# The OCI image of one variant: the suite plus a small shell environment and a C++ tool chain
# (Verilator compiles its models with it). Built as a streamed layered image: the build output is
# a script that writes the image tar to standard output, e.g. `$(nix build ...) | docker load`.
{
  pkgs,
  suite,
  variant,
}:

pkgs.dockerTools.streamLayeredImage {
  name = "fresh-eda-suite";
  tag = variant;
  contents = [
    suite
    pkgs.bashInteractive
    pkgs.coreutils
    pkgs.findutils
    pkgs.gnugrep
    pkgs.gnused
    pkgs.gawk
    pkgs.diffutils
    pkgs.which
    pkgs.gnumake
    pkgs.stdenv.cc
    pkgs.dockerTools.caCertificates
    pkgs.dockerTools.fakeNss
    pkgs.dockerTools.usrBinEnv
  ];
  extraCommands = ''
    mkdir -p tmp work
    chmod 1777 tmp
  '';
  config = {
    Cmd = [ "/bin/bash" ];
    WorkingDir = "/work";
    Env = [
      "PATH=/bin"
      "LANG=C.UTF-8"
      "FES_VARIANT=${variant}"
    ];
    Labels = {
      "org.opencontainers.image.title" = "fresh-eda-suite";
      "org.opencontainers.image.description" = "Open-source EDA tools at upstream heads (${variant})";
      "org.opencontainers.image.source" = "https://github.com/Johannes-ece/fresh-eda-suite";
      "org.opencontainers.image.licenses" = "MIT AND (each tool's own licence)";
    };
  };
  maxLayers = 100;
}
