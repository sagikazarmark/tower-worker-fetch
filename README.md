# tower-worker-fetch

[![CI](https://img.shields.io/github/actions/workflow/status/sagikazarmark/tower-worker-fetch/ci.yaml?style=flat-square)](https://github.com/sagikazarmark/tower-worker-fetch/actions/workflows/ci.yaml)
[![OpenSSF Scorecard](https://api.securityscorecards.dev/projects/github.com/sagikazarmark/tower-worker-fetch/badge?style=flat-square)](https://securityscorecards.dev/viewer/?uri=github.com/sagikazarmark/tower-worker-fetch)
[![crates.io](https://img.shields.io/crates/v/tower-worker-fetch?style=flat-square)](https://crates.io/crates/tower-worker-fetch)
[![docs.rs](https://img.shields.io/docsrs/tower-worker-fetch?style=flat-square)](https://docs.rs/tower-worker-fetch)
[![Rust version](https://img.shields.io/crates/msrv/tower-worker-fetch?style=flat-square)](https://crates.io/crates/tower-worker-fetch)

**Use Cloudflare Workers `fetch` as a [Tower service](https://docs.rs/tower-service/latest/tower_service/trait.Service.html).**

Keep your API clients and middleware built around `http::Request` and `http::Response`.
`FetchService` sends those requests through the Worker's global `fetch` or a service
binding. It plays the same role on Workers as [`tower-reqwest`](https://crates.io/crates/tower-reqwest)
does on native hosts.

[Examples](https://github.com/sagikazarmark/tower-worker-fetch/tree/main/examples/smoke) · [Documentation](#documentation) · [API reference](https://docs.rs/tower-worker-fetch)

## Features

- 🔌 **Service bindings** — Call another Worker without changing your client’s request types.
- 🌊 **Streaming bodies** — Send and receive `http_body` frames without buffering the whole exchange.
- ⏱️ **Timeouts and cancellation** — Set a deadline, supply an abort signal or drop the unfinished response.
- ↪️ **Redirect control** — Follow redirects or inspect the original status and `Location` header.
- 🔎 **Error details** — Identify which stage failed and inspect the JavaScript error and its causes.

## Quick start

In an existing [Rust Worker](https://developers.cloudflare.com/workers/languages/rust/)
targeting `wasm32-unknown-unknown`, add:

```bash
cargo add tower-worker-fetch bytes http http-body-util
cargo add tower --features util
```

Add this helper to `src/lib.rs` and call `fetch_page().await` from your Worker’s
fetch handler. It returns the HTTP status and the response bytes, including for
non-success statuses.

```rust,no_run
use bytes::Bytes;
use http_body_util::{BodyExt as _, Empty};
use tower::ServiceExt as _;
use tower_worker_fetch::FetchService;

type BoxError = Box<dyn std::error::Error + Send + Sync>;

async fn fetch_page() -> Result<(http::StatusCode, Bytes), BoxError> {
    let req = http::Request::get("https://example.com/")
        .body(Empty::<Bytes>::new())?;
    let resp = FetchService::new().oneshot(req).await?;
    let status = resp.status();
    let body = resp.into_body().collect().await?.to_bytes();
    Ok((status, body))
}
```

For a service binding named `API`, pass the handler’s `worker::Env` to the helper
and replace `FetchService::new()` with `FetchService::from(env.service("API")?)`.
Before adding credentials, check the [redirect policy](#redirects): Workers
forwards headers even across origins.

## Examples

[Run the smoke Worker locally](https://github.com/sagikazarmark/tower-worker-fetch/tree/main/examples/smoke)
to try POST bodies, streaming, cancellation, redirects, service bindings and Tower middleware.

## Documentation

| I want to… | Start here |
|---|---|
| Reuse Tower middleware | [Composing with Tower layers on Workers](#composing-with-tower-layers-on-workers) |
| Set a timeout, cancel a request or handle redirects | [Request extensions](#request-extensions) |
| Stream a request or response | [Bodies](#bodies) |
| Diagnose a failed fetch | [Errors](#errors) |
| Browse all types and methods | [API reference](https://docs.rs/tower-worker-fetch) |

## Platform support

The service runs only on Cloudflare Workers, on `wasm32-unknown-unknown`
without the `atomics` target feature. See [Threading](#threading) for why.

### Host builds

Native builds support `cargo check`, tests, documentation and rust-analyzer.
Polling a fetch on a native host panics inside wasm-bindgen. If your client
uses a different native transport, add this dependency only for wasm32:

```bash
cargo add tower-worker-fetch --target 'cfg(target_arch = "wasm32")'
```

## What you get

| Interface | `tower-reqwest` | `tower-worker-fetch` |
|---|---|---|
| Request | `http::Request<B>` | `http::Request<B>`, `B: http_body::Body<Data = Bytes> + 'static` |
| Response | `http::Response<reqwest::Body>` | `http::Response<tower_worker_fetch::Body>` (streaming) |
| Error | `reqwest::Error` | `tower_worker_fetch::Error` (stage + JS error name/code/message, `Into<BoxError>`) |
| Transport | reqwest / hyper | Workers `fetch`, or a `worker::Fetcher` service binding |
| Cancellation | tower layers / tokio, cancel on drop | `Timeout` / `AbortSignal` in request extensions, cancel on drop |
| Redirects | `reqwest::redirect::Policy` | `Redirect::Follow` / `Redirect::Manual` in request extensions |
| Target | native | `wasm32-unknown-unknown` on Cloudflare Workers |

## Composing with Tower layers on Workers

The service, its future and the response body are `Send + Sync`. For example,
you can add a header in a layer and box the resulting service:

```rust,no_run
use bytes::Bytes;
use http_body_util::Full;
use tower::{ServiceBuilder, util::BoxCloneService};
use tower_worker_fetch::{Body, Error, FetchService};

let svc = ServiceBuilder::new()
    .map_request(|mut req: http::Request<Full<Bytes>>| {
        let agent = http::HeaderValue::from_static("my-worker/1.0");
        req.headers_mut().insert("user-agent", agent);
        req
    })
    .service(FetchService::new());

let boxed: BoxCloneService<_, http::Response<Body>, Error> = BoxCloneService::new(svc);
```

Works: `map_request`, `map_response`, `map_err`, `then`, `retry` with a `Clone`
request body (`http_body_util::Full<Bytes>`), `BoxService`, `BoxCloneService`,
`BoxCloneSyncService`, and anything else that only needs `Send`.

Avoid `tower::timeout`, `tower::buffer`, `tower::limit::rate` and layers that use
Tokio timers or spawn Tokio tasks. They can compile for wasm32 but panic at runtime
because a Worker has no Tokio runtime.

## Request extensions

| Extension | Effect |
|---|---|
| `Timeout(Duration)` | Abort the fetch after the duration elapses, including time spent reading the body |
| `tower_worker_fetch::AbortSignal` | Cancel the fetch when the caller’s signal fires |
| `Redirect` | Set the redirect mode to `Follow` or `Manual`; omit it to preserve the original mode |

Use `Redirect` instead of `worker::RequestRedirect`: `worker` reads a private
type of the same name during conversion. It passes through `worker::Cf` as
incoming metadata, not as outbound options such as `cacheTtl` or `resolveOverride`.

### Timeouts

Use the platform’s timer instead of `tower::timeout`. Set the extension when
building a request, or insert it later with `req.extensions_mut().insert(...)`:

```rust,no_run
use std::time::Duration;
use tower_worker_fetch::Timeout;

let req = http::Request::get("https://example.com/")
    .extension(Timeout(Duration::from_secs(10)))
    .body(http_body_util::Empty::<bytes::Bytes>::new())
    .unwrap();
```

The service turns it into an `AbortSignal.timeout()` on the outgoing request (whole
milliseconds, rounded up, saturated to `u32::MAX`; the runtime's `setTimeout` caps at
about 24.8 days regardless). A caller-built `AbortSignal` with a timeout in the
extensions still works, and the two combine: either one cancels the fetch.

A timeout before headers arrive fails the response future at `Stage::Fetch`.
After headers arrive, it fails the streaming body at `Stage::Body`. In both
cases `is_abort()` and `is_timeout()` return `true`. To limit only the wait for
headers, race the response future against `worker::Delay` with `futures_util::future::select`.

### Cancel on drop

As with reqwest, dropping the response future before it resolves aborts the fetch,
and dropping the response `Body` before end of stream cancels the underlying
`ReadableStream`. Nothing is required of you: every fetch gets its own
`AbortController`, combined with your `AbortSignal` extension (if any) via
`AbortSignal.any`. A body read to the end, or an empty one, has nothing left to
cancel. `Body::into_inner` disarms this: the returned `worker::Body` is on its own.

This abort is never observable as an `Error`: by the time it fires nothing is polling,
so `is_abort()` keeps meaning "the caller's signal or `Timeout` fired".

### Redirects

Without a `Redirect` extension the service leaves the request's redirect mode alone. A
request you build yourself has `follow`: redirects are followed and you never see the
3xx. An *incoming* Worker request you forward has `manual`, which `worker` carries over,
so the 3xx is passed back as-is (what a plain `fetch(request)` proxy does in JS). Insert
the variant you want when that distinction matters. `Redirect::Manual` gets you the
redirect response itself, status and `Location` header intact (workerd returns the real
response, not a browser-style opaque one):

```rust,no_run
use tower_worker_fetch::Redirect;

let req = http::Request::get("https://example.com/")
    .extension(Redirect::Manual)
    .body(http_body_util::Empty::<bytes::Bytes>::new())
    .unwrap();
```

**`follow` forwards every header to the redirect target**, including `Cookie`,
`Authorization` and any signed or application-specific headers, even when the target is
another host. Workers does not strip them the way a browser would. If the upstream is
not fully trusted to redirect only where you would send those credentials, use
`Redirect::Manual` and decide what to do with the `Location` yourself; this is also
why forwarded incoming requests arrive in `manual` mode.

There is no `error` mode: workerd rejects `redirect: "error"` as not making sense at
the edge and tells you to use `manual` and check the status code. To fail on redirects,
do that in a layer:

```rust,no_run
use tower::ServiceBuilder;
use tower_worker_fetch::{Body, Error, FetchService, Redirect};

let svc = ServiceBuilder::new()
    .map_request(|mut req: http::Request<http_body_util::Full<bytes::Bytes>>| {
        req.extensions_mut().insert(Redirect::Manual); // every request
        req
    })
    .map_result(|result: Result<http::Response<Body>, Error>| match result {
        Ok(resp) if resp.status().is_redirection() => Err("redirect refused".into()),
        Ok(resp) => Ok(resp),
        Err(err) => Err(Box::<dyn std::error::Error + Send + Sync>::from(err)),
    })
    .service(FetchService::new());
```

## Bodies

**Request.** Any `B: http_body::Body<Data = Bytes> + 'static`. `http_body_util::Full<Bytes>`
and `Empty<Bytes>` are the usual choices. Every body that is not already at end of
stream is sent as a `ReadableStream`, including `Full<Bytes>`. That means the
subrequest carries no `Content-Length` unless you set the header yourself; if an
upstream rejects chunked requests, set `content-length` explicitly.

**Response.** `tower_worker_fetch::Body` implements `http_body::Body<Data = Bytes, Error = Error>`
and streams. Collect it with `http_body_util::BodyExt::collect`, or read it frame by
frame with `BodyExt::frame`. `Body::into_inner` gives you the underlying `worker::Body`
and disarms cancel-on-drop for it (see [Cancel on drop](#cancel-on-drop)).

## Errors

`Error` records the `Stage` at which the fetch failed (`Request`, `Fetch`, `Response`,
`Body`), the JavaScript error's `name` and `code` when present, the message, and the
`cause` chain (via `std::error::Error::source`). `Error::is_abort()` recognizes
`AbortError` and `TimeoutError`; `Error::is_timeout()` recognizes only `TimeoutError`.
A custom abort reason may produce neither name. The runtime does not classify network
errors further: a connect or read timeout is a plain fetch failure, not `is_timeout()`.

## Threading

`FetchService`, `ResponseFuture` and `Body` are `Send + Sync`. What that rests on:

- `FetchService` holds a JavaScript handle (`JsValue`). wasm-bindgen marks `JsValue`
  `Send + Sync` on targets without the `atomics` feature, which is every Workers build.
- `ResponseFuture` wraps the in-flight future in `worker::send::SendFuture`. The future
  holds a `JsFuture` (`Rc`-based, `!Send`), the per-fetch `AbortController` handle
  behind cancel-on-drop (a `JsValue`, as above) and, until the request has been
  converted, your request body `B`, which has no `Send` bound.
- `Body` is `worker::Body`, which `worker` marks `Send + Sync` itself, plus the same
  `AbortController` handle once the response has arrived.

The reasoning is the one the `worker` crate uses throughout: Workers is single-threaded,
so these values never leave the isolate's thread. This crate contains no `unsafe` code
of its own. Because the `Send` claims only hold without `atomics`, building for a wasm
target with the `atomics` target feature enabled fails with a `compile_error!` that states
this assumption.

## License

Licensed under either of

- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE) or <https://www.apache.org/licenses/LICENSE-2.0>)
- MIT license ([LICENSE-MIT](LICENSE-MIT) or <https://opensource.org/licenses/MIT>)

at your option.

### Contribution

Unless you explicitly state otherwise, any contribution intentionally submitted
for inclusion in the work by you, as defined in the Apache-2.0 license, shall be
dual licensed as above, without any additional terms or conditions.
