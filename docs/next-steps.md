# Next Steps for Dunder

This document tracks open, unimplemented engineering work and hardware verification items beyond `v2.8.0`. Shipped milestones and release notes live in [Releases](releases.md).

## Path to 1M LOC/s clean builds (complementary codegen + compile time)

Dunder targets **1,000,000 non-blank source lines per second (1M LOC/s)** on clean optimized builds alongside C/C++-class runtime performance (**≤ 1.10× geomean, ≤ 1.25× max** vs Clang `-O3` with safety checks enabled). `v2.7.3`–`v2.7.4` and follow-up work shipped exact `pow2 + 16B` slab classes and `ThreadArena` recycling across ARM64 & x86-64, persistent `task scope` worker thread pools across ARM64 & x86-64 (Linux pthread + Win64 `SRWLOCK`/`CONDITION_VARIABLE`), table-driven lexing + `extend_range` interning, parallel HIR arena remapping, per-worker `MirBody`/`Builder` reuse with wave-parallel lazy `mir_escape`, zero-churn `ArmBuf`/`FnCodegen` + `memcpy` code emission, and tighter MIR/SSA/regalloc hot loops — cutting clean parallel self-builds by another **~671M instructions (−3.0%)**, **−254 MB peak RSS (−26.4%, 962 MB → 708 MB)**, and **−14.9k page reclaims**, reaching **~289 ms** (~588k LOC/s on 10-core Apple Silicon) without weakening optimization or codegen quality. Remaining high-leverage steps toward 1M LOC/s:

1. **Deeper parallelization & front-end/driver serial cuts**: Cut the remaining ~60 ms of serial wall time across `load` (`predisc` + derives/validate), `hir_lower` (`resolve` + BFS), `hir_mono`, `ssa_expand`, and `inl_ph1` without sacrificing deterministic diagnostics or module-load order.
2. **Algorithmic MIR/SSA/ISel work reduction**: Reduce total CPU work across `ssa_opt` (~548 ms single-job: `pass_mem2reg`, `gvn`, `pass_cfg_dce`, `simplify_cfg_before_dom`, `pass_check_elision`), `isel`/`regalloc` (~248 ms), `mir2_check` (~235 ms), and `ssa_lower` (~88 ms) to push clean parallel self-builds below 200 ms without weakening optimization or codegen quality.

## Incremental compilation expansion

CLI `--incremental` is wired to the packed content-hashed per-function cache in [`ssa_fragments.ddr`](../selfhost/backend/ssa_fragments.ddr) (with compiler binary identity, cross-module canonical symbol keys, `@embed_bytes`/statics hashing, parallel blob merging, and sound fallbacks — currently ~109 ms warm and ~126 ms on a single-function leaf edit across the ~169k-LOC self-host compiler), `--timings=json` emits structured v1 JSON phase timings, `--profile-compiler` emits single-line `dunder-compiler-profile-v1` JSON phase and top-20 per-function profiling reports, `--time-passes` prints lock-free per-pass SSA optimizer timings and stragglers, and `--fuzz-cov` provides 64 KiB SSA edge-coverage instrumentation (`cov=edge64k`) for `dunder-fuzz`. Remaining work:

1. Extend incremental fragment reuse to cover additional build configurations (custom link configs, parallel fragment emission, and library outputs) and benchmark a private leaf edit on a 100k-line corpus against the interactive latency target of **p95 ≤ 100 ms** end-to-end (including relinking and signing). [Incremental compilation](incremental.md) · [Measurement protocol](performance.md)

## Measure memory routines on physical x86-64

Run the zeroing, array-memory, and row-comparison workloads on physical Linux and Windows x86-64 hardware (rather than translated environments), covering row widths 95, 96, and 97 and comparing baseline SSE2 and AVX2 codegen. [Benchmark suite](../benchmarks/README.md)

## Windows platform hardening

Native Windows host verification of the cross-compiled `x86_64-windows` compiler (deterministic single-/multi-job self-builds, Unicode/spaces CLI & LSP & Win64 callback checks, in-use binary upgrade, console-mode restoration, and local-calendar DST/FILETIME tests) is complete, and Win64 multithreaded `task scope` persistent worker-pool code generation (`CreateThread` + `SRWLOCK` / `CONDITION_VARIABLE`) is implemented. Remaining work:

1. Define and verify a contract for **Windows private-file ACLs/DACLs** (tested under a second user account) and investigate what guarantees a **durable directory rename** can provide across a reboot. [File permissions and sync](sys.md)
2. Execute the multithreaded `task scope` runtime suite on a native Windows host (beyond PE32+ codegen verification).

## Measure deadlines across system sleep

Measure wall-clock time, `Deadline`, and `Raw` across the same system sleep interval and document the operating system and measured time spent asleep. [Clock contract](standard.md)

## C-library and codegen findings (`dunder-libc`, Dunder 2.8.0)

Building and benchmarking the public [`dunder-libc`](https://github.com/Mik-pe/dunder-libc) library on Dunder `2.8.0` surfaced concrete compiler, runtime, and language gaps:

1. **Elide `@export` arena-register prologue/epilogue for `@no_alloc` leaf functions**: `_dlibc_sqrt` (`x.sqrt()`) currently emits `stp x29, x30`, `sub sp, #0x20`, save/zero/restore `x19–x21`, `fsqrt d16, d0`, `fmov d0, d16`, a redundant `b .+4`, `ldp`, and `ret` — running in `1.69 ns` vs `0.50 ns` inline `fsqrt` on Apple M5 (3.4× slower purely from call + frame + arena-register save/zero/restore). Also eliminate the redundant `d16 → d0` move and fallthrough `b .+4` branch.
2. **Avoid unconditional `calloc`/`free` imports in `--staticlib`/`--dylib` when no heap allocation is reachable**: `arm64_isel.ddr` and `x86_isel.ddr` unconditionally emit host `calloc`/`free` imports in library mode, blocking collision-free replacement or freestanding C libraries in unprefixed mode (`--std`).
3. **Fix ARM64 Dunder-to-Dunder calls to `extern "C"` functions returning 16-byte `{f64, f64}` structs**: C callers receive the right value, whereas internal Dunder callers corrupt the return value on ARM64.
4. **Mark non-allocating `stdlib/sys.ddr` intrinsics as `@no_alloc`**: Annotate `linux_syscall`, `envp`, `atomic_*`, `fp_*`, and memory primitives (`memory_copy`/`memory_zero`) as `@no_alloc` so `@no_alloc` libraries and custom allocators do not have to drop `@no_alloc` at OS, atomic, or `fenv` boundaries.
5. **Pure-Dunder libc gaps (currently requiring thin `.c`/`.S` shims)**: C variadic function definitions and `va_list` (`printf`/`scanf`/`open`/`fcntl`), `thread_local` storage (`errno`/`strtok`/`localtime`), `u128`/`i128` (double-double, `fma`, and decimal float formatting), `setjmp`/`longjmp` (or inline asm), and SIMD/vectorization intrinsics for memory and string loops (`memcpy`/`memmove`/`memset`/`memcmp`/`strlen` hit 23–36 GB/s scalar/8-byte SWAR vs 53–141 GB/s NEON on Apple M5).
