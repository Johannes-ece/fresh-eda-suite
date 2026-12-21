# EQY, the equivalence checking front end of Yosys. Not in nixpkgs. Its three Yosys plugins are
# built with the suite's yosys-config; the script finds them next to itself, and finds Yosys,
# SymbiYosys and the solvers on the PATH its wrapper sets.
{
  lib,
  stdenv,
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

  postFixup = ''
    wrapProgram $out/bin/eqy --prefix PATH : ${lib.makeBinPath [ sby ]}:${solverPath}
  '';

  meta = {
    description = "Equivalence checking with Yosys";
    homepage = "https://github.com/YosysHQ/eqy";
    license = lib.licenses.isc;
    platforms = lib.platforms.linux;
    mainProgram = "eqy";
  };
}
