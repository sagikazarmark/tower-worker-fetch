set lazy
set default-list
set ignore-comments

# Run all CI jobs (except the smoke test: `just test-smoke`).
ci: check-workflows fmt clippy test package doc audit deny

# Check formatting.
fmt:
    cargo fmt --all --check

# Run clippy, on the host and on wasm32.
clippy:
    cargo clippy --workspace --all-targets --all-features --locked -- --deny warnings
    cargo clippy --workspace --all-targets --all-features --target wasm32-unknown-unknown --locked -- --deny warnings

# Run tests.
test:
    cargo test --workspace --all-features --locked

# `cargo publish` without uploading, as the Release workflow packages: catches files missing from
# the package and dev-dependencies that `cargo publish` strips. It skips the smoke Worker
# (`publish = false`).
[doc("Build the crate from its packaged sources.")]
package:
    cargo publish --dry-run --workspace --locked

# Run rustdoc, on the host and on wasm32.
[env("RUSTDOCFLAGS", "--deny warnings")]
doc:
    cargo doc --all-features --no-deps --locked
    cargo doc --all-features --no-deps --target wasm32-unknown-unknown --locked

# Audit Cargo.lock for vulnerable crates.
audit:
    cargo audit

# Check dependency advisories, bans, licenses and sources.
deny:
    cargo deny --workspace --all-features --locked check

# Start a temporary Worker unless the development stack is already running.
test-smoke:
    #!/usr/bin/env bash
    set -euo pipefail
    if ! devenv processes list >/dev/null 2>&1; then
        devenv up -d wrangler-smoke
        trap 'devenv down' EXIT
    fi
    devenv processes wait --timeout 600
    devenv shell -- just smoke

# Smoke test a running smoke Worker (`devenv up wrangler-smoke`); `just test-smoke` does both.
smoke url=env("SMOKE_URL", "http://127.0.0.1:8787") timeout="300":
    #!/usr/bin/env bash
    set -euo pipefail

    # Wrangler may accept connections while the Worker is still building.
    until curl --silent --max-time 1 --output /dev/null "{{ url }}/"; do
        if (( SECONDS >= {{ timeout }} )); then
            echo "Timed out waiting for the smoke Worker at {{ url }}" >&2
            exit 1
        fi
        sleep 1
    done

    failed=0
    for route in test-get test-post test-stream test-abort test-timeout test-timeout-ext test-timeout-with-signal test-timeout-ok test-redirect test-redirect-binding test-redirect-proxy test-drop-future test-drop-body test-binding test-tower; do
        body="$(curl --silent --show-error --max-time 30 --write-out '\n%{http_code}' "{{ url }}/${route}" || true)"
        status="${body##*$'\n'}"
        body="${body%$'\n'*}"
        if [[ "$status" == "200" ]] && jq -e '.ok == true' >/dev/null <<<"$body"; then
            echo "PASS /${route}  ${body}"
        else
            echo "FAIL /${route}  HTTP ${status}  ${body}"
            failed=1
        fi
    done
    exit "$failed"

# Validate GitHub Actions workflows.
check-workflows:
    actionlint .github/workflows/*.yaml

# Stage the Nix-built Worker for local Wrangler and packaging.
build-worker:
    #!/usr/bin/env bash
    set -euo pipefail
    out=$(devenv build --no-tui outputs.worker | jq -er '."outputs.worker"')
    rm -rf examples/smoke/build
    cp -R "$out" examples/smoke/build
    chmod -R u+w examples/smoke/build
