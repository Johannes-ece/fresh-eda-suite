#!/usr/bin/env bash
# fresh-eda-suite: times Icarus builds on the synthetic SDF gate-level workload.
#
# Usage: pgo/bench.sh WORKDIR LABEL=BINDIR [LABEL=BINDIR ...]
#
# Generates one workload (pgo/gen_gls.py, seed 11, size from FES_BENCH_FLOPS and
# FES_BENCH_CYCLES), compiles it with each build's iverilog and runs its vvp FES_BENCH_REPS times
# (default 3), alternating the builds. Prints a Markdown table: median wall time of the
# simulation, speed-up against the first build, and the checksum, which must be equal for all.
# Exit code 0, or 1 if a run fails or the checksums differ.
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
work=$1
shift
reps=${FES_BENCH_REPS:-3}
mkdir -p "$work"
python3 "$here/gen_gls.py" --out "$work/gls" --flops "${FES_BENCH_FLOPS:-3000}" --depth 4 \
  --cycles "${FES_BENCH_CYCLES:-3000}" --seed 11

labels=()
for spec in "$@"; do
  label=${spec%%=*}
  bindir=$(cd -- "${spec#*=}" && pwd -P)
  labels+=("$label")
  mkdir -p "$work/$label"
  (
    cd "$work/gls"
    "$bindir/iverilog" -g2012 -gspecify -ginterconnect -Ttyp -o "$work/$label/gls.vvp" \
      tb.v netlist.v "$here/cells.v"
  )
  echo "$bindir" >"$work/$label/bindir"
  "$bindir/iverilog" -V 2>&1 | head -n 1 >"$work/$label/version"
done

for rep in $(seq 1 "$reps"); do
  for label in "${labels[@]}"; do
    bindir=$(cat "$work/$label/bindir")
    start=$(date +%s.%N)
    (cd "$work/gls" && "$bindir/vvp" -n "$work/$label/gls.vvp" >"$work/$label/run$rep.out")
    end=$(date +%s.%N)
    echo "$end - $start" | bc >>"$work/$label/times"
    grep '^GLS_CHECKSUM' "$work/$label/run$rep.out" >"$work/$label/checksum"
  done
done

status=0
first=""
reference=""
echo "| Build | Version | Median s | Speed-up | Checksum |"
echo "|---|---|---|---|---|"
for label in "${labels[@]}"; do
  median=$(sort -n "$work/$label/times" | awk '{a[NR]=$1} END {print a[int((NR+1)/2)]}')
  checksum=$(cut -d' ' -f2 "$work/$label/checksum")
  if [ -z "$first" ]; then
    first=$median
    reference=$checksum
  fi
  speedup=$(echo "scale=2; $first / $median" | bc)
  if [ "$checksum" != "$reference" ]; then
    status=1
  fi
  echo "| $label | $(cat "$work/$label/version") | $median | ${speedup}x | $checksum |"
done
exit "$status"
