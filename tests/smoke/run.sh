#!/usr/bin/env bash
# fresh-eda-suite smoke tests: a version print per program and one tiny job per tool.
#
# Usage: tests/smoke/run.sh [WORKDIR]
#
# Uses the programs on PATH, so the same script tests the Nix build, an unpacked tarball (put
# its bin/ first on PATH) and the OCI image. Copies the test files into WORKDIR (default: a new
# temporary directory), runs every test even after a failure, prints one line per test and exits
# 0 only if all of them passed.
set -uo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
work=${1:-$(mktemp -d "${TMPDIR:-/tmp}/fes-smoke.XXXXXX")}
mkdir -p "$work"
cp -r "$here"/. "$work"/
chmod -R u+w "$work"
cd "$work" || exit 2
mkdir -p build logs

failures=0
results=()

# Runs one test in a subshell (tests may cd): name, then the command. Output: logs/<name>.log.
check() {
  local name=$1
  shift
  if ("$@") >"logs/$name.log" 2>&1; then
    results+=("PASS $name")
  else
    results+=("FAIL $name (log: $work/logs/$name.log)")
    failures=$((failures + 1))
    sed 's/^/    /' "logs/$name.log" | tail -n 30
  fi
}

# Prints the first line of a version command and fails if the command fails.
version() {
  local out
  out=$("$@" 2>&1) || {
    echo "$out"
    return 1
  }
  printf '%-14s %s\n' "$1" "$(printf '%s\n' "$out" | head -n 1)"
}

version_report() {
  version yosys -V &&
    version yosys-abc -q 'version' &&
    version yosys-config --version &&
    version iverilog -V &&
    version vvp -V &&
    version verilator --version &&
    version sv2v --version &&
    version sby --version &&
    version eqy --version &&
    version bitwuzla --version &&
    version boolector --version &&
    version yices --version &&
    version yices-smt2 --version &&
    version z3 --version
}

iverilog_sdf() {
  cd sdf &&
    iverilog -g2005 -gspecify -Ttyp -o ../build/sdf.vvp tb.v top.v cells.v &&
    vvp -n ../build/sdf.vvp | tee ../build/sdf.out &&
    grep -q '^SDF_OK' ../build/sdf.out
}

verilator_lint() {
  verilator --lint-only -Wall counter.sv
}

yosys_synth() {
  yosys -q -p 'read_verilog -sv counter.sv; synth -top counter; stat;
    write_verilog -noattr build/counter_syn.v' &&
    test -s build/counter_syn.v
}

yosys_slang() {
  yosys -q -p 'read_slang counter.sv; synth -top counter; stat'
}

sv2v_convert() {
  sv2v counter.sv >build/counter_sv2v.v &&
    iverilog -g2005 -o build/counter_sv2v.vvp build/counter_sv2v.v
}

sby_prove() {
  sby -f counter.sby
}

eqy_equiv() {
  cp counter.eqy build/ &&
    cd build &&
    eqy -f counter.eqy
}

check versions version_report
check iverilog-sdf iverilog_sdf
check verilator-lint verilator_lint
check yosys-synth yosys_synth
check yosys-slang yosys_slang
check sv2v sv2v_convert
check sby-prove sby_prove
check eqy-equiv eqy_equiv

echo "== versions"
sed 's/^/  /' logs/versions.log
echo "== results"
printf '  %s\n' "${results[@]}"
if [ "$failures" -ne 0 ]; then
  echo "smoke: $failures test(s) failed"
  exit 1
fi
echo "smoke: all tests passed"
