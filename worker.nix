{ config, pkgs }:

config.worker-build.import ./. {
  src = pkgs.lib.fileset.toSource {
    root = ./.;
    fileset = pkgs.lib.fileset.unions [
      ./Cargo.lock
      ./Cargo.toml
      ./README.md
      ./examples/smoke/Cargo.toml
      ./examples/smoke/src
      ./src
    ];
  };
  buildAndTestSubdir = "examples/smoke";
}
