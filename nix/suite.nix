# One variant of the suite as a single tree: bin/ holds every program of the core tools.
{
  pkgs,
  set,
  variant,
}:

pkgs.buildEnv {
  name = "fresh-eda-suite-${variant}";
  paths = [
    set.yosys
    set.iverilog
    set.verilator
    set.sv2v
    set.sby
    set.eqy
    set.bitwuzla
    set.boolector
    set.yices
    set.z3
  ];
  pathsToLink = [ "/bin" ];
  meta.description = "fresh-eda-suite (${variant}): the core open-source EDA tools at upstream heads";
}
