#!/usr/bin/env bash
# fresh-eda-suite: builds Icarus Verilog with profile-guided and link-time optimisation.
#
# Usage: pgo/build_pgo.sh SRCDIR PREFIX [CONFIGURE_ARGS...]
#
# Run in an unpacked, patched Icarus tree. Three steps:
#   1. configure and build with -fprofile-generate, install into a staging directory;
#   2. train: compile and simulate the synthetic SDF gate-level workload of pgo/gen_gls.py;
#   3. configure again and build with -fprofile-use -flto.
# It stops after the last `make`; the caller installs (`make install`, with DESTDIR if wanted).
# PREFIX must not exist yet during the build (Icarus then finds its files relative to itself).
#
# Environment: JOBS (default: nproc), PYTHON (default: python3), CC and CXX as for configure,
# FES_PGO_FLOPS and FES_PGO_CYCLES (size of the training run), FES_PGO_EXTRA_CFLAGS.
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
src=$(cd -- "$1" && pwd -P)
prefix=$2
shift 2
jobs=${JOBS:-$(nproc)}
python=${PYTHON:-python3}
pgo_dir="$src/pgo-data"
stage="$src/pgo-stage"
work="$src/pgo-work"
extra=${FES_PGO_EXTRA_CFLAGS:-}

cd "$src"
if [ ! -x configure ]; then
  sh autoconf.sh
fi

echo "pgo: step 1, instrumented build"
rm -rf "$pgo_dir" "$stage" "$work"
mkdir -p "$pgo_dir"
gen="-fprofile-generate=$pgo_dir -fprofile-update=prefer-atomic"
./configure --prefix="$prefix" "$@" \
  CFLAGS="-std=gnu17 -O2 $gen $extra" CXXFLAGS="-O2 $gen $extra" LDFLAGS="$gen"
make -j"$jobs"
make install DESTDIR="$stage"

echo "pgo: step 2, training run"
"$python" "$here/gen_gls.py" --out "$work" --flops "${FES_PGO_FLOPS:-1500}" --depth 4 \
  --cycles "${FES_PGO_CYCLES:-1500}" --seed 7
export IVERILOG_VPI_MODULE_PATH="$stage$prefix/lib/ivl"
(
  cd "$work"
  start=$(date +%s)
  "$stage$prefix/bin/iverilog" -g2012 -gspecify -ginterconnect -Ttyp -o gls.vvp \
    tb.v netlist.v "$here/cells.v"
  "$stage$prefix/bin/vvp" -n gls.vvp | tee train.out
  grep -q '^GLS_CHECKSUM' train.out
  echo "pgo: training took $(($(date +%s) - start)) s"
)
unset IVERILOG_VPI_MODULE_PATH
find "$pgo_dir" -name '*.gcda' | wc -l | sed 's/^/pgo: profile files: /'

echo "pgo: step 3, optimised build"
make distclean >/dev/null
# configure's own test programs were instrumented too; their profiles would not match the next
# configure's test programs (a coverage mismatch is an error), so drop them.
find "$pgo_dir" -name '*conftest*' -delete
# Generated sources (gperf, bison) are made again after the clean; where GCC finds that a
# function's source moved it warns and builds that function without its profile.
use="-fprofile-use=$pgo_dir -fprofile-partial-training -Wno-missing-profile"
use="$use -Wno-error=coverage-mismatch"
lto="-flto=auto -ffat-lto-objects"
./configure --prefix="$prefix" "$@" \
  CFLAGS="-std=gnu17 -O2 $use $lto $extra" CXXFLAGS="-O2 $use $lto $extra" \
  LDFLAGS="-flto=auto -O2"
make -j"$jobs"
rm -rf "$stage" "$work"
echo "pgo: done"
