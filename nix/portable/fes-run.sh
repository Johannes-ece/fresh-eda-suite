#!/usr/bin/env bash
# fresh-eda-suite: starts one program of an unpacked tarball.
#
# Usage: libexec/fes-run PROGRAM [ARGS...]   (the scripts in bin/ call it)
#
# The tarball carries a Nix store closure under nix/store. Its programs expect that closure at
# /nix/store, so the launcher picks one of three ways to run them:
#   direct  the suite's store path already exists at /nix/store (a Nix machine, the OCI image)
#   bwrap   an unprivileged mount namespace that shows nix/ at /nix (needs user namespaces)
#   proot   the same through ptrace, slower, for hosts without user namespaces
# FES_RUNNER=direct|bwrap|proot forces one; FES_DEBUG=1 prints the choice.
set -euo pipefail

root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
suite='@suite@'
ldso="$root"'@ldso@'
libpath=$(printf '%s' '@libpath@' | sed "s#/nix/store#$root/nix/store#g")
bwrap="$root"'@bwrap@'
proot="$root"'@proot@'

if [ $# -lt 1 ]; then
  echo "usage: fes-run PROGRAM [ARGS...]" >&2
  exit 2
fi
prog=$1
shift
exe="$suite/bin/$prog"

# Runs a helper (bwrap, proot) from the tarball's own store through its own dynamic loader.
helper() {
  local tool=$1
  shift
  "$ldso" --library-path "$libpath" "$tool" "$@"
}

# The arguments that rebuild the host's root inside bwrap's empty root, except /nix.
bwrap_root_args() {
  local entry
  for entry in /*; do
    case $entry in
      /nix) continue ;;
    esac
    if [ -L "$entry" ]; then
      printf '%s\0' --symlink "$(readlink "$entry")" "$entry"
    elif [ -e "$entry" ]; then
      printf '%s\0' --dev-bind "$entry" "$entry"
    fi
  done
}

bwrap_works() {
  helper "$bwrap" --ro-bind / / -- "$ldso" --version >/dev/null 2>&1
}

method=${FES_RUNNER:-}
if [ -z "$method" ]; then
  if [ -x "$exe" ]; then
    method=direct
  elif bwrap_works; then
    method=bwrap
  else
    method=proot
  fi
fi
if [ "${FES_DEBUG:-0}" = 1 ]; then
  echo "fes-run: $prog via $method (root $root)" >&2
fi

export PATH="$suite/bin:$PATH"
export FES_ROOT="$root"

case $method in
  direct)
    exec "$exe" "$@"
    ;;
  bwrap)
    mapfile -d '' root_args < <(bwrap_root_args)
    exec "$ldso" --library-path "$libpath" "$bwrap" \
      "${root_args[@]}" --bind "$root/nix" /nix --die-with-parent -- "$exe" "$@"
    ;;
  proot)
    exec "$ldso" --library-path "$libpath" "$proot" -b "$root/nix:/nix" "$exe" "$@"
    ;;
  *)
    echo "fes-run: unknown FES_RUNNER '$method' (direct, bwrap or proot)" >&2
    exit 2
    ;;
esac
