# app-emulation/proton-ge-custom

- Every release pins its submodules. Run `scripts/proton-trees.py <ebuild> <version>` after the rename; the bumper does
  this in its pins step. A plain rename builds the new launcher and patches on the old Wine and DXVK, as 11.18 and
  11.19 did.
- If the script reports a new submodule, build it in `src_compile` the way Proton's `Makefile.in` does and install it
  under `components/lib/wine/<name>/`. `cnc-ddraw` (11.20) is an example.
- A patch that fails in the prep script stops the build. Check the pins before changing or dropping a patch.
