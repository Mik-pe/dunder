# Next Steps for Dunder

This document tracks open, unimplemented engineering work and hardware verification items beyond `v2.3.0`. Shipped milestones and release notes live in [Releases](releases.md).

## Ergonomics and standard-library gaps

Experience building larger multi-module applications on Dunder `2.x` has highlighted several concrete language, compiler, and standard-library improvements:

1. **End-to-end `&str` support across `std.json`, `std.text`, `std.wire`, `sqlite`, and `http`:** Borrowed `&str` views are supported in `std.bytes` (`append_str`, `StringBuilder`), `std.text` (`graphemes`, `lines`), `http.Request` methods (`method_str`, `target_str`, `header*`), and `sqlite` (`RowView`, `Statement::bind_str`), but several downstream APIs still require owned `string` by value — including `std.json.Writer` (`key`, `string`, `write_str`, `field_str`), `std.json` parse/lookup helpers, `std.text` predicates/transforms (`starts_with`, `trim`, `split`), `std.wire.put_str`, `packages/http` free functions (`header`, `target_path`, `parse_query`), and `sqlite.Database` SQL parameters (`query_set`, `exec`, `prepare`). Accepting `&str` (or supporting implicit `string -> &str` coercion at call sites) would let borrowed views flow end-to-end without cloning back to `string`.
2. **Raw JSON fragment emission on `std.json.Writer`:** Embedding pre-encoded JSON fragments (such as SQLite `json_object(...)` payload columns or canonicalized sub-documents) into a `Writer` array or object currently requires dropping down to manual `[]u8` byte pushing (`out.push(b'[')`, commas, `bytes.append_utf8`). Adding `Writer::raw(&mut self, fragment: &str)` would keep structured JSON assembly safe and zero-copy.
3. **`packages/sqlite` ergonomics (`Statement` text/blob getters, borrowed params, nested patterns):**
   - `Statement` provides `col_i64` and `col_f64`, but still lacks `col_text` and `col_blob` convenience accessors, forcing `match stmt.col_value(i) { .Ok(v) => v.as_text()... }`.
   - `Database::query_set` and `exec` accept `&[]SqlValue`, where `.Text(string)` requires cloning strings into owned values; a borrowed parameter view (`&str` / `&[]u8`) would eliminate per-query parameter allocations.
   - Reading an owned string from `RowView::value(i)` currently requires nested matches (`match r.value(i) { .Some(c) => match c { .Text(v) => ... } }`); adding `RowView::get_text(&self, col: i32) -> Option<string>` (and supporting nested enum patterns such as `.Some(.Text(v))` in the compiler) would remove that boilerplate.
4. **Borrowing request body API on `packages/http_client.Client`:** `http_client.Request::with_body(move body: []u8)` takes ownership of the body buffer, whereas the one-shot `http_client.request_monitored_with_ca` borrows `&[]u8`. Callers uploading large binary artifacts or working with borrowed slices must clone the buffer to reuse `Client` (or fall back to the non-pooled one-shot call). Adding a borrowing `Client::send` (or `RequestRef`) would eliminate that copy while keeping connection and TLS reuse.
5. **Streaming / head-first hook in `packages/http` `http.serve`:** `http.serve` buffers the full request body before calling `Handler::handle(&self, req: &Request) -> Response`. Servers combining JSON APIs with SSE streams, pre-body auth/quota checks with deferred `100 Continue` (`BodyReader`), or streamed binary downloads cannot adopt `http.serve` directly without a head-first/streaming handler or connection hijack hook.
6. **`W1002: unused import` on test-aggregator barrel modules:** A test entrypoint that imports `*_test.ddr` modules solely to pull their `@test` functions into one `dunder test` graph triggers `W1002` for every import (`selfhost/driver/modules.ddr`). Either support `import _ .mod`, suppress `W1002` when the imported module contributes `@test` items, or add package-wide test discovery to `dunder test`.
7. **Stateful streaming SHA-256 in `std.sha256`:** `std.sha256` only exposes one-shot in-memory functions (`digest`, `digest_bytes`, `digest_range`, `digest_text`, `hex_bytes`, `hex_text`), forcing applications that hash large files or streamed descriptors to write custom streaming SHA-256 or load `libcrypto`/CommonCrypto. Adding `sha256.Hasher` (`new`, `update`, `finish`) would remove both custom crypto code and FFI boilerplate.
8. **Safe `std.process` current-process env mutation and `std.fs` advisory file locks:** Modifying the current process environment (beyond child `Command::set_env`/`unset_env`) and acquiring advisory file locks (`flock`) still require raw `extern "C"` blocks.
9. **Explicit `std.process.Child::detach(move self) -> i32`:** Because `process.Child` is `@resource(dispose)` (killing un-reaped children on drop), callers that want to spawn detached background processes without keeping a `Child` or `ChildSet` alive have no safe escape hatch. Adding `Child::detach(move self) -> i32` would make ownership transfer explicit.

## Wire CLI `--incremental` and compiler profiling

Wire CLI `--incremental` in `selfhost/driver/driver.ddr` (which currently passes `cache_dir = ""` to `ssa_driver.native_options`) to the content-hashed per-function cache in [`ssa_fragments.ddr`](../selfhost/backend/ssa_fragments.ddr), and wire `--timings=json` and `--profile-compiler` to emit machine-readable JSON timing and per-function profiling reports for the current pipeline.

The interactive latency target for a private leaf edit on a 100k-line corpus is **p95 ≤ 100 ms** end-to-end (including relinking and signing). [Incremental compilation](incremental.md) · [Measurement protocol](performance.md)

## Measure memory routines on physical x86-64

Run the zeroing, array-memory, and row-comparison workloads on physical Linux and Windows x86-64 hardware (rather than translated environments), covering row widths 95, 96, and 97 and comparing baseline SSE2 and AVX2 codegen. [Benchmark suite](../benchmarks/README.md)

## Verify Windows as a native compiler host

Dunder distributes a cross-compiled `x86_64-windows` compiler. Run and document the following on a real Windows installation (beyond Wine verification), recording the Windows version, source revision, and results:

1. Download the published `.exe`, verify its SHA-256, and build the compiler twice with one job (`--jobs 1`), comparing the outputs byte-for-byte. Repeat with multiple jobs.
2. Run [the CLI and language-server suite](../tests/suites/test_lsp_and_dwarf.ddr) with the compiler path as an argument (exercising paths with spaces and non-ASCII characters), [the Unicode process test](../tests/fixtures/process-unicode.ddr), and [the Win64 callback fixture](../tests/fixtures/ffi/windows.ddr) with arguments `"sök väg" "" "🦔"`.
3. Install and upgrade into an empty directory, and verify replacing the binary while the installed `.exe` is in use. [Installation and distribution](releases.md) · [Platform contract](targets.md)
4. Run `dunder run tests/fixtures/windows-terminal.ddr` in a real Windows console to verify console-mode restoration after early return and reading back two children's output from separate screen buffers.
5. Run `dunder run tests/fixtures/local-calendar.ddr -- UTC` across host time zones `UTC`, `Europe/Stockholm`, and `America/New_York` to verify year boundaries, DST transitions, the 2007 US rule changes, and FILETIME limits. [Calendar test](../tests/fixtures/local-calendar.ddr) · [Windows time zone rules by year](https://learn.microsoft.com/en-us/windows/win32/api/timezoneapi/nf-timezoneapi-gettimezoneinformationforyear)
6. Define and verify a contract for **Windows private-file ACLs/DACLs** (tested under a second user account) and investigate what guarantees a **durable directory rename** can provide across a reboot. [File permissions and sync](sys.md)

## Measure deadlines across system sleep

Measure wall-clock time, `Deadline`, and `Raw` across the same system sleep interval and document the operating system and measured time spent asleep. [Clock contract](standard.md)
