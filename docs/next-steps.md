# Next Steps for Dunder

This document tracks open, unimplemented engineering work and hardware verification items beyond `v2.3.0`. Shipped milestones and release notes live in [Releases](releases.md).

## Incremental compilation measurement and compiler profiling

CLI `--incremental` is wired to the content-hashed per-function cache in [`ssa_fragments.ddr`](../selfhost/backend/ssa_fragments.ddr) (with compiler binary identity, `@embed_bytes`/statics hashing, and sound fallbacks), and `--timings=json` emits structured v1 JSON phase timings. Remaining work:

1. Wire `--profile-compiler` to emit machine-readable per-function profiling reports for the current SSA pipeline.
2. Extend incremental fragment reuse to cover additional build configurations (custom link configs, parallel fragment emission, and library outputs) and benchmark a private leaf edit on a 100k-line corpus against the interactive latency target of **p95 ≤ 100 ms** end-to-end (including relinking and signing). [Incremental compilation](incremental.md) · [Measurement protocol](performance.md)

## Multi-package workspaces and reachability-scoped grants

1. Add multi-package `[workspace]` support in `dunder.toml` (shared `dunder.lock`, shared build cache, and workspace-wide check/test commands).
2. Scope dependency capability and `native_libs` checks to modules reachable for the active target (or optional manifest `[features]`) so pure consumers do not need blanket capability or wildcard `native_libs` grants.
3. Expand coverage-guided fuzzing (`tools/fuzz/`, [Fuzzing](fuzzing.md)) with optional lightweight SSA edge-coverage instrumentation (`--fuzz-cov`).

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
7. Implement and verify multithreaded `task scope` code generation on Windows.

## Measure deadlines across system sleep

Measure wall-clock time, `Deadline`, and `Raw` across the same system sleep interval and document the operating system and measured time spent asleep. [Clock contract](standard.md)
