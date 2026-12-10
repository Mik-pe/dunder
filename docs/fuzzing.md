# Fuzzing Dunder

Dunder includes a native, 100% `.ddr` fuzzing suite in `tools/fuzz/` that builds to `dunder-fuzz` and is automatically discovered by `selfhost/driver/extensions.ddr` as `dunder fuzz`.

## Building and Quick Start

Build the compiler and the `dunder-fuzz` extension binary side by side:

```sh
./tools/bootstrap.sh
build/selfhost/arm64-macos/dunder build tools/fuzz/main.ddr -o build/selfhost/arm64-macos/dunder-fuzz
```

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

- **Deterministic PRNG (`prng.ddr`)**: SplitMix64 seeding + Xoshiro256++ generator (`--seed N` reproduces campaigns deterministically; omitting `--seed` draws OS entropy via `std.random`).
- **Auto-seed Corpus & Structural Feedback (`corpus.ddr`)**: loads built-in synthetic seeds plus `--corpus DIR` (or repo fixtures under `examples/` and `tests/fixtures/`). Each worker returns structural feature hashes (token kind masks, AST/diagnostic code sets, compiler stages reached, parser success classes); inputs discovering unseen features are retained in the dynamic corpus.
- **Mutators (`mutate.ddr`)**: bit/byte flips, arithmetic deltas, slice delete/duplicate/swap, byte & line-level splicing, nested delimiter bursts, boundary integers/UTF-8 edge cases, and Dunder/stdlib token dictionaries.
- **Typed Grammar Generator (`gen.ddr`)**: generates valid, self-contained, overflow-safe Dunder programs (wrapping arithmetic, safe divisors/shifts, structs, enums, `match`, slices, loops, recursion, generics, traits, closures, `Result`/`?`) to reach deep MIR2/SSA/ISel passes and differential execution.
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
| `ssa` | In-memory frontend -> `ssa_driver.compile_mir_program_ssa_detailed` (`verify_ssa = true`) across `arm64`, `x86_64`, `wasm32` | Zero traps, zero hangs, zero ICEs, pre-opt and post-opt `ssa_verify` green, non-empty emitted binary image |
| `stdlib` | `std.{json,toml,bytes.utf8,parse,base64,wire,net}`, `packages/zlib.decompress`, `packages/http` (`parse_query`, `parse_form_urlencoded`, `percent_decode`, `form_decode`, `read_head`), `selfhost/backend/link_inspect.inspect_bytes` | Zero traps, zero hangs, `utf8.validate_range == utf8.decode.is_ok()`, `base64.decode(encode(x)) == x`, valid JSON output when `toml.parse` succeeds |
| `diff` | Grammar-generated & mutated `.ddr` compiled via `$DUNDER build --mir=on` vs `--mir=off` | Zero compiler traps/ICEs/timeouts, compile success/failure agreement, identical exit code, signal, stdout, and stderr |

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
  [--timeout-ms MS] \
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

`tests/suites/test_fuzz.ddr` runs a fast (<5s), deterministic verification suite covering PRNG determinism, corpus deduplication and feature retention, mutators, grammar generation, `dunder fuzz list` extension dispatch, worker trap/timeout isolation, ddmin shrinking across both oracle failures and OS traps, and deterministic smoke-fuzz runs across all 7 targets:

```sh
build/selfhost/arm64-macos/dunder run tests/suites/test_fuzz.ddr --mir=off --jobs 1 -- build/selfhost/arm64-macos/dunder
```
