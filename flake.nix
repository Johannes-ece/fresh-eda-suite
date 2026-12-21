{
  description = "fresh-eda-suite: the open-source EDA tools at their upstream heads, built together";

  # nixpkgs supplies compilers, libraries and the recipes we start from. The tools themselves are
  # pinned in suite.lock, not here.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      systems = [ "x86_64-linux" ];
      variants = {
        baseline = false;
        patched = true;
      };
      toolNames = [
        "yosys"
        "iverilog"
        "verilator"
        "sv2v"
        "sby"
        "eqy"
        "bitwuzla"
        "boolector"
        "yices"
        "z3"
      ];
      # Physical design (P2): packages of their own, not yet in suite, tarball or image.
      physicalNames = [
        "klayout"
        "magic"
        "netgen"
      ];

      locked = import ./nix/lock.nix {
        inherit lib;
        root = ./.;
      };

      perSystem =
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};

          variant =
            name: patched:
            let
              set = import ./nix/tools {
                inherit pkgs lib patched;
                inherit (locked) tools;
              };
              suite = import ./nix/suite.nix {
                inherit pkgs set;
                variant = name;
              };
            in
            {
              inherit set suite;
              tarball = import ./nix/tarball.nix {
                inherit pkgs suite;
                variant = name;
                lockFile = ./suite.lock;
              };
              image = import ./nix/image.nix {
                inherit pkgs suite;
                variant = name;
              };
              smoke = pkgs.runCommand "fresh-eda-suite-${name}-smoke" { nativeBuildInputs = [ suite ]; } ''
                export HOME=$TMPDIR
                bash ${./tests/smoke}/run.sh $TMPDIR/smoke | tee $TMPDIR/smoke.out
                mkdir -p $out
                cp $TMPDIR/smoke.out $out/
              '';
            };

          built = lib.mapAttrs variant variants;

          variantPackages =
            name: v:
            lib.listToAttrs (
              map (tool: lib.nameValuePair "${name}-${tool}" v.set.${tool}) (toolNames ++ physicalNames)
            )
            // {
              # Both Icarus builds of a variant, for the benchmark; plain <variant>-iverilog is
              # the one the variant ships.
              "${name}-iverilog-nopgo" = v.set.iverilogPlain;
              "${name}-iverilog-pgo" = v.set.iverilogPgo;
              "${name}-physical" = pkgs.buildEnv {
                name = "fresh-eda-suite-${name}-physical";
                paths = map (tool: v.set.${tool}) physicalNames;
                pathsToLink = [ "/bin" ];
              };
              "${name}-suite" = v.suite;
              "${name}-tarball" = v.tarball;
              "${name}-image" = v.image;
            };
        in
        {
          packages =
            lib.foldl' (acc: name: acc // variantPackages name built.${name}) { } (lib.attrNames built)
            # Plain names are the patched variant, the one projects use.
            // lib.genAttrs toolNames (tool: built.patched.set.${tool})
            // {
              suite = built.patched.suite;
              tarball = built.patched.tarball;
              image = built.patched.image;
              default = built.patched.suite;
            };

          checks = lib.mapAttrs' (name: v: lib.nameValuePair "smoke-${name}" v.smoke) built;

          devShells.default = pkgs.mkShell { packages = [ built.patched.suite ]; };

          formatter = pkgs.nixfmt-tree;
        };

      bySystem = lib.genAttrs systems perSystem;
    in
    {
      packages = lib.mapAttrs (_: s: s.packages) bySystem;
      checks = lib.mapAttrs (_: s: s.checks) bySystem;
      devShells = lib.mapAttrs (_: s: s.devShells) bySystem;
      formatter = lib.mapAttrs (_: s: s.formatter) bySystem;

      # The parsed lock, for scripts and the docs: nix eval .#lock --json
      lock = locked.lock;
    };
}
