{ config, pkgs, ... }:

{
  cachix.pull = [ "sagikazarmark-ci" ];

  env = {
    CF_SEND_TELEMETRY = "false";
    WRANGLER_SEND_METRICS = "false";
    SMOKE_URL = "http://127.0.0.1:${toString config.processes.wrangler-smoke.ports.http.value}";
  };

  packages = with pkgs; [
    just
    actionlint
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

  languages.javascript = {
    enable = true;
    npm.enable = true;
  };

  tasks."smoke:install" = {
    cwd = "${config.git.root}/examples/smoke";
    exec = "npm ci --ignore-scripts && just build-worker";
  };

  processes.wrangler-smoke = {
    cwd = "${config.git.root}/examples/smoke";
    after = [ "smoke:install" ];
    ports.http.allocate = 8787;
    ports.inspector.allocate = 9229;
    exec = let
      ports = config.processes.wrangler-smoke.ports;
    in ''
      exec ./node_modules/.bin/wrangler dev --experimental-new-config --local \
        --ip 127.0.0.1 --port ${toString ports.http.value} \
        --inspector-port ${toString ports.inspector.value} --show-interactive-dev-session=false
    '';
    ready = {
      exec = "curl -sS --max-time 2 http://127.0.0.1:${toString config.processes.wrangler-smoke.ports.http.value}/ -o /dev/null";
      period = 1;
    };
  };

  outputs.worker = import ./worker.nix { inherit config pkgs; };
}
