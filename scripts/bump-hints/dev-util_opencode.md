# dev-util/opencode

- Ship the web UI, as upstream does. Never add --skip-web-ui.
- NPM_PKGS: scripts/npm-deps.py on bun.lock. Drop elibc_musl from the two iroh
  musl entries afterwards: bun fetches them on glibc too.
- CRATES and GIT_CRATES: scripts/opencode-crates.py <version> <ebuild>. It also
  prints the dev-util/wasm-bindgen-cli version needed; rename that ebuild and
  its pin in BDEPEND if it changed (its lockfile is resolved from CRATES, so
  regenerate CRATES and GIT_CRATES from upstream's workspace).
- files/web-build.sh is a port of packages/desktop/scripts/web.ps1. Diff the
  script between the two tags and carry over any change.
- web-publish-manifest.mjs and web-verify-packs.mjs are the inline scripts of
  web.ps1; refresh them if they changed.
- dev-util/binaryen: web.ps1 names the version it pins.
- dev-libs/libghostty-vt-wasm: packages/desktop/crates/terminal/build.rs names
  the Ghostty version it pins.
- The fat LTO link needs about 10 GB and most of an hour. Start it detached.
- 2.7.0: wasm-bindgen-cli 0.2.129, binaryen 134 and libghostty-vt-wasm 1.4.0
  all unchanged; NPM_PKGS changed only psychoscript 0.20.0 -> 0.22.0 and dropped
  htmlparser2. web.ps1 dropped `-C target-feature=+simd128` and `--enable-simd`
  (WebKit JSC bug), always sets RUNE_SPLIT_SKIP_BROTLI=1 on finalize-manifest,
  gives rune-cli opt-level=2/lto=false/codegen-units=16, and extracts the Brotli
  step into scripts/web-brotli.mjs, which the port now runs after web-page.mjs
  (the port had no Brotli step before). Inline manifest/verify scripts unchanged.
