# Target platforms and cross-compilation

Dunder normally selects the current machine's target. `--target` explicitly
chooses the format and ABI for the build, independent of the host's OS and
processor.

| Target | File format | Runtime environment |
| --- | --- | --- |
| `arm64-macos` | Mach-O with ad hoc signature | macOS on Apple Silicon |
| `arm64-ios` | Mach-O with iOS platform | iPhone and iPad with iOS 17 or later |
| `arm64-ios-simulator` | Mach-O with simulator platform | iOS Simulator on Apple Silicon, iOS 17 or later |
| `arm64-android` | ELF64, AArch64, shared or static library | Android with `arm64-v8a` and Bionic |
| `arm64-linux` | ELF64, AArch64 | Linux on ARM64 |
| `x86_64-linux` | ELF64, x86-64 | Linux on x86-64 (SSE2 baseline) |
| `wasm32` | WebAssembly module | Browser or standalone Wasm host with bulk memory operations |
| `wasm32-wasi` | WebAssembly module (WASIp1) | WASI host (`wasi_snapshot_preview1`: `fd_write`, `proc_exit`) |
| `x86_64-windows` | PE32+ | Windows on x86-64 with Win64 calling convention, Unicode paths, and system threads. The compiler is distributed as a cross-built `.exe`. |
| `esp32` | ESP32 ROM image (`0xE9`, `.bin`) | Bare-metal Xtensa LX6 (`call0` ABI) on ESP32 with its own DRAM heap and UART0 output |

```sh
dunder_bin="$(./tools/bootstrap.sh)"
"$dunder_bin" run examples/hello.ddr
"$dunder_bin" build examples/hello.ddr --target x86_64-linux
"$dunder_bin" build examples/hello.ddr --target arm64-linux
"$dunder_bin" build examples/hello.ddr --target arm64-macos
"$dunder_bin" build examples/hello.ddr --target wasm32
"$dunder_bin" build examples/hello.ddr --target wasm32-wasi
"$dunder_bin" build examples/hello.ddr --target x86_64-windows
"$dunder_bin" build examples/hello.ddr --target esp32
```

Output goes to `build/<target>/<name>` if `-o` is omitted. Wasm files get the
`.wasm` extension, Windows binaries `.exe`, and ESP32 images `.bin`. Library
builds (`--staticlib`, `--dylib`, `--kind staticlib|dylib`, or `kind` in
`dunder.toml`) write `lib<name>.a` / `<name>.lib` for static libraries and
`lib<name>.dylib` / `lib<name>.so` / `<name>.dll` for dynamic libraries. The
same rules apply to projects with `dunder.toml`. The target triples
`aarch64-apple-darwin`, `aarch64-unknown-linux-gnu`, `x86_64-unknown-linux-gnu`,
`wasm32-unknown-unknown`, `wasm32-wasip1`/`wasi`,
`x86_64-pc-windows-msvc`/`windows`, `xtensa-esp32`/`xtensa-esp32-none`,
`aarch64-apple-ios`, `aarch64-apple-ios-sim`, and `aarch64-linux-android` are
also accepted as aliases. Regular Linux binaries use direct syscalls. Programs
with reachable external calls use the system's dynamic loader and the libraries
the program declares.

On macOS, you can run the two newly built Linux programs in Kiri. Both should
print `42` and `true`, one line each.

```sh
kiri run --rm --platform linux/arm64 -v "$PWD/build/arm64-linux:/out:ro" arm64v8/debian:bookworm-slim /out/hello
kiri run --rm --platform linux/amd64 -v "$PWD/build/x86_64-linux:/out:ro" amd64/debian:bookworm-slim /out/hello
```

[Compiler verification](../selfhost/README.md#verification) uses the same split
to test the cross-built Linux compiler and its tools.

All ten targets are built into the same compiler. It writes machine code and
binary formats directly. Compilation requires no target packages, headers,
sysroot, external compilers, assemblers, or linkers, and executes no code from
the target platform.

`run` and `test` only execute programs for the host platform. Any other target
produces a clear error before emission or execution. Use `build` and transfer
the file to the target platform to run it there (or `dunder flash` for ESP32).
`check` requires no native backend, and `--list-targets` lists the supported
targets. The `-g` / `--debug` flag (supported for `build`, `run`, and `install`)
emits DWARF v4 debug information and symbol tables for macOS and Linux. For
fine-grained binary control, `--subsystem console|gui` (Windows),
`--rpath <path>` (Darwin/Linux), `--libc gnu|musl` (Linux), `-L` / `--lib-dir <dir>`,
`--link <path>`, and `--no-stage` (local shared-library verification and staging) are also
available. `dunder lsp` starts a JSON-RPC language server over standard streams.
x86-64/macOS is not yet an execution target.

Details for the Windows and WASI targets are verified in the
[WASI and Windows tests](../tests/suites/test_wasi_and_windows.ddr). On native
targets, the program heap grows dynamically with extra allocation pages (slabs)
beyond the initial mapping (with up to `1 GiB` per individual allocation), and
`sys.read_u8`/`read_u8_limit`/`read_text_limit` support up to `1 GiB`
(`1,073,741,823` bytes).

## Static and dynamic libraries

Every native target (`arm64-macos`, `arm64-ios`, `arm64-ios-simulator`,
`arm64-linux`, `x86_64-linux`, `arm64-android`, and `x86_64-windows`) can build
standalone C-ABI static and dynamic libraries directly without an external
compiler, assembler, archiver, or linker:

```sh
dunder build src/lib.ddr --staticlib                  # build/<target>/lib<name>.a (or <name>.lib)
dunder build src/lib.ddr --dylib                      # build/<target>/lib<name>.dylib|.so (or <name>.dll)
dunder build --target x86_64-linux --kind dylib       # cross-compile a Linux .so from macOS
dunder build --target x86_64-windows --kind dylib     # cross-compile a Windows .dll
```

You can also set a package's default artifact kind in `dunder.toml` with
`kind = "staticlib"` or `kind = "dylib"` (default `"bin"`). CLI flags
(`--kind <bin|staticlib|dylib>`, `--staticlib`, `--dylib`) override `kind` for
`dunder build`, while `dunder test` and `--example` always compile executables.

| Target | `--staticlib` | `--dylib` |
| --- | --- | --- |
| `arm64-macos`, `arm64-ios`, `arm64-ios-simulator` | `lib<name>.a` (BSD archive + Mach-O `MH_OBJECT`) | `lib<name>.dylib` (ad hoc-signed `MH_DYLIB`, `@rpath/lib<name>.dylib`) |
| `arm64-linux`, `x86_64-linux`, `arm64-android` | `lib<name>.a` (SysV archive + ELF64 `ET_REL`) | `lib<name>.so` (ELF64 `ET_DYN` with `DT_SONAME`) |
| `x86_64-windows` | `<name>.lib` (COFF archive + x86-64 `.obj`) | `<name>.dll` (PE32+ DLL with Export Directory, `.reloc`, `DllMain`) |

Library builds require at least one `@export("...") extern "C"` (or
`extern "system"`) function and do not require `main`. Only `@export` symbols
receive external linkage; all internal Dunder functions and runtime helpers
stay local/hidden, so multiple Dunder static libraries can be linked into the
same host binary without symbol collisions. Another Dunder program can link
against a built shared library cross-platform with `@link("<name>")` plus
`-L <dir>`, `--link <path>`, or `[native] lib_dirs = [...]` in `dunder.toml` —
with zero manual `--rpath` flags or file copying. The compiler verifies the
library's target architecture and exported symbols at compile time (including
during cross-compilation, reporting `E5003` with suggestions on mismatches),
injects the appropriate runtime search path (`@executable_path`, `@loader_path`,
`@executable_path/../Frameworks`, or `$ORIGIN`), and stages the library next to
the output binary (or inside `Contents/Frameworks/` for `--app` bundles; pass
`--no-stage` or `stage = false` to opt out). Library builds use the host
allocator (`calloc`/`free` on POSIX/Darwin, `HeapAlloc`/`HeapFree` on Windows)
so allocations do not leak per-call arena slabs across C calls.

## WebAssembly

`wasm32` and the alias `wasm32-unknown-unknown` use 32-bit pointers and `usize`.
`i64` and `u64` keep 64 bits. `@repr(C)` uses the target's field sizes. The
self-hosted compiler translates the same type-checked functions and memory
operations as the native targets to Wasm. The module exports `memory`,
`__indirect_function_table`, `_start` (for `wasm32-wasi`), and all non-extern
user functions (including `main` and public library functions). The table can
be used by the host to invoke a Dunder callback.

`@link("module") extern "C" { ... }` becomes typed functions in the import
table when the declarations are used. The interface takes scalars and pointers
and passes `@repr(C)` structs via pointers. JavaScript receives `i64` values as
`BigInt` and 32-bit integers as `Number`. An unsigned `i32` format can be read
with `value >>> 0`. The host provides print functions under the import module
`dunder`. A program that prints an integer and a bool can be run like this.

```sh
dunder build examples/hello.ddr --target wasm32 -o hello.wasm
node -e 'WebAssembly.instantiate(require("fs").readFileSync("hello.wasm"), {
  dunder: {print_i32: console.log, print_bool: x => console.log(Boolean(x))}
}).then(({instance}) => instance.exports.main())'
```

`print_string` receives a pointer to the string's 64-bit byte length in
little-endian format, followed by the UTF-8 text at offset 8. Read
`instance.exports.memory.buffer` on every host call because `memory.grow` can
allocate a new buffer. The compact Dunder runtime uses a first-fit free list and
a bump pointer (`$hp`) with 8-byte size headers in linear memory (`memory.grow`)
for dynamic arrays, reference-counted strings, and scratch regions. Addressable
locals reside on a checked value stack in linear memory. A Wasm trap terminates
the call. Create a new instance if the program needs to be restarted after such
an error. Programs that need files or windows declare the host's API via
imports. `std.sys.decode_u8` and `decode_u8_range` operate in linear memory.

In `tools/verify-selfhost.sh`, Node runs programs for compound arrays and byte
operations, among others. The tests check both correct results and Wasm traps
for invalid indices or ranges.
[Array tests](../tests/suites/test_aggregate_arrays.ddr) · [Byte and memory tests](../tests/suites/test_memory_bytes.ddr)

## Bootstrap and code generation

The self-hosted compiler in `selfhost/` reads the same source language and
standard library for all targets. Frozen Dunder compilers for the three native
hosts can rebuild the sources offline. The bootstrap script verifies two
byte-identical self-builds. [Rebuilding](../bootstrap/README.md)

All ten targets compile through Dunder's shared unidirectional pipeline
(`parser -> HIR -> MIR2 -> SSA MIR`) and then directly to each target's native
instruction selector and binary format:

- **ARM64 (`arm64-macos`, `arm64-ios`, `arm64-ios-simulator`, `arm64-linux`, `arm64-android`):**
  [`arm64_isel.ddr`](../selfhost/backend/arm64_isel.ddr) (with shared linear-scan
  [`regalloc.ddr`](../selfhost/backend/regalloc.ddr) and NEON loop auto-vectorization
  in [`arm64_neon.ddr`](../selfhost/backend/arm64_neon.ddr)) lowers verified SSA MIR
  directly to AArch64 machine code via the stateless encoder
  [`arm64_enc.ddr`](../selfhost/backend/arm64_enc.ddr) and
  [`object_module.ddr`](../selfhost/backend/object_module.ddr), which is then
  written as ad hoc-signed Mach-O ([`macho.ddr`](../selfhost/backend/macho.ddr))
  or ELF64 ([`elf.ddr`](../selfhost/backend/elf.ddr)).
- **x86-64 (`x86_64-linux`, `x86_64-windows`):**
  [`x86_isel.ddr`](../selfhost/backend/x86_isel.ddr) (native System V AMD64 or
  Win64 ABI with shared [`regalloc.ddr`](../selfhost/backend/regalloc.ddr) and
  SSE2 + runtime CPUID-dispatched AVX2 loop auto-vectorization in
  [`x86_sse.ddr`](../selfhost/backend/x86_sse.ddr), without an emulated `%r15`
  register bank) lowers verified SSA MIR via the stateless encoder
  [`x86_enc.ddr`](../selfhost/backend/x86_enc.ddr) and
  [`object_module.ddr`](../selfhost/backend/object_module.ddr) into ELF64
  ([`elf.ddr`](../selfhost/backend/elf.ddr)) or PE32+
  ([`pe.ddr`](../selfhost/backend/pe.ddr)).
- **WebAssembly (`wasm32`, `wasm32-wasi`):**
  [`wasm_isel.ddr`](../selfhost/backend/wasm_isel.ddr) +
  [`wasm_bytes.ddr`](../selfhost/backend/wasm_bytes.ddr) lowers verified SSA MIR
  directly to native typed Wasm locals, structured control blocks, only two
  module globals, and per-signature `call_indirect`. `wasm32` uses the host
  import `dunder` while `wasm32-wasi` wires standard output and exit to
  `wasi_snapshot_preview1`.
- **ESP32 (`esp32`):**
  [`xtensa_isel.ddr`](../selfhost/backend/xtensa_isel.ddr) lowers verified SSA
  MIR directly to Xtensa LX6 machine code (`call0` ABI) via
  [`xtensa_enc.ddr`](../selfhost/backend/xtensa_enc.ddr) and packages the result
  as a directly ROM-bootable ESP32 firmware image (`0xE9` extended header with
  IRAM at `0x40080000` and DRAM at `0x3FFB0000`) via
  [`esp_image.ddr`](../selfhost/backend/esp_image.ddr). A custom bare-metal
  startup sequence disables WDT timers, sets the stack pointer in DRAM,
  initializes a DRAM heap, and writes `print(...)` directly to UART0 without
  ESP-IDF or GCC.

## External subcommands (`dunder-<cmd>`) and ESP32

`dunder <cmd>` looks up an executable named `dunder-<cmd>` in the `dunder`
binary's directory, `$DUNDER_HOME/bin` (`~/.dunder/bin`), or `$PATH` (similar to
Cargo) when `<cmd>` is not a built-in subcommand. This lets hardware tools such
as `dunder-flash` run seamlessly with `dunder flash`, `dunder help flash`, and
appear in `dunder --help`.

Run the heap test on a connected ESP32 test board with `dunder-flash`
installed. The test verifies that the heap returns to its baseline and prints
`ESP32_HEAP_OK` over UART once all checks pass.

```sh
dunder build tests/fixtures/esp32_heap.ddr --target esp32 -o build/esp32/esp32_heap.bin
dunder flash build/esp32/esp32_heap.bin --monitor --timeout 15000
```

The callback bridge saves, zeroes, and restores the thread's arena registers in
the prologue and epilogue of `extern` functions (`X19`–`X21` on ARM64, `R15` on
SysV x86-64), isolating allocations across nested calls and foreign OS threads.
[SSA driver](../selfhost/backend/ssa_driver.ddr) · [ARM64 ISel](../selfhost/backend/arm64_isel.ddr) · [x86-64 ISel](../selfhost/backend/x86_isel.ddr) · [Wasm ISel](../selfhost/backend/wasm_isel.ddr) · [Xtensa ISel](../selfhost/backend/xtensa_isel.ddr) · [PE32+ writer](../selfhost/backend/pe.ddr)

Regular Linux images contain their own startup code and direct syscalls, without
a dynamic loader or libc. The compile-time predicate `target_is("...")` in
`if`/`else if` branches is evaluated at compile time and skips unreachable
branches before `@link`/`extern` symbols are registered; for example,
`std.process` builds static ELF binaries on Linux via `sys.linux_syscall` and
`sys.envp` without `libc` or `libdl`. Reachable `extern` declarations produce a
dynamic ELF with the declared libraries and symbols, separate RX/RW segments,
and the target's C ABI. The stack is non-executable and the code segment is
non-writable. Linux return and runtime errors use `exit_group` so that graphics
driver worker threads also terminate. The system library adapts syscall numbers,
arguments, metadata layout, and error codes to the target. Dunder's internal
function ABI is not a public C ABI.

## Mobile targets

`target_is("ios")` selects both the device and the simulator. Use
`target_is("ios-simulator")` for the simulator and `target_is("darwin")` for
code sharing the Apple ABI between macOS and iOS. `target_is("macos")` selects
macOS and `target_is("android")` selects Android. `target_is("linux")` selects
Dunder's two Linux targets. All three mobile targets are included in `arm64` and
`native`. Use the corresponding keys in `@link` and in `[target.<target>.native]`.

`dunder build --app --target arm64-ios-simulator` creates an installable
simulator app. Switch to `arm64-ios` for a device build. The `.app` directory
follows the iOS layout with the executable and `Info.plist` directly inside the
directory. `[app].bundle_id` selects the app's identifier. Running on a physical
device requires Apple signing and a provisioning profile for the app and device.

```sh
dunder build examples/hello.ddr --app --target arm64-ios-simulator -o build/Hello.app
xcrun simctl install booted build/Hello.app
```

### Android

`dunder build --target arm64-android` defaults to `kind = "dylib"` and writes
`build/arm64-android/lib<name>.so` (pass `--staticlib` to emit
`build/arm64-android/lib<name>.a` instead).
Android loads the library with Bionic and calls C symbols exported with
`@export`. Each name must be unique and belong to a concrete `extern "C"` (or
`extern "system"`) function in the root or any imported module. Arguments and
the return value follow the C ABI. For a NativeActivity, the entry module can
start like this.

```dunder
capability unsafe

@export("ANativeActivity_onCreate")
extern "C" fn on_create(_activity: ptr, _saved_state: ptr, _saved_size: usize) {}
```

Place the library under `lib/arm64-v8a/` in the APK and specify its name in the
manifest's `android.app.lib_name`. Dunder writes ELF segments with 16 KiB
alignment. Android's build tools package the manifest, resources, and library.
For an uncompressed library loaded directly from the APK, run `zipalign -P 16`
before `apksigner`. Then install the APK on a device or emulator with
`adb install`. Choose the minimum API level based on the Android functions the
Dunder program imports.
[NativeActivity](https://developer.android.com/ndk/reference/group/native-activity) · [APK alignment](https://developer.android.com/tools/zipalign)

`dunder check --target arm64-android` checks Android source code from the host
machine. Run the APK on Android to test the system's calls. `dunder run` and
`dunder test` run on the host platform.

## Local verification

During a standard run of `tools/verify-selfhost.sh`, Skrift's package tests are
included when the repo exists alongside Dunder as `../dunder-skrift`. They run
with the newly built host compiler and are selected with `--filter ecosystem:`.

Run interactive window tests in an active graphical session. On Wayland, a
compositor may pause presentation when the session is locked. A test over SSH
can use a separate windowless rendering path.

Build with `./tools/bootstrap.sh`, run `dunder test tests/suite.ddr` on the host
platform, and choose the corresponding test host for cross-compiled code. QEMU
can run cross-built Linux programs and Node can instantiate Wasm modules. On
macOS, `codesign --verify --strict` verifies the signature on a Mach-O binary.
[Run commands for contracts and test suites](../selfhost/README.md#verification)
