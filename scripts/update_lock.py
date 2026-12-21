#!/usr/bin/env python3
"""update_lock: move the tools in suite.lock to their current upstream heads.

Usage: scripts/update_lock.py [--lock FILE] [--tool NAME ...] [--check]

For each tool (default: all) it reads the head of the tracked branch, and if that differs from
the locked commit it fetches the source with `nix flake prefetch` (the same fetcher the flake
uses, so the hash matches) and rewrites `rev`, `narHash`, `date` and `describe` in place.
Comments and every other field stay as they are. Submodule components are refreshed from their
parent's tree.

Inputs
  --lock FILE   the lock file (default: suite.lock next to this script's parent directory)
  --tool NAME   only this tool; may be given more than once
  --check       change nothing; list the tools behind upstream

Output
  One line per tool on standard output: "<tool> <old> -> <new>" or "<tool> current".

Exit code
  0 on success (with --check: every tool current), 1 if a tool is behind (--check) or a
  command failed, 2 for wrong usage.

Needs git and nix (with the nix-command and flakes features) on PATH.
"""

from __future__ import annotations

import argparse
import datetime
import json
import re
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

NIX = ["nix", "--extra-experimental-features", "nix-command flakes"]


def run(cmd: list[str], cwd: Path | None = None) -> str:
    """Run a command and return its standard output; raise on failure."""
    result = subprocess.run(cmd, cwd=cwd, check=True, capture_output=True, text=True)
    return result.stdout


def remote_head(repo: str, branch: str) -> str:
    """Return the commit at the head of a remote branch."""
    out = run(["git", "ls-remote", repo, f"refs/heads/{branch}"]).split()
    if not out:
        raise RuntimeError(f"{repo}: no branch {branch}")
    return out[0]


def flake_ref(entry: dict, rev: str) -> str:
    """Return the flake reference that fetches a tool's tree the way nix/lock.nix does."""
    if entry["fetch"] == "git":
        return f"git+{entry['repo']}?rev={rev}&submodules=1&shallow=1"
    owner_repo = entry["repo"].removeprefix("https://github.com/")
    return f"github:{owner_repo}/{rev}"


def prefetch(entry: dict, rev: str) -> tuple[str, str]:
    """Fetch a tree; return its NAR hash and its commit date (YYYY-MM-DD)."""
    info = json.loads(run([*NIX, "flake", "prefetch", "--json", flake_ref(entry, rev)]))
    stamp = info["locked"].get("lastModified", 0)
    date = datetime.datetime.fromtimestamp(stamp, tz=datetime.UTC).strftime("%Y-%m-%d")
    return info["hash"], date


def bare_clone(repo: str, rev: str, into: Path) -> Path:
    """Clone a repository's history without file contents; return its directory."""
    target = into / re.sub(r"\W", "_", repo)
    if not target.exists():
        run(["git", "clone", "--quiet", "--bare", "--filter=blob:none", repo, str(target)])
    run(["git", "fetch", "--quiet", "origin", rev], cwd=target)
    return target


def describe(clone: Path, rev: str) -> str:
    """Return `git describe --tags` of a commit, or its short hash if it has no tag."""
    try:
        return run(["git", "describe", "--tags", "--abbrev=9", rev], cwd=clone).strip()
    except subprocess.CalledProcessError:
        return rev[:9]


def submodule_rev(clone: Path, rev: str, path: str) -> str:
    """Return the commit a parent tree pins for a submodule path."""
    line = run(["git", "ls-tree", rev, path], cwd=clone).split()
    if len(line) < 3 or line[1] != "commit":
        raise RuntimeError(f"{path} is not a submodule at {rev}")
    return line[2]


def set_field(text: str, table: str, key: str, value: str) -> str:
    """Replace `key = "..."` inside one [table] of the lock text."""
    start = text.index(f"[{table}]\n")
    end = text.find("\n[", start + 1)
    end = len(text) if end < 0 else end
    block = text[start:end]
    pattern = re.compile(rf'^{re.escape(key)} = ".*"$', re.MULTILINE)
    if not pattern.search(block):
        raise RuntimeError(f"[{table}] has no {key}")
    block = pattern.sub(f'{key} = "{value}"', block, count=1)
    return text[:start] + block + text[end:]


def main() -> int:
    """Update or check the lock; see the module docstring."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    default_lock = Path(__file__).resolve().parent.parent / "suite.lock"
    parser.add_argument("--lock", type=Path, default=default_lock)
    parser.add_argument("--tool", action="append", default=[])
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    text = args.lock.read_text()
    lock = tomllib.loads(text)
    external = lock.get("external", {})
    tools = (
        [name for name in args.tool if name in lock["tools"]] if args.tool else list(lock["tools"])
    )
    unknown = [name for name in args.tool if name not in lock["tools"] and name not in external]
    if unknown:
        parser.error(f"unknown tool(s): {', '.join(unknown)}")

    behind = 0
    # External tools (built outside the flake) only carry a commit.
    for name, entry in lock.get("external", {}).items():
        if args.tool and name not in args.tool:
            continue
        head = remote_head(entry["repo"], entry["branch"])
        if head == entry["rev"]:
            print(f"{name} current")
            continue
        behind += 1
        print(f"{name} {entry['rev'][:12]} -> {head[:12]}")
        if not args.check:
            text = set_field(text, f"external.{name}", "rev", head)

    with tempfile.TemporaryDirectory(prefix="fes-lock-") as tmp:
        for name in tools:
            entry = lock["tools"][name]
            head = remote_head(entry["repo"], entry["branch"])
            if head == entry["rev"]:
                print(f"{name} current")
                continue
            behind += 1
            print(f"{name} {entry['rev'][:12]} -> {head[:12]}")
            if args.check:
                continue
            nar_hash, date = prefetch(entry, head)
            clone = bare_clone(entry["repo"], head, Path(tmp))
            text = set_field(text, f"tools.{name}", "rev", head)
            text = set_field(text, f"tools.{name}", "narHash", nar_hash)
            text = set_field(text, f"tools.{name}", "date", date)
            text = set_field(text, f"tools.{name}", "describe", describe(clone, head))
            for comp_name, comp in lock.get("components", {}).items():
                if comp["parent"] == name:
                    pinned = submodule_rev(clone, head, comp["path"])
                    text = set_field(text, f"components.{comp_name}", "rev", pinned)

    if not args.check:
        args.lock.write_text(text)
    return 1 if args.check and behind else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (subprocess.CalledProcessError, RuntimeError) as error:
        detail = getattr(error, "stderr", "") or ""
        print(f"update_lock: {error}\n{detail}", file=sys.stderr)
        sys.exit(1)
