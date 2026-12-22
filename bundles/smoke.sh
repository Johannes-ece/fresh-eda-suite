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
  formal)
    # Yosys, SymbiYosys, EQY, the solvers and sv2v. SymbiYosys and EQY need Python >= 3.9 and
    # make from the host (bundles.yml installs them into the container first).
    check version yosys -V
    check version-sby sby --version
    check version-eqy eqy --version
    check version-bitwuzla bitwuzla --version
    check version-boolector boolector --version
    check btorsim sh -c 'command -v btorsim'
    check version-yices yices --version
    check version-yices-smt2 yices-smt2 --version
    check version-z3 z3 --version
    check version-sv2v sv2v --version
    check members cat "$root/share/fes-formal/VERSIONS"
    # Scripts of the slang plugin builds run unchanged: the empty slang.so loads, and
    # read_slang is the built-in command.
    check slang-compat sh -c "yosys -m slang -q -p 'read_slang counter.sv; prep -top counter' &&
      yosys -q -p 'plugin -i slang; read_slang counter.sv; prep -top counter' && echo loads"
    # Each engine proves the counter's property; with the property planted wrong (count <= 8)
    # each must find the counterexample (SymbiYosys exits 2 and writes FAIL). The count reaches
    # 9 only after 10 steps, so the fault's base case gets depth 12 (at depth 4 the smtbmc
    # engines see only a failed induction step, which is no counterexample).
    mkdir -p "$work/fault"
    cp "$work"/counter.sv "$work"/counter_bmc.sby "$work/fault/"
    sed 's/^depth 4$/depth 12/' "$work/counter.sby" >"$work/fault/counter.sby"
    sed "s/count <= 4'd9/count <= 4'd8/" "$work/counter_check.sv" >"$work/fault/counter_check.sv"
    for task in yices z3 bitwuzla boolector abc_pdr; do
      check "prove-$task" sby -f counter.sby "$task"
      check "fault-$task" sh -c "cd fault && { sby -f counter.sby $task; test \$? -eq 2; } &&
        grep FAIL counter_$task/status"
    done
    check bmc-btormc sby -f counter_bmc.sby btormc
    check fault-btormc sh -c 'cd fault && { sby -f counter_bmc.sby btormc; test $? -eq 2; } &&
      grep FAIL counter_bmc_btormc/status'
    # EQY: the counter against Yosys's netlist of it; then the gold side planted wrong (wraps
    # after 8), which EQY must refuse.
    check eqy sh -c "mkdir -p build && yosys -q -p 'read_verilog -sv counter.sv;
      synth -top counter; write_verilog -noattr build/counter_syn.v' &&
      cp counter.eqy build/ && cd build && eqy -f counter.eqy && echo 'eqy: equivalent'"
    check fault-eqy sh -c "mkdir -p fault/build && cp build/counter_syn.v counter.eqy fault/build/ &&
      sed \"s/4'd9/4'd8/\" counter.sv > fault/counter.sv && cd fault/build &&
      ! eqy -f counter.eqy && echo 'eqy: the planted difference is refused'"
    check sv2v sh -c "sv2v counter.sv > counter2005.v &&
      yosys -q -p 'read_verilog counter2005.v; synth -top counter; stat' && head -n 1 counter2005.v"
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
