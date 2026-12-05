# Dunder ⚡

<p align="center">
  <img src="docs/dunder.jpg" width="320" alt="Dunder's logo with a stone troll and a golden lightning bolt">
</p>

Dunder is a statically typed language with the `.ddr` file extension. The compiler is
written in Dunder and builds programs for ARM64/macOS, ARM64/Linux, x86-64/Linux,
Windows x86-64, WebAssembly, WASI, iOS on device and simulator,
Android on ARM64, and ESP32 with Xtensa LX6.
The compiler links native executables and signs macOS binaries. On macOS and Linux,
builds can embed DWARF debug information with `-g`. The toolchain also includes
a formatter (`dunder fmt`) and a language server (`dunder lsp`).

Dunder **1.3.1** is available for ARM64/macOS, ARM64/Linux, x86-64/Linux, and
as a preview for x86-64/Windows. `1.3.1` boosts x86-64 performance
significantly (better register allocation without unnecessary spills around bit/SIMD intrinsics,
immediate folding, constant shifts, branchless `cmov`, out-of-line traps,
fast `Map<u32/u64>` lookup, and SSE2 `mem_copy`/`mem_zero`) and fixes
deep cloning on `Map::get()` for `[]T` as well as `u8`/`u16` rotation on ARM64.
In addition, the 1.3 series brings fast, safe block,
search, and endian operations in `std.bytes`, thread-safe `Once` primitives in
`std.sync` (`Once`, `OnceU64`, `OncePtr`, `OnceCell<T>`, `StaticOnce*`),
automatic `&mut` reborrowing, disjoint field borrows, `type` aliases for
`extern "C" fn` function pointers, `static`/`static mut` globals in `.bss`,
native bit and endian intrinsics with `@inline` support and safe
loop bounds-check elimination (BCE), as well as `dunder test --filter`,
clearer `assert` diagnostics, and `dunder build --symbols`.
[Installation and compatibility](docs/releases.md)

```dunder
@test {
    ("Ada") -> "Hello, Ada!"
}
fn greet(name: string) -> string {
    f"Hello, {name}!"
}

fn main() {
    print(greet("world"))
}
```

## Install and run

Agents writing Dunder can read the project's portable skill. Copy the directory to `.agents/skills/dunder/` in another project to give its agents the same syntax guide and runnable examples. [Dunder skill](.agents/skills/dunder/SKILL.md)

Install the latest stable compiler on ARM64/macOS, ARM64/Linux, or
x86-64/Linux. The standard library is bundled in the binary.

```sh
curl -fsSLo install-dunder.sh https://raw.githubusercontent.com/Mik-pe/dunder/main/tools/install.sh && sh install-dunder.sh --release
export PATH="${DUNDER_HOME:-$HOME/.dunder}/bin:$PATH"
dunder init demo && cd demo
dunder test
dunder run
```

`dunder init demo` creates the program `src/main.ddr` and a separate
test root in `tests/suite.ddr`. To try the greeting above, save it in
`src/main.ddr`. Run `dunder test src/main.ddr` to test `greet` and
`dunder run` to print `Hello, world!`.

`dunder run program.ddr` builds and runs a source file. With `dunder build program.ddr -o program`
you get an executable binary for distribution. `dunder install` installs a project or
example, `dunder clean` removes build artifacts, and `dunder upgrade` updates the compiler.
[Installation requirements and release selection](docs/releases.md#installing-a-compiler) · [Build, install, and clean commands](docs/dependencies.md#running-installing-and-testing)

For Windows x86-64, a separate `.exe` with a checksum is available. The release
is cross-built on macOS. Verification of the full compiler on Windows remains to be done.
[Download the Windows compiler](docs/releases.md#windows-x86-64)

## Build from source

The project's release is built from the seed on ARM64/macOS. The Mac compiler also
builds the Linux binaries, which run in Kiri. For offline builds, seeds are included
for ARM64/macOS, ARM64/Linux, and x86-64/Linux. Run from the repository root.

```sh
dunder_bin="$(./tools/bootstrap.sh)"
"$dunder_bin" --list-examples
"$dunder_bin" run --example hello
"$dunder_bin" test
```

`examples/hello.ddr` prints `42` and `true` on separate lines. Without file arguments,
`build` and `test` use the nearest `dunder.toml`. In this project, the
manifest specifies that program and `tests/suite.ddr` as the test root.
[Project manifest and dependencies](docs/dependencies.md)

`dunder run --example` lists the project's example names. To get Tab completion
suggestions in zsh, add `eval "$(dunder shim zsh)"` to `~/.zshrc`.
[Runnable examples and Tab completion](docs/dependencies.md#runnable-examples)

```sh
"$dunder_bin" check examples/modules/math.ddr
"$dunder_bin" build examples/hello.ddr --target x86_64-linux -o build/hello-linux
```

`check` performs fast type checking with multiple errors, warnings, and `--agent` diagnostics.
Run `dunder explain <CODE>` (e.g., `dunder explain E4003`) to get an explanation and code example for an error code. [Diagnostics guidelines and error codes](docs/diagnostics.md)
The same compiler can cross-compile for all targets. [Target platforms and runtimes](docs/targets.md)
`build --app` packages a program for macOS or iOS as a `.app`.
[App bundles for macOS](docs/app-bundles.md)

Run `./tools/install.sh` to install the self-built version in
`$DUNDER_HOME/bin` (default `~/.dunder/bin`).

## Language and libraries

- [Syntax](docs/syntax.md) describes functions, modules, traits, raw/multiline strings, `@embed_file`, `&str`, and tests. [Small runnable examples](examples/)
- [Memory model](docs/memory.md) describes ownership, moves, dynamic slabs, and bounded borrows (`&[]T`, `&str`).
- [Standard library](docs/standard.md) contains collections, streams, math, serialization, and OS access. [API levels](docs/standard.md#choosing-an-api-level) · [System library](docs/sys.md) · [TOML](docs/toml.md) · [Cryptography](docs/crypto.md)
- [Packages](packages/) provide [SQLite](docs/sqlite.md), [HTTP server and HTTP client](docs/http.md), [command-line parser](packages/cli/), [structured logging](packages/log/), and [zlib decoding](packages/zlib/) for applications.
- [C FFI](docs/ffi.md) describes external calls and data layout. [Parallel tasks and synchronization](docs/tasks.md)

Hundmat is Dunder's testbed. Tabell, the HTTP server, and the graphics examples for
Metal, Vulkan, and WebGPU let us test the language, compiler, and
standard library in real programs. [dunder-hundmat](https://github.com/Mik-pe/dunder-hundmat)

## Compiler development

`./tools/dev.sh` runs an incremental build and executes the core tests. Run
`./tools/verify-selfhost.sh` for a build from the seed and the compiler's standard
verification. The test tools are written in Dunder. [Test levels and system tools](selfhost/README.md#verification)

[Guide to the compiler code](selfhost/README.md) · [Architecture overview](docs/architecture.md) · [Bootstrapping from seed](bootstrap/README.md) · [Incremental compilation](docs/incremental.md) · [Development areas](docs/next-steps.md)
