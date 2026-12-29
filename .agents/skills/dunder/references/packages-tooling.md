# Dunder Manifest, Packages, CLI & Diagnostics Reference (2.9.1)

## Project manifest (`dunder.toml`)

```toml
name = "myapp"
version = "0.1.0"
dunder = "2.9"                  # optional minimum compiler version (>= 2.7.0)
kind = "bin"                    # "bin" (default) | "staticlib" | "dylib"
root = "src/main.ddr"           # optional when [bins] is non-empty
default_bin = "myapp"           # default binary for bare `dunder run` / `install`
test_root = "tests/suite.ddr"

[registries]
default = "https://registry.example.test"
company = { index = "https://packages.company.test/dunder" }

[dependencies]
utils = { path = "../utils", capabilities = ["filesystem"] }
json  = "^1.2"
pkg   = { version = "^0.4", registry = "company", package = "@org/pkg", capabilities = ["network"] }
netkit = { git = "https://github.com/your-team/dunder-netkit.git", tag = "v2.9.1", subdir = "packages/net", capabilities = ["network"] }

[bins]
myapp = "src/main.ddr"          # `dunder run --bin myapp -- arg1 arg2`
worker = "src/worker.ddr"

[examples]
demo = "examples/demo.ddr"      # `dunder run --example demo -- arg1 arg2`

[native]
lib_dirs = ["libs"]             # local shared-library search dirs (compile-time verify + auto-stage)
rpath = ["$ORIGIN/../lib"]
stage = true                    # default true; set false or override per lib in [native.libs.<key>]

[target.x86_64-linux.native]
libc = "glibc"                  # "glibc" | "musl" | "bionic" (CLI `--libc` uses `gnu` | `musl` | `bionic`)

[target.arm64-macos.native.libs.vulkan]
path = "@rpath/libMoltenVK.dylib"
stage = true

[app]
subsystem = "console"           # "console" | "gui" (Windows)
bundle_id = "org.example.myapp" # macOS / iOS `--app`
entitlements = "macos/entitlements.plist"
frameworks = ["vendor/Foo.framework"]

[workspace]
members = ["crates/*"]          # multi-package workspace: shared dunder.lock & build/ cache; use --workspace or -p <name>
```

- Registry dependencies support SemVer 2.0 requirements (`^`, `~`, `=`, `>`, `>=`, `<`, `<=`, `*`/`1.*`/`1.2.*`, comma-separated comparators; bare `"1.2"` defaults to `^`). String shorthands without `/` or `\` that look like version requirements (`*` or starting with digit/`^`/`~`/`=`/`<`/`>`) resolve via `[registries]`, while paths like `"../utils"` stay `path` deps; use `package = "@org/pkg"` for scoped or hyphenated packages.
- `[registries]` accepts `https://`, `http://`, or `file://` URLs (`default` when `registry` is omitted) and is inherited by workspace members; global defaults and auth live in `$DUNDER_HOME/config.toml` and `credentials.toml`, overridable by `DUNDER_REGISTRY_DEFAULT`, `DUNDER_REGISTRIES_<NAME>_INDEX`, `DUNDER_REGISTRIES_<NAME>_TOKEN`, and `DUNDER_TOKEN`.
- Git dependencies accept at most one of `branch`, `tag`, or `rev` (plus optional `subdir`), pinned in `dunder.lock`. `dunder.lock` uses `version = 1` (`[[git]]`-only) or `version = 2` (`[[git]]` + `[[package]]`), preserving locked yanked versions, unifying compatible versions per major group, and letting distinct major versions coexist.
- Capabilities (`filesystem`, `network`, `process`, `stdio`, `unsafe`) and `native_libs` must be explicitly granted at every hop in the dependency graph, and are enforced **only for symbols reachable on the active target** (respecting `@cfg(...)` and `target_is(...)`).

## CLI commands & flags

- **Check**: `dunder check [file.ddr | --bin name | --example name] [--workspace | -p <pkg>] [--tests] [--unused-functions] [--agent] [--diagnostics-only] [--include-stdlib] [--timings[=json]] [--profile-compiler] [--target T] [-L|--lib-dir D] [--link P] [--offline] [--locked] [--jobs N]`
  - `--agent` emits NDJSON lines (`kind: "binding" | "error" | "warning" | "ok" | "failed"`), omitting `<stdlib/*>` bindings by default (`--include-stdlib` opts in; `--diagnostics-only` emits only diagnostics and status).
  - `--profile-compiler` emits single-line `dunder-compiler-profile-v1` JSON phase timings and top-20 per-function SSA timings/code sizes on stderr.
  - `--time-passes` emits a lock-free per-pass SSA optimizer breakdown (`time_ms`, `calls`, `changed`, instruction/block deltas, worst straggler function, and `dom_rebuild` stats) on stderr without altering generated code.
- **Test**:
  - `dunder test [file.ddr | --all [dir]] [--workspace | -p <pkg>] [-o dir] [-f|--filter <pat>] [--affected] [--isolate] [--incremental] [--verify-ssa] [--fuzz-cov] [--timeout-ms N] [-L|--lib-dir D] [--link P] [--no-stage] [--offline] [--locked] [--jobs N]`
  - `dunder build-tests [file.ddr] [--list | --group ID] [-o path] [--target T]`
- **Build & run**:
  - `dunder build [file.ddr | --bin name | --example name] [--workspace | -p <pkg>] [-o path] [--target T] [--kind bin|staticlib|dylib | --staticlib | --dylib] [-g|--debug] [--symbols] [--incremental] [--verify-ssa] [--mir=off|--mir=on] [--fuzz-cov] [--timings[=json]] [--profile-compiler] [--time-passes] [--runtime-profile] [--app] [--subsystem console|gui] [--libc gnu|musl|bionic] [--rpath P] [-L|--lib-dir D] [--link P] [--no-stage] [--agent] [--diagnostics-only]`
  - `dunder run [file.ddr | --bin name | --example name] [-p <pkg>] [options] [-- program-args...]`
  - `dunder install [file.ddr | --bin name | --example name] [--dir D | --prefix D] [-g|--debug] [--symbols] [--incremental] [-L|--lib-dir D] [--link P] [--no-stage] [--offline] [--locked]`
- **Project & tools**:
  - `dunder init [name] [--lib]`
  - `dunder fmt [--check | --stdout] [--workspace | -p <pkg>] [path...]`
  - `dunder clean [--all] [--workspace]`
  - `dunder update [--workspace | -p <pkg>] [--offline] [--locked]`
  - `dunder upgrade [--check] [--version tag] [--force]`
  - `dunder lsp [--stdio]`
  - `dunder shim zsh`
  - `dunder fuzz <list|run|repro|shrink>` (external `dunder-fuzz` extension; build with `--fuzz-cov` for 64 KiB SSA edge-coverage-guided fuzzing across `lexer`/`parser`/`fmt`/`frontend`/`ssa`/`borrowck`/`leak`/`concurrency`/`diff-x86`/`stdlib`/`diff`/`diff-wasm` with ddmin shrinking)
- **Packages & registries**:
  - `dunder add <pkg>[@<req>] [--registry <name>] [--as <alias>] [--cap <cap>]... [--native-lib <lib>]... [--offline] [--locked]`
  - `dunder pack [-o <path>]`
  - `dunder publish [--registry <name>] [--token <tok>] [--dry-run]`
  - `dunder yank <pkg>@<version> [--undo] [--registry <name>] [--token <tok>]`
  - `dunder login [--registry <name>] [--token <tok>]`
  - `dunder search [query] [--registry <name>]`
  - `dunder store init <dir> [--public-url <url>]` / `dunder store serve --dir <dir> [--addr <host:port>] [--token <tok>] [--public-url <url>] [--read-only]` (alias: `dunder registry`)
- **Discovery, skill & help**:
  - `dunder help [command]`
  - `dunder --version`
  - `dunder --list-targets` (`arm64-macos`, `arm64-linux`, `x86_64-linux`, `x86_64-windows`, `wasm32`, `wasm32-wasi`, `arm64-ios`, `arm64-ios-simulator`, `arm64-android`, `esp32`)
  - `dunder --list-bins`
  - `dunder --list-examples`
  - `dunder explain <CODE>` / `dunder explain --list`
  - `dunder skill [<topic>... | --list | --all | --check [dir] | --write [dir] | --help]` (alias: `dunder --skill ...`)

## Diagnostic codes (`dunder explain <CODE>`)

| Range | Area | Notable codes |
| --- | --- | --- |
| `E1xxx` | Lexer & syntax | `E1001` literal/f-string, `E1002` syntax (`let`/`var`/`func`), `E1003` depth > 128, `E1004` `capability`/attr/`pub impl`, `E1005` `break`/jump in `defer`, `E1099` invalid embedded UTF-8 |
| `E2xxx` | Modules & names | `E2001` import/cycle/`.ddr`, `E2002` unknown ident, `E2003` unknown type/member, `E2004` private item, `E2005` duplicate, `E2006` missing `main`/`opaque struct`/`__` |
| `E3xxx` | Types & patterns | `E3001` type mismatch/operator/`&mut` field, `E3002` missing return/field, `E3003` arity/index/range, `E3004` trait/`@derive`, `E3005` generics, `E3006` `match`, `E3007` const/cast, `E3099` `@resource` in `Fn` |
| `E4xxx` | Ownership & borrows | `E4001` use after move/`?` in `defer`, `E4002` mutate immutable/shared, `E4003` borrow conflict/return borrow, `E4004` `@resource`/`Copy`/`Sync` static, `E4005` region/ptr escape |
| `E5xxx` | Safety & effects | `E5001` missing `unsafe`, `E5002` missing `capability`/manifest grant, `E5003` FFI/`@repr(C)`/`native_libs`/missing native exports, `E5004` `task scope`/`Sendable`/`Sync`, `E5005` allocation in `@no_alloc` |
| `E9xxx` | Internal IR | `E9001` `mir_verify` ICE, `E9100` `ssa_lower` ICE, `E9101` `ssa_verify` ICE |
| `W1xxx` | Warnings | `W1001` unused local/param/pattern binding, `W1002` unused import (exempt for `@test` imports in test mode), `W1003` unused private fn (`--unused-functions`), `W1004` unreachable code, `W1005` unused `mut`, `W1006` discarded `Result`/`Option`/`@resource`, `W1007` reserved (unused module `capability`, not yet emitted), `W1008` suspicious op (self-assign / non-float self-compare), `W1009` redundant `Arc<...>` around already-refcounted `std.sync` handle, `W1010` deprecated untyped `ptr` / `ptr(...)` / `addr(...)` / `load_*` / `store_*` (prefer `*const T`/`*mut T`, `addr_of`/`addr_of_mut`, `.read()`/`.write()`) |

## Runtime trap exit codes (abort-only)

Native executable traps (`101`–`112`) print `trap <code>: <reason>` (plus `<file>:<line>:<col> in <fn>` under `-g`) and a zero-allocation symbolized frame-pointer backtrace to stderr (`wasm32-wasi` prints the reason line; `sys.exit(code)` remains silent):

| Exit code | Cause |
| --- | --- |
| `101` | Integer arithmetic overflow or out-of-range narrowing cast |
| `102` | Integer division or remainder by zero |
| `103` | Array/string index out of bounds, invalid slice range, or `.pop()` on empty array |
| `104` | Failed `assert(...)` or `@test` assertion |
| `105` | `.unwrap()` / `.expect()` on `.None` or `.Err` |
| `106` | String slice landed inside a multi-byte UTF-8 character, invalid rune, or `unreachable()` |
| `107` | Invalid float-to-integer conversion (NaN, Inf, or out of range) |
| `108` | Invalid closed enum discriminant |
| `109` | Out of memory / allocation failure |
| `112` | Runtime invariant violation (corrupted refcount / invalid task scope) |
