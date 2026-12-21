#!/usr/bin/env bash
# fresh-eda-suite bundles: identity check of the baseline and the patched OpenROAD bundle.
#
# Usage: bundles/identity.sh BASELINE_ROOT PATCHED_ROOT OPENROAD_TEST_DIR OUT_DIR
#
# Runs OpenROAD's own gcd_nangate45 flow test (bundles/identity/gcd_timed.tcl) four times, in
# the order baseline, patched, baseline, patched, and compares the routed DEF, the final DEF,
# the detailed-route DRC report, the DRC count and the STA report. Baseline against baseline
# shows whether the flow repeats at all; any difference between baseline and patched is a
# finding. Writes OUT_DIR/identity.md (a table of hashes and times) and exits 0 only if every
# run finished and the baseline and patched results are byte-identical.
set -uo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
base=$(cd -- "$1" && pwd -P)
patched=$(cd -- "$2" && pwd -P)
tests=$(cd -- "$3" && pwd -P)
mkdir -p "$4"
out=$(cd -- "$4" && pwd -P)

runs=(baseline-1 patched-1 baseline-2 patched-2)
files=(gcd_nangate45_route-tcl.def final.def gcd_nangate45_route_drc-tcl.rpt drv.txt sta.rpt)
failed=0

for run in "${runs[@]}"; do
  root=$base
  [[ $run == patched-* ]] && root=$patched
  dir="$out/$run"
  mkdir -p "$dir"
  "$root/bin/openroad" -version >"$dir/version.txt" 2>&1
  start=$(date +%s%N)
  (cd "$tests" && RESULTS_DIR="$dir" "$root/bin/openroad" -no_init -no_splash -exit \
    -metrics "$dir/metrics.json" "$here/identity/gcd_timed.tcl") >"$dir/log.txt" 2>&1
  status=$?
  echo "wall $(( ($(date +%s%N) - start) / 1000000 ))" >>"$dir/times.txt"
  echo "$run: openroad $(head -n 1 "$dir/version.txt"), exit $status"
  if [ "$status" -ne 0 ]; then
    tail -n 30 "$dir/log.txt"
    failed=1
  fi
done

hash_of() {
  if [ -f "$1" ]; then sha256sum "$1" | cut -c1-12; else echo missing; fi
}

# The value of one key in a run's times.txt, or a dash.
time_of() {
  awk -v key="$2" '$1 == key {print $2; found = 1} END {if (!found) print "-"}' "$out/$1/times.txt"
}

{
  echo "## OpenROAD identity check: gcd_nangate45"
  echo
  echo "| Result (sha256) | baseline-1 | patched-1 | baseline-2 | patched-2 |"
  echo "|---|---|---|---|---|"
  for file in "${files[@]}"; do
    row="| $file"
    for run in "${runs[@]}"; do row+=" | $(hash_of "$out/$run/$file")"; done
    echo "$row |"
  done
  row="| DRC markers in the route report"
  for run in "${runs[@]}"; do
    row+=" | $(grep -c '^violation type' "$out/$run/gcd_nangate45_route_drc-tcl.rpt" 2>/dev/null)"
  done
  echo "$row |"
  echo
  echo "| Time (ms) | baseline-1 | patched-1 | baseline-2 | patched-2 |"
  echo "|---|---|---|---|---|"
  for key in wall flow global_placement detailed_placement clock_tree_synthesis repair_design \
    repair_timing global_route detailed_route repair_antennas extract_parasitics sta_reports; do
    row="| $key"
    for run in "${runs[@]}"; do row+=" | $(time_of "$run" "$key")"; done
    echo "$row |"
  done
  echo
} >"$out/identity.md"

# Compare one pair of runs; print one verdict line per file, return 1 on any difference.
compare() {
  local a=$1 b=$2 differ=0
  for file in "${files[@]}"; do
    if cmp -s "$out/$a/$file" "$out/$b/$file" && [ -f "$out/$a/$file" ]; then
      echo "same      $a $b $file"
    else
      echo "DIFFERENT $a $b $file"
      differ=1
    fi
  done
  return "$differ"
}

{
  echo '```'
  compare baseline-1 baseline-2 || echo "note: the baseline flow does not repeat"
  compare patched-1 patched-2 || echo "note: the patched flow does not repeat"
  identical=1
  compare baseline-1 patched-1 || identical=0
  compare baseline-2 patched-2 || identical=0
  if [ "$identical" -eq 1 ]; then
    echo "IDENTITY: baseline and patched results are byte-identical"
  else
    echo "IDENTITY: FAIL, baseline and patched results differ"
    failed=1
  fi
  echo '```'
} | tee -a "$out/identity.md"

if grep -q '^IDENTITY: FAIL' "$out/identity.md"; then
  failed=1
fi
exit "$failed"
