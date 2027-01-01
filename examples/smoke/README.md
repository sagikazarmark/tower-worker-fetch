# Local fetch Worker

**Try [tower-worker-fetch](../../README.md) against a real Workers runtime on your machine.**
The Worker calls itself through both global `fetch` and a service binding.
You don’t need a Cloudflare account or an external API.

[Project](../../README.md) · [Documentation](../../README.md#request-extensions) · [API reference](https://docs.rs/tower-worker-fetch)

## Run locally

From the repository root with [devenv](https://devenv.sh/getting-started/) installed:

```bash
devenv up wrangler-smoke
```

Wait for Wrangler to print the local URL. In another terminal, use that URL
in place of `http://127.0.0.1:8787` if devenv allocated a different port:

```bash
curl http://127.0.0.1:8787/test-get
curl http://127.0.0.1:8787/test-binding
curl http://127.0.0.1:8787/test-stream
```

The first two requests return `{"ok":true}` when a custom header makes the
round trip. The third reports the byte and frame counts of a streamed response.
Stop the Worker with Ctrl+C.

## How it works

The [fetch handler](src/lib.rs) sends requests to local helper routes.
`/test-get` uses `FetchService::new()` to call `/echo`. `/test-binding` sends
the same request through the `SELF` binding in [cloudflare.config.ts](cloudflare.config.ts).
`/test-stream` reads `/echo-stream` one frame at a time.

Try `/test-timeout-ext` to see how a `Timeout` interrupts a slow request.
The expected result is `{"ok":true,"name":"TimeoutError",…}`: the cancellation
is what the route checks.

## Troubleshooting

| Problem | Solution |
|---|---|
| `/` returns `404` | Open `/test-get` instead. There is no home page. |
| A test route returns `500` | Read the `error` field and check Wrangler’s output for the failing request. |

## Limitations

Run this example locally. The cancellation checks rely on requests sharing a
single isolate and inspect the most recent fetch, so run them one at a time.
