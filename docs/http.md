# HTTP for real clients and servers

The HTTP server and HTTP client are shipped as Dunder packages. With a local
copy of the packages, a project can add them to its `dunder.toml`.

```toml
[dependencies]
http = { path = "../dunder/packages/http", capabilities = ["network", "unsafe"], native_libs = ["c"] }
http_client = { path = "../dunder/packages/http_client", capabilities = ["network", "unsafe"], native_libs = ["/usr/lib/libcurl.dylib", "libcurl.so.4"] }
```

Import them with `import http` and `import http_client`. Network access requires
`capability network` in the caller.
[HTTP server package](../packages/http/) · [HTTP client package](../packages/http_client/)

`http.read_request(&stream, max_body, timeout_ms)` reads a complete HTTP/1.0 or
HTTP/1.1 request. The result contains `ok`, `status`, `error`, `method`,
`target`, parallel `header_names`/`header_values`, and binary `body`. Header
names are normalized to lowercase. `http.header(&request, name)` retrieves a
value with that name, and `http.headers(&request, name)` returns all matching
values in order.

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
keep-alive server via `http.serve(&listener, &config, &cancel, &handler)` (where
`handler` implements `Handler + Clone + Sendable`; `http.serve_channel` is also
available), built on `std.net.PollSet`/`Waker`, `std.sync.channel`
(`Sender`/`Receiver`, `CancelToken`), and a `task scope` worker pool: an event
loop multiplexes idle connections and hands active requests to worker threads
that implement the `http.Handler` trait. In addition, web primitives are
provided without a built-in router: `percent_encode` / `percent_decode` /
`percent_decode_bytes`, `form_encode_component` / `form_decode`,
`target_path` / `target_query`, `parse_query` / `parse_form_urlencoded` /
`encode_form_urlencoded` / `param_get` / `param_get_all` (`FormParam`), `Cookie`
/ `parse_cookies` / `cookie` / `SetCookie` / `SameSite`, `BasicCredentials` /
`parse_bearer` / `parse_basic` / `format_bearer` / `format_basic`, and
`escape_html`. The module still includes no router or authorization policy.
[HTTP and web tests](../tests/suites/test_http_web.ddr)

`http_client.request(method, url, &names, &values, &body, timeout_ms, max_bytes)`
returns `Response { ok, status, transport_code, body, error }`. `ok` applies to
the transport; an HTTP 404 is a transport-level successful response with
`status == 404`. The caller chooses how application status should be handled. The
response body is binary, and its limit is checked before the callback appends
more bytes. `transport_code` is the libcurl code (for example, 7 for failed
connection, 28 for timeout, and 42 for aborted); successful HTTP transport and
local validation errors have code 0. Classify transport errors using this code,
not the OS-dependent message text.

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
