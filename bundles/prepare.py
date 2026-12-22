#!/usr/bin/env python3
"""prepare: fetch one tool's locked source for a bundle build and apply its patch queue.

Usage: bundles/prepare.py TOOL --src DIR [--variant baseline|patched] [--github-output FILE]

For a bundle of several tools (a [bundles.*] table of suite.lock, e.g. formal) it only prints
the bundle's name and its members; each member is prepared on its own.

Reads suite.lock, checks out the tool's locked commit (with submodules) into DIR, applies the
tool's patches in the patched variant (for OpenROAD also its OpenSTA patches, inside the
submodule, and then its late_patches from the top of the tree), and prints the bundle name and
version. The version is the locked describe string (or commit) with -fesN for N patches and
late_patches together, -staM for M OpenSTA patches, -experimental for a
patched build that suite.lock marks experimental, and -pgo. With
--github-output it also appends name=, version=, rev= and pgo= lines to that file.

Exit code: 0, 1 if a command fails, 2 for wrong usage. Needs git and Python 3.11.
"""

from __future__ import annotations

import argparse
import hashlib
import re
import shutil
import subprocess
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def git(*args: str, cwd: Path) -> None:
    """Run a git command in a directory; raise on failure."""
    subprocess.run(["git", *args], cwd=cwd, check=True)


def version_of(describe: str) -> str:
    """Turn a describe string into a version, as nix/lock.nix does."""
    match = re.match(r"([A-Za-z0-9]*-)?v?([0-9].*)", describe)
    return (match.group(2) if match else describe).replace("_", ".")


def bundle_name(bundle: str, lock: dict, github_output: Path | None) -> int:
    """Print the name of a bundle of several tools (suite.lock [bundles.*]); fetch nothing.

    Its version is the first tool's version and the first eight hex digits of the sha256 of
    every member's `tool rev` line, so any moved commit gives a new name. With --github-output
    also name=, version=, tools= (space-separated) and versions= (tool=describe, comma-separated).
    """
    tools = lock["bundles"][bundle]["tools"]
    lines = "".join(f"{tool} {lock['tools'][tool]['rev']}\n" for tool in tools)
    digest = hashlib.sha256(lines.encode()).hexdigest()[:8]
    version = f"{version_of(lock['tools'][tools[0]]['describe'])}-{digest}"
    version = re.sub(r"[^A-Za-z0-9._-]", "-", version)
    name = f"fes-{bundle}-{version}"
    described = ",".join(f"{tool}={lock['tools'][tool]['describe']}" for tool in tools)
    print(f"{name} ({described})")
    if github_output:
        with github_output.open("a") as out:
            out.write(f"name={name}\nversion={version}\ntools={' '.join(tools)}\n")
            out.write(f"versions={described}\n")
    return 0


def main() -> int:
    """Prepare the source; see the module docstring."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("tool")
    parser.add_argument("--src", type=Path, required=True)
    parser.add_argument("--variant", choices=["baseline", "patched"], default="patched")
    parser.add_argument("--github-output", type=Path)
    args = parser.parse_args()

    lock = tomllib.loads((ROOT / "suite.lock").read_text())
    if args.tool in lock.get("bundles", {}):
        return bundle_name(args.tool, lock, args.github_output)
    entry = lock["tools"].get(args.tool) or lock.get("external", {}).get(args.tool)
    if entry is None:
        parser.error(f"unknown tool {args.tool}")

    src = args.src
    src.mkdir(parents=True, exist_ok=True)
    git("init", "-q", cwd=src)
    # A named remote: relative submodule URLs (OpenROAD's OpenSTA) resolve against it.
    git("remote", "add", "origin", entry["repo"], cwd=src)
    git("fetch", "-q", "--depth", "1", "origin", entry["rev"], cwd=src)
    git("checkout", "-q", "FETCH_HEAD", cwd=src)
    git("submodule", "update", "-q", "--init", "--recursive", "--depth", "1", cwd=src)

    patches = entry.get("patches", []) if args.variant == "patched" else []
    for patch in patches:
        git("apply", "--whitespace=nowarn", str(ROOT / "patches" / args.tool / patch), cwd=src)
    # OpenROAD's OpenSTA queue applies inside the submodule, at its locked commit.
    sta_patches = entry.get("sta_patches", []) if args.variant == "patched" else []
    if "sta_rev" in entry:
        sta = src / entry["sta_path"]
        head = subprocess.run(["git", "rev-parse", "HEAD"], cwd=sta, check=True,
                              capture_output=True, text=True).stdout.strip()
        if head != entry["sta_rev"]:
            print(f"prepare: {entry['sta_path']} is at {head}, suite.lock says {entry['sta_rev']}",
                  file=sys.stderr)
            return 1
    for patch in sta_patches:
        git("apply", "--whitespace=nowarn", str(ROOT / "patches" / "opensta" / patch),
            cwd=src / entry["sta_path"])
    # Patches that also change the OpenSTA submodule apply after its queue, from the top.
    late_patches = entry.get("late_patches", []) if args.variant == "patched" else []
    for patch in late_patches:
        git("apply", "--whitespace=nowarn", str(ROOT / "patches" / args.tool / patch), cwd=src)
    patches = patches + late_patches

    describe = entry.get("describe", entry["rev"][:9])
    version = version_of(describe)
    if patches:
        version += f"-fes{len(patches)}"
    if sta_patches:
        version += f"-sta{len(sta_patches)}"
    if args.variant == "patched" and entry.get("experimental", False):
        version += "-experimental"
    pgo = args.variant == "patched" and bool(entry.get("pgo", False))
    if pgo:
        version += "-pgo"
    version = re.sub(r"[^A-Za-z0-9._-]", "-", version)
    name = f"fes-{args.tool}-{version}"
    if args.tool == "iverilog":
        # Icarus takes its version tag from git when .git exists; a shallow clone has no tags,
        # so give it the locked describe string and no .git (as in the Nix build).
        tag = describe + (f"+fes.{len(patches)}" if patches else "") + ("+pgo" if pgo else "")
        (src / "release_tag.h").write_text(f'#define VERSION_TAG "{tag}"\n')
        shutil.rmtree(src / ".git")
    print(f"{name} (rev {entry['rev'][:12]}, {len(patches)} patches, "
          f"{len(sta_patches)} OpenSTA patches, pgo {pgo})")
    if args.github_output:
        with args.github_output.open("a") as out:
            out.write(f"name={name}\nversion={version}\nrev={entry['rev']}\n")
            out.write(f"describe={describe}\n")
            out.write(f"pgo={'1' if pgo else '0'}\npatches={len(patches)}\n")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as error:
        print(f"prepare: {error}", file=sys.stderr)
        sys.exit(1)
