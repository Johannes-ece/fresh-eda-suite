# EQY, the equivalence checking front end of Yosys. Not in nixpkgs. Its three Yosys plugins are
# built with the suite's yosys-config; the script finds them next to itself, and finds Yosys,
# SymbiYosys, make (it runs its strategies through a generated Makefile) and the solvers on the
# PATH its wrapper sets.
{
  lib,
  stdenv,
  bash,
  gnumake,
  makeWrapper,
  python3,
  yosys,
  sby,
  solverPath,
}:

let
  pythonEnv = python3.withPackages (ps: [ ps.click ]);
in
stdenv.mkDerivation {
  pname = "eqy";
  version = "locked";
  src = null;

  nativeBuildInputs = [
    yosys
    makeWrapper
  ];
  buildInputs = [ pythonEnv ];

  makeFlags = [
    "PREFIX=${placeholder "out"}"
    "YOSYS_CONFIG=${yosys}/bin/yosys-config"
  ];

  enableParallelBuilding = true;

  # EQY starts its tasks through /usr/bin/env, which neither the Nix sandbox nor a minimal
  # container has (SymbiYosys gets the same fix in its nixpkgs recipe).
  postPatch = ''
    substituteInPlace src/eqy_job.py \
      --replace-fail '"/usr/bin/env", "bash"' '"${lib.getExe bash}"'
  '';

  postFixup = ''
    wrapProgram $out/bin/eqy --prefix PATH : ${
      lib.makeBinPath [
        sby
        gnumake
      ]
    }:${solverPath}
  '';

  meta = {
    description = "Equivalence checking with Yosys";
    homepage = "https://github.com/YosysHQ/eqy";
    license = lib.licenses.isc;
    platforms = lib.platforms.linux;
    mainProgram = "eqy";
  };
}
