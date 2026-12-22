# dev-lang/bun

- CRATES lists only bun's own lockfiles. Do not add std's crates for
  -Zbuild-std: src_unpack copies them from the installed rust-src.
- Build with the newest released stable Rust. Never add a beta or nightly
  toolchain for bun without asking. The pinned nightly's newer APIs can be
  worked around in src_prepare (see the 1.5.0 ebuild): feature gates, closures
  around extern "C" fns, borrow checker rewrites.
