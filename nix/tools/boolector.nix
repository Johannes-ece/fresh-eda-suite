# Boolector, the SMT solver for bit-vectors and arrays. nixpkgs dropped it when upstream was
# archived (final release 3.2.4); SymbiYosys and EQY still offer it as an smtbmc back end, so the
# suite builds it itself. Recipe after the last nixpkgs one; source, version and patches come from
# suite.lock through nix/tools/default.nix.
{
  lib,
  stdenv,
  cmake,
  gtest,
  lingeling,
  btor2tools,
  gmp,
}:

stdenv.mkDerivation {
  pname = "boolector";
  version = "locked";
  src = null;

  nativeBuildInputs = [
    cmake
    gtest
  ];
  buildInputs = [
    lingeling
    btor2tools
    gmp
  ];

  cmakeFlags = [
    (lib.cmakeBool "BUILD_SHARED_LIBS" true)
    (lib.cmakeBool "USE_LINGELING" true)
    (lib.cmakeBool "USE_GMP" true)
    (lib.cmakeFeature "Btor2Tools_INCLUDE_DIR" "${lib.getDev btor2tools}/include/btor2parser")
    # The tree asks for CMake 3.3; CMake 4 refuses anything below 3.5 unless told otherwise.
    (lib.cmakeFeature "CMAKE_POLICY_VERSION_MINIMUM" "3.5")
  ];

  # Kept from the nixpkgs recipe: Haskell bindings expect the headers at the top level.
  postInstall = ''
    cp $out/include/boolector/boolector.h $out/include/boolector.h
    cp $out/include/boolector/btortypes.h $out/include/btortypes.h
  '';

  meta = {
    description = "SMT solver for bit-vectors and arrays (archived upstream)";
    homepage = "https://github.com/Boolector/boolector";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "boolector";
  };
}
