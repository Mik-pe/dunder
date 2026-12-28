# Dunder Architecture

Dunder emits ten targets with explicit target selection: seven native targets
(`arm64-macos`, `arm64-ios`, `arm64-ios-simulator`, `arm64-linux`,
`arm64-android`, `x86_64-linux`, `x86_64-windows`), two WebAssembly targets
(`wasm32`, `wasm32-wasi`), and bare-metal `esp32` (Xtensa LX6). Mach-O, ELF64,
PE32+, BSD/SysV/COFF static archives (`--staticlib`), dynamic libraries
(`--dylib`), Wasm, ESP32 firmware images, system calls, and code generation are
all built into the compiler. Dunder uses a unidirectional, typed compiler
pipeline from a lossless AST through HIR (`selfhost/hir/`), high-level CFG MIR
(`selfhost/mir2/`), and target-independent typed SSA MIR (`selfhost/ssa/`) to
native target-specific instruction selectors (`arm64_isel`, `x86_isel`,
`wasm_isel`, `xtensa_isel`) with shared linear-scan register allocation
(`regalloc`) and loop auto-vectorization (`loop_vec`, `arm64_neon`, `x86_sse`),
stateless encoders (`arm64_enc`, `x86_enc`, `wasm_bytes`, `xtensa_enc`), and a
target-independent `ObjectModule` feeding the Mach-O, ELF64, PE32+, archive,
Wasm, ESP32, and DWARF emitters. Read [target platforms and
limitations](targets.md) and [code generation and SSA optimization](optimization.md).

The core requirements are native machine code, a self-contained toolchain,
memory safety without GC, fast compilation, and self-hosting.
[Syntax](syntax.md) · [Next steps](next-steps.md)
Automatic freeing for arrays, strings, and `@resource(dispose)`, flat POD
values, and verified SSA optimization (Mem2Reg/SROA, unified SSA inlining, GVN
with store-to-load forwarding, LICM, bounds-check elimination, loop
auto-vectorization, and DCE) are included by default.
Builds for macOS and Linux can embed DWARF v4 debug information (`-g`/`--debug`),
and unchanged project builds reuse verified [build receipts](incremental.md)
(including O(1) compiler-identity and native-library stamps in `build_receipt.ddr`).
`dunder lsp` suggests `mut` on assignment to an immutable local variable. When
an imported module is edited, diagnostics are also updated in open files that
depend on it. The language server batches edits already waiting on stdin and
checks the latest document version. Completion, hover, and go-to-definition
reuse the latest analysis as long as the sources and package settings remain
unchanged. Completion prioritizes local names in scope and uses the receiver's
type to select fields, instance methods, and associated functions. Reference
search uses symbol resolution for imports and searches workspace source files
and unsaved buffers. Local bindings follow their lexical scopes. Fields and
methods are identified from the receiver's type.

## Language cost model

Dunder rests on five foundational design promises:

1. **No surprise allocations**: common value operations — flat POD values and data enums inline on the stack and unboxed elements in `[]T`, `[T; N]`, `Map`, and `Set` for nested `Copy` structs, tuples, `Copy` enums, and fixed arrays `[T; N]` (including `[f64; 2]`, `[f32; 4]`, `Option<(i32, i32)>` iterators, and `Result` propagation with `?`) — avoid unexpected heap allocations.
2. **No surprise copies**: copyable values are copied directly, while resource-owning values (`string`, collections, capturing `Fn` closures, etc.) are moved by default and require explicit `.clone()` or `move`.
3. **Safe by default**: overflow checks, index bounds, and borrowing and ownership rules apply identically even in optimized builds.
4. **Fast by construction**: direct machine-code generation, content-addressed fragment caching, and demand-driven generic specialization keep compile times predictable.
5. **One clear way**: a unified model for traits, value representation, and ownership without parallel special-case mechanisms for the same problem.

A value has a statically known type and layout. The language includes fixed-width integers, booleans, structs, fixed arrays, slices, functions, and structured control flow. A slice consists of an address and a length and borrows its storage. Calls are direct when the target is known. Allocation, copying of owned resources, and dynamic dispatch must be visible where they are chosen. A small standard library may depend on operating system interfaces.

Ordinary integer arithmetic checks for overflow. Methods such as `wrapping_add` provide explicit wrapping arithmetic for hashing and the like. Out-of-bounds indices and division by zero must have defined behavior. The same program has the same safety rules in all build profiles. If the compiler proves an index is within bounds, it may remove the check.

### Data-oriented design (no vtables, no OOP hierarchies)

Dunder is intentionally **data-oriented**: the language omits `dyn Trait`
runtime trait objects, hidden vtable pointers, and object-oriented class or
inheritance hierarchies. Polymorphism and extensibility are expressed with
statically known layouts and visible dispatch cost:

- **Flat contiguous storage**: `[]T`, `[T; N]`, SoA-backed generational
  `std.alloc.Pool<T>` / `Id<T>` / `SecondaryMap<T, U>` (exposing contiguous
  `ids()`, `values()`, and `values_mut()`), 2-level paged
  `std.sparse.SparseSet<T>` (contiguous `ids()` and `values()` columns with O(1)
  sparse lookup and swap-remove), `std.sparse.BitSet`, power-of-2 circular
  `std.deque.{Deque, RingBuf}`, flat `std.intern.{StringInterner, Sym}`,
  `Arena<A>` / `Sendable + Sync` `FrozenArena<A>`, `FixedBufAllocator`, lexical
  `region` scratch arenas, and `std.simd` 128-bit vectors keep hot data packed
  in cache-friendly arrays rather than scattered behind per-object heap pointers.
- **Closed polymorphism with tagged `enum`s**: variant data lives inline on the
  stack or in contiguous arrays and dispatches through exhaustive `match`
  without heap allocation or indirect virtual calls.
- **Static dispatch with generics and traits**: generic functions and types
  (`where T: Trait`) monomorphize directly to concrete machine code.
- **Explicit function values and borrowing structs**: when runtime selection is
  wanted, pass a plain function pointer (`fn(...)`, which is `Copy + Sendable`,
  as in `http.serve_fn`), a scoped closure (`&Fn` / `&mut FnMut`), or a
  borrowing struct so every indirect call remains explicit in the signature.

## Memory without GC

The implemented model combines **unique array buffers, value copies, lexical
cleanup, and reference-counted immutable strings**. Assignment replaces and
frees old resources; scope exit, `break`, `continue`, and `return` clean up
owned values. Nested structs and active enum payloads are cleaned up
recursively. String clones and snapshot iterators retain their string owner;
local range views instead borrow the original's storage until the end of the
block. String reference counts are updated atomically on native targets and
cover only immutable leaves without cycles. Read [layout, allocation, tests, and
limits](memory.md).

The borrowing model covers read and write borrows in function parameters, local
bindings, and return values whose lifetime belongs to a source parameter.

| Situation | What the compiler must allow or detect |
| --- | --- |
| Reading a buffer from two functions | Multiple concurrent read borrows are valid. |
| Writing through a reference | An exclusive borrow grants sole access to the borrowed location for the duration of the borrow. |
| Moving, freeing, or growing a buffer while a slice is live | Reject. All three operations can invalidate the address. |
| Returning a reference | Verify that all return paths lead to the signature's source parameter. Bind the caller's borrow to the corresponding argument. |
| One branch moves a value and the other keeps it | Reading after the branch requires the value to be initialized on both paths. Cleanup frees precisely the resources each path still owns. |
| Resetting an arena | Requires exclusive access to the arena. All borrows from it must have ended. |
| Going through a raw pointer or an external C call | Requires a scoped `unsafe` operation with a documented contract. Safe callers may only see a safe interface if the wrapper upholds the contract. |

Call types are checked against the signature. Borrow origins and possible
raw-pointer exposure are also tracked through a shared interprocedural analysis.
Inside a function, initialization and moves are distinguished from active
borrows. Struct fields have separate initialization states; local field borrows
allow access to independent siblings, whereas array elements lock their entire
array. Borrows across calls continue to be checked conservatively per root.
Branches are joined conservatively, and every loop back-edge must restore the
ownership invariants required at the start of the loop. An early return still
cleans up owned resources in reverse order.

### Initialization, CFG borrow checking, and drop elaboration (`selfhost/mir2/`)

All ownership, borrow, and cleanup checking happens on a typed high-level CFG
MIR ([`selfhost/mir2/`](../selfhost/mir2/mir_body.ddr)) rather than through
lexical token scanning during parsing:

- **Unified LIFO control-flow graph ([`mir_build.ddr`](../selfhost/mir2/mir_build.ddr))**:
  each function is lowered from typed HIR into basic blocks with explicit
  `Place` projections, `Call`, `Drop`, `RegionEnter`/`RegionExit`,
  `TaskScopeEnter`/`TaskScopeJoin`, and shared `defer` basic blocks
  (`unwind_target`-`SwitchInt` with a loop-reset active flag). Early exits
  (`return`, `?`, `break`, `continue`) always unwind inner `task scope`s before
  outer `defer` and `Drop`.
- **Definite initialization and partial moves ([`mir_init.ddr`](../selfhost/mir2/mir_init.ddr))**:
  a sparse canonical place tree per function (`maybe_init`/`maybe_uninit`
  bitsets over the CFG) verifies field moves, reinitialization, `replace`, and
  that `@resource(dispose)` structs are not partially moved or destructured in
  safe code.
- **Polonius-like CFG borrow checking ([`mir_borrowck.ddr`](../selfhost/mir2/mir_borrowck.ddr))**:
  backward origin liveness (including `dropck` for `@resource(dispose)` and
  `may_dangle` for plain views) combined with block-boundary-propagated loan
  sets (`contains[bb_entry][O]` streamed per statement) eliminates false
  conflicts on colliding field names and disjoint `if`/`else` branches. The
  model enforces bidirectional invariance (`O_a <-> O_b`) behind
  `&mut T`/`&mut FnMut`, `TwoPhaseMut` for implicit `&mut self` receivers,
  `Shared` locks in `match` guards, non-borrowing `Iterator`, `PARAM_ENV` for
  closures returning captured borrows, and unidirectional evaluation order for
  call arguments and binary operators.
- **Raw-pointer exposure ([`mir_escape.ddr`](../selfhost/mir2/mir_escape.ddr))**:
  unconditional call-graph analysis across all functions, traits, generic
  instances, and closures prevents scratch and local borrows from reaching
  `addr_of` (`E4005`).
- **Drop elaboration ([`mir_drop_elab.ddr`](../selfhost/mir2/mir_drop_elab.ddr))**:
  lowers `Drop(p)` directly to unconditional calls when the place is
  guaranteed initialized, removes dead `Drop`s when the place has been moved,
  and reserves minimal 1-byte drop flags only for conditionally moved paths.

### First-class views (`&[]T`, `&mut [T]`, `&str`) and isolated tasks

`&[]T`, `&mut [T]`, and `&str` are represented as first-class 2-word values
`(ptr, len)` (16 bytes on 64-bit native targets, 8 bytes on `wasm32`/`esp32`),
without 48-byte stack-frame descriptors and without hidden `sret` copying.
`&[]T` and `&str` are `Copy`, while `&mut [T]` is an exclusive non-`Copy`
mutable slice supporting `&mut arr[lo..hi]`, coercions from `&mut []T`,
`&mut [T; N]`, and POD `region` slices (and down to `&[]T`), auto-reborrowing,
and pure-SSA bounds-checked `.split_at_mut(mid) -> (&mut [T], &mut [T])`.
Range bounds are checked before UTF-8 boundaries (exit status 103 and 106,
respectively), and views in `Option<&str>`, `Result<&str, E>`, tuples, and user
structs can be returned freely with `from`.

Verified build receipts do not skip checks when inputs change: every change runs
full type and borrow checking across the entire source tree.
[Runnable borrow tests](../tests/suites/test_local_borrows.ddr) ·
[Phase 0 regressions](../tests/suites/test_phase0_soundness.ddr).

On macOS, Linux, and Windows, isolated tasks run across multiple OS threads with
`Sendable` + `Sync`, per-thread arenas, and lock-free `SyncSlab`-backed
synchronization primitives (`std.sync` typed inline buffers with a 7-class
`SyncSlab` up to 4 KiB, unified `Arc<T>`/`Published<T>` with 16-stripe padded
readers, `Mutex<T>`, `RwLock<T>`, `Condvar`, `Barrier`, `WaitGroup`, `Semaphore`,
`CancelToken`, channels, refcounted `Atomic*`, inline zero-heap `Atomic*Cell`
with `MemOrder`/`fence`, and 64-byte `CachePadded<T>`, plus lint `W1009` warning
on redundant `Arc<T>` around already-refcounted primitives while excluding
inline `Atomic*Cell`/`CachePadded<T>`) using a persistent
worker thread pool on both ARM64 and x86-64 (Linux `pthread` + Win64
`SRWLOCK`/`CONDITION_VARIABLE`; native Windows runtime verification is tracked
in [Next steps](next-steps.md)).
[Tasks and ownership](tasks.md)

## Unidirectional compiler pipeline (from source to machine code)

```text
Source code (.ddr)
  → Lexer + lossless AST           (selfhost/frontend/lexer.ddr, parser.ddr, ast.ddr, sources.ddr)
  → Typed HIR + monomorphization   (selfhost/hir/hir_types, hir_body, hir_resolve, hir_pat, hir_expr_helpers, hir_expr, hir_builtins, hir_subst, hir_lower, hir_mono)
  → High-level CFG MIR + borrowck  (selfhost/mir2/mir_body, mir_build, mir_verify, mir_init, mir_borrowck, mir_escape, mir_drop_elab, mir_check)
  → Target-indep. typed SSA MIR    (selfhost/ssa/ssa_ir, ssa_lower, ssa_expand, ssa_verify, ssa_opt_{mem2reg,inline_gvn,bce_dce,loops}, ssa_opt, ssa_runtime, ssa_fuzz_cov)
  → Native LIR/ISel + regalloc     (selfhost/backend/regalloc, loop_vec, div_magic, arm64_{abi,runtime,intrinsics,isel,neon}, x86_{abi,runtime,intrinsics,isel,sse}, wasm_isel, xtensa_isel)
  → Stateless encoders             (selfhost/backend/arm64_enc, x86_enc, wasm_bytes, xtensa_enc)
  → Driver, inspect & ObjectModule (selfhost/backend/ssa_driver, ssa_fragments, object_module, imports, link_inspect)
  → Binary formats & debug info    (selfhost/backend/macho, elf, pe, archive, esp_image, dwarf)
```

### Active module tree in `selfhost/`

| Directory | Responsibilities and included modules |
| --- | --- |
| `selfhost/frontend/` | Lexer, lossless parser, AST, unified source store, diagnostics, error-code explanations, derives, and scalar helpers (`ast`, `derive`, `diagnostics`, `explain`, `lexer`, `parser`, `scalar_rules`, `sources`). [Diagnostics guidelines](diagnostics.md) |
| `selfhost/hir/` | Unidirectional type checking, name/trait resolution, pattern/exhaustiveness lowering, expression/builtin lowering, type substitution, monomorphization, and sealed `TypeTable` (`hir_types`, `hir_body`, `hir_resolve`, `hir_pat`, `hir_expr_helpers`, `hir_expr`, `hir_builtins`, `hir_subst`, `hir_lower`, `hir_mono`). |
| `selfhost/mir2/` | High-level CFG MIR, verification, definite initialization, Polonius-like CFG borrow checking, raw-pointer escape checking, and drop elaboration (`mir_body`, `mir_build`, `mir_verify`, `mir_init`, `mir_borrowck`, `mir_escape`, `mir_drop_elab`, `mir_check`). |
| `selfhost/ssa/` | Target-independent typed SSA MIR, lowering from post-drop MIR2, intrinsic expansion, semantic verifier, modularized SSA optimizer (`ssa_opt_mem2reg`, `ssa_opt_inline_gvn`, `ssa_opt_bce_dce`, `ssa_opt_loops`, `ssa_opt`), edge-coverage instrumentation, and unified type-specialized runtime/task helpers (`ssa_ir`, `ssa_lower`, `ssa_expand`, `ssa_verify`, `ssa_opt*`, `ssa_runtime`, `ssa_fuzz_cov` — with legacy `synthesize_runtime`/`TYPE_DESC_TABLE` removed). |
| `selfhost/backend/` | Shared linear-scan register allocator, counted-loop auto-vectorization, and constant-division math (`regalloc`, `loop_vec`, `div_magic`), modularized native instruction selectors (`arm64_abi`, `arm64_runtime`, `arm64_intrinsics`, `arm64_isel`, `arm64_neon`, `x86_abi`, `x86_runtime`, `x86_intrinsics`, `x86_isel`, `x86_sse`, `wasm_isel`, `xtensa_isel`), stateless encoders (`arm64_enc`, `x86_enc`, `wasm_bytes`, `xtensa_enc`), SSA driver, SHA-256 fragment cache, and O(1) native shared-library inspector (`ssa_driver`, `ssa_fragments`, `object_module`, `imports`, `link_inspect`), and binary/archive/debug emitters (`macho`, `elf`, `pe`, `archive`, `esp_image`, `dwarf`). |
| `selfhost/driver/` | CLI, build driver, centralized OS extern bindings (`os_extern`), module loader, manifest, Git/package dependencies, package capability/native-lib grants, registry client/store/tar/SemVer, local native-library resolution/verification/staging, build receipts, incremental cache I/O, test runner, formatter (`fmt`), language server (`lsp`), app bundling, external subcommand dispatch, bundled agent skill, and self-upgrade (`agent`, `budget`, `build_receipt`, `bundle`, `bundle_fs`, `cache_io`, `cli`, `compiler_profile`, `dependencies`, `driver`, `extensions`, `fmt`, `git_dependencies`, `lsp`, `lsp_positions`, `manifest`, `modules`, `native_link`, `os_extern`, `paths`, `pkg_grants`, `process`, `project_tools`, `receipts`, `registry`, `registry_cli`, `semver`, `shim`, `skill`, `stderr`, `store_server`, `tar`, `timings`, `upgrade`). |
| `selfhost/tasks/` | Parallel module lexing and parallel Mach-O page hashing/signing (`lex_modules`, `sign_macho`). |

1. **Module loading and AST**: [The module loader](../selfhost/driver/modules.ddr)
   resolves imports, preserves source positions, and produces a shared lossless
   AST for `build`, `check`, `fmt`, and `lsp`.
2. **Typed HIR and sealed `TypeTable` ([`selfhost/hir/`](../selfhost/hir/hir_types.ddr))**:
   declarations, trait contracts (`Sendable`, `Sync`, `Iterator`),
   `ParamMode::BorrowOrCopy`, pattern exhaustiveness ([`hir_pat.ddr`](../selfhost/hir/hir_pat.ddr)),
   and closures as typed capture structs are lowered and monomorphized in HIR
   before a single sealed `TypeTable` is frozen for parallel workers (without a
   `declared`/`body` split or token rewriting).
   [Generics design](generics-design.md)
3. **Verified high-level MIR ([`selfhost/mir2/`](../selfhost/mir2/mir_verify.ddr))**:
   each function goes through `mir_verify`, `mir_init`, `mir_borrowck`,
   `mir_escape`, and `mir_drop_elab` in isolated workers on the frozen HIR
   snapshot. Uncalled bodies are checked as well.
   [Compiler modules](../selfhost/README.md) ·
   [Parallel compilation](tasks.md#the-compiler-as-a-task-consumer)
4. **Target-independent SSA MIR and unified optimizer ([`selfhost/ssa/`](../selfhost/ssa/ssa_opt.ddr))**:
   after drop elaboration, each function is lowered to target-independent typed
   SSA MIR with explicit `StackSlot(size, align)` (no baked-in ARM64 registers
   or flags). The modular optimizer runs Mem2Reg/SROA ([`ssa_opt_mem2reg.ddr`](../selfhost/ssa/ssa_opt_mem2reg.ddr)),
   unified SSA MIR inlining and dominator-based GVN/constant folding ([`ssa_opt_inline_gvn.ddr`](../selfhost/ssa/ssa_opt_inline_gvn.ddr)),
   bounds-check elimination and CFG/DCE cleanup ([`ssa_opt_bce_dce.ddr`](../selfhost/ssa/ssa_opt_bce_dce.ddr)),
   and loop optimizations (LICM, unrolling, SROA, LSR, ILP reassociation in
   [`ssa_opt_loops.ddr`](../selfhost/ssa/ssa_opt_loops.ddr)).
   [`ssa_verify.ddr`](../selfhost/ssa/ssa_verify.ddr) verifies SSA invariants
   when `--verify-ssa` is passed (or in unit tests), while regular CLI builds
   skip that extra checking pass.
   [Code generation](optimization.md#unified-whole-function-pipeline)
5. **Native target ISel, `ObjectModule`, library inspection, and linking**:
   [`arm64_isel.ddr`](../selfhost/backend/arm64_isel.ddr) (with `arm64_abi`,
   `arm64_runtime`, `arm64_intrinsics`), [`x86_isel.ddr`](../selfhost/backend/x86_isel.ddr)
   (with `x86_abi`, `x86_runtime`, `x86_intrinsics`),
   [`wasm_isel.ddr`](../selfhost/backend/wasm_isel.ddr), and
   [`xtensa_isel.ddr`](../selfhost/backend/xtensa_isel.ddr) lower SSA MIR
   directly to each target's own ABI and registers/Wasm locals via the stateless
   encoders [`arm64_enc.ddr`](../selfhost/backend/arm64_enc.ddr),
   [`x86_enc.ddr`](../selfhost/backend/x86_enc.ddr),
   [`wasm_bytes.ddr`](../selfhost/backend/wasm_bytes.ddr), and
   [`xtensa_enc.ddr`](../selfhost/backend/xtensa_enc.ddr) into
   [`object_module.ddr`](../selfhost/backend/object_module.ddr). When local
   shared libraries are configured (`-L`, `--link`, `[native].lib_dirs`),
   [`native_link.ddr`](../selfhost/driver/native_link.ddr) and
   [`link_inspect.ddr`](../selfhost/backend/link_inspect.ddr) verify target
   architecture and exported symbols in-process, inject RPATH, and stage them
   beside the output (or into `Frameworks/` for `--app`). The linker places
   reachable functions, data segments, `.rodata` tables, and imports in
   deterministic order, emitting executables, static archives (`--staticlib` via
   [`archive.ddr`](../selfhost/backend/archive.ddr)), or dynamic libraries
   (`--dylib`), and the Mach-O writer ad-hoc signs Apple images.

## Toolchain and target platforms

The native targets are `arm64-macos`, `arm64-ios`, `arm64-ios-simulator`,
`arm64-linux`, `arm64-android`, `x86_64-linux`, and `x86_64-windows` (PE32+).
The WebAssembly targets are `wasm32` and `wasm32-wasi`, and the bare-metal
microcontroller target is `esp32`. Dunder owns the parser, type checker, code
generation, relocations, native shared-library inspection, image and archive
emission (Mach-O, ELF64, PE32+, BSD/SysV/COFF `ar`, Wasm, ESP32), DWARF v4
debug info, Apple ad-hoc signing, and build driver
(`dunder build`/`run`/`test`/`build-tests`/`check`/`install`/`init`/`fmt`/`clean`/`update`/`upgrade`/`lsp`/`shim`/`explain`/`skill`/`help`, plus registry commands `add`/`pack`/`publish`/`yank`/`login`/`search`/`store`).
All native targets support executable builds as well as C-ABI static libraries
(`--staticlib`) and shared libraries (`--dylib`) exporting `@export` functions.
A regular Dunder build never invokes LLVM, GCC, an external assembler, linker,
or signer. Plain Linux images use direct system calls without libc (even when
using `std.sys`, `std.fs`, `std.net`, `std.sync`, `std.vm`, and `std.time`, all
of which route through `sys.linux_syscall` in pure Dunder); on Windows, the
standard library binds exclusively to Win32 and unified `ucrtbase.dll`
(`@link(windows = "c")`, with no `msvcrt` dependency). A program with reachable
`extern` declarations (`@link(...) extern "<abi>" { ... }`) produces a dynamic
ELF with the libraries and symbols specified by the declarations. On Wasm, those
declarations become typed value imports (or WASI imports under `wasm32-wasi`).

The compiler embeds the standard modules listed in
[stdlib/modules.txt](../stdlib/modules.txt). When the self-hosted compiler's
embedded source text is regenerated, [selfhost/embed.ddr](../selfhost/embed.ddr)
reads the same list and strips `@test` and `@cfg(test)` items so bundled stdlib
modules carry zero test code into user compilations. Regular file imports are
resolved on disk relative to the importing file.

The machine layer owns instruction encoding, shared linear-scan register
allocation ([`regalloc.ddr`](../selfhost/backend/regalloc.ddr)), counted-loop
auto-vectorization ([`loop_vec.ddr`](../selfhost/backend/loop_vec.ddr)), and
branch range. The platform layer adapts entry points, system calls, metadata
layout, and binary formats. The five ARM64 targets share the encoder
[`arm64_enc`](../selfhost/backend/arm64_enc.ddr),
[`arm64_isel`](../selfhost/backend/arm64_isel.ddr) (with `arm64_abi`,
`arm64_runtime`, and `arm64_intrinsics`), and
[`arm64_neon`](../selfhost/backend/arm64_neon.ddr); x86-64/Linux and
x86-64/Windows use [`x86_isel`](../selfhost/backend/x86_isel.ddr) (with
`x86_abi`, `x86_runtime`, and `x86_intrinsics`),
[`x86_sse`](../selfhost/backend/x86_sse.ddr), and
[`x86_enc`](../selfhost/backend/x86_enc.ddr) with native System V and Win64
ABIs respectively (without an emulated ARM64 register bank); the Wasm targets
use [`wasm_isel`](../selfhost/backend/wasm_isel.ddr) directly to typed Wasm
locals, structured control flow, and per-signature `call_indirect`; and ESP32
uses [`xtensa_isel`](../selfhost/backend/xtensa_isel.ddr),
[`xtensa_enc`](../selfhost/backend/xtensa_enc.ddr), and
[`esp_image`](../selfhost/backend/esp_image.ddr). Dunder's internal function
ABI is not a public C ABI (use `@export` on `extern "C"` / `extern "system"`
functions for C-ABI exports). See [the target platforms](targets.md) for
verification and limitations.

## The build contract

`dunder build` searches upward from the working directory for the nearest
`dunder.toml`. The initial manifest only needs a program name and root module.
The root module's explicit imports determine what is built. Dependencies can be
local directories or [Git sources with locked commits](dependencies.md). The
default command builds optimized binaries for the host's supported target and
writes to `build/<target>/<program>`. Local and cached dependencies can be
built without network access; `--offline` forbids fetching. Git sources are
fetched using Git, without a background daemon or user-written build scripts.
`--target arm64-macos` selects the target explicitly. `--timings` reports phase
durations and counts on stdout. An error reports a source position, a nonzero
exit code from the command, and no partially written output.

Unchanged project builds use verified build receipts under `dunder/builds`
(checked via [`build_receipt.ddr`](../selfhost/driver/build_receipt.ddr),
including O(1) compiler identity via Mach-O `LC_UUID` / Linux
`NT_GNU_BUILD_ID` and O(1) `kind == 5` native-library stamps) to reuse
previously built binaries.
[`ssa_fragments.ddr`](../selfhost/backend/ssa_fragments.ddr) also implements
content-hashed per-function caching via `ssa_driver` and is wired into CLI
`--incremental` in [`driver.ddr`](../selfhost/driver/driver.ddr) (falling back
to a full build for unsupported configurations such as `-g`, `--symbols`,
`--verify-ssa`, `--fuzz-cov`, `--runtime-profile`, `--app`, library outputs,
custom link configs, Wasm, ESP32, or Android).
[Usage and cache contract](incremental.md).

## Rebuilding

A verified Dunder seed for the host platform first builds the compiler source
tree under `selfhost/`. The new binary then builds the same tree again. Two
consecutive builds must be byte-for-byte identical before the script publishes
the compiler. It can then build programs for all ten targets.
[Seeds and rebuilding](../bootstrap/README.md).

The Wasm backend ([`wasm_isel`](../selfhost/backend/wasm_isel.ddr) +
[`wasm_bytes`](../selfhost/backend/wasm_bytes.ddr)) lowers verified SSA MIR
directly to Wasm (with only 2 globals and native typed locals). It converts
control flow into structured Wasm blocks, calls into typed Wasm functions
(`call` / per-signature `call_indirect`), and memory accesses into operations on
the module's linear memory. Reachable external declarations become typed imports.
Files and processes belong to the native host API.
