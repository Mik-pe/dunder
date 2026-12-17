<p align="center">
  <img src="docs/banner.jpg" alt="Dunder — storm troll mascot with golden lightning crest and DUNDER wordmark" width="100%">
</p>

<p align="center">
  <a href="#install--quickstart">Install</a> ·
  <a href="#documentation">Docs</a> ·
  <a href=".agents/skills/dunder/SKILL.md">Skill for AI Agents</a> ·
  <a href="docs/releases.md">Releases</a> ·
  <a href="docs/fuzzing.md">Fuzzing</a>
</p>

Dunder (`.ddr`) is a statically typed, memory-safe, data-oriented systems and application language with a self-hosted native compiler and zero-toolchain linking across 10 targets. It has no garbage collector and no OOP vtables by design — favoring flat data layout, tagged enums, explicit ownership, and direct native codegen.

```dunder
import std.alloc.{ Id, Pool }

struct Transform { x: i32, y: i32 }
struct Body { using pos: Transform, vx: i32, vy: i32 }
@derive(Eq) enum Step { Moved(i32), Idle }

fn tick(pool: &mut Pool<Body>, id: Id<Body>) -> Step {
    if .Some(b) := pool.get_mut(id) {
        b.x += b.vx; b.y += b.vy
        return .Moved(b.x + b.y)
    }
    .Idle
}

@test fn advances_body() {
    mut pool := Pool<Body>::new()
    id := pool.insert(Body { pos: Transform { x: 1, y: 2 }, vx: 3, vy: 4 })
    assert(tick(&mut pool, id) == .Moved(10))
}

fn main() {
    mut pool := Pool<Body>::new()
    id := pool.insert(Body { pos: Transform { x: 1, y: 2 }, vx: 3, vy: 4 })
    if .Moved(sum) := tick(&mut pool, id) { print(f"moved -> {sum}") }
}
```

## Highlights

- **Fast self-hosted native compiler**: fast parallel native builds (~590–640k LOC/s on 10-core Apple Silicon), 3-stage byte-identical self-bootstrap in ~2.4s, packed incremental fragment caching (~109ms warm), DWARF debug info (`-g`), and zero-toolchain emission of native executables, dead-strippable static/dynamic libraries (`.a`/`.lib`, `.dylib`/`.so`/`.dll`), and signed macOS/iOS `.app` bundles — including fast local shared-library linking (`-L`, `--link`, `[native]`) across Mach-O, ELF64, and PE32+.
- **Memory safety without GC or vtables**: ownership and NLL borrow checking, `@resource(dispose)` RAII, `Box<T>`, borrowing structs (`&mut` fields), explicit `unsafe` blocks, overflow-checked integer arithmetic, and symbolized zero-allocation trap backtraces.
- **Data-oriented by design**: `using` flat struct composition, SoA `alloc.Pool<T>`/`Id<T>`, `std.sparse` (`SparseSet`/`BitSet`), `Arena`, lexical `region` scratch buffers, `@no_alloc`, register-resident `@repr(simd)` / `std.simd` (128-bit NEON `Q`-register allocation & SSE) plus general integer/SLP auto-vectorization, tagged `enum`s with `.discriminant()`, `if`/`while` pattern bindings, `?` with `From<T>`, `@cfg(...)`, and `pub import` re-exports.
- **Built-in tooling & agent workflow**: bundled skill (`dunder skill` / `dunder --skill`, `--check`, `--write`), structured `dunder check --agent` diagnostics, `dunder explain <CODE>`, `dunder test --all`, `[workspace]` and `[bins]` (`--bin`, `--list-bins`) manifests, versioned package registries (`dunder add`/`pack`/`publish`/`store serve`), `dunder fmt`, `dunder lsp`, coverage-guided `dunder fuzz` (`--fuzz-cov` 64 KiB SSA edge coverage & `diff-wasm`), `--verify-ssa`, `--profile-compiler`, and reachability-scoped `capability` & `native_libs` grants.

## Install & Quickstart

Install the latest release on ARM64/macOS, ARM64/Linux, or x86-64/Linux (the standard library and AI agent skill are bundled in the binary):

```sh
curl -fsSLo install-dunder.sh https://raw.githubusercontent.com/Mik-pe/dunder/main/tools/install.sh && sh install-dunder.sh --release
export PATH="${DUNDER_HOME:-$HOME/.dunder}/bin:$PATH"
dunder init demo && cd demo
dunder test
dunder run
```

`dunder init demo` creates `src/main.ddr` and `tests/suite.ddr`. Run `dunder run file.ddr` to build and execute a single file, `dunder build file.ddr -o app` to produce a standalone binary, `dunder install` to install a binary (`--bin`) or example (`--example`), `dunder add` / `pack` / `publish` / `store serve` to manage versioned packages, `dunder clean` to clear build outputs, and `dunder upgrade` to update the compiler.

- **AI agents**: run `dunder skill` (or `dunder --skill`, plus `<topic>` / `--list` / `--all`) to read the language guide directly from the compiler, `dunder skill --write` inside a project to materialize [`.agents/skills/dunder/`](.agents/skills/dunder/SKILL.md), and `dunder skill --check` to verify it matches the installed compiler.
- **Windows x86-64**: a cross-built `.exe` and SHA-256 checksum are published with each release, and `install.sh --release` works in Git Bash. [Windows x86-64 installation](docs/releases.md#windows-x86-64) · [All release notes](docs/releases.md#installing-a-compiler)

## Targets

Every installed compiler can cross-compile to all 10 targets via `--target <name>` with no external linker or SDK required:

| Target | Output format | Runtime environment |
| --- | --- | --- |
| `arm64-macos` | Mach-O (ad hoc signed) | macOS on Apple Silicon |
| `arm64-linux` | ELF64 (AArch64) | Linux on ARM64 |
| `x86_64-linux` | ELF64 (x86-64, SSE2) | Linux on x86-64 |
| `x86_64-windows` | PE32+ (Win64) | Windows on x86-64 |
| `arm64-ios` | Mach-O (iOS platform) | iPhone & iPad (iOS 17+) |
| `arm64-ios-simulator` | Mach-O (simulator) | iOS Simulator on Apple Silicon |
| `arm64-android` | ELF64 (AArch64 `.so`/`.a`) | Android `arm64-v8a` (Bionic) |
| `wasm32` | WebAssembly module | Browser or standalone Wasm host |
| `wasm32-wasi` | WebAssembly (WASIp1) | WASI host (`wasi_snapshot_preview1`) |
| `esp32` | ESP32 ROM image (`.bin`) | Bare-metal Xtensa LX6 (`call0` ABI) |

See [Target platforms and runtimes](docs/targets.md) and [App bundles for macOS and iOS](docs/app-bundles.md) for `--staticlib`, `--dylib`, and `--app` packaging.

## CLI & Tooling

```sh
dunder check src/main.ddr --agent          # fast type & borrow checking with JSON diagnostics
dunder explain E4003                       # error explanation and minimal fix example
dunder skill --check                       # verify local .agents/skills/dunder/ is up to date
dunder test --all                          # discover and run all @test files recursively
dunder test --workspace                    # run tests across every workspace member
dunder build src/main.ddr --target x86_64-linux -o build/app-linux
dunder fmt src/                            # canonical code formatter
dunder lsp                                 # built-in Language Server Protocol server
```

For zsh Tab completion (including runnable examples via `dunder run --example`), add `eval "$(dunder shim zsh)"` to `~/.zshrc`. See [Diagnostics](docs/diagnostics.md), [Dependencies & workspaces](docs/dependencies.md), and [Fuzzing](docs/fuzzing.md) (`--fuzz-cov`, `diff`, `diff-wasm`).

## Build from Source

Offline bootstrap seeds are included for ARM64/macOS, ARM64/Linux, and x86-64/Linux. From the repository root:

```sh
dunder_bin="$(./tools/bootstrap.sh)"
"$dunder_bin" --list-examples
"$dunder_bin" run --example hello
"$dunder_bin" test
```

- `./tools/dev.sh` runs an incremental rebuild and core tests.
- `./tools/verify-selfhost.sh` bootstraps from the seed and runs the full Dunder-written verification suite.
- `./tools/install.sh` installs the self-built compiler into `${DUNDER_HOME:-$HOME/.dunder}/bin`.

## Documentation

- **Language & memory**: [Syntax](docs/syntax.md) · [Memory model](docs/memory.md) · [Enums](docs/enums.md) · [Generics](docs/generics-design.md) · [Floating point](docs/floating.md) · [C FFI](docs/ffi.md) · [Tasks & sync](docs/tasks.md) · [Examples](examples/)
- **Standard library & packages**: [Standard library](docs/standard.md) ([API levels](docs/standard.md#choosing-an-api-level)) · [System (`std.sys`)](docs/sys.md) · [TOML](docs/toml.md) · [Crypto](docs/crypto.md) · [Packages](packages/) ([SQLite](docs/sqlite.md), [HTTP](docs/http.md), [CLI](packages/cli/), [Log](packages/log/), [Zlib](packages/zlib/))
- **Workflow & builds**: [Manifests & workspaces](docs/dependencies.md) ([running & installing](docs/dependencies.md#running-installing-and-testing), [examples](docs/dependencies.md#runnable-examples)) · [Releases](docs/releases.md) · [Diagnostics](docs/diagnostics.md) · [Targets](docs/targets.md) · [App bundles](docs/app-bundles.md) · [Fuzzing](docs/fuzzing.md)
- **Compiler internals**: [Compiler guide](selfhost/README.md) ([verification](selfhost/README.md#verification)) · [Architecture](docs/architecture.md) · [Incremental builds](docs/incremental.md) · [Optimization](docs/optimization.md) · [Performance](docs/performance.md) · [Bootstrap seed](bootstrap/README.md) · [Next steps](docs/next-steps.md)
