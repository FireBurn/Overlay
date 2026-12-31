# sci-misc/llama-cpp

- 1.3.0: all 20 release patches rebased. Not a simple rename.
- 0001 (iq4_xs): the failed automatic attempt's workdir had hunks 3 and 5
  partially applied. Always verify rebased patches against a fresh extract
  of the distfile and diff the patched trees, not just `patch` exit codes.
- 0010 (gated_delta_net state): upstream added `misalign_offsets`, taking
  `vk_op_gated_delta_net_push_constants` to 32 fields / 128 bytes, so the
  patch's `out_stride` overflowed the 128-byte static_assert. Fix packs
  `K` and `keep` into one `k_keep` word (`K << 1 | keep`) in the struct,
  the shader and the pc initializer; 33 fields would be 132 bytes.
- 0018/0021: upstream took FA flag 4096 for FP8; 0021 uses free bit 2048
  (`FA_FLAG_P_TRANSPOSED`) and is disabled for FP8.
- 0009: `tests/test-backend-ops.cpp` was split into
  `tests/test-backend-ops/attention.cpp`; eval/perf cases go in
  `add_eval_cases_attention` / `add_perf_cases_attention`.
- npm: `ui/apps/chat/package-lock.json` deps identical to 1.2.0 (638
  packages); `scripts/npm-deps.py --strict --ebuild` reports "no NPM_PKGS
  block found" because the block is indented inside the PV if/else, so
  generate without `--ebuild` and compare instead.
