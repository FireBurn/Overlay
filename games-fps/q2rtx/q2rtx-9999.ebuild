# Copyright 2025-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

PYTHON_COMPAT=( python3_{11..14} )
inherit cmake git-r3 python-any-r1

EGIT_REPO_URI="https://github.com/FireBurn/Q2RTX.git"
EGIT_SUBMODULES=( '-*' 'extern/stb' 'extern/tinyobjloader-c' 'extern/UniversalScalers-Vulkan' )
RELEASE_VER="1.8.0"

DESCRIPTION="NVIDIA's implementation of RTX ray-tracing in Quake II"
HOMEPAGE="https://github.com/NVIDIA/Q2RTX"
SRC_URI="
	https://github.com/NVIDIA/Q2RTX/releases/download/v${RELEASE_VER}/q2rtx-${RELEASE_VER}-linux.tar.gz
"

LICENSE="GPL-2 MIT all-rights-reserved"
SLOT="0"
KEYWORDS="~amd64"
IUSE="+universal-scalers"
RESTRICT="bindist mirror"

DEPEND="
	dev-util/vulkan-headers
	media-libs/vulkan-loader
	media-libs/libsdl2
	media-libs/openal
	net-misc/curl
	virtual/zlib
"

BDEPEND="
	${PYTHON_DEPS}
	app-arch/7zip
	dev-util/glslang
	dev-util/spirv-tools
	universal-scalers? ( media-libs/shaderc )
"

RDEPEND="
	${DEPEND}
"

src_unpack() {
	git-r3_src_unpack

	unpack q2rtx-${RELEASE_VER}-linux.tar.gz
}

src_prepare() {
	cmake_src_prepare

	local release_base=${WORKDIR}/${PN}/baseq2

	[[ -f ${release_base}/blue_noise.pkz ]] || die "missing blue_noise.pkz"
	[[ -f ${release_base}/q2rtx_media.pkz ]] || die "missing q2rtx_media.pkz"
	[[ -f ${release_base}/pak0.pak ]] || die "missing shareware pak0.pak"
	[[ -d ${release_base}/players ]] || die "missing shareware player models"

	cp -p "${release_base}/blue_noise.pkz" "${S}/baseq2/" || die
	# The checkout deliberately omits NVIDIA's large media tree. The packaging
	# script updates only the source-controlled menu/config entries in this
	# release archive, preserving the original textures/models/audio.
	cp -p "${release_base}/q2rtx_media.pkz" "${S}/baseq2/" || die
	mkdir -p "${S}/baseq2/shareware" || die
	cp -p "${release_base}/pak0.pak" "${S}/baseq2/shareware/" || die
	cp -a "${release_base}/players" "${S}/baseq2/shareware/" || die
}

src_configure() {
	local mycmakeargs=(
		-DCONFIG_LINUX_PACKAGING_SUPPORT=ON
		-DCONFIG_LINUX_PACKAGING_SKIP_PKZ=OFF
		-DCONFIG_BUILD_GLSLANG=OFF
		-DCONFIG_VKPT_RENDERER=ON
		-DCONFIG_VKPT_UNIVERSAL_SCALERS=$(usex universal-scalers ON OFF)
		-DUSE_SYSTEM_ZLIB=ON
		-DUSE_SYSTEM_OPENAL=ON
		-DUSE_SYSTEM_CURL=ON
		-DUSE_SYSTEM_SDL2=ON
	)
	cmake_src_configure
}

src_install() {
	cmake_src_install

	local game_root=${ED}/usr/share/quake2rtx
	[[ -x ${ED}/usr/bin/q2rtx ]] || die "launcher was not installed to /usr/bin"
	grep -Fq "Q2RTX shader layout revision:" "${ED}/usr/bin/q2rtx" ||
		die "launcher shader-layout migration was not installed"
	[[ -x ${ED}/usr/bin/q2rtxded ]] || die "dedicated server was not installed to /usr/bin"
	[[ -x ${game_root}/bin/q2rtx ]] || die "client binary was not installed"
	[[ -x ${game_root}/bin/find-retail-paks.sh ]] || die "retail PAK importer was not installed"
	[[ -f ${game_root}/baseq2/q2rtx_media.pkz ]] || die "media archive was not installed"
	[[ -f ${game_root}/baseq2/q2rtx.menu ]] || die "versioned menu override was not installed"
	[[ -f ${game_root}/baseq2/shaders.pkz ]] || die "shader archive was not installed"
	[[ -f ${game_root}/baseq2/blue_noise.pkz ]] || die "blue-noise asset was not installed"
	[[ -f ${game_root}/baseq2/pak0.pak ]] || die "shareware PAK was not installed"
	[[ -d ${game_root}/baseq2/players ]] || die "shareware player models were not installed"
}

pkg_postinst() {
	elog "The shareware data is installed. Retail PAKs, players, and music are optional."
	elog "On first launch, choose the retail import prompt or copy them to:"
	elog "  \${XDG_DATA_HOME:-\${HOME}/.local/share}/quake2rtx/baseq2"
	if use universal-scalers; then
		elog "UniversalScalers-Vulkan v2.0.0 is enabled (flt_upscaler string keys):"
		elog "  - auto, fsr4, fsr3, xess, dlss, sgsr2, nis, off"
		elog "  - DLSS 5 Neural Rendering (flt_dlss_nr) & FSR3 Frame Generation (flt_frame_generation)"
		elog "  - Optional runtime shader/model blobs can be placed under ~/.local/share/quake2rtx/baseq2/:"
		elog "    fsr4_shaders/, xess/, dlss_models/"
	fi
}
