# Fast Rebuilds and Agent Output

```sh
dunder check examples/functions.ddr --agent
dunder build examples/functions.ddr --incremental --timings
dunder check examples/functions.ddr --agent --timings=json
dunder test --affected
```

## Reading check results as JSON

`dunder check --unused-functions` warns with `W1003` for private top-level
functions that have no references in the package. Public functions, methods,
and functions with attributes are excluded. A reference in a test or as a
function value also counts.

`check --agent` (as well as `build --agent`) writes one JSON object per line to
stdout. A successful check reports the name and type of parameters and local
bindings, followed by a record with `kind: "ok"` and the module count. Warnings
are emitted as records with `kind: "warning"`. A source error produces a record
with `kind: "error"`, error code, path, message, and span (plus optional
`note`, `note_path`, `note_start`, and `note_end` fields), followed by
`kind: "failed"` with module, error, and warning counts and exit code 1. `start`
and `end` are zero-based UTF-8 byte offsets in the specified file. The end
position is exclusive. `--target wasm32` or `wasm32-wasi` selects Wasm's
pointer width during type checking as well.

## Rebuilding a project and reusing check/run/test

Regular `dunder build` from a project, `dunder run` (regardless of arguments
after `--`), `dunder test` (regardless of `-f`/`--filter`, `--jobs`,
`--timeout-ms`, or `--isolate`), and `dunder check` reuse previous results when
the compiler identity, compile-affecting build arguments, resolved sources,
embedded resources, and any resolved local shared libraries are identical. The
compiler identity uses the Mach-O `LC_UUID` on macOS, the ELF `NT_GNU_BUILD_ID`
note on Linux (avoiding hashing the multi-megabyte compiler binary), or a
SHA-256 fallback. On lookup,
[`build_receipt.ddr`](../selfhost/driver/build_receipt.ddr) checks the SHA-256
of source inputs and embedded files, validates resolved local shared libraries
(`-L`/`--link`/`[native].lib_dirs`, including staged copies) in O(1) via their
size and embedded build ID (`kind == 5` stamps: Mach-O `LC_UUID`, ELF
`NT_GNU_BUILD_ID`, PE `TimeDateStamp` + `CheckSum`, falling back to full-file
SHA-256 when absent), and verifies the published output binary. A modified or
deleted binary or native library triggers a rebuild. Successful builds and runs
save a receipt in the user's cache directory under `dunder/builds`, successful
`check` runs save a receipt under `dunder/checks`, and `dunder test` caches its
compiled `suite` binary and test group list under `dunder/tests` (skipping the
receipt when `--affected` or an existing `.affected/` directory is active). On
POSIX hosts, `dunder test` executes groups across a persistent worker pool
(respawning workers on traps or timeouts); pass `--isolate` to force a separate
OS process per `@test`. On a cache hit for `build` or `check`, any warnings are
printed again.

Builds with `--timings`, `--agent`, `--debug`, `--app`, `--runtime-profile`, or
`--incremental` (as well as `build` with an explicit source file) run the full
pipeline. `dunder check` skips the receipt when `--timings`, `--agent`, or
`--profile-compiler` is passed.

## Reusing machine code

The module [`ssa_fragments.ddr`](../selfhost/backend/ssa_fragments.ddr)
implements a content-hashed per-function fragment cache via `ssa_driver`'s
`cache_dir` API (stored as `.frag` files under `.dunder-ssa-cache`). The key in
`ssa_fragments.ddr` covers `"dunder-ssa-frag-v1"`, `FRAGMENT_VERSION`, the
target, optimization mode (`run_opt`), entry flag, the function's canonical HIR,
referenced types, direct call signatures, and constants (though not the identity
of the compiler binary). Restored fragments contain pre-generated
`ObjectModule` parts with rodata, imports, and debug info that do not go
through the SSA optimizer or ISel a second time.

In the current CLI driver (`selfhost/driver/driver.ddr`), an empty `cache_dir`
(`""`) is still passed to `ssa_driver.native_options`, so `--incremental` skips
the project receipt in `dunder/builds` and performs a full build instead of
enabling the per-function fragment cache.

## Measuring build pipeline phases

`--timings` writes a summary line in text format to stdout for `check`
(`check-v2 timings: load=... parse=... lower=... mono=... mir2=... total=...`)
and for `build` or `install`
(`build-v2 timings: load=... parse=... lower=... mono=... mir2=... emit=... image=... total=...`),
including counts of types, functions, and lowered bodies. The flag produces no
timing output for `run` or `test` and does not report reuse counts.

The `--timings=json` and `--profile-compiler` flags are not yet wired into the
CLI driver: `--timings=json` suppresses the text output without producing a
JSON timing report, and `--profile-compiler` only forces single-threaded
compilation (`--jobs 1`) together with `--timings` (without `compiler_detail`
or `slowest_mir_functions`, which belonged to the older interface in
`timings.ddr` and `compiler_profile.ddr`).

`--mir=off` disables the SSA optimization passes (`ssa_opts.run_opt = false`),
while `--mir-opt=off` only affects the receipt policy for `test --affected`.
`-g` / `--debug` also disables SSA optimization and forces `--jobs 1`.

### Counting allocations in the built program

```sh
dunder build examples/hello.ddr --runtime-profile -o build/profiled-hello
./build/profiled-hello
```

After a normal return from `main`, the program writes a `runtime_profile` v1
JSON record to stderr. It counts completed allocations, requested and
size-classed payload bytes, new and reused blocks, retain/release calls, array
clones, string slices, struct construction, struct clones, and copied bytes.
Integer counters are modulo 2^64. Retain/release also counts null calls and
immortal strings. These traffic metrics do not measure live memory or peak
memory. The report formatter allocates nothing, and its pool initialization is
not counted as a regular allocation. Normal stdout and the program's exit
status are preserved, even if stderr is closed. Traps and explicit process
exits produce no final report.

The flag is supported for the three POSIX native targets (`arm64-macos`,
`arm64-linux`, `x86_64-linux`), not for `x86_64-windows` or WebAssembly.
`check` does not accept the flag, and the compiler rejects programs whose
compiled function bodies contain `task scope`. `test --affected` distinguishes
profiled and regular builds. Measure allocation counts and compiler phase
timings in separate runs: the clock's own temporary values would otherwise be
included in the allocation traffic.
[Standalone dogfood cases](../benchmarks/dogfood/README.md) provides a tool for
validated allocation attribution and a separate regular timing series.

## Running affected tests

`test --affected` runs all groups on the first invocation. Thereafter, it
reuses passing results for groups whose transitively reachable function bodies
and type context match. Dependencies also include function values, comparison
methods, `for`-loop `next`, `Display.str` when printing, and resource cleanup
methods. If multiple types share a method name, a change may rerun additional
tests. A changed timeout or scalar optimization mode triggers a rerun. Tests
with reachable system calls, raw pointers, or external calls run every time
because the outside environment may have changed. Failing groups require a new
passing run. Regular `dunder test` always runs the entire suite.

Result receipts are saved under `.affected/` in the chosen test output
directory (`-o`). The summary reports how many groups were skipped and how many
passed or failed.
