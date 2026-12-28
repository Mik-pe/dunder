# Fuzzing Dunder

Dunder includes a native, 100% `.ddr` fuzzing suite in `tools/fuzz/` that builds to `dunder-fuzz` and is automatically discovered by `selfhost/driver/extensions.ddr` as `dunder fuzz`.

## Building and Quick Start

Build the compiler and the coverage-instrumented `dunder-fuzz` extension binary side by side:

```sh
./tools/bootstrap.sh
build/selfhost/arm64-macos/dunder build tools/fuzz/main.ddr --fuzz-cov -o build/selfhost/arm64-macos/dunder-fuzz
```

Pass `--fuzz-cov` (supported on `build`, `run`, `test`, `build-tests` for native ARM64 and x86-64 targets) to enable 64 KiB SSA edge-coverage instrumentation (`cov=edge64k`). Building `dunder-fuzz` without `--fuzz-cov` still works and falls back automatically to structural feature feedback (`cov=struct`).

Because `dunder` searches its own directory, `$DUNDER_HOME/bin`, and `$PATH` for `dunder-<name>` binaries, `dunder fuzz` is immediately available:

```sh
build/selfhost/arm64-macos/dunder fuzz list
build/selfhost/arm64-macos/dunder fuzz run --target all --iters 2000 --jobs 4 --shrink
```

## Architecture

### Process-Isolated Persistent Worker Pool

Dunder runtime traps (exit codes `101`–`112`: integer overflow, division by zero, out-of-bounds indexing, failed `assert`, `.unwrap()` failure, invalid UTF-8 slice boundary, float-to-int trap, closed enum trap, OOM/RC sentinels) abort the OS process rather than unwinding.

To achieve high throughput while surviving traps, signals, and exponential hangs, `dunder fuzz` runs a controller/worker architecture:

- **Controller (`runner.ddr`, `worker.ddr`)** manages `N` (`--jobs N`) persistent child processes (`dunder-fuzz --worker --target <name>`) over stdin/stdout pipes using a length-prefixed binary request protocol and magic-framed (`DFUZRESP`) responses.
- **Fast path**: target functions import compiler and standard library modules directly in memory, avoiding per-input fork/exec overhead.
- **Failure path**:
  - If a worker aborts with a trap (`101`–`112`), crashes with a signal, or returns an oracle failure, the controller already holds the exact in-flight input bytes, classifies the failure, deduplicates by `(target, signature)`, writes the reproducer + `.meta` file, respawns the worker, and continues.
  - Per-input timeouts (`--timeout-ms`) kill hung workers (catching `O(2^n)` parser, typechecker, or formatter blowups) and record a `timeout` artifact.
  - Workers are recycled periodically (`WORKER_RECYCLE_EXECS`) to keep long-running memory usage bounded.

### Generation, Mutation, Coverage Feedback, and Shrinking

- **64 KiB Edge-Coverage Instrumentation (`--fuzz-cov`)**:
  - Post-optimization SSA pass (`selfhost/ssa/ssa_fuzz_cov.ddr`) prepends a zero-allocation `SsaInstKind.FuzzCovEdge(cur_loc)` instruction at every reachable basic block entry (skipping `<ssa_runtime>` and `fuzz_cov_*` helpers) so optimizer decisions are unperturbed.
  - Native ARM64 and x86-64 backends reserve a 65,544-byte `.bss` region (`[+0..7]` = `prev_loc: u32`, `[+8..65543]` = `cov: [u8; 65536]`) and emit a 2-instruction per-block call into a leaf helper `__dunder_rt_fuzz_cov_edge(cur_loc)` updating `cov[(prev ^ cur) & 0xFFFF] += 1; prev = cur >> 1` without touching allocated registers.
  - Programs inspect and reset coverage via `sys.fuzz_cov_word(word_index: i32) -> u64` (safe bounds-checked 8-byte word read), `sys.fuzz_cov_ptr() -> *const u8`, `sys.fuzz_cov_len() -> i32`, and `sys.fuzz_cov_reset()` (returning `0` / null `*const u8` / no-op when built without `--fuzz-cov`).
  - Inside `tools/fuzz/worker.ddr`, each iteration resets the bitmap before `eval_target`, scans the 64 KiB map in 8,192 `u64` words via `sys.fuzz_cov_word` afterward (~5 µs, without `capability unsafe`), buckets AFL hit counts (`0..7`) against a worker-local 64 KiB `virgin_bits` table, and reports novel `(edge_idx << 3) | bucket` features alongside structural features. `runner.ddr` reports `cov=edge64k edges=<N>` vs `cov=struct`.
- **Deterministic PRNG (`prng.ddr`)**: SplitMix64 seeding + Xoshiro256++ generator (`--seed N` reproduces campaigns deterministically; omitting `--seed` draws OS entropy via `std.random`).
- **Auto-seed Corpus & Coverage Retention (`corpus.ddr`)**: loads built-in synthetic seeds plus `--corpus DIR` (or repo fixtures under `examples/` and `tests/fixtures/`). Inputs discovering unseen edge-coverage buckets or structural features are retained in the dynamic corpus.
- **Mutators (`mutate.ddr`)**: bit/byte flips, arithmetic deltas, slice delete/duplicate/swap, byte & line-level splicing, nested delimiter bursts, boundary integers/UTF-8 edge cases, and Dunder/stdlib token dictionaries.
- **Typed & Specialized Generators (`gen.ddr`, `gen_borrowck.ddr`, `gen_leak.ddr`, `gen_concurrency.ddr`, `gen_x86.ddr`)**: generate valid, self-contained, overflow-safe, deterministic Dunder programs (wrapping & saturating arithmetic across `i8`/`u8`/`i32`/`u32`/`i64`/`u64`, shifts/rotates/unsigned & signed div/rem, sign/zero-extension casts, `f32`/`f64` arithmetic/comparisons/`.min`/`.max`/`.clamp`/`-0.0`/float-to-int conversions, nested structs, large `sret` (>16B) return values, multi-variant enums with payloads, `match`, `&[]T`/`&mut [T]` slices and `split_at_mut`, loops with `break`/`continue`, recursion, generics, `const` generics, `needs_drop(T)`, generic `@repr(align(64))`, `region` POD struct slices, traits, closures, `Map`/`Set`, UTF-8 string operations, `Result`/`?` with `From` conversion, `Box<T>`, `std.mem.forget`, `@cfg(...)`, `pub import`, `std.alloc.{Pool, SecondaryMap, Arena, FrozenArena}`, `std.sparse.{SparseSet, BitSet}`, `std.deque.{Deque, RingBuf}`, `std.intern.StringInterner`, `std.sync`, `std.thread`, and zero-copy `task scope (shared ...)`) to reach deep MIR2/SSA/ISel passes, runtime concurrency/RC paths, and cross-backend differential execution.
- **ddmin Shrinker (`shrink.ddr`)**: minimizes failing inputs using the same process-isolated worker oracle in three stages:
  1. Line-based ddmin
  2. Balanced `{...}`, `(...)`, `[...]` block deletion and hollowing
  3. Byte/chunk ddmin

## Fuzz Targets and Oracles

| Target | Entrypoint | Oracles |
| --- | --- | --- |
| `lexer` | `selfhost/frontend/lexer.scan` | Zero traps, zero hangs, monotonic token spans within `[0, src.len]`, non-empty token stream when `ok` |
| `parser` | `selfhost/frontend/parser.parse_source` | Zero traps, zero hangs, zero `E9001`/`E9100`/`E9101` ICEs, item/stmt/expr/diagnostic span bounds in `[0, src.len]` |
| `fmt` | `selfhost/driver/fmt.format_source_str` | Zero traps, zero hangs, **idempotence** (`fmt(fmt(s)) == fmt(s)`), **parse preservation** (cleanly-parsing input still parses cleanly after formatting) |
| `frontend` | `modules.make_memory_workspace` -> `hir_lower` -> `hir_mono` -> `mir_check` | Zero traps, zero hangs, zero `E9001`/`E9100`/`E9101` ICEs across all stages |
| `ssa` | In-memory frontend -> `ssa_driver.compile_mir_program_ssa_detailed` (`verify_ssa = true`) across `arm64`, `x86_64` (Linux & Windows), `wasm32`, including ARM64 `unopt + --fuzz-cov` | Zero traps, zero hangs, zero ICEs, pre-opt and post-opt `ssa_verify` green, non-empty emitted binary image |
| `borrowck` | `gen_borrowck.ddr` -> in-memory frontend/MIR2 + host compile/run (`ACCEPT_RUN` vs `REJECT`) | Zero ICEs, sound rejection of all `REJECT` cases (`&mut [T]`/`split_at_mut` aliasing, `region` escapes, `task scope (shared ...)` mutation/move, `for` over borrowed slices), acceptance and clean trap/signal-free execution of all `ACCEPT_RUN` cases |
| `leak` | `gen_leak.ddr` -> in-process host `opt` + `unopt` with `--runtime-profile` & `--check-leaks` | Zero traps/ICEs, `allocation_count == release_calls` and zero leaked `@resource(dispose)` drops across `string` RC, `Option`/`Result<string>` unwrap, `FrozenArena` freeze/thaw, `SecondaryMap`, paged `SparseSet`, `StringInterner`, `Deque<string>`, and `std.sync` primitives |
| `concurrency` | `gen_concurrency.ddr` -> in-process host `opt` (×2) + `unopt` (`verify_ssa = true`) multi-threaded stress | Zero traps/UAF/races/hangs across `string` `rc == 1` vs cross-thread `.clone()`, `ClosureEnv` RC, `std.thread.spawn` `ThreadArena` recycling & cross-thread frees, unified `Arc`/`Published`, `RwLock`, `Barrier`, `WaitGroup`, inline `Atomic*Cell` + `MemOrder` + `CachePadded<T>`, `Arc`/`Published<FrozenArena<System>>` + `thaw()` + `Arc<StringInterner>`, zero-copy `task scope (shared ...)`, and `std.thread.{scope_slice, scope_mut_slice, par_for_slice, par_for_slice_mut}` |
| `diff-x86` | `gen_x86.ddr` -> fast in-process host/x86-64 `opt` vs `unopt` + `verify_ssa` + `-g` debug-info parity | Zero compiler traps/ICEs/timeouts, compile agreement, identical exit code, stdout, and stderr across optimized, unoptimized, and debug builds |
| `stdlib` | `std.{json,toml,bytes.utf8,parse,base64,wire,net,sha256,crypto,io,time,terminal,path,alloc,sparse,deque,intern,simd}`, `selfhost/backend/link_inspect.inspect_bytes` | Zero traps, zero hangs, `utf8.validate_range == utf8.decode.is_ok()`, `base64.decode(encode(x)) == x`, valid JSON when `toml.parse` succeeds, SHA/BLAKE2b streaming parity, AEAD round-trip + tamper rejection, `time` UTC round-trip, `path` zero-alloc view & `normalize` parity, plus differential state-machine oracles for paged `SparseSet`, `BitSet`, `Pool` + `SecondaryMap`, `Arena`/`FrozenArena`/`Bump`/`with_fixed_buf`, `StringInterner`, `Deque`/`RingBuf`, and all 7 `std.simd` slice ops |
| `diff` | Grammar-generated & mutated `.ddr` compiled via `$DUNDER build --mir=on` vs `--mir=off` | Zero compiler traps/ICEs/timeouts, compile success/failure agreement, identical exit code, signal, stdout, and stderr (on matching trap exits `101`–`112`, differing trap/backtrace stderr formatting is allowed) |
| `diff-wasm` | Grammar-generated & mutated `.ddr` compiled via host native (`--mir=on`) vs `--target wasm32-wasi --mir=on` and executed natively vs `node:wasi` | Zero compiler traps/ICEs/timeouts, valid WASM module (`WebAssembly.validate`), compile agreement (excluding mutated non-WASI OS/FFI imports), identical exit code (including traps `101`–`112`), identical stdout, and identical stderr on non-trap exits |

### Cross-Backend Differential Fuzzing (`diff-wasm`)

`diff-wasm` compares the host native backend (`arm64-macos`, `arm64-linux`, `x86_64-linux`, or `x86_64-windows`) against `wasm32-wasi` by running each compiled `.wasm` module under Node's built-in `node:wasi` (`WASI` preview1 with `returnOnExit: true`). Each worker writes a temporary `run_wasi.cjs` harness inside its per-worker temp directory (removed automatically on exit).

- **Prerequisite**: `node` with built-in `node:wasi` on `$PATH`. If unavailable, `dunder fuzz run --target all` skips `diff-wasm` cleanly and explicit `--target diff-wasm` reports a clear error.
- **`--target all` pacing**: when running `--target all`, `diff-wasm` runs with a modest iteration share (`max(20, iters / 20)`, or `25` by default when `--iters`/`--time` are omitted) so full campaigns stay fast; pass `--target diff-wasm --iters N` for dedicated cross-backend campaigns.
- **Trap-stderr tolerance**: on both `diff` and `diff-wasm`, when both executions trap with the exact same Dunder trap exit code (`101`–`112`), stdout and exit code must still match identically while differing trap diagnostic or backtrace formatting on stderr is permitted.

## CLI Reference

```sh
# List targets
dunder fuzz list

# Run a fuzzing campaign
dunder fuzz run --target <name|all> \
  [--iters N] \
  [--time SECS] \
  [--seed N] \
  [--jobs N] \
  [--corpus DIR] \
  [--out DIR] \
  [--timeout-ms MS] \   # default: 2000 (borrowck: 5000, diff-x86/leak: 8000, diff/concurrency: 12000, diff-wasm: 15000)
  [--shrink] \
  [--dunder PATH] \
  [--quiet]

# Reproduce a single saved input
dunder fuzz repro --target <name> <file> [--timeout-ms MS] [--dunder PATH]

# Minimize a failing input with ddmin
dunder fuzz shrink --target <name> <crash_file> [-o <minimized_file>] [--timeout-ms MS] [--dunder PATH]
```

### Crash Artifacts

Unique failures are written under `--out` (default `build/fuzz-crashes`, gitignored under `build/`):

```text
build/fuzz-crashes/
  <target>/
    <sha256-16>.ddr   # (or .bin for stdlib) failing / minimized input
    <sha256-16>.meta  # target, status, signature, seed, iter, exit_code, signal, detail, stderr
```

`dunder fuzz run` exits with code `0` if zero crashes are found, and `1` if one or more unique failures were discovered.

## Verification Test Suite

`tests/suites/test_fuzz.ddr` runs a fast, deterministic verification suite covering PRNG determinism, corpus deduplication and feature retention, mutators, grammar generation, `dunder fuzz list` extension dispatch, worker trap/timeout isolation, ddmin shrinking across both oracle failures and OS traps, and deterministic smoke-fuzz runs across all 12 targets (skipping `diff-wasm` gracefully when `node:wasi` is unavailable):

```sh
build/selfhost/arm64-macos/dunder run tests/suites/test_fuzz.ddr --mir=off --jobs 1 -- build/selfhost/arm64-macos/dunder
```
