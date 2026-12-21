#!/usr/bin/env bash
# fresh-eda-suite bundles: helpers shared by build.sh and the OpenROAD job. Source it.
#
# A bundle is one directory <name>/ with bin/, lib/ and whatever the tool installs, that runs
# from any path on any x86-64 Linux with glibc >= the build host's (2.28 on manylinux_2_28):
# every shared library except glibc, libgcc_s and libstdc++ is copied into lib/, and every ELF
# file gets an $ORIGIN-relative RUNPATH to it.

# True if the file is an ELF object.
fes_is_elf() {
  [ -f "$1" ] && [ "$(head -c 4 "$1" 2>/dev/null | od -An -c | tr -d ' \n')" = '177ELF' ]
}

# True for the libraries every target system has and that must not be bundled.
fes_is_system_lib() {
  case $1 in
    linux-vdso.so* | ld-linux*.so* | libc.so* | libm.so* | libdl.so* | libpthread.so* | \
      librt.so* | libutil.so* | libresolv.so* | libgcc_s.so* | libstdc++.so* | libmvec.so*)
      return 0
      ;;
  esac
  return 1
}

# Copies every non-system library the ELF files under ROOT need into ROOT/lib (repeated until
# nothing new appears), then points every ELF file's RUNPATH at ROOT/lib.
fes_bundle_libs() {
  local root=$1
  local round=0
  local new=1
  local file dep base rel
  mkdir -p "$root/lib"
  while [ "$new" -ne 0 ]; do
    new=0
    round=$((round + 1))
    while IFS= read -r -d '' file; do
      fes_is_elf "$file" || continue
      while read -r dep; do
        base=$(basename "$dep")
        fes_is_system_lib "$base" && continue
        [ -e "$root/lib/$base" ] && continue
        case $(readlink -f "$dep") in
          "$root"/*) continue ;;
        esac
        cp -L "$dep" "$root/lib/$base"
        chmod u+w "$root/lib/$base"
        echo "bundle: $base (for ${file#"$root"/})"
        new=1
      done < <(ldd "$file" 2>/dev/null | awk '$2 == "=>" && $3 ~ /^\// {print $3}')
    done < <(find "$root" -type f -print0)
    if [ "$round" -gt 10 ]; then
      echo "bundle: library closure does not settle" >&2
      return 1
    fi
  done
  # FES_RPATH_EXTRA: more bundle directories (relative to ROOT) to search, e.g. plugin libraries
  # that other plugins link against.
  local extra dir rpath
  while IFS= read -r -d '' file; do
    fes_is_elf "$file" || continue
    rel=$(realpath --relative-to="$(dirname "$file")" "$root/lib")
    rpath="\$ORIGIN/$rel"
    for extra in ${FES_RPATH_EXTRA:-}; do
      dir=$(realpath --relative-to="$(dirname "$file")" "$root/$extra")
      rpath="$rpath:\$ORIGIN/$dir"
    done
    patchelf --set-rpath "$rpath" "$file" 2>/dev/null || true
  done < <(find "$root" -type f -print0)
  # Anything still unresolved is a bundling error.
  local missing=0
  while IFS= read -r -d '' file; do
    fes_is_elf "$file" || continue
    if ldd "$file" 2>/dev/null | grep -q 'not found'; then
      echo "bundle: unresolved libraries in ${file#"$root"/}:" >&2
      ldd "$file" | grep 'not found' >&2
      missing=1
    fi
  done < <(find "$root" -type f -print0)
  return "$missing"
}

# Writes bin/NAME as a shell wrapper that exports ENV assignments (values may use $root) and
# runs TARGET (relative to the bundle root). Usage: fes_wrapper ROOT NAME TARGET [VAR=VALUE...]
fes_wrapper() {
  local root=$1
  local name=$2
  local target=$3
  shift 3
  {
    echo '#!/bin/sh'
    echo '# fresh-eda-suite bundle wrapper'
    echo 'root=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)'
    local assignment
    for assignment in "$@"; do
      echo "export $assignment"
    done
    echo "exec \"\$root/$target\" \"\$@\""
  } >"$root/bin/$name"
  chmod 755 "$root/bin/$name"
}

# Prints the highest GLIBC symbol version any ELF file under ROOT needs.
fes_max_glibc() {
  local root=$1
  find "$root" -type f -print0 | while IFS= read -r -d '' file; do
    fes_is_elf "$file" && objdump -T "$file" 2>/dev/null
  done | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -n 1
}

# Packs ROOT into OUTDIR/<name>.tar.xz and writes its sha256 next to it.
fes_pack() {
  local root=$1
  local outdir=$2
  local name
  name=$(basename "$root")
  mkdir -p "$outdir"
  XZ_OPT=-T0 tar -C "$(dirname "$root")" --owner=0 --group=0 --numeric-owner -cJf \
    "$outdir/$name.tar.xz" "$name"
  (cd "$outdir" && sha256sum "$name.tar.xz" >"$name.tar.xz.sha256")
  cat "$outdir/$name.tar.xz.sha256"
}
