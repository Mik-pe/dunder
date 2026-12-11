# Next Steps for Dunder

This document tracks open, unimplemented engineering work and hardware verification items beyond `v2.6.2`. Shipped milestones and release notes live in [Releases](releases.md).

## Incremental compilation expansion

CLI `--incremental` is wired to the packed content-hashed per-function cache in [`ssa_fragments.ddr`](../selfhost/backend/ssa_fragments.ddr) (with compiler binary identity, cross-module canonical symbol keys, `@embed_bytes`/statics hashing, parallel blob merging, and sound fallbacks — currently ~109 ms warm and ~126 ms on a single-function leaf edit across the ~169k-LOC self-host compiler), `--timings=json` emits structured v1 JSON phase timings, `--profile-compiler` emits single-line `dunder-compiler-profile-v1` JSON phase and top-20 per-function profiling reports, and `--fuzz-cov` provides 64 KiB SSA edge-coverage instrumentation (`cov=edge64k`) for `dunder-fuzz`. Remaining work:

1. Extend incremental fragment reuse to cover additional build configurations (custom link configs, parallel fragment emission, and library outputs) and benchmark a private leaf edit on a 100k-line corpus against the interactive latency target of **p95 ≤ 100 ms** end-to-end (including relinking and signing). [Incremental compilation](incremental.md) · [Measurement protocol](performance.md)

## Measure memory routines on physical x86-64

Run the zeroing, array-memory, and row-comparison workloads on physical Linux and Windows x86-64 hardware (rather than translated environments), covering row widths 95, 96, and 97 and comparing baseline SSE2 and AVX2 codegen. [Benchmark suite](../benchmarks/README.md)

## Windows platform hardening

Native Windows host verification of the cross-compiled `x86_64-windows` compiler (deterministic single-/multi-job self-builds, Unicode/spaces CLI & LSP & Win64 callback checks, in-use binary upgrade, console-mode restoration, and local-calendar DST/FILETIME tests) is complete, and Win64 multithreaded `task scope` code generation (`CreateThread` / `WaitForSingleObject` / `CloseHandle` / `GetCurrentThreadId`) is implemented. Remaining work:

1. Define and verify a contract for **Windows private-file ACLs/DACLs** (tested under a second user account) and investigate what guarantees a **durable directory rename** can provide across a reboot. [File permissions and sync](sys.md)
2. Execute the multithreaded `task scope` runtime suite on a native Windows host (beyond PE32+ codegen verification).

## Measure deadlines across system sleep

Measure wall-clock time, `Deadline`, and `Raw` across the same system sleep interval and document the operating system and measured time spent asleep. [Clock contract](standard.md)
