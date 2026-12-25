# The Dunder Compiler

Run from the project root to build the compiler and run a program.

```sh
dunder_bin="$(./tools/bootstrap.sh)"
"$dunder_bin" run examples/hello.ddr
```

[Bootstrap](../bootstrap/README.md) describes the frozen compilers and how
self-builds are compared. All three hosts build [the same compiler](main.ddr).

## From source file to program

1. The [driver](driver/driver.ddr) reads the [manifest](driver/manifest.ddr),
   resolves dependencies, and selects the target, sharing OS FFI declarations
   via [`os_extern.ddr`](driver/os_extern.ddr). The [module loader](driver/modules.ddr)
   resolves imports and preserves source locations so errors point to the right
   file, line, and column. For unchanged project builds, the
   [build receipt](driver/build_receipt.ddr) verifies the compiler identity and
   input digests (including O(1) `kind == 5` build-ID / head-tail stamps for
   large native shared libraries).
2. The [lexer](frontend/lexer.ddr) and [parser](frontend/parser.ddr) build a
   lossless [AST](frontend/ast.ddr) and expand
   [`@derive`](frontend/derive.ddr). On syntax errors, the parser synchronizes to
   the next statement so multiple diagnostics can be collected in a single run.
   [Diagnostics](frontend/diagnostics.ddr) and
   [error explanations](frontend/explain.ddr) provide secondary `note:` spans,
   `help:` hints, and `dunder explain`. [Diagnostics guidelines](../docs/diagnostics.md)
3. [HIR lowering](hir/hir_lower.ddr) resolves declarations, methods, and traits
   into the shared [type table](hir/hir_types.ddr) and
   [HIR representation](hir/hir_body.ddr) using [`hir_pat.ddr`](hir/hir_pat.ddr),
   [`hir_expr_helpers.ddr`](hir/hir_expr_helpers.ddr), and
   [`hir_expr.ddr`](hir/hir_expr.ddr), and the
   [monomorphizer](hir/hir_mono.ddr) specializes generic functions and
   types before type information is frozen.
4. The [MIR2 pipeline](mir2/mir_check.ddr) lowers each function body via
   [`mir_build.ddr`](mir2/mir_build.ddr) to high-level CFG ([`mir_body.ddr`](mir2/mir_body.ddr))
   with shared `defer` blocks and runs [`mir_verify.ddr`](mir2/mir_verify.ddr),
   [definite initialization](mir2/mir_init.ddr), [CFG borrow checking](mir2/mir_borrowck.ddr),
   [raw-pointer escape checking](mir2/mir_escape.ddr), and
   [drop elaboration](mir2/mir_drop_elab.ddr). The [memory model](../docs/memory.md)
   describes the language rules.
5. [SSA lowering](ssa/ssa_lower.ddr) transforms post-drop MIR2 into target-independent
   typed [SSA MIR](ssa/ssa_ir.ddr), where the modular [SSA optimizer](ssa/ssa_opt.ddr)
   ([`ssa_opt_mem2reg.ddr`](ssa/ssa_opt_mem2reg.ddr),
   [`ssa_opt_inline_gvn.ddr`](ssa/ssa_opt_inline_gvn.ddr),
   [`ssa_opt_bce_dce.ddr`](ssa/ssa_opt_bce_dce.ddr),
   [`ssa_opt_loops.ddr`](ssa/ssa_opt_loops.ddr)) optimizes reachable functions
   and the [SSA verifier](ssa/ssa_verify.ddr) can check the invariants.
6. The [SSA driver](backend/ssa_driver.ddr) drives each target's
   instruction selector ([`arm64_isel.ddr`](backend/arm64_isel.ddr) with
   [`arm64_abi.ddr`](backend/arm64_abi.ddr), [`arm64_runtime.ddr`](backend/arm64_runtime.ddr),
   and [`arm64_intrinsics.ddr`](backend/arm64_intrinsics.ddr);
   [`x86_isel.ddr`](backend/x86_isel.ddr) with [`x86_abi.ddr`](backend/x86_abi.ddr),
   [`x86_runtime.ddr`](backend/x86_runtime.ddr), and [`x86_intrinsics.ddr`](backend/x86_intrinsics.ddr);
   [`wasm_isel.ddr`](backend/wasm_isel.ddr); and [`xtensa_isel.ddr`](backend/xtensa_isel.ddr))
   and stateless encoders ([`arm64_enc.ddr`](backend/arm64_enc.ddr),
   [`x86_enc.ddr`](backend/x86_enc.ddr), [`wasm_bytes.ddr`](backend/wasm_bytes.ddr),
   [`xtensa_enc.ddr`](backend/xtensa_enc.ddr)), target vector/firmware passes
   ([`arm64_neon.ddr`](backend/arm64_neon.ddr), [`x86_sse.ddr`](backend/x86_sse.ddr),
   [`esp_image.ddr`](backend/esp_image.ddr)) into
   [`object_module.ddr`](backend/object_module.ddr) and the format emitters
   ([`macho.ddr`](backend/macho.ddr), [`elf.ddr`](backend/elf.ddr),
   [`pe.ddr`](backend/pe.ddr), [`archive.ddr`](backend/archive.ddr),
   [`dwarf.ddr`](backend/dwarf.ddr)). For native shared-library linking and app
   packaging, [`native_link.ddr`](driver/native_link.ddr) uses the pure sans-I/O
   [`link_inspect.ddr`](backend/link_inspect.ddr) inspector to verify target
   architecture and exports, inject auto-RPATHs, and stage local libraries beside
   the output (or inside `.app` bundles via [`bundle.ddr`](driver/bundle.ddr)).
   The driver publishes the executable or library only after a successful build.
   [`ssa_fragments.ddr`](backend/ssa_fragments.ddr) provides content-hashed
   per-function caching via `ssa_driver` and is wired into CLI `--incremental`
   in [`driver.ddr`](driver/driver.ddr) (keyed with the compiler binary identity
   from [`build_receipt.ddr`](driver/build_receipt.ddr), falling back to a full
   build for unsupported configurations such as `-g`, `--symbols`, `--verify-ssa`,
   `--fuzz-cov`, `--runtime-profile`, `--app`, library outputs, custom link
   configs, Wasm, ESP32, or Android). Unchanged project builds without
   `--incremental` reuse the verified whole-build
   [build receipt](../docs/incremental.md).

## Tasks in the compiler

The compiler uses `task scope` for parallel processing across multiple workers in
[module lexing](tasks/lex_modules.ddr), parsing ([`driver.ddr`](driver/driver.ddr)),
[HIR lowering](hir/hir_lower.ddr), [MIR2 checking](mir2/mir_check.ddr),
[SSA lowering](ssa/ssa_lower.ddr), and [SSA optimization](ssa/ssa_opt.ddr) via
[`ssa_driver.ddr`](backend/ssa_driver.ddr), native code generation in
[`arm64_isel.ddr`](backend/arm64_isel.ddr) and [`x86_isel.ddr`](backend/x86_isel.ddr),
and [Mach-O page hashing](tasks/sign_macho.ddr). Workers share the frozen
`TypeTable` and `HirProgram` image and return results in deterministic
order. `--jobs 1`, `-g`/`--debug`, and `--profile-compiler` run the pipeline on a single thread.
`check` stops after semantic checking and MIR2 verification.
[Work budget and function jobs](../docs/tasks.md#the-compiler-as-a-task-consumer) ·
[SSA passes and verification](../docs/optimization.md#unified-whole-function-pipeline)

## Bundled standard library and skill

Edit the source files in [stdlib](../stdlib/), the [prelude](../runtime/prelude/), the
[floating-point formatter](../runtime/float.ddr), or the [Dunder skill](../.agents/skills/dunder/).
The [module list](../stdlib/modules.txt) specifies which standard modules are bundled with
the compiler (including [stdlib/sys/posix.ddr](../stdlib/sys/posix.ddr) for centralized
target-scoped POSIX bindings). [embed.ddr](embed.ddr) strips `@test` and `@cfg(test)` items
when generating [bundled.ddr](bundled.ddr) so embedded stdlib modules carry no test code
into regular builds. Regenerate [bundled.ddr](bundled.ddr) before rebuilding the compiler.

```sh
"$dunder_bin" run selfhost/embed.ddr
```

## Verification

`./tools/dev.sh` runs an incremental build and executes the core suites.
`./tools/verify-selfhost.sh` starts with a fresh self-build from the host's seed.

The Dunder test tools run Node.js for Wasm and a C compiler for the
ABI tests, among others. The DWARF tests use `/usr/bin/dwarfdump` on macOS and
`/usr/bin/llvm-dwarfdump` on Linux (the Debian `llvm` package).
Git, curl, gzip, and openssl (optional `sha256sum` fallback on macOS) are also used.
`std.crypto` is implemented in pure Dunder with no external cryptographic libraries. [Cryptography](../docs/crypto.md)

```sh
./tools/dev.sh --filter isel
./tools/verify-selfhost.sh
```

`--fast` runs the core suites. Without a level flag (or with `--full` / `--exhaustive`),
standard verification is run (on ARM64, `--filter ssa` also selects
`unit:ssa_all_units`). `--release` and `--all` add the release tests on
macOS. `--filter` selects suites with matching names.

On macOS, the script builds Dunder from the local seed and cross-compiles
the Linux compiler, verifier, and compiler API fixture. Open Kiri and
select the architecture. All subsequent flags are passed to the verifier.

```sh
./tools/verify-selfhost.sh --linux arm64 --all --jobs 2
./tools/verify-selfhost.sh --linux x86_64 --filter test-io
```

Kiri builds the test image from Debian's `bookworm-slim` for the chosen
architecture and the system packages in `tools/verify-selfhost.sh`. Unchanged build steps are reused from the cache. With
`DUNDER_KIRI_IMAGE`, you can select a prepared image for the same architecture.
The guest reads the source tree and the prebuilt ELF files read-only.
The CLI tests compile their test programs inside the guest using their own temporary
build volume. Release packaging is tested on macOS. On a Linux host,
`./tools/verify-selfhost.sh` runs directly with the host's seed.

Individual test groups can be listed, built, and run from the project root.

```sh
"$dunder_bin" build-tests tests/suite.ddr --list
"$dunder_bin" build-tests tests/suite.ddr --group 0 -o build/group0
./build/group0
```

The [borrow tests](../tests/suites/test_local_borrows.ddr)
cross-build the three native targets and run the host's binaries. With
`--runner TARGET=COMMAND`, the tests can also run a cross-built binary in a local
target environment. The command receives the binary's absolute path as its last argument.
[Target platforms and runtimes](../docs/targets.md)
