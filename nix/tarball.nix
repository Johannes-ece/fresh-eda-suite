# The portable tarball of one variant: fresh-eda-suite/{bin,libexec,nix/store}, like an OSS CAD
# Suite release. bin/ holds one small script per program; each calls libexec/fes-run, which runs
# the program from the bundled store (see nix/portable/fes-run.sh).
{
  pkgs,
  suite,
  variant,
  lockFile,
}:

let
  helpers = [
    pkgs.bubblewrap
    pkgs.proot
  ];
  closure = pkgs.closureInfo { rootPaths = [ suite ] ++ helpers; };
  helperClosure = pkgs.closureInfo { rootPaths = helpers; };
  ldso = pkgs.stdenv.cc.bintools.dynamicLinker;
  name = "fresh-eda-suite-${variant}-${pkgs.stdenv.hostPlatform.system}";
in
pkgs.runCommand "${name}-tarball"
  {
    nativeBuildInputs = [
      pkgs.zstd
      pkgs.gnutar
    ];
    passthru = { inherit suite; };
  }
  ''
    top=fresh-eda-suite
    mkdir -p $top/bin $top/libexec $top/nix/store
    while read -r path; do
      cp -a "$path" $top/nix/store/
    done < ${closure}/store-paths
    chmod -R u+w $top/nix

    libpath=""
    while read -r path; do
      if [ -d "$path/lib" ]; then libpath="$libpath''${libpath:+:}$path/lib"; fi
    done < ${helperClosure}/store-paths

    substitute ${./portable/fes-run.sh} $top/libexec/fes-run \
      --subst-var-by suite ${suite} \
      --subst-var-by ldso ${ldso} \
      --subst-var-by libpath "$libpath" \
      --subst-var-by bwrap ${pkgs.bubblewrap}/bin/bwrap \
      --subst-var-by proot ${pkgs.proot}/bin/proot
    chmod +x $top/libexec/fes-run

    for program in ${suite}/bin/*; do
      base=$(basename "$program")
      printf '%s\n' '#!/bin/sh' \
        "exec \"\$(dirname -- \"\$(readlink -f -- \"\$0\")\")/../libexec/fes-run\" $base \"\$@\"" \
        > $top/bin/$base
      chmod +x $top/bin/$base
    done

    cp ${lockFile} $top/suite.lock
    printf 'fresh-eda-suite %s %s\nsuite %s\n' ${variant} ${pkgs.stdenv.hostPlatform.system} \
      ${suite} > $top/VERSION

    mkdir -p $out
    tar --sort=name --mtime=@1 --owner=0 --group=0 --numeric-owner -cf - $top \
      | zstd -T$NIX_BUILD_CORES -12 -q -o $out/${name}.tar.zst
    du -sb $top | cut -f1 > $out/unpacked-bytes
  ''
