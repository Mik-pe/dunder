# Next Steps for Dunder

This document tracks open, unimplemented engineering work and hardware verification items beyond `v2.7.3`. Shipped milestones and release notes live in [Releases](releases.md).

## Path to 1M LOC/s clean builds (complementary codegen + compile time)

Dunder targets **1,000,000 non-blank source lines per second (1M LOC/s)** on clean optimized builds alongside C/C++-class runtime performance (**≤ 1.10× geomean, ≤ 1.25× max** vs Clang `-O3` with safety checks enabled). On Apple M5 (`--jobs 10`), clean self-builds of `selfhost/main.ddr` (~203k non-blank LOC across 136 modules) currently run in **~274 ms** (~740k non-blank LOC/s, 789 MB peak RSS), leaving ~70 ms of wall-clock headroom to reach 1M LOC/s without trading away optimization or codegen quality. Highest-leverage next steps:

1. **Persistent worker thread pool for `task scope`**: Replace per-scope OS thread spawn/teardown (currently 8 compiler scopes × 9 fresh pthreads = 72 thread create/join round-trips per clean self-build) with a reusable worker pool across `task scope`s — eliminating kernel thread churn while accelerating every multithreaded Dunder program.
2. **x86-64 runtime allocator parity (`x86_isel.ddr`)**: Port the ARM64 exact `pow2 + 16B` size classes, `ThreadArena` worker-arena recycling, `__dunder_rt_alloc_uninit`, and zero-length `__dunder_rt_arr_grow` skip to [`x86_isel.ddr`](../selfhost/backend/x86_isel.ddr) so Linux and Windows x86-64 binaries get the same peak-RSS reduction and allocation speedup.
3. **Fused CFG cleanup, faster dominance/preds, and compact regalloc liveness**: Cut repeated `remove_unreachable_blocks_scratch`, `compute_preds`, `doms_compute_rpo`, and `compute_compact_liveness_into` / `allocate_registers_into` overhead across [`ssa_opt.ddr`](../selfhost/ssa/ssa_opt.ddr) and the register allocator without weakening GVN, bounds-check elision, or allocation quality.
4. **Faster MIR analysis, SSA construction, and front-end commit**: Optimize `pass_mem2reg` (`rename_walk`), `mir_init` (`init_run_cyclic_pass`), `mir_borrowck`, serial `hir_lower` BFS commit, and `StringInterner::intern_bytes` / lexer `scan_into` to close the remaining wall-clock gap to 1M LOC/s.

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
