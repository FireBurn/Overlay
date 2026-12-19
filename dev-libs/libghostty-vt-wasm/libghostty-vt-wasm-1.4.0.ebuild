# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DESCRIPTION="libghostty-vt as a static WebAssembly library"
HOMEPAGE="https://lib.ghostty.org/vt/"

declare -g -r -A ZBS_DEPENDENCIES=(
	[N-V-__8AADYiAAB_80AWnH1AxXC0tql9thT-R-DYO1gBqTLc.tar.gz]='https://deps.files.ghostty.org/pixels-12207ff340169c7d40c570b4b6a97db614fe47e0d83b5801a932dcd44917424c8806.tar.gz'
	[aro-0.0.0-JSD1QtuBNwCASyBtNF3pqTl_W3oAJQGEVyFAtrBSE_Pa.tar.gz]='https://deps.files.ghostty.org/aro-d0c8c4d9c55daa7ef6e40cf0f630a5b5e900989b.tar.gz'
	[N-V-__8AAGmZhABbsPJLfbqrh6JTHsXhY6qCaLAQyx25e0XE.tar.gz]='https://deps.files.ghostty.org/highway-66486a10623fa0d72fe91260f96c892e41aceb06.tar.gz'
	[translate_c-2.0.0-Q_BUWltOBwBYABF84EUL208pIFeUIwbBs29FmVBaafN5.tar.gz]='https://deps.files.ghostty.org/translate_c-02ff0c523fb92a38939b04d0145c4a9602a74d56.tar.gz'
	[uucode-0.2.0-ZZjBPoGFVgCiflJNFc6Io8xzC67B6PA5bUkk4LT0kCxg.tar.gz]='https://deps.files.ghostty.org/uucode-ea62149739404a73c202b48a33bf6dd2af4bd9b0.tar.gz'
	[N-V-__8AAP5JWgCGP_AD0teWpa4krRvE9VPZzvviGdbmN4jI.tar.gz]='https://deps.files.ghostty.org/wuffs-7411f488fe2e2c205c3d3b3d28638b7356522930.tar.gz'
)

ZIG_SLOT="0.17"
ZIG_NEEDS_LLVM=1
inherit zig

SRC_URI="
	https://release.files.ghostty.org/${PV}/ghostty-${PV}.tar.gz
	${ZBS_DEPENDENCIES_SRC_URI}
"
S="${WORKDIR}/ghostty-${PV}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64"
RESTRICT="strip test"

pkg_setup() {
	export ZIG_TARGET=wasm32-freestanding ZIG_CPU=baseline
	zig_pkg_setup
}

src_prepare() {
	zig_src_prepare
	# Zig built against LLVM 23 no longer knows this CPU feature
	sed -i '/\.amx_tf32,/d' "${ZIG_LOCAL_PKG_DIR}"/aro-*/src/aro/Compilation.zig || die
}

src_configure() {
	local my_zbs_args=(
		-Doptimize=ReleaseSmall
		-Demit-lib-vt=true
		-Dapp-runtime=none
		-Demit-xcframework=false
		-Demit-themes=false
		-Dsimd=false
		-Dversion-string="${PV}"
		-Dstrip=false
	)

	zig_src_configure
}

src_install() {
	DESTDIR="${T}/image" ezig build install "${ZBS_ARGS[@]}"
	insinto /usr/lib/libghostty-vt-wasm
	doins "$(find "${T}/image" -name libghostty-vt.a -print -quit)"
}
