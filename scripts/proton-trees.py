#!/usr/bin/env python3
"""Pin the submodules of a GE-Proton release in its ebuild.

Usage: proton-trees.py EBUILD VERSION

Rewrites PROTON_TREES, VKD3D_PROTON_COMMIT and WINE_REVERT_COMMIT from the
GE-Proton tag. Top level submodules are the ones already listed plus any that
the prep script patches; what lives under them is found recursively. Those in
UNUSED are not needed by the build. Exits with status 3, after writing the
ebuild, if there is a new top level submodule for src_compile to build.
"""
import base64
import concurrent.futures
import configparser
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request

REPO = "GloriousEggroll/proton-ge-custom"
PREP = "patches/protonprep-valve-staging.sh"
UNUSED = re.compile(r"^protonfixes/")


def token():
    if os.environ.get("GITHUB_TOKEN"):
        return os.environ["GITHUB_TOKEN"]
    try:
        return subprocess.run(["gh", "auth", "token"], capture_output=True,
                              text=True, timeout=20).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ""


TOKEN = token()


def api(path, missing_ok=False):
    req = urllib.request.Request(f"https://api.github.com/repos/{path}")
    if TOKEN:
        req.add_header("Authorization", f"Bearer {TOKEN}")
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        if missing_ok and e.code == 404:
            return None
        sys.exit(f"ERROR: {path}: {e}")


def text(repo, path, ref):
    data = api(f"{repo}/contents/{path}?ref={ref}", missing_ok=True)
    return base64.b64decode(data["content"]).decode() if data else ""


def submodules(repo, ref):
    """{path: (repository, commit)} of the submodules REPO has at REF."""
    modules = text(repo, ".gitmodules", ref)
    if not modules:
        return {}
    ini = configparser.ConfigParser(strict=False, interpolation=None)
    ini.read_string("\n".join(line.strip() for line in modules.splitlines()))
    tree = api(f"{repo}/git/trees/{ref}?recursive=1")
    pins = {t["path"]: t["sha"] for t in tree["tree"] if t["type"] == "commit"}
    found = {}
    for section in ini.sections():
        path, url = ini[section]["path"], ini[section]["url"]
        if path not in pins:
            if tree.get("truncated"):
                sys.exit(f"ERROR: {repo}: tree listing cut short, {path} not seen")
            continue
        found[path] = (re.sub(r"\.git$", "", url.rstrip("/")), pins[path])
    return found


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    ebuild, version = sys.argv[1:]
    tag = "GE-Proton" + version.replace(".", "-", 1)
    with open(ebuild) as f:
        src = f.read()
    block = re.search(r'^PROTON_TREES=\(\n(.*?)^\)\n', src, re.M | re.S)
    if not block:
        sys.exit(f"ERROR: no PROTON_TREES in {ebuild}")
    listed = [line.strip().strip('"').split()[0]
              for line in block[1].splitlines() if line.strip()]

    top = submodules(REPO, tag)
    prep = text(REPO, PREP, tag)
    if not prep:
        sys.exit(f"ERROR: {tag} has no {PREP}")
    wanted = [p for p in listed if p in top]
    added = []
    gone = [p for p in listed if p not in top
            and not any(p.startswith(q + "/") for q in wanted)]
    if gone:
        sys.exit(f"ERROR: {tag} no longer has {', '.join(gone)}")
    for path in re.findall(r"^\s*pushd\s+(\S+)", prep, re.M):
        if path in top and path not in wanted:
            added.append(path)
            wanted.append(path)

    trees = [(p, *top[p]) for p in wanted]
    level = trees
    while level:
        for path, url, _ in level:
            if not url.startswith("https://github.com/"):
                sys.exit(f"ERROR: {path} is not on GitHub: {url}")
        with concurrent.futures.ThreadPoolExecutor(8) as pool:
            subs = list(pool.map(lambda t: submodules(t[1][19:], t[2]), level))
        level = [(f"{tree[0]}/{sub}", *pin)
                 for tree, found in zip(level, subs) for sub, pin in found.items()
                 if not UNUSED.match(f"{tree[0]}/{sub}")]
        for path, _, _ in level:
            if path not in listed:
                print(f"new nested submodule: {path}")
        trees = trees + level
    # keep the order of the list; new trees go last, parents still first
    order = {p: i for i, p in enumerate(listed)}
    trees.sort(key=lambda t: order.get(t[0], len(order)))

    reverts = re.findall(r"git revert --no-commit ([0-9a-f]{40})", prep)
    if len(reverts) != 1:
        sys.exit(f"ERROR: expected one git revert in {PREP}, found {len(reverts)}")

    lines = "".join(f'\t"{p} {u[19:]} {c}"\n' for p, u, c in trees)
    src = src[:block.start(1)] + lines + src[block.end(1):]
    for name, value in (("VKD3D_PROTON_COMMIT", top["vkd3d-proton"][1]),
                        ("WINE_REVERT_COMMIT", reverts[0])):
        src, n = re.subn(rf"^{name}=.*$", f"{name}={value}", src, flags=re.M)
        if n != 1:
            sys.exit(f"ERROR: {name} not found in {ebuild}")
    with open(ebuild, "w") as f:
        f.write(src)
    print(f"pinned {len(trees)} trees from {tag}")
    if added:
        print(f"ERROR: new submodule {', '.join(added)}: the pins are written, but "
              "src_compile has to build it the way Makefile.in does", file=sys.stderr)
        sys.exit(3)


if __name__ == "__main__":
    main()
