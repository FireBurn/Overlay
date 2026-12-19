#!/usr/bin/env python3
# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2
"""Regenerate CRATES and GIT_CRATES of dev-util/opencode.

Usage: opencode-crates.py VERSION EBUILD

The web UI is built from five Cargo workspaces: the desktop one and its
terminal guest in opencode, and Rune with its two guests at the revision the
desktop one pins. Their lockfiles are merged and given to cargo-crates.py.
"""

import json
import re
import subprocess
import sys
import tempfile
import tomllib
import urllib.request
from pathlib import Path


def lock(repo, rev, path):
    url = f"https://raw.githubusercontent.com/{repo}/{rev}/{path}"
    with urllib.request.urlopen(url, timeout=60) as r:
        return tomllib.loads(r.read().decode())["package"]


def main():
    version, ebuild = sys.argv[1], sys.argv[2]
    desktop = lock("anomalyco/opencode", f"v{version}", "packages/desktop/Cargo.lock")
    revs = {m[1] for p in desktop if (m := re.search(r"anomalyco/rune\?rev=(\w+)", p.get("source", "")))}
    if len(revs) != 1:
        sys.exit(f"expected one pinned Rune revision, found {sorted(revs)}")
    rune = revs.pop()

    packages = desktop + lock("anomalyco/opencode", f"v{version}",
                              "packages/desktop/tools/terminal-wasm/Cargo.lock")
    for path in ("Cargo.lock", "tools/mermaid-wasm/Cargo.lock", "tools/spell-wasm/Cargo.lock"):
        packages += lock("anomalyco/rune", rune, path)

    seen = sorted({(p["name"], p["version"], p["source"]) for p in packages if "source" in p})
    with tempfile.TemporaryDirectory() as tmp:
        merged = Path(tmp) / "Cargo.lock"
        merged.write_text("".join(
            f"[[package]]\nname = {json.dumps(n)}\nversion = {json.dumps(v)}\nsource = {json.dumps(s)}\n\n"
            for n, v, s in seen))
        script = Path(__file__).with_name("cargo-crates.py")
        subprocess.run([sys.executable, str(script), str(merged), "--ebuild", ebuild], check=True)

    bindgen = sorted({p["version"] for p in desktop if p["name"] == "wasm-bindgen"})
    print(f"web UI needs dev-util/wasm-bindgen-cli {', '.join(bindgen)}")


if __name__ == "__main__":
    main()
