# sci-misc/stable-diffusion-cpp bump hints

Not a plain rename. Each bump needs:

- `MY_COMMIT` = the 7-char commit in the tag name (`master-<build>-<commit>`).
- `GGML_COMMIT` = the ggml submodule pointer at that tag. It moves between
  releases, so fetch it: `curl -s https://api.github.com/repos/leejet/stable-diffusion.cpp/git/trees/<tag> | ... path==ggml`.
  Then re-fetch the ggml distfile and regenerate the Manifest. Patches 0004/0005
  (ggml vulkan) still apply with fuzz/offset.
- 0007 (ffmpeg `<exception>` include) went redundant at 1266 — upstream added the
  include. Drop it from PATCHES once it no longer applies; keep the file (9999 uses it).
- hipcc compiles every .cpp as HIP (`rocm_use_hipcc` sets CXX=hipcc). A global
  variable whose initializer references host-only functions (1266's
  `sd_vulkan_vae::vae_tile_ops{split,merge,finish}`) fails the device link with
  `undefined symbol`. Fix: make it a host-only accessor function (0008 patch,
  applied in src_prepare only when `use hip`). If a future version adds another
  such global, expect the same failure and the same fix. `__host__` on the
  variable does NOT work. Do not drop CXX=hipcc: ggml-hip relies on
  CXX_IS_HIPCC to enable_language(HIP).
- ggml-vulkan builds shaderc (SPIRV-Tools/GLSLang, host-only) through an
  ExternalProject that propagates CMAKE_C/CXX_COMPILER. With hipcc, clang
  parses `operator<<<T>` specializations (hex_float.h Float16/BFloat16) as
  kernel launches. 9999 fix: 0009 swaps hipcc for clang/clang++ and drops
  CMAKE_TOOLCHAIN_FILE from propagation (gentoo_toolchain.cmake re-sets the
  compilers to hipcc after the -C cache file). Note 0008/0009 apply to the
  ggml submodule only for 9999; the release's pinned ggml predates both.
- 0003 rebased for 9999 onto HEAD 0d314cc: convert_tensor fallback now runs
  inside upstream c2e8de6's try/catch and null-convert_buf breaks instead of
  returning. 0006/0007 dropped from 9999 (upstream 70aa035, b6f8f93); the
  shared copies are untouched for the release.

- 1352: 0003 rebased onto upstream's c2e8de6 try/catch (null-convert_buf
  still `return`); 0004 rebased onto ggml 1b15aef807 — get_fa_pipeline_state
  gained use_kv_rows/bias_bins/gqa_tok, flag 32 is now Q_IN_REGS so
  KV_TAIL_SHIFT uses flag 8192, and the cpp condition now excludes
  use_kv_rows. In cm1.comp, mask loads use fa_mask_index_ts + mcol (mask
  is no longer fa_kv_index-gated), stage_k/stage_v now test GATHER_KV
  instead of USE_SPARSE, and the stage_v inner bounds check is gone
  (kv_active encodes it). 0009 (shaderc host compiler) is now needed by
  the release too — copied to files/0009 and added to the non-9999
  PATCHES; the pinned ggml no longer predates it.
