{ config, pkgs, ... }:

{
  env = {
    CF_SEND_TELEMETRY = "false";
    WRANGLER_SEND_METRICS = "false";
  };

  packages = with pkgs; [
    just
    curl
    jq

    cargo-audit
    cargo-deny
    cargo-release
    cargo-watch
  ];

  languages.rust = {
    enable = true;
    channel = "stable";
    lld.enable = true;
  };

  # Enables wasm32 and matches worker-build and wasm-bindgen to the workspace.
  worker-build = {
    enable = true;
    cargoLock = ./Cargo.lock;
  };

  wrangler = {
    enable = true;
    dev.smoke.directory = "examples/smoke";
  };

  enterTest = ''
    just smoke "${config.wrangler.dev.smoke.url}"
  '';
}
