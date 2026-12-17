# HTTP for real clients and servers

The HTTP server and HTTP client are shipped as Dunder packages. With a local
copy of the packages, a project can add them to its `dunder.toml`.

```toml
[dependencies]
http = { path = "../dunder/packages/http", capabilities = ["network"] }
http_client = { path = "../dunder/packages/http_client", capabilities = ["network", "unsafe"], native_libs = ["/usr/lib/libcurl.dylib", "libcurl.so.4"] }
```

Import them with `import http` and `import http_client`. Network access requires
`capability network` in the caller.
[HTTP server package](../packages/http/) · [HTTP client package](../packages/http_client/)

`http.read_request(&stream, max_body, timeout_ms)` reads a complete HTTP/1.0 or
HTTP/1.1 request and returns an opaque `http.Request` value. Inspect it through
its methods: `.ok()`, `.status()`, `.error()`, `.method()` / `.method_str()`,
`.target()` / `.target_str()`, `.body()` / `.body_mut()`, `.raw_head()`,
`.set_body(move body)`, `.append_body(&data)`, and `.set_error(status, move message)`.
Headers are stored as byte spans over `raw_head` and matched ASCII
case-insensitively via `.has_header(name)`, `.header(name)`, `.header_str(name)`,
`.header_bytes(name)`, `.headers(name)`, `.header_count()`,
`.header_name_at(index)`, and `.header_value_at(index)` (free functions
`http.header(&request, name)`, `http.headers(&request, name)`, and
`http.has_header(&request, name)` are also provided, along with
`Request::from_parts(...)` and `Request::failed(status, move message)`).

A server that needs to choose a limit or stream after inspecting the path calls
`http.read_head(&stream, timeout_ms)` first. It consumes exactly the header
block and leaves the body bytes in the socket. Afterward, the server can call
`http.read_body(&stream, move head, max_body, timeout_ms)` or stream the body to
another bounds-checked consumer. `read_head` accepts a valid 64-bit
`Content-Length` without allocating the body. `read_body` and `read_request`
have an explicit limit of at most 64 MiB.

Large uploads use `http.BodyReader::new(&head, max_bytes, timeout_ms)`. Check
`.ok()`, `.status()`, `.count()`, and `.error()` before creating any storage
area. After authentication and staging, `.read(&stream, &mut chunk, max_chunk)`
is called repeatedly. Each call clears the buffer and returns
`BodyResult { ok, eof, count, status, error }`; a positive `count` is followed by
a separate call with `eof == true`. The buffer limit is `1..1 MiB` and the total
limit is a 64-bit integer. The decoder never buffers the entire body in memory.
The first read sends `100 Continue` if applicable, so permissions and quota can
be checked before that response. The caller can check its lease between reads; a
shared deadline also applies to chunked data and trailers.

The parser limits headers to 32 KiB and a single line to 8192 bytes. Among other
things, it rejects ambiguous `Content-Length`/`Transfer-Encoding`, duplicate
control headers, invalid CRLF, and forbidden trailers. Custom token fields of
the form `X-…-Token` are also rejected in trailers. `Content-Length` and
chunked bodies preserve arbitrary binary bytes. `100 Continue` is sent only
after the body's declared limits have been checked. Reading uses non-blocking
sockets and a monotonically measured deadline. `read_request` shares the same
total time budget between header and body; the separate calls each have their
own explicit budget. The caller owns and closes the socket.

`http.write_response` writes a one-shot response with an explicit content type
and custom headers using `Connection: close` and proper bodyless HEAD/204
responses. `http.write_all` handles partial writes and the write deadline.

For structured response building and persistent HTTP/1.1, the `http.Response`
builder is provided (`Response::new(status)`, `ok`, `text`, `html`, `json`,
`bytes`, `empty`, `redirect`, `.set_status`, `.header`/`.with_header`,
`.set_content_type`/`.with_content_type`, `.set_body_text`/`.set_body_bytes`,
`.set_keep_alive`/`.with_keep_alive`, `.set_cookie`/`.with_cookie`), together
with `Header`, `connection_wants_close`, `connection_wants_keep_alive`,
`should_keep_alive`, `encode_response`, `send_response`, and `graceful_close`
(ordered half-close drain).

For multi-user servers, `packages/http` provides a multiplexed HTTP/1.1
keep-alive server built on `std.net.PollSet`/`Waker`, `std.sync.channel`
(`Sender`/`Receiver`, `CancelToken`), and a `task scope` worker pool:

- `http.serve(&listener, &config, &cancel, &handler)` dispatches buffered
  requests to workers implementing `Handler + Clone + Sendable`.
- `http.serve_fn(&listener, handler)` (plus `serve_fn_with_cancel` and
  `serve_fn_with_config`) serves requests directly from a plain function
  `fn(&Request) -> Response` with no trait boilerplate.
- `http.serve_stream(&listener, &config, &cancel, &handler)` dispatches
  head-first streaming connections to a `StreamHandler + Clone + Sendable`
  for large uploads or custom response streaming.
- `http.serve_channel(...)` exposes the raw request/response channels directly.

In addition, web primitives are provided without a built-in router: `percent_encode` / `percent_decode` /
`percent_decode_bytes`, `form_encode_component` / `form_decode`,
`target_path` / `target_query`, `parse_query` / `parse_form_urlencoded` /
`encode_form_urlencoded` / `param_get` / `param_get_all` (`FormParam`), `Cookie`
/ `parse_cookies` / `cookie` / `SetCookie` / `SameSite`, `BasicCredentials` /
`parse_bearer` / `parse_basic` / `format_bearer` / `format_basic`, and
`escape_html`. The module still includes no router or authorization policy.
[HTTP and web tests](../tests/suites/test_http_web.ddr)

For ergonomic requests and connection reuse, `http_client` provides `Client`,
`Request`, `HttpClientError` (`.code()`, `.message()`, `Display`, `Eq`), and
one-shot `get`/`post` shorthands — all returning `Result<Response, HttpClientError>`:

- `http_client.get(url)` and `http_client.post(url, &body)` perform one-shot
  requests with default limits (30 s timeout, 16 MiB maximum response size).
- `http_client.Request` builds custom requests via `Request::new(method, url)`,
  `Request::get(url)`, `Request::post(url, move body)`, `.header(name, value)`,
  `.headers(move names, move values)`, `.with_body(move body)`,
  `.timeout(timeout_ms)`, `.max_response_bytes(max_bytes)`, and
  `.ca_bundle_path(ca_bundle)`.
- `http_client.Client` is a `@resource(dispose)` handle that reuses an
  underlying libcurl easy handle across requests (resetting per-request options
  between calls): `Client::new() -> Result<Client, HttpClientError>`,
  `.request(&req)`, `.request_monitored(&req, monitor)`, `.get(url)`,
  `.post(url, &body)`, and `.close()`.

Lower-level free functions `http_client.request(method, url, &names, &values,
&body, timeout_ms, max_bytes)` (as well as `request_with_ca`,
`request_monitored`, and `request_monitored_with_ca`) return
`Response { ok, status, transport_code, body, error }` directly. `ok` applies to
the transport (and maps to `.Ok(resp)` in the `Result`-returning APIs); an HTTP
404 is a transport-level successful response with `status == 404`. The caller
chooses how application status should be handled. The response body is binary,
and its limit is checked before the callback appends more bytes.
`transport_code` is the libcurl code (for example, 7 for failed connection, 28
for timeout, and 42 for aborted); successful HTTP transport and local validation
errors have code 0. Classify transport errors using this code (or
`HttpClientError.code()`), not the OS-dependent message text.

The client uses the system's libcurl, verifies TLS certificates and hostnames,
allows only HTTP/HTTPS, and does not follow redirects. A connection has at most
five seconds, and the entire request uses the chosen deadline. A private PKI can
be specified through `request_with_ca(..., ca_bundle)` without disabling TLS
verification. No module logs credentials. Concurrent task calls require a
libcurl with thread-safe global initialization; tightly bounded DNS lookups
require asynchronous DNS in libcurl.

`request_monitored(..., monitor)` and
`request_monitored_with_ca(..., ca_bundle, monitor)` add a synchronous
`&mut FnMut() -> bool` closure for cancellation and lease renewal. `false` also
cancels a connection waiting for HTTP headers or the TLS handshake, and the
closure must not leave its Dunder thread. A separate HTTP request for lease
renewal can be made from the callback. Both declared and actually received
response lengths are checked against the same limit before any larger buffer is
allocated.

On macOS, the system's libcurl is used. Linux requires `libcurl.so.4`. Monitored
requests use `curl_multi_poll` (libcurl 7.66 or later) and wait at most 100 ms
per poll before calling the monitor again. The client suite uses OpenSSL for
local TLS fixtures.

```sh
/absolute/path/to/dunder run tests/suites/test_http.ddr -- --compiler /absolute/path/to/dunder
/absolute/path/to/dunder run tests/suites/test_http_web.ddr -- --compiler /absolute/path/to/dunder
/absolute/path/to/dunder run tests/suites/test_http_client.ddr -- /absolute/path/to/dunder
```

The suites test real sockets, fragmentation, limits, deadlines, and TLS trust.
Linux cross-builds do not substitute for running on a Linux host.
