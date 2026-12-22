#!/usr/bin/env bash
# fresh-eda-suite bundles: smoke test of one unpacked bundle in a clean container.
#
# Usage: bundles/smoke.sh TOOL BUNDLE_ROOT
#
# Expects the repository at the path of this script and, for iverilog, a workload from
# pgo/gen_gls.py in $FES_GLS (the container has no Python). Uses only what the bundle and the
# base image provide; prints one line per check and exits 0 only if all passed.
set -uo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
repo=$(dirname "$here")
tool=$1
root=$(cd -- "$2" && pwd -P)
work=$(mktemp -d)
export PATH="$root/bin:$PATH"
failures=0

check() {
  local label=$1
  shift
  if (cd "$work" && "$@") >"$work/$label.log" 2>&1; then
    echo "PASS $tool $label: $(head -n 1 "$work/$label.log")"
  else
    echo "FAIL $tool $label"
    sed 's/^/    /' "$work/$label.log" | tail -n 25
    failures=$((failures + 1))
  fi
}

cp -r "$repo/tests/smoke/." "$work/"
cp "$repo/pgo/cells.v" "$work/"

case $tool in
  iverilog)
    check version iverilog -V
    check vvp-version vvp -V
    check sdf sh -c 'cd sdf && iverilog -g2005 -gspecify -ginterconnect -Ttyp -o t.vvp tb.v top.v \
      cells.v && vvp -n t.vvp | tee t.out && grep -q "^SDF_OK" t.out && grep SDF_OK t.out'
    # The bundle is the patched Icarus: vvp takes -sdf-exact, and with -sdf-info the annotator
    # reports the exact-limits pass, which only runs with that option.
    check sdf-exact sh -c 'cd sdf && vvp -n t.vvp -sdf-exact -sdf-info > e.out 2>&1;
      grep -q "^SDF_OK" e.out && grep "use the exact limits" e.out'
    if [ -n "${FES_GLS:-}" ]; then
      check gls sh -c "cp $FES_GLS/* . && iverilog -g2012 -gspecify -ginterconnect -Ttyp \
        -o g.vvp tb.v netlist.v cells.v && vvp -n g.vvp | grep GLS_CHECKSUM"
    fi
    ;;
  verilator)
    check version verilator --version
    check lint verilator --lint-only -Wall counter.sv
    ;;
  yosys)
    check version yosys -V
    check abc yosys-abc -q version
    check synth yosys -q -p 'read_verilog -sv counter.sv; synth -top counter; tee -o stat.txt stat'
    check slang yosys -q -p 'read_slang counter.sv; synth -top counter; stat'
    # `yosys -y`, as LibreLane's synthesis steps call it, with the bundle's own Python.
    check python sh -c 'printf "%s\n" "from pyosys import libyosys as ys" \
      "d = ys.Design()" "ys.run_pass(\"read_slang counter.sv\", d)" \
      "ys.run_pass(\"synth -top counter\", d)" "print(\"pyosys ok\")" > py.py && yosys -y py.py'
    ;;
  magic)
    check version magic --version
    check batch sh -c 'printf "puts \"magic tcl [info patchlevel]\"\nquit -noprompt\n" |
      magic -dnull -noconsole -norcfile'
    ;;
  netgen)
    check batch sh -c 'printf "puts \"netgen tcl [info patchlevel]\"\nquit\n" | netgen -batch'
    ;;
  klayout)
    check version klayout -b -v
    check ruby klayout -b -r "$here/smoke_klayout.rb"
    check python klayout -b -r "$here/smoke_klayout.py"
    ;;
  openroad)
    check version openroad -version
    check tcl sh -c 'printf "puts \"sta [sta::version]\"\nexit\n" > v.tcl &&
      openroad -no_init -no_splash -exit v.tcl'
    ;;
  *)
    echo "smoke: unknown tool $tool" >&2
    exit 2
    ;;
esac

if [ "$failures" -ne 0 ]; then
  echo "smoke: $tool: $failures check(s) failed"
  exit 1
fi
echo "smoke: $tool: all checks passed"
