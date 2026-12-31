#!/bin/bash
# The release path of packages/desktop/scripts/web.ps1, which needs PowerShell.
# Run from packages/desktop; FILESDIR and OPENCODE_VERSION come from the ebuild.

set -eu -o pipefail

root="${PWD}"
out="${root}/target/web"
next="${out}.next"
wasm_target=wasm32-unknown-unknown

us=$'\x1f'
join() { local IFS="${us}"; echo "$*"; }

# wasm_cargo RUSTFLAGS_ARRAY_NAME CARGO_ARGS...
# The host RUSTFLAGS of make.conf must not reach the wasm targets.
wasm_cargo() {
	local -n _flags="$1"; shift
	env -u RUSTFLAGS CARGO_ENCODED_RUSTFLAGS="$(join "${_flags[@]}")" cargo "$@"
}

flags=(
	--cfg 'getrandom_backend="wasm_js"'
	--cfg rune_wasm_split
	-C link-arg=--emit-relocs
	-C link-arg=--no-merge-data-segments
	-C link-arg=-zstack-size=2097152
	"--remap-path-prefix=${root}=/app"
	"--remap-path-prefix=${CARGO_HOME}=/cargo"
)
messages="${root}/target/web-cargo.json"
mkdir -p "${root}/target"
OPENCODE_RUNE_VERSION="${OPENCODE_VERSION}" OPENCODE_RUNE_BUILD_CHANNEL=stable \
	wasm_cargo flags build --offline -p opencode-web --lib --target "${wasm_target}" --release \
	--config 'profile.release.package.zeno.opt-level=3' \
	--config 'profile.release.package.rune-paint.opt-level=3' \
	--config 'profile.release.package.rune-cpu-boot.opt-level=3' \
	--config 'profile.release.opt-level="z"' \
	--config 'profile.release.lto="fat"' \
	--config 'profile.release.codegen-units=1' \
	--config 'profile.release.debug=0' \
	--config 'profile.release.strip="debuginfo"' \
	--config 'profile.release.incremental=false' \
	--message-format=json-render-diagnostics >"${messages}"

meta="${root}/target/web-metadata.json"
cargo metadata --offline --format-version 1 --filter-platform "${wasm_target}" >"${meta}"

json() { python3 -c "import json,sys; $1" "${@:2}"; }
crate_dir() {
	json 'import os; print(next(os.path.dirname(p["manifest_path"]) for p in json.load(open(sys.argv[1]))["packages"] if p["name"] == sys.argv[2]))' "${meta}" "$1"
}
target_dir="$(json 'print(json.load(open(sys.argv[1]))["target_directory"])' "${meta}")"
wasm="${target_dir}/${wasm_target}/release/opencode_web.wasm"
desktop_out="$(json '
import os, re
rx = re.compile(r"(?:^opencode-desktop |#opencode-desktop(?:@|$)|/opencode-desktop#[0-9])")
out, matched = None, False
for line in open(sys.argv[1]):
    m = json.loads(line) if line.startswith("{") else {}
    if m.get("reason") != "build-script-executed" or not m.get("out_dir") or not m.get("package_id"):
        continue
    if rx.search(m["package_id"]):
        od = m["out_dir"]
        wasm_out = "/wasm32-unknown-unknown/" in od or os.path.isfile(os.path.join(od, "web-plugins", "index.json"))
        if wasm_out or not matched:
            out, matched = od, wasm_out or matched
print(out or "")' "${messages}")"
[[ -n ${desktop_out} ]] || { echo "no out_dir for opencode-desktop" >&2; exit 1; }

kit="$(crate_dir rune-kit-core)"
rune="${kit%/crates/*}"

env -u RUSTFLAGS cargo build --offline --release -p rune-cli \
	--manifest-path "${rune}/Cargo.toml" --target-dir "${target_dir}/rune-cli" \
	--config 'profile.release.opt-level=2' \
	--config 'profile.release.lto=false' \
	--config 'profile.release.codegen-units=16'
rune_cli="${target_dir}/rune-cli/release/rune"

opt_features=(
	--enable-bulk-memory --enable-nontrapping-float-to-int
	--enable-sign-ext --enable-mutable-globals --enable-reference-types
	--enable-multivalue --enable-extended-const
)
# optimise FILE OPTIONS...
optimise() {
	local f="$1"; shift
	wasm-opt -Oz --converge "$@" "${opt_features[@]}" -o "${f}.opt" "${f}"
	mv "${f}.opt" "${f}"
}

rm -rf "${next}"
stage="${next}/.split"
mkdir -p "${stage}"
"${rune_cli}" split "${wasm}" --out-dir "${stage}" --pre-opt

# chunks MANIFEST -- the main module, then the other chunks
chunks() {
	json 'm = json.load(open(sys.argv[1]))
print(m["main"]["file"])
for c in [m.get("shared"), *m.get("chunks", [])]:
    if c and c.get("file"): print(c["file"])' "$1"
}
mapfile -t files < <(chunks "${stage}/split-manifest.json")
main="${stage}/${files[0]}"

wasm-bindgen --target web --keep-lld-exports --no-typescript --out-dir "${next}" --out-name app "${main}"
optimise "${next}/app_bg.wasm" -g
for f in "${files[@]:1}"; do
	optimise "${stage}/${f}"
done

bun "${root}/scripts/web-warm.mjs" "${next}/app_bg.wasm" "${root}/apps/web/warm.txt"
cp "${next}/app_bg.wasm" "${main}"
RUNE_SPLIT_SKIP_BROTLI=1 "${rune_cli}" split --finalize-manifest "${stage}"
cp "${main}" "${next}/app_bg.wasm"
mapfile -t files < <(chunks "${stage}/split-manifest.json")
for f in "${files[@]:1}"; do
	cp "${stage}/${f}" "${next}/"
done
bun "${FILESDIR}/web-publish-manifest.mjs" "${stage}/split-manifest.json" "${next}"
cp "${rune}/scripts/web-chunk-loader.mjs" "${next}/chunk-loader.js"
rm -rf "${stage}"

assets="${root}/apps/desktop/assets"
mkdir -p "${next}"/{fonts,spell,assets,math,plugins}
cp "${root}"/apps/web/fonts/*.woff2 "${next}/fonts/"
cp "${assets}"/fonts/{*-LICENSE.txt,OpenMono-OFL.txt} "${next}/fonts/"
cp "${root}"/apps/web/spell/{*.aff,*.dic,*.LICENSE.txt} "${next}/spell/"
cp "${root}/LICENSE" "${root}/THIRD_PARTY_NOTICES.md" "${assets}/themes.json" "${next}/"
cp "${root}/features/settings/assets/anomaly-brush.svg.body" "${next}/assets/"
bun "${root}/scripts/web-i18n.mjs" "${next}/i18n"
cp "${kit}"/assets/math/{ratex-math.wasm.deflate,katex-fonts.pack.deflate} "${next}/math/"
cp "$(crate_dir rune-highlights)/vendor/highlights.wasm" "${next}/"

# guest MANIFEST NAME MAX_MEMORY REMAP
guest() {
	local manifest="$1" name="$2" dir="${target_dir}/$2-wasm"
	local gflags=( "--remap-path-prefix=$4" -C "link-arg=--max-memory=$3" )
	wasm_cargo gflags build --offline --release --target "${wasm_target}" \
		--manifest-path "${manifest}" --target-dir "${dir}"
	cp "${dir}/${wasm_target}/release/${name}_wasm.wasm" "${next}/${name}.wasm"
	optimise "${next}/${name}.wasm"
}
guest "${rune}/tools/mermaid-wasm/Cargo.toml" mermaid 67108864 "${rune}=/rune"
guest "${rune}/tools/spell-wasm/Cargo.toml" spell 268435456 "${rune}=/rune"
guest "${root}/tools/terminal-wasm/Cargo.toml" terminal 268435456 "${root}=/app"

cp -r "${assets}/sounds" "${next}/sounds"
cp -r "${root}"/apps/web/pwa/* "${next}/"
bun "${root}/scripts/web-icons.mjs" "$(crate_dir rune-theme-opencode)" "${next}/icons"

json 'print("\n".join(e["file"] for e in json.load(open(sys.argv[1]))))' "${desktop_out}/web-plugins/index.json" |
	while read -r pack; do
		cp "${desktop_out}/web-plugins/${pack}" "${next}/plugins/"
	done
sha="$(sha256sum "${wasm}" | cut -d' ' -f1)"
bun "${FILESDIR}/web-verify-packs.mjs" "${next}/plugins" "${desktop_out}/web-plugins/index.json" \
	"${desktop_out}/js_builtins.rs" write "${wasm}.web-plugins.json" "${sha}" "${desktop_out}"
bun "${root}/scripts/web-page.mjs" "${next}"
bun "${root}/scripts/web-brotli.mjs" "${next}"

rm -rf "${out}"
mv "${next}" "${out}"
