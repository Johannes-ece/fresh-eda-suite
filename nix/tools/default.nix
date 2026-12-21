# The core tools of one variant.
#
# baseline: every tool at its locked upstream commit, no patches.
# patched:  the same commits plus each tool's patch queue from suite.lock.
#
# A tool without patches yields the same derivation in both variants, so CI builds it once.
{
  pkgs,
  lib,
  tools,
  patched,
}:

let
  inherit (pkgs) callPackage;

  # Moves a recipe to the locked source: version, source tree, patch queue, test switch, flags
  # (appended to the attribute the recipe uses for them) and a changelog link to the commit.
  pin =
    t: flagsAttr: drv:
    drv.overrideAttrs (
      old:
      {
        inherit (t) version src;
        patches = (old.patches or [ ]) ++ lib.optionals patched t.patchFiles;
        doCheck = t.check;
        doInstallCheck = t.check;
        meta = (old.meta or { }) // {
          changelog = "${t.repo}/commits/${t.rev}";
          homepage = t.repo;
        };
      }
      // lib.optionalAttrs (flagsAttr != null && t.flags != [ ]) {
        ${flagsAttr} = (old.${flagsAttr} or [ ]) ++ t.flags;
      }
    );

  self = {
    # Upstream's own recipe from the locked tree; ABC, sv-elab and slang are its submodules.
    yosys =
      (callPackage "${tools.yosys.src}/nix/pkgs/yosys.nix" {
        inherit (tools.yosys) src;
        rev = tools.yosys.shortRev;
      }).overrideAttrs
        (old: {
          name = "yosys-${tools.yosys.version}";
          pname = "yosys";
          inherit (tools.yosys) version;
          patches = (old.patches or [ ]) ++ lib.optionals patched tools.yosys.patchFiles;
          cmakeFlags = (old.cmakeFlags or [ ]) ++ tools.yosys.flags;
          doCheck = tools.yosys.check;
          # yosys-smtbmc and yosys-witness are Python scripts; keep an interpreter at run time.
          buildInputs = (old.buildInputs or [ ]) ++ [ pkgs.python3 ];
          meta = (old.meta or { }) // {
            mainProgram = "yosys";
            changelog = "${tools.yosys.repo}/commits/${tools.yosys.rev}";
          };
        });

    # The tarball has no .git, so give `iverilog -V` the locked describe string (and, in the
    # patched variant, the number of patches) through release_tag.h.
    iverilogPlain = (pin tools.iverilog "configureFlags" pkgs.iverilog).overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        echo '#define VERSION_TAG "${tools.iverilog.describe}${
          lib.optionalString (
            patched && tools.iverilog.patches != [ ]
          ) "+fes.${toString (builtins.length tools.iverilog.patches)}"
        }"' > release_tag.h
      '';
    });

    # Icarus with profile-guided and link-time optimisation (pgo/build_pgo.sh): an instrumented
    # build, a training run on the synthetic SDF gate-level workload of pgo/, then the optimised
    # build. The version tag ends in "+pgo".
    iverilogPgo = self.iverilogPlain.overrideAttrs (old: {
      nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.python3 ];
      postPatch = (old.postPatch or "") + ''
        sed -i 's/"$/+pgo"/' release_tag.h
      '';
      dontConfigure = true;
      buildPhase = ''
        runHook preBuild
        JOBS=$NIX_BUILD_CORES bash ${../../pgo}/build_pgo.sh . $out
        runHook postBuild
      '';
    });

    # The patched variant takes the PGO build when suite.lock says `pgo = true`.
    iverilog =
      if patched && (tools.iverilog.pgo or false) then self.iverilogPgo else self.iverilogPlain;

    verilator = (pin tools.verilator "configureFlags" pkgs.verilator).overrideAttrs (_: {
      # The nixpkgs list names files of one release; patch whatever the locked tree has.
      postPatch = ''
        patchShebangs bin src nodist docs/bin test_regress ci examples
        substituteInPlace bin/verilator --replace-fail "/bin/sh" "${pkgs.bash}/bin/sh"
      '';
    });

    sv2v =
      let
        t = tools.sv2v;
        cabal = builtins.readFile "${t.src}/sv2v.cabal";
        cabalVersion = builtins.head (builtins.match ".*\nversion: *([0-9.]+)\n.*" cabal);
      in
      pkgs.haskell.lib.compose.overrideCabal (_: {
        inherit (t) src;
        version = cabalVersion;
        patches = lib.optionals patched t.patchFiles;
        doCheck = t.check;
        configureFlags = t.flags;
        homepage = t.repo;
      }) pkgs.haskellPackages.sv2v;

    bitwuzla = pin tools.bitwuzla "mesonFlags" pkgs.bitwuzla;

    boolector = pin tools.boolector "cmakeFlags" (callPackage ./boolector.nix { });

    yices = pin tools.yices "configureFlags" pkgs.yices;

    z3 = pin tools.z3 "cmakeFlags" pkgs.z3;

    # Programs the formal front ends start by name.
    solverPath = lib.makeBinPath [
      self.yosys
      self.yices
      self.z3
      self.bitwuzla
      self.boolector
      pkgs.aiger
      pkgs.btor2tools
    ];

    sby =
      (pin tools.sby null (
        pkgs.sby.override {
          inherit (self) yosys yices z3;
        }
      )).overrideAttrs
        (old: {
          # Upstream's Makefile writes the version at install time; the nixpkgs recipe copies.
          postPatch = (old.postPatch or "") + ''
            substituteInPlace sbysrc/sby.py --replace-fail "##yosys-release-version##" \
              "release_version = 'SBY ${tools.sby.describe}'"
          '';
          nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.makeWrapper ];
          postFixup = (old.postFixup or "") + ''
            wrapProgram $out/bin/sby --prefix PATH : ${self.solverPath}
          '';
        });

    # Physical design (P2), not yet in the suite.
    klayout = pin tools.klayout null pkgs.klayout;
    magic = pin tools.magic "configureFlags" pkgs.magic-vlsi;
    netgen = pin tools.netgen "configureFlags" pkgs.netgen-vlsi;

    eqy = pin tools.eqy "makeFlags" (
      callPackage ./eqy.nix {
        inherit (self) yosys sby;
        inherit (self) solverPath;
      }
    );
  };
in
self
