# Next Steps for Dunder

## Memory safety, borrows, and new IR for 1.0 (Phases 0–5 DONE)

All phases of the 1.0 rebuild (**Phase 0, 1, 1b, 2A, 2B, 2C-1, 2C-2, 3A, 3B, 3C, 4A, 4B, 4C, 4D, full native SSA backend switchover, and Phase 5**) are now **completed and released in Dunder `1.0.0`** (`c1376c6`):

- **Single 1.0 pipeline:** `parser -> HIR (hir_lower + hir_mono) -> MIR2 (mir_build + mir_verify + mir_init + mir_borrowck Polonius-lite + mir_escape + mir_drop_elab + mir_check) -> SSA MIR (ssa_ir + ssa_lower + ssa_opt; optional ssa_verify / ssa_runtime) -> Native ISel (arm64_isel + x86_isel without %r15 register bank + wasm_isel with 2 globals) -> ObjectModule (+ ssa_fragments SHA-256 cache via ssa_driver) -> {Mach-O | ELF64 | PE32+ | WASM32/WASI}`. The `--check-v2` and `--build-v2` flags are now always enabled by default (and are accepted solely as no-op compatibility aliases).
- **127 legacy files / ~65,500 lines removed:** Phase 2C-2 deleted 61 legacy frontend and scalar optimizer files (31,664 lines, including `compile.ddr`, `generics.ddr`, `closures.ddr`, `borrowed_view.ddr`, `selfhost/opt/*`), and the Phase 3/4 switchover deleted 66 legacy MIR/emulation/runtime files (33,863 lines, including `mir_emit.ddr`, `mir_lift.ddr`, `arm64.ddr`, `x86.ddr`, `x86_mir.ddr`, `wasm_mir.ddr`, `wasm_native.ddr`, `selfhost/mir/*`, `selfhost/runtime/*`).
- **Final verification (`v1.0.0`, `c1376c6`):** After the switchover in `6d9c418` (`75/75` suites in `26.69 s`), ARM64/Linux parity was completed (`b5c5a54`), along with Phase 5 soundness closure (`c45dd4d`, including closure borrows, `FnMut`, field-wise drops, and `E3001`), full `x86_64-linux` parity (`c1d5dac`, `R15_MEM=0`), lock-free per-thread `ThreadArena` and parallel SSA/ISel/frontend/MIR2 optimization, and frozen 3-host seeds for `1.0.0` (~8.7 MiB `arm64-macos`, ~8.6 MiB `arm64-linux`, ~12.5 MiB `x86_64-linux`) with byte-identical self-builds and 0 warnings.

### Summary of completed 1.0 phases

- **Phase 0 (`0.13.2`, `07c7c6e`):** The twelve confirmed memory-safety holes in the frontend, `std.alloc` encapsulation, `unsafe fn` for raw file descriptors in `sys.net_*`, `Sync` and `unsafe impl Sendable`/`Sync`, thread-safe per-thread callback frames, Windows `VirtualAlloc`/`VirtualFree` in `std.sync`/`std.net`, and bounded `TYPE_DESC_TABLE` instead of a negative RC jump address were fixed and verified on `arm64-macos`, `arm64-linux`, and `x86_64-linux` (0/58 exploits in the red-team tests). [Architecture specification](memory-safety-1.0.md) · [Phase 0 regressions](../tests/suites/test_phase0_soundness.ddr)
- **Phase 1 / 1b (`0.14`):** Lossless full-body parser in `selfhost/frontend/{ast,parser}.ddr`, unidirectional `selfhost/hir/` (`hir_types`, `hir_body`, `hir_lower`, `hir_mono` with a unified `TypeTable`, `ParamMode::BorrowOrCopy`, non-borrowing `Iterator`, and `Sendable`/`Sync`), and `selfhost/mir2/` (`mir_build`, `mir_verify`, `mir_init`, Polonius-like `mir_borrowck` with invariance under `&mut`, guard-locked pattern bindings, and `dropck` for `@resource(dispose)`, `mir_escape`, `mir_drop_elab`, `mir_check`) with 100% corpus parity and all three usability cliffs C-1/C-2/C-3 resolved. [Parser corpus](../tests/suites/test_parser_corpus.ddr) · [V2 check tests](../tests/suites/test_check_v2.ddr)
- **Phase 2 (`0.15`, 2A/2B/2C-1/2C-2):** Full codegen parity including first-class 2-word `Copy` views `(ptr, len)` for `&str`/`&[]T`, FFI/`task scope`/`std.sync`, `-g` DWARF, and 3-stage byte-identical self-hosting; then switching the default path to `hir`/`mir2` and deleting the 61 legacy frontend/opt files (31,664 lines). [FFI/task parity tests](../tests/suites/test_build_v2_ffi_tasks.ddr)
- **Phase 3 (`0.16`, 3A/3B/3C):** Target-independent typed SSA MIR in `selfhost/ssa/` (`ssa_ir`, `ssa_lower`, `ssa_verify`, `ssa_opt`, `ssa_runtime`) with `StackSlot(size, align)`, a unified SSA optimizer (Mem2Reg/SROA, SSA inlining, GVN/constant folding, bounds-check elimination, CFG simplification/DCE) and semantic `ssa_verify`, plus stateless encoders (`arm64_enc`, `x86_enc`) and target-independent `object_module`.
- **Phase 4 (`0.17`, 4A/4B/4C/4D + full native switchover `6d9c418`):** Native target-specific instruction selectors over SSA MIR — `arm64_isel`, `x86_isel` (native SysV/Win64 without `%r15` register bank), and `wasm_isel` (native typed locals, 2 globals, per-signature `call_indirect`) — connected via `ssa_driver.ddr` and `ssa_fragments.ddr` to `object_module.ddr` and `{macho,elf,pe,dwarf}.ddr`, plus deletion of the 66 legacy MIR/emulation/runtime files (33,863 lines).
- **Phase 5 (`1.0.0`, `c1376c6`):** Final soundness closure, three-host parity (`arm64-macos`, `arm64-linux`, `x86_64-linux`), `ThreadArena` and parallel SSA/ISel, plus frozen 1.0.0 seeds and `docs/` synchronization. Wiring CLI `--incremental` to `ssa_fragments.ddr` as well as `--timings=json`/`--profile-compiler` for the 1.0 phases remains as follow-up work below. [Architecture](architecture.md) · [Code generation and SSA optimization](optimization.md)

## Ergonomics and stdlib gaps found while migrating Snus to 2.0.0

Migrating and optimizing the Snus codebase (~24k lines across 167 modules) on Dunder `2.0.0` surfaced several concrete language, compiler, and standard-library friction points worth addressing next:

1. **End-to-end `&str` support across `std.bytes`, `std.json`, `std.text`, `sqlite`, and `http`:** `sqlite.RowView` (`col_name`, `as_str`, `field_str`) and `http.Request` (`method_str`, `target_str`) now expose zero-copy `&str` views, but downstream APIs (`json.Writer::key`, `json.Writer::string`, `json.write_str`, `bytes.append_utf8`, `bytes.from_text`, `text.starts_with`/`trim`/`split`, `sqlite.Database::query_set`/`exec`/`prepare`, `http.header`) still take owned `string` by value. Accepting `&str` (or supporting implicit `string -> &str` coercion at call sites) would let borrowed views flow end-to-end without cloning back to `string`.
2. **Raw JSON fragment emission on `std.json.Writer`:** Embedding pre-encoded JSON fragments (such as SQLite `json_object(...)` payload columns or canonicalized sub-documents) into a `Writer` array/object currently forces dropping down to manual `[]u8` byte pushing (`out.push(b'[')`, commas, `bytes.append_utf8`). Adding `Writer::raw(&mut self, fragment: &str)` keeps structured JSON assembly safe and zero-copy.
3. **`packages/sqlite` ergonomics (`Statement` text/blob getters, borrowed params, nested matches):**
   - `Statement` provides `col_i64` and `col_f64`, but lacks `col_text` / `col_blob` convenience accessors, forcing `match stmt.col_value(i) { .Ok(v) => v.as_text()... }`.
   - `Database::query_set` / `exec` accept `&[]SqlValue` where `.Text(string)` requires cloning strings into owned values; a borrowed parameter slice (`&str` / `&[]u8`) would remove per-query parameter allocations.
   - Reading an owned string from `RowView::value(i)` currently requires nested matches (`match r.value(i) { .Some(c) => match c { .Text(v) => ... } }`); adding `RowView::get_text(&self, col: i32) -> Option<string>` (and supporting nested enum patterns such as `.Some(.Text(v))` in the compiler) would cut significant boilerplate.
4. **Borrowing request body API on `packages/http_client.Client`:** `http_client.Request::with_body(move body: []u8)` takes ownership of the body buffer, whereas the one-shot `http_client.request_monitored_with_ca` borrows `&[]u8`. Callers uploading large binary artifacts or working with borrowed slices must clone the buffer to reuse `Client` (or fall back to the non-pooled one-shot call). Adding a borrowing `Client::send` (or `RequestRef`) eliminates that copy while keeping connection/TLS reuse.
5. **Streaming / head-first hook in `packages/http` `http.serve`:** `http.serve` buffers the full request body before calling `Handler::handle(&self, req: &Request) -> Response`. Servers combining JSON APIs with SSE streams, pre-body auth/quota checks with deferred `100 Continue` (`BodyReader`), or streamed binary downloads cannot adopt `http.serve` directly without a head-first/streaming handler or connection hijack hook.
6. **`W1002: unused import` on test-aggregator barrel modules:** A test entrypoint like `ddr/tests.ddr` that imports `*_test.ddr` modules solely to pull their `@test` functions into one `dunder test` graph triggers `W1002` for every import. Either support `import _ .mod`, suppress `W1002` when the imported module contributes `@test` items, or add package-wide test discovery to `dunder test`.
7. **Stateful streaming SHA-256 in `std.sha256`:** `std.sha256` only exposes one-shot in-memory functions (`digest_bytes`, `digest_range`, `digest_text`), forcing applications that hash large files or streamed descriptors to hand-roll streaming SHA-256 or `dlopen` `libcrypto`/CommonCrypto. Adding `sha256.Hasher` (`new`, `update`, `finish`) removes both custom crypto code and FFI boilerplate.
8. **Safe `std.process` env mutation and `std.fs` advisory file locks:** Modifying the current process environment (for CLI secret wrappers and tests) and acquiring advisory file locks (`flock`) still require raw `extern "C"` blocks.
9. **Explicit `std.process.Child::detach(move self) -> i32`:** Making `process.Child` `@resource(dispose)` (killing un-reaped children on drop) is great for RAII safety, but breaks 1.x code that extracts `child.pid()` to manage child lifetimes externally — and gives no escape hatch for spawning detached executors without keeping a `Child`/`ChildSet` alive. Adding `Child::detach(move self) -> i32` makes ownership transfer explicit.

## Get private edits under 100 ms at p95

Wire CLI `--incremental` in `selfhost/driver/driver.ddr` to the per-function
cache in `ssa_fragments.ddr` (and update `--timings=json`/`--profile-compiler`
for the 1.0 phases) to measure and drive down latency on incremental edits in
the new pipeline.

In the pre-1.0 benchmark series (`8c82aa0`, November 25, 2026) on Apple M5, a
private leaf edit took 104.33 ms at p95. Editing a private function inlined into
50 callers took 131.68 ms. Only 1 and 51 of 1,042 functions were rebuilt,
respectively. Measure how much time is spent reading and name-resolving
unchanged modules and relinking their code. Also track edited string literals
in the real projects. [Project measurements and raw data](../benchmarks/compiler/2026-11-25-project-builds/README.md)

In the same pre-1.0 series, the clean build of 123,188 token-bearing lines
took 378.26 ms at p95, approximately 326,000 lines/s. An unchanged build took
6.48 ms at p95. Both met the targets in auto mode. After changing a shared
struct layout, all functions were rebuilt and the output was byte-for-byte
identical to a clean build. [Measurement protocol](performance.md)

## Measure memory routines on native x86-64

Run the zeroing and comparison benchmarks on physical Linux and Windows x64. On
translated Linux x86-64, the time for two cell planes dropped from 26.0 to
0.28 µs and row comparison dropped from 40.9 to 3.20 µs. Row widths 95, 96, and
97 are included in the test. [Execution environment and series](../benchmarks/runtime/2026-11-25-array-memory/README.md)

## Verify Windows as a compiler host

Dunder distributes a cross-compiled x86-64 compiler for Windows. Run the
following on a real Windows installation and document the Windows version,
source revision, and results.

Under Wine 8 in Kiri, the published Windows compiler 0.12.1 built its source
tag byte-identically with the release file in two generations with one and
three jobs. The compiler from `8c82aa0` also produced the same x64 binary in all
four self-builds, with SHA-256
`12f276e7c22c9f7aeeb51043128a825b8bdec0a4562109def780d376df57fb86`. The CLI,
language server, Unicode arguments, child processes, Win64 callbacks,
pseudoterminal, and calendar tests for three time zones passed. A locked Git
dependency could be built offline with a disconnected origin. When upgrading to
0.12.1, an open `.exe` returned exit status 3. After closing it, the verified
replacement could be installed and ran a test returning 42.
[Release files](https://github.com/Mik-pe/dunder/releases/tag/v0.12.1) ·
[CLI tests](../tests/suites/test_lsp_and_dwarf.ddr)

1. Download the published `.exe`, verify its SHA-256, and build the compiler twice with one job. Compare the files byte-for-byte. Repeat with multiple jobs.
2. Run [the test for `check`, `build`, `run`, `test`, and the language server](../tests/suites/test_lsp_and_dwarf.ddr) with the compiler path as an argument. It uses a local package in a path containing spaces and non-ASCII characters. Also run [the test for environment, stderr, and process interruption](../tests/fixtures/process-unicode.ddr) as well as [the Win64 callback](../tests/fixtures/ffi/windows.ddr) with arguments `"sök väg" "" "🦔"`.
3. Install and upgrade into an empty directory. Also test replacing the file while the installed binary is in use. [Installation and distribution](releases.md) · [Platform contract](targets.md)

Also run `dunder run tests/fixtures/windows-terminal.ddr` in a console. The test
compares the console mode before and after an early return and reads back two
children's output from separate screen buffers.

Private files on Windows need a contract for Windows access control lists.
Verify access as another user account and investigate what guarantees a durable
directory rename can provide across a reboot.
[File permissions and sync](sys.md)

Under Wine 8, 0.12.0 produced the right UTC calendar and weekday at 1601-01-01,
before the Unix epoch, and on 2024-03-31. Times outside the FILETIME range
yielded `.None`. [Time conversion](../stdlib/time.ddr)

Run `dunder run tests/fixtures/local-calendar.ddr -- UTC` on Windows. Set the
host time zone to `UTC`, `Europe/Stockholm`, or `America/New_York`. The test
checks year boundaries, the start and end of daylight saving time, the 2007 US
rule changes, and FILETIME limits. Under Wine 8, all three zones passed.
[Calendar test](../tests/fixtures/local-calendar.ddr) ·
[Windows time zone rules by year](https://learn.microsoft.com/en-us/windows/win32/api/timezoneapi/nf-timezoneapi-gettimezoneinformationforyear)

## Measure deadlines across system sleep

Measure wall-clock time, `Deadline`, and `Raw` across the same system sleep
interval and document the operating system and measured time spent asleep.
[Clock contract](standard.md)

## Completed on November 26, 2026

- **Phase 0 for memory safety and concurrency (`07c7c6e`)**: closed aliasing and borrowing holes in `Option<&mut T>`, `&mut` alias mutations, temporary borrowing iterators, `&str` comparisons, `defer` on early return/`?`/`break`/`continue`, `task scope` closing before outer `defer`, `@resource(dispose)` destructuring outside `unsafe`, cloning `Fn` capturing `@resource`, and `E4005` checking through closures; encapsulated `std.alloc` as `pub opaque struct`, marked raw FD calls in `sys.net_*` as `unsafe fn`, introduced `Sync` and `unsafe impl Sendable`/`Sync` with `T: Sendable + Sync` for `Published<T>` and shared task scopes, replaced negative RC jump address with bounded `TYPE_DESC_TABLE`, moved Windows `sync_mmap`/`waker_mmap` to `VirtualAlloc`/`VirtualFree`, and isolated FFI callback frames per thread. Verified across `arm64-macos` (88/88), `arm64-linux` (84/84), and `x86_64-linux` (84/84) with 3-stage byte-identical self-hosting. [Architecture specification](memory-safety-1.0.md) · [Phase 0 regressions](../tests/suites/test_phase0_soundness.ddr)

## Completed on November 25, 2026

- A constant string can yield a local `&str`. The strings `"]"` and `","` can appear in constant arrays. Type inference handles fixed array arguments under move and borrow, and generic callers can compare arrays. [Generics test](../tests/fixtures/generics/main.ddr) · [Generics suite](../tests/suites/test_generics.ddr)
- Public type aliases preserve the original type's identity and visibility in signatures, constructors, and patterns. Enum constructors can be used as function values. A simple variant predicate on a borrowed enum can be inlined. [Language reference](syntax.md) · [Call test](../tests/fixtures/closures/values.ddr)
- Return contracts can name two origins. `return move` preserves borrows in a struct, and a line reader can release the owner on a return branch. The cursor test produced 598,016 and zero struct clones on direct construction, via a method, and via a forwarding function. [Return test](../tests/fixtures/returned_borrows/values.ddr) · [Ownership tests](../tests/suites/ownership_probe_cases.ddr)
- `match &mut` can mutate an enum's payload in place. Pattern bindings preserve the owner of borrowed fields, a lookup can return `Option<&mut T>`, and a synchronous callback can borrow a struct with borrowed fields. [Pattern test](../tests/fixtures/returned_borrows/matched_payloads.ddr) · [Borrow contract](memory.md)
- Short dynamic array literals reserve capacity according to their length. `array.resize_with` constructs each new element once and supports movable resources. `array.repeat` moves the last instance. [Capacity, memory, and push](../benchmarks/runtime/2026-11-25-array-memory/README.md) · [Resource test](../tests/suite.ddr)
- Hashing a borrowed string view produces the same hash as owned UTF-8. `text.view.scalar_at` yields the scalar and next byte index without allocation. `text.lower_unicode` uses Unicode 17 and handles both expanding lowercase mappings and Greek final sigma. `bytes.append_u64` writes the full unsigned range directly into a buffer. [Standard library](standard.md) · [Profiled view test](../tests/fixtures/local_borrows/profile-views.ddr)
- JSON iterators traverse arrays and objects in source order. Derived decoding can reject duplicate known keys. Custom encoders can report errors, and pairs and fixed arrays support both encoding and decoding. [Encoding test](../tests/fixtures/json-collections.ddr) · [Timings for 1,024 to 4,096 elements](../benchmarks/runtime/2026-11-25-json/README.md)

## Verified after 0.12.0

A loop can unpack integer pairs from a temporary array. The compiler previously
attempted to free the stack copy of each pair. The regression test passes with
default flags on macOS ARM64 and Linux ARM64 and x86-64. The frame test aborted
under 0.12.0 after 3,347 bytes on macOS. With the fix, it produced the same
10,829,338 bytes on all three as the control build with 0.12.0 and
`--mir-memory=off` on macOS.
[Regression test](../tests/fixtures/aggregate_arrays/temporary_pairs.ddr) ·
[Cell test](https://github.com/Mik-pe/dunder-tui/blob/5eb4c33/tests/border_cells.ddr)

- Value types, container unboxing, consistent ownership, simplified generics, and new task surface: nested `Copy` structs, tuples, `Copy` enums (`Color`, `Option<i32>`, `Option<(i32, i32)>`, `Result<u64, ()>`), and fixed `Copy` arrays `[T; N]` up to 128 bytes are stored inline on the stack without heap allocations, and unboxed contiguously in `[]T`, `[T; N]`, `Map`, and `Set`. Fieldless enum variants reuse static constants and pure integer enums pass as 4-byte scalars. In [the POD tests](../tests/suites/test_pod_values.ddr), 253,440 iterations over `Option<(i32, i32)>`, 10,001 `[f64; 2]` copies, 10,001 steps with `Color`/`Styled`/`Rect`/`Option<i32>`/`Result<u64, ()>`, and 12,000 fieldless enum writes each for `Copy` and owned enums produced zero allocation calls, while 10,000 `Point`, 10,000 `Color`, and 100 `Map<Point, Color>` entries in containers produced at most 15 allocations total (one 24-byte `Map` header and zero struct clones). Fixed arrays `[T; N]` now inherit `Copy`/move from `T`, capturing `Fn` closures are movable with explicit `.clone()`, the older `where storable(T)` and `where T.method: ...` constraints are removed, and `task scope` now uses the `.spawn`/`.wait_any` methods and movable `Task<T>` handles with `.join()` ([task tests](../tests/suites/test_concurrency_workers.ddr)).
- Seed renewal and unified task syntax: new byte-identical bootstrap seeds were generated and verified for ARM64/macOS, ARM64/Linux, and x86-64/Linux from `07bfe9e` (`34b2236`), after which `selfhost/tasks/` and all test/benchmark files were migrated to `Task<T>`, `.spawn`, `.wait_any`, and `.join()`, and the older syntax (`spawn`, `spawn!`, `await`, `await!`, `await_any`, `TaskID<T>`) was removed completely from the compiler. Verified on ARM64/macOS as well as ARM64/Linux and x86-64/Linux in Kiri.

## Verified in 0.12.0

- A local struct can borrow two owners. Both are protected until the last read. `for x in &mut values` borrows one element per iteration and prevents the array from being moved or grown during the borrow. `swap(&mut a, &mut b)` also swaps owned resources behind mutable parameters. 4,095 swaps of two array-owning structs produced the same 19 allocation calls as local moves. [Ownership](memory.md) · [Borrow test](../tests/suites/ownership_probe_cases.ddr)
- `Option<&str> from value` preserves a subview's byte range and owner. With `from self.text`, two graphemes can live while the same iterator advances. Returning local sources and a different field is rejected. [Iterator](../stdlib/text.ddr) · [Subviews](../tests/fixtures/local_borrows)
- For 1,024 iterator items with an inner struct, copies dropped from 5,312 to 3,264 and allocation calls dropped from 7,489 to 5,377. The remaining copies occur, among other places, when the inner structs are constructed. The index reader made one allocation call. Both yielded 110,080. [Benchmark program](https://github.com/Mik-pe/dunder-tui/blob/f3ecfc1/benchmarks/language/iterator_item.ddr)
- 65,536 color lookups made 259 allocation calls when passed directly, borrowed, and immediately matched optional color. The optional path previously made 65,795. Two paths through `Result<(),string>` now each made 4,103 calls and the same 4,096 errors. Saved results and resource-owning payloads are covered by regression tests. [Color lookups](https://github.com/Mik-pe/dunder-tui/blob/d1765d8/benchmarks/language/colors.ddr) · [Results](https://github.com/Mik-pe/dunder-tui/blob/a7cb034/benchmarks/language/unit_result.ddr)
- Local read-only integer tables and fixed string tables as module constants made one allocation call per process. Checksums were 581,894,144 and 131,072, respectively. A copied coordinate pair retains its value on a later write. Both copied and borrowed reads yielded 836,000 with no extra tuple copies in the loop. The conditional branch with two scalar fields yielded 67,096,575 and zero tuple constructions. [Table and tuple tests](https://github.com/Mik-pe/dunder-tui/tree/b9d76a2/benchmarks/language)
- 24 row comparisons of 96 `i64`s with `==` took 1.06 µs on macOS ARM64 and 0.87 µs on Linux ARM64 in Kiri. `std.array.equal` took 0.95 and 0.82 µs, respectively. Median of three runs' medians. Previously, `==` took 9.85 and 8.43 µs. Tests cover empty and offset ranges, differing lengths, first and last element differences, and user-defined `Eq`. [Benchmark program](https://github.com/Mik-pe/dunder-tui/blob/b9d76a2/benchmarks/language/row_equality.ddr) · [Regressions](../tests/fixtures/local_borrows/views.ddr)
- On macOS, the first line with `std.text.lines` took 32 ns vs. 14 ns with the caller's index reader. All 3,073 lines took 39.00 and 54.46 µs, respectively. The entire test process made 27 vs. 24 allocation calls on early break and 28 vs. 25 for the full text. Checksums were 5 and 10,243. [Benchmark program with both readers](../benchmarks/stdlib/line_scan.ddr)
- `std.array.append_move` made 4,291 allocation calls with reserved capacity and 4,297 when the destination grew. All 24,576 integers preserved order and both profiles showed zero array copies. [Benchmark program](../benchmarks/stdlib/append_move.ddr)
- `ByteQueue.remove(start,count)` can remove a cursor reply between keystrokes and preserve an incomplete UTF-8 character. When reading 1 MiB from a file descriptor in 128-byte blocks, the intermediate buffer and queue took 8.11 ms vs. 7.73 ms for direct processing. Median of seven runs with high variance. The queue added one allocation call in total. [Benchmark program](../benchmarks/stdlib/byte_queue.ddr) · [Byte queue and its test](../stdlib/bytes.ddr)
- Across 5,244 emojis, 742 presentation variants, 2,175 ligature cases, and ten control cases, all 48,059 widths matched the reference test, even after splitting at every scalar boundary. Dunder returned `.None` for all 13 subspans with control characters. [Corpus and splits](https://github.com/Mik-pe/dunder-tui/blob/8601157/docs/parity.md#bredd-vid-delade-unicode-sekvenser)
- `terminal.columns` reads the borrowed UTF-8 view forward and scans backward for script-specific ligatures. In 65,536 calls, allocation calls dropped from 196,625 to 65,545 on macOS and Linux ARM64. With four saved widths, it dropped from 17 to 9. Both paths yielded 98,304. In separate tests with three startup allocations, `.runes()` added 131,072 calls and returning `Some(i32)` added 65,536. [Benchmark program](https://github.com/Mik-pe/dunder-tui/blob/8601157/benchmarks/language/terminal_width.ddr) · [Width measurement](../stdlib/terminal/width.ddr)
- The chart view produced an identical 4,829,492 bytes over 1,100 frames in a pseudoterminal with 0.11.3 and 0.12.0. Median for an unchanged frame went from 96 to 93 µs, and for a full redraw from 162 to 160 µs. On physical Linux x86-64, switching between two sizes of a formatted frame went from 4.44 to 4.21 µs. Over the entire size test, allocation calls dropped from 338,866 to 941 with the same 38 fresh allocations and checksum 9,912,320. [Chart view](https://github.com/Mik-pe/dunder-tui/tree/v0.9.0/benchmarks) · [Size test](https://github.com/Mik-pe/dunder-tui/blob/b9d76a2/benchmarks/reshape.ddr)
- On physical Intel Core i5-1035G7, row filling went from 177.06 to 167.01 instructions per cell with the merged x86 stack checks. Row comparison went from 202.98 to 192.93. On ARM64, the functions' machine code was identical through the first return, 78 and 90 instructions respectively. The calendar test produced the same cells over 1,100 frames. The locked calendar's previous PTY median was 544 µs in Dunder and 89 µs in Ratatui, and 11.40% of Dunder instructions were in `Frame::styled_rune`. The layout test comprises 30 runs per representation and architecture. [Layout data](../benchmarks/layout/2026-11-22/README.md) · [Calendar workload](https://github.com/Mik-pe/dunder-tui/blob/v0.12.0/benchmarks/calendar.md)

Run `line_scan std first time` and switch to `cursor` or `all` for the other
line benchmarks. For allocation profiles, build with `--runtime-profile` and omit
`time`. Run `append_move reserved` and `append_move grow`. Create byte input
with `byte_queue input > in.bin` and run `byte_queue direct < in.bin` and
`byte_queue queue < in.bin`, respectively.

Platform conditions, specialization, separate field borrows, match arms,
unpacking unit results, and shared UTF-16 encoding were already verified in
0.11.3. [Tests and earlier measurements](https://github.com/Mik-pe/dunder/blob/db06960/docs/next-steps.md)
