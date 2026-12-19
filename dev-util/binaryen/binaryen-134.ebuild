# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit cmake

DESCRIPTION="Optimizer and compiler toolchain library for WebAssembly"
HOMEPAGE="https://github.com/WebAssembly/binaryen"
SRC_URI="https://github.com/WebAssembly/binaryen/archive/refs/tags/version_${PV}.tar.gz -> ${P}.gh.tar.gz"
S="${WORKDIR}/${PN}-version_${PV}"

LICENSE="Apache-2.0"
SLOT="0"
KEYWORDS="~amd64"
RESTRICT="test"

src_configure() {
	local mycmakeargs=(
		-DBUILD_TESTS=OFF
		-DENABLE_WERROR=OFF
		-DINSTALL_LIBS=ON
	)
	cmake_src_configure
}
