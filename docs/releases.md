# Distributing Dunder

## Dunder 2.9

### 2.9.1

- **Implicit-hook reachability & direct-call verification (`selfhost/hir/hir_body.ddr`, `selfhost/mir2/mir_check.ddr`, `selfhost/ssa/ssa_verify.ddr`, `selfhost/backend/{ssa_driver,ssa_fragments,arm64_abi,x86_isel}.ddr`, `tests/suites/test_cli.ddr`)**:
  - Unified implicit compiler hook matching (`eq`, `cmp`, `str`, `hash`, `format_float_bits`) behind a single zero-allocation predicate `hb.is_implicit_synth_hook_name` across test-mode pruning (`mir_check`), MIR/HIR codegen reachability (`ssa_driver`), and incremental fragment roots (`ssa_fragments`), fixing cross-module `@derive(Eq)` and `Ord`/`str` hooks on `Option<T>` / `Result<T, E>` in `dunder test` (#2).
  - Extended `ssa_verify.verify_program` to verify every reachable direct `.Call` resolves to an emitted function and emitted `TRAP_UNREACHABLE` (`106`) in ARM64 and x86-64 codegen instead of silently omitting unresolved direct calls.
- **Semantic target predicates & canonical read-only intrinsic borrows (`selfhost/target.ddr`, `selfhost/hir/hir_body.ddr`, `selfhost/mir2/mir_build.ddr`, `selfhost/ssa/{ssa_runtime,ssa_lower,ssa_expand}.ddr`, `selfhost/backend/{xtensa_isel,ssa_fragments}.ddr`, `tests/suites/{test_native_manifest,test_safety_checks}.ddr`)**:
  - Added `targets.is_x86_64` and `targets.is_32bit` and replaced raw platform-ID comparisons in `ssa_runtime` and `ssa_lower`, restoring identical aligned-`Box`, `exp_drop`/`exp_clone`, and `FnOnce`-free codegen on `arm64-ios`, `arm64-ios-simulator`, `arm64-android`, and `esp32`.
  - Centralized read-only intrinsic argument borrows in `hb.intrinsic_arg_borrows`, fixed `INTRINSIC_MAP_GET_OR` miss deep-cloning, guarded `custom_str` discovery against `MoveVal` receivers, added `RT_STR_RETAIN` for Xtensa `INTRINSIC_TO_STR(.String)`, and bumped `FRAGMENT_VERSION` to `7`.
- **Strict `task scope` ownership & DoD memory lifecycle (`selfhost/hir/hir_builtins.ddr`, `selfhost/mir2/mir_build.ddr`, `selfhost/ssa/{ssa_ir,ssa_lower,ssa_runtime,ssa_opt}.ddr`, `selfhost/backend/{arm64,x86}_{abi,runtime,intrinsics,isel}.ddr`, `docs/tasks.md`, `tests/suites/{task_source_cases,test_safety_checks}.ddr`)**:
  - Enforced `move` on `s.spawn(...)` arguments for `MoveVal` worker parameters and recursive `TF_RESOURCE`/`TF_DISPOSE` inputs (including structs wrapping `@resource` and `&r`), and fixed `mir_build` to borrow temporary `shared` expressions so they drop once after `TaskScopeJoin`.
  - Packed a 2-owner `u32 rc` + `u32 closed` lifecycle into reserved `TaskNode[0..7]` (`RT_TASK_RELEASE`, `Drop` on `Task<T>`) and stored a flat contiguous N-argument per-task cleanup table in unused `TaskNode[120]` (ARM64) / `[216]` (x86-64) with zero `TaskNode` size growth (368 B / 256 B).
  - Wired per-argument clone/drop/box-free cleanup, full `drop_syms` lookup for x86-64 unawaited `res_drop_fn`, unconditional freeing of `ScopeHdr`, workspace buffers, `stk_args_ptr`, and `sret_buf`, and `--check-leaks` exemption for persistent `PoolWorker` records — verified with `--check-leaks` (`0` leaks) on macOS ARM64, Linux ARM64, and Linux x86-64.

### 2.9.0

- **Data-oriented language & compiler upgrades (`selfhost/{frontend,hir,mir2,ssa}/*`, `tests/suites/test_dod_compiler.ddr`)**:
  - Added first-class mutable sub-slices `&mut [T]` (`&mut arr[lo..hi]`, coercions from `&mut []T`/`&mut [T; N]`/POD `region` slices and down to `&[]T`, auto-reborrowing, pure-SSA bounds-checked `.split_at_mut(mid) -> (&mut [T], &mut [T])`, and `unsafe` `slice_view` / `slice_view_mut`), full `const` generics (`const N: usize`, `const FLAG: bool`, `[T; N]`, `[T; R * C]`, brace expressions, inferred & explicit args), compile-time `needs_drop(T) -> bool`, generic `@repr(align(N))` propagation, and `region` `&[]Pod` / `&mut [Pod]` views for `!needs_drop(T)` structs.
  - Upgraded `task scope (shared ...)` to borrow `@resource` / `@resource(dispose)` `Sync` handles and explicit `shared &place` zero-copy with full MIR2 borrowck locking until `TaskScopeJoin` (preserving legacy snapshot semantics for plain non-resource by-value `shared`), eliminated hidden `INTRINSIC_CLONE` on read-only `for s in strings`, expanded `W1009` to `RwLock`/`Barrier`/`WaitGroup`, added `W1010` deprecation lint for untyped `ptr` APIs, and fixed three soundness bugs: aggregate `Fn` closure `.clone()` retaining closure envs, `for` loops never destructively moving out of borrowed slices returned by calls, and `unsafe` `@resource(dispose)` destructuring suppressing `dispose()`.
  - Added carry/borrow intrinsics, POD SROA, `U128`/`I128`, and hardware AES/CLMUL support across the compiler and stdlib.
- **Runtime RC, `ThreadArena`, over-alignment & `std.thread` data parallelism (`selfhost/backend/*`, `stdlib/thread.ddr`, `tests/suites/test_dod_runtime.ddr`)**:
  - Added sound single-owner `rc == 1` non-atomic drop fast paths on `string` and `ClosureEnv` (x86-64 TSO load, ARM64 `ldar`), atomic ARM64 `ClosureEnv` RC, and zero-retain moves for owned `Option<string>` / `Result<string, E>` `unwrap*`.
  - Fixed x86-64 `ThreadArena.next_arena` offset, added global cross-thread freelist reclamation and `extern "C" fn` / `std.thread` arena recycling (`__dunder_rt_arena_release`), wired `TaskScopeJoin` to free `SHARED_CLONE` snapshots (`ScopeHdr` 96 B), added dynamic stack-slot and `[]T` over-alignment (`> 16 B`), and added 64-bit `sys.atomic_*_i64` lowering in `wasm_isel.ddr` and `xtensa_isel.ddr`.
  - Added `std.thread.{scope_slice, scope_mut_slice, SliceScope, MutSliceScope, par_for, par_for_shared, par_for_slice, par_for_slice_mut}` alongside structured scoped threads (`scope`, `scope_ref`, `scope_bytes`).
- **x86-64 codegen, compile speed & borrowck/leak safety checks (`selfhost/{backend,ssa,hir,mir2,driver}/*`, `tests/suites/test_safety_checks.ddr`)**:
  - Added multi-pass rel8 branch relaxation, bounded `movdqu` copy/zero loops, liveness-driven `LOC_MEM_HOME` stack-slot reuse (`-22.8%` selfhost binary size), runtime-CPUID AVX2 256-bit integer vectorization (with SSE2 fallback), general SysV sibling TCO, zero-STLF GP↔XMM `movq`, memory-operand folding, and IEEE-exact `minsd`/`maxsd`.
  - Delivered Phase B compile-time optimizations (runtime arena/empty-array sentinel, raised x86-64 `ThreadArena` to 256 KiB / 15 classes, parallel HIR lowering, guided work-stealing, 1-pass acyclic dominators, zero-copy in-place ELF/DWARF packaging) and split monoliths (`x86_isel`, `arm64_isel`, `hir_expr`, `ssa_opt`) into acyclic DAGs.
  - Added `--check-leaks` (atomic alloc/free tracking, exit `113`) and always-on small-slab double-free / `RC_FREED` trap `110` detection across x86-64 and ARM64, fixed the synthesized Darwin `--worker` test runner calling `read`/`write`/`__error` as `Direct` instead of `Extern`, fixed ARM64 over-aligned `[]T` `align`/`moved_prefix` header offset collision at `[hdr+28]` (which skipped dropping `CachePadded<T>` elements), fixed ARM64 `--runtime-profile` `release_calls` and `__dunder_rt_alloc_try` accounting, fixed `ssa_runtime` reachability BFS ignoring `ClosureMake` closure bodies (which could omit `exp_clone`/`exp_drop` helpers for types cloned only inside closures), fixed HIR `if`/`match`/block lowering prematurely coercing owned `string`/`[]T` branch temporaries to `&str`/`&[]T` inside branch scopes (`E4003`), fixed `Option`/`Result` `unwrap_or`/`unwrap_or_else` missing HIR type checks (`E3001` instead of `E9001`), fixed MIR2 `ForRange` wildcard loops (`for _ in 0..n`) mistyping non-`i32` integer bounds as `i32` (`E9001`), fixed attached `@test { ... }` blocks crashing (`trap 103`) on parameter-shadowing locals while wiring full table-row/loop/assertion lowering and execution into `dunder test`, refined `mir_escape` raw-pointer escape tracking (eliminating false-positive `E4005` on non-escaping pointer arithmetic/reads, `ffi.copy_bytes`, POD field writes, indirect `extern "C"` handles, self-referential `&mut` storage, stack-local `&mut` out-params, `?` error extraction, and deep `&mut FnMut` chains while preserving sound cross-param/static/return escape rejection), and closed safe-code UAF/aliasing holes and leak/double-free bugs across MIR2/SSA/HIR.
- **Typed-pointer migration & pure-Dunder OS layer (`stdlib/sys/posix.ddr`, `selfhost/{raw_mem,driver/os_extern}.ddr`)**:
  - Eliminated public untyped `ptr` APIs across `stdlib/`, centralized POSIX bindings in `stdlib/sys/posix.ddr`, unified Windows CRT bindings on `ucrtbase.dll`, deleted 31 obsolete `__sys_*` intrinsics/stubs and 8 dead `__sync_*` intrinsics, decoupled Stage-0 untyped `ptr` calls via `raw_mem` and `os_extern`, and switched Linux `vm`/`time`/`sys` reads to zero-copy direct syscalls.
  - Stripped `@test`/`@cfg(test)` items from `selfhost/bundled.ddr` during embedding.
- **Unified `std.sync` & major standard library expansion (`stdlib/*`, `selfhost/driver/modules.ddr`, `tests/suites/test_dod_{sync,stdlib}.ddr`)**:
  - Overhauled `std.sync` with 7-class `SyncSlab`, unified `Arc<T>` and `Published<T>` (`from_arc`, `publish_arc`, `load -> Arc<T>`, 16-stripe 64B-padded readers), writer-preferring `RwLock<T>` (futex / Windows `SRWLOCK`), reusable `Barrier`, `WaitGroup`, `MemOrder`, `sync.fence`, zero-heap inline `Atomic{U32,I64,U64,Bool}Cell`, and `@repr(align(64)) CachePadded<T>`.
  - Added pure-Dunder `std.compress` (DEFLATE/zlib/gzip), `std.hash.crc32` (replacing external `gzip` subprocesses in `tar.ddr`), `std.url` (RFC 3986), `std.crypto.roots` (cross-platform system CA loader), `std.fs.Mmap` + rich `DirEntry`/`read_dir`, `std.intern` (`StringInterner`, `Sym`), and `std.deque` (`Deque<T>`, `RingBuf<T>`).
  - Added capability-free `std.crypto.core`, X25519, AES-128-GCM, SHA-1/384, HMAC/HKDF, PEM decoding, and SIMD ChaCha20; implemented full Windows Winsock2, cross-platform `Poller`/`PollerWaker` reactor (`kqueue`/`epoll`/`WSAPoll`), and zero-alloc server I/O in `std.net`.
  - Converted `std.bytes` to pure-Dunder SIMD (zero libc), added `@no_alloc` parsers and civil date formatting in `std.parse`/`std.time`, unified read-only `&str` parameters and `Result` conversions across stdlib, upgraded `std.alloc` (`FrozenArena<A>`, `StrSpan`, `ArenaRef`/`ArenaSlice`, `Bump::mark()/rewind()`, `@no_alloc FixedBufAllocator`, `SecondaryMap`, `Pool::ids/values_mut/retain`, Windows `System` `VirtualAlloc`) and `std.sparse` (paged `SparseSet<T>`, `BitSet` set ops), added zero-alloc `std.path.*_view` helpers, and completed `std.simd` `from_slice`/`copy_to_slice` across all 7 vector types.
- **Expanded 12-target fuzzing suite & test registration (`tools/fuzz/*`, `tools/verify.ddr`, `tests/suites/test_fuzz.ddr`, `docs/fuzzing.md`)**:
  - Added `borrowck`, `leak`, `diff-x86`, and multi-threaded `concurrency` fuzz targets (`gen_{borrowck,leak,x86,concurrency}.ddr`), upgraded structure-aware mutation and signature-normalized ddmin shrinking, expanded `eval_stdlib` with differential state-machine oracles for all new DoD containers, and registered `test_safety_checks` and `test_dod_{compiler,sync,stdlib,runtime}` in `tools/verify.ddr`.

## Dunder 2.8

### 2.8.4

- **Token-efficient, LLM-actionable compiler diagnostics (`selfhost/frontend/`, `selfhost/hir/`, `selfhost/mir2/`, `selfhost/driver/`, `selfhost/backend/`, `docs/diagnostics.md`)**:
  - Improved diagnostics across lexing, parsing, HIR, MIR2, driver, and LSP with clearer messages, secondary `note:` locations, and targeted `help:` fixes.
  - Added 1-based `line`/`col` (and `note_line`/`note_col`) fields to `--agent` NDJSON diagnostics, capped stderr output at 50 errors with a `dunder explain` summary line, and expanded `W1001`–`W1008` warnings (`W1004` unreachable code, `W1005` unused `mut`, `W1006` discarded `Result`/`Option`/`@resource`, reserved `W1007`, and `W1008` suspicious self-assign/self-compare).
- **Pure-Dunder `std.crypto` without `dlopen` & fuzz-driven stdlib fixes (`stdlib/crypto.ddr`, `stdlib/crypto/`, `stdlib/{array,io,set,time}.ddr`, `selfhost/driver/tar.ddr`, `tools/fuzz/targets.ddr`)**:
  - Replaced OpenSSL and `libargon2` `dlopen` dependencies in `std.crypto` with constant-time pure-Dunder implementations under `stdlib/crypto/` (SHA-512, BLAKE2b, bitsliced AES-256-GCM, ChaCha20-Poly1305, Argon2id v19, Ed25519 over 5×51-bit GF(2^255-19)), exposing `sha512`, `sha512_hex`, `hmac_sha512`, `blake2b`, `blake2b_keyed`, `chacha20_poly1305_seal`/`open`, and `argon2id_hash_with_params` with static Linux ELF and `wasm32-wasi` support.
  - Fixed `i64`/`i32` overflow traps in `std.io` `Cursor::seek` and `std.time` (`UnixTime::as_millis`/`sub_millis`, `utc_from_unix`, `pad4`, `format_rfc3339_ms`), guarded `std.array` `partition`/`partition_by` against OOB on non-strict-weak comparators, cleaned tombstones after `std.set` `Set::retain`, made the `tar.ddr` archive unit test independent of `readdir` order, and expanded `tools/fuzz/targets.ddr` `eval_stdlib` oracles.
- **Repository cleanup (`packages/`, `docs/`, `tests/`, `tools/`)**:
  - Removed in-repo `packages/` (`cli`, `http`, `http_client`, `log`, `sqlite`, `zlib`), their dedicated docs/test suites, and unused C dev dependencies from `tools/verify-selfhost.sh` to keep the repository focused on the compiler and standard library.

### 2.8.3

- **HIR `.MethodCall` borrow-check false-positive fix (`selfhost/hir/hir_builtins.ddr`, `tests/hir_units.ddr`)**:
  - Removed two erroneous recursive checks in `hir_expr_mutates_place` and `hir_expr_mutates_local` that treated `e.a` on `.MethodCall` nodes as a caller `expr_id` rather than a global `fn_id` (or negative `INTRINSIC_ARR_*` ID). When a method's `fn_id` happened to equal an unrelated mutating `expr_id` in the caller, indexed array assignments and borrowed call arguments could falsely fail with `E4003` (`compute mutations before assigning an array element`). Receiver and argument expressions are already traversed via `buf.expr_list[e.arg_start..e.arg_start + e.arg_len]`.
  - Added `hir_method_call_fn_id_never_treated_as_expr_id` in `tests/hir_units.ddr` verifying that a `.MethodCall` whose `fn_id` collides with a mutating `expr_id` is not misclassified while real mutations in arguments and mutating array intrinsics are still detected.

### 2.8.2

- **SysV x86-64 leaf-frame elision soundness fix (`selfhost/backend/x86_isel.ddr`, `tests/suites/test_no_alloc.ddr`)**:
  - Fixed a regression in `v2.8.1` where `can_elide_leaf_frame_x64` elided `push rbp; mov rbp, rsp` on SysV x86-64 leaf functions whose instructions or intrinsics still wrote to `[RBP + ra.scratch_save_off]` (variable shifts/rotates saving `RCX`, integer div/mod saving `RAX`/`RDX`, unsigned checked multiplication, pointer-mode SIMD, and pair `Select`/`Copy`/`ConstBlob`), adjusted `RSP` (`FnPtr -> ClosureEnv` / `RegionSlice -> Array` casts), or emitted inline traps without establishing a frame (signed `abs`, missing terminator). Because `RBP` still pointed to the caller's frame, those scratch saves corrupted callers' spilled locals on Linux x86-64 (manifesting as out-of-bounds trap `103` in `gvn_fold_binary` and segfaults).
  - Added `check_leaf_frame_caller_preservation` in `tests/suites/test_no_alloc.ddr` exercising leaf helpers with variable shifts/rotates, div/mod, unsigned checked multiplication, and signed `abs` called from a high-register-pressure spilling caller.

### 2.8.1

- **Interprocedural `@no_alloc` inference, `stdlib` annotations & on-demand allocator imports (`selfhost/hir/`, `selfhost/backend/`, `stdlib/sys.ddr`, `stdlib/simd.ddr`)**:
  - Added fixed-point interprocedural `@no_alloc` inference so leaf and helper functions no longer need manual coloring while `@no_alloc` enforces allocation-free contracts at boundaries.
  - Annotated `stdlib/sys.ddr` intrinsics (`linux_syscall`, `atomic_*`, `fp_*`, `envp`) and all 7 `stdlib/simd.ddr` impl blocks with `@no_alloc`.
  - Omitted `calloc`/`free` host imports in `--staticlib`/`--dylib` outputs whenever no heap allocation is reachable, and added direct ARM64/x86-64 Dunder-to-`extern "C"` HFA/SSE struct call ABI support.
- **ARM64 & x86-64 SIMD codegen, `.mul_hi` intrinsic, and vectorized memory stubs (`selfhost/backend/arm64_enc.ddr`, `arm64_isel.ddr`, `x86_isel.ddr`, `selfhost/ssa/ssa_opt.ddr`, `selfhost/hir/`)**:
  - Added ARM64 paired `ldp q`/`stp q` NEON fusion and upgraded `__dunder_rt_memcpy`, `__dunder_rt_memzero`, and `__dunder_rt_mem_eq` with 128B/64B NEON loops + branchless `<=64B` handling.
  - Enabled SysV x86-64 `REPR_VEC128` register allocation (`XMM0..XMM13`) and SSA SROA promotion, register-only SSE2 splats, and 128B/64B + branchless `<=64B` SSE2 memory stubs (`__dunder_mem_copy`, `__dunder_mem_zero`, backward `mem_copy`, 64B `mem_equal`).
  - Added the widening-multiply `.mul_hi` intrinsic (`umulh`/`mul`) across HIR, const-eval, ARM64, x86-64, and Wasm32.
- **Frameless tail-calls, 1-instruction export thunks, SysV x86-64 leaf frames, pure-inline ARM64 `atomic_cas`, and Linux x86-64 syscalls (`selfhost/backend/arm64_isel.ddr`, `x86_isel.ddr`, `regalloc.ddr`)**:
  - Added frameless sibling tail-calls (`b _callee` / `jmp callee`) and 1-instruction direct pass-through tail-call thunks for `extern "C"` exports on ARM64 and SysV x86-64, plus tail-call regalloc liveness (`term_is_tail_return_call`) so cold-path helper calls no longer spill callee-saved registers on hot fast paths.
  - Added SysV x86-64 leaf-frame elision (`can_elide_leaf_frame_x64`), eliminating `push rbp`/`sub rsp` frames on pure register/SIMD/pointer leaf functions.
  - Switched ARM64 `atomic_cas`/`atomic_cas_u32` to non-allocatable scratch registers (`X0`/`X1`/`X2`/`X16`/`X17`) and marked them pure-inline in `regalloc.ddr`.
  - Added 17 missing Linux x86-64 POSIX syscall translations (`getdents64`, `getcwd`, `faccessat`, `readlinkat`, `clock_getres`, `getuid`/`gettid`, etc.) to `__dunder_xlat_syscall`.

### 2.8.0

- **x86-64 persistent `task scope` worker thread pool & faster clean self-builds (`selfhost/backend/x86_isel.ddr`, `selfhost/frontend/lexer.ddr`, `selfhost/hir/`, `selfhost/mir2/`, `selfhost/ssa/`)**:
  - Ported the persistent `task scope` worker thread pool to Linux x86-64 (`pthread`) and Win64 (`SRWLOCK`/`CONDITION_VARIABLE`) with warm `ThreadArena` recycling across scopes.
  - Added table-driven lexing + `extend_range` interning, parallel HIR arena remapping, per-worker `MirBody`/`Builder` reuse with wave-parallel lazy `mir_escape`, ARM64 SP-relative addressing with O(N) stack slot reuse, and zero-churn `ArmBuf`/`FnCodegen` + `memcpy` code emission — bringing clean 10-worker self-builds down to **~289–302 ms** and cutting peak RSS by **−254 MB** (−26.4%).
- **Dead-strippable static libraries (`selfhost/backend/macho.ddr`, `selfhost/backend/elf.ddr`, `selfhost/backend/object_module.ddr`)**:
  - Enabled dead-strippable `.a` static libraries via Mach-O `MH_SUBSECTIONS_VIA_SYMBOLS` and ELF per-function `.text.<fn>` sections so linkers can strip unreferenced functions cleanly.
- **ARM64 TBI/MTE tagged pointer safety & iOS/Android fixes (`stdlib/`, `packages/sqlite/`, `selfhost/`)**:
  - Switched pointer-to-`i64` conversions across stdlib, `packages/sqlite`, and the compiler to unchecked bitwise conversions so bit-63-set tagged pointers (e.g. ARM64 Android Scudo TBI/MTE) never trigger trap `101` overflow checks, and fixed Linux `mmap` error checks to test the `-4095..-1` `-errno` range.
  - Fixed iOS `std.sync` public POSIX futex + `ios_futex_wait` parameter-escape false positive (`E4005`) and Android `std.thread` `_SC_NPROCESSORS_ONLN` CPU detection.
- **Safe standard library expansion, `dunder skill` CLI & unsafe reduction (`stdlib/`, `selfhost/driver/skill.ddr`, `selfhost/embed.ddr`, `tools/`)**:
  - Added `str.as_ptr()`, safe `std.thread.spawn`, `std.time.local_utc_offset_secs()`, UDP multicast/reuse options, UTF-8 char-boundary helpers (`is_char_boundary`, `floor_char_boundary`, `slice_floor`), `sys.exit(code)`, safe `fs.temp_dir_in`, `fs.copy_file` (CoW fast path + streaming fallback), `fs.read_link`, `process.current_exe`, `process.signal_pid`, and `sys.fuzz_cov_word(word_index) -> u64`.
  - Added the built-in `dunder skill` subcommand (`--list`, `--all`, `--check`, `--write`) backed by embedded docs in `selfhost/bundled.ddr`, with automated freshness verification in `dev.sh`, `verify-selfhost.sh`, and `release.sh`.
  - Eliminated `capability unsafe` from 14+ files across `tools/` (0 `capability unsafe` files remaining in `tools/`), `packages/http`, `selfhost/`, and `tests/`, and pruned obsolete legacy code and fixtures.
- **Lock-free `--time-passes` SSA pass profiler & fuzz-driven soundness fixes (`selfhost/ssa/ssa_opt.ddr`, `ssa_runtime.ddr`, `selfhost/mir2/mir_build.ddr`, `selfhost/hir/`, `selfhost/backend/`)**:
  - Added `--time-passes` with lock-free per-worker accumulators in `OptStageCScratch` reporting per-pass CPU time, invocation/change counts, instruction/block deltas, worst straggler function, and `dom_rebuild` counts/time with zero overhead when disabled and byte-identical output.
  - Fixed a borrowed-callable drop soundness bug discovered by differential fuzzing (`--mir=on` vs `--mir=off`): borrowed `ClosureEnv` types (`&Fn(...)` / `&mut FnMut(...)`, `TF_CLOSURE_BORROWED`) are now excluded from MIR2/SSA/backend drop eligibility so dropping borrowing structs never reads adjacent stack memory as a closure refcount (`SIGBUS`) or prematurely releases an owned closure.
  - Fixed nested generic closure monomorphization/substitution and `E4005`/`E5002` false positives, with regression tests in `tests/suites/test_dod_lang.ddr` and `tests/suites/test_profile_and_incremental.ddr`.

## Dunder 2.7

### 2.7.4

- **Persistent ARM64 `task scope` worker thread pool (`selfhost/backend/arm64_enc.ddr`, `selfhost/backend/arm64_isel.ddr`)**:
  - Replaced per-spawn `pthread_create` / `pthread_join` round-trips with an elastic persistent worker pool (`__dunder_rt_task_spawn`, `__dunder_rt_task_wait`, and persistent worker loop in `__dunder_rt_pthread_trampoline`, caching up to 64 detached workers, emitted only when a binary actually spawns tasks so single-threaded/no-alloc binaries pull zero `libpthread` imports).
  - Workers keep their warm `ThreadArena` across tasks, park via a short `yield`-hint spin followed by per-worker `pthread_cond_wait`, and wake joiners via a lock-free `dmb ish` + atomic waiter check (**3.24× faster** `task scope` spawn/join microbenchmark: `13.4 ms` → `4.1 ms` across 1,600 spawns).
- **x86-64 runtime allocator parity & codegen improvements (`selfhost/backend/x86_isel.ddr`, `tests/x86_isel_units.ddr`)**:
  - Upgraded both Linux x86-64 and Win64 `__dunder_alloc` / `__dunder_free` to exact `pow2 + 16B` size classes (`0..11`, payloads `16B..32 KiB`, `(16 << idx) + 16`), added `ThreadArena` recycling (`bss_alloc_pool_off`) in `__dunder_rt_pthread_trampoline` on Linux & Win64, and added a zero-length fast skip in `__dunder_arr_grow` / `__dunder_arr_try_grow`.
  - Fused single-use `FieldAddr + Load/Store` into direct `[base + (foff + disp)]` memory operands (eliminating redundant `lea`), fused single-use integer `Binary(cmp) + Select` into direct `cmp`/`test` + `cmovcc` (eliminating `setcc + movzx + test`), folded `Select(bool_cond, 1, 0)` / `(0, 1)` without branches, made spilled-condition `Select` branchless when the result lives in a register, and guarded `RCX` spill/reload around variable shifts/rotates with live-across checks — shrinking the cross-compiled `x86_64-linux` self-hosted compiler binary by **12.3 KiB** (`14,184,488` → `14,172,216` bytes) even after adding the arena pool runtime.
- **Compiler pipeline speedups (`selfhost/ssa/ssa_ir.ddr`, `ssa_opt.ddr`, `selfhost/backend/regalloc.ddr`, `selfhost/frontend/sources.ddr`)**:
  - Reused buffer lengths/capacities across `compute_preds`, `compute_doms_into_ex`, `doms_build_children_and_euler`, `compute_dom_euler_into`, and `remove_unreachable_blocks_scratch`, and guarded unreachable-block cleanup with `reachable_clean`.
  - Collapsed three full-function GVN scans (`val_slot` propagation + escape scan) into a single `dom.rpo_order` pass, and added O(1) memoized `mem2reg_resolve_addr_slot` so `mem2reg_fused_scan_validate_du` handles 100% of functions in a single pass regardless of block ordering.
  - Replaced full-instruction scans for dying-operand coalescing hints in `allocate_registers_into` with an O(`n_ord`) walk over `sc.order`, lazy-initialized single-block loop hole arrays only when a candidate loop exists, and pre-reserved `StringInterner::buf` with first/last-byte fast reject in `bytes_match`.
  - Reduced clean `--jobs 10` self-build work by **−193M instructions** and **−130M cycles** vs `v2.7.3` (**−1.01B instructions** and **−420M cycles** vs `v2.7.2`, median `~322–328 ms` on Apple Silicon).

### 2.7.3

- **ARM64 runtime allocator, `ThreadArena` recycling, and NEON `memcpy` (`selfhost/backend/arm64_isel.ddr`, `selfhost/ssa/ssa_runtime.ddr`)**:
  - Upgraded the ARM64 slab allocator to exact `pow2 + 16B` size classes (`(16 << idx) + 16` for `16B..256 KiB` payloads), eliminating ~50% slab waste on power-of-2 array headers and `Vec`/`Map`/`string` buffers (32B array headers now fit in 48B instead of 64B).
  - Added a `ThreadArena` recycling pool in `__dunder_rt_pthread_trampoline` so `task scope` worker threads reuse warm freelists and bump slabs across scopes instead of `mmap`/faulting fresh 4 MiB arenas on every scope (**−23.2% peak RSS** and **−17.7% page reclaims** on clean self-builds).
  - Added `__dunder_rt_alloc_uninit` for array headers and backing buffers, a zero-length skip in `__dunder_rt_arr_grow` / `__dunder_rt_arr_try_grow`, and upgraded `__dunder_rt_memcpy` 64-byte NEON loops to `ldp`/`stp` (8 instructions per 64B).
- **Zero-codegen-loss SSA pass speedups (`selfhost/ssa/ssa_opt.ddr`)**: Reused `LicmScratch` buffers in `pass_loop_field_promote`, added O(1) non-`@inline` metrics and `ssa_const_int` lookups, zero-allocation pre-filters for `pass_loop_addr_lsr`, `pass_ilp_reassoc`, and `pass_loop_bce_version`, and true loop-header gating (which also shrank ARM64 `__text` by 288 bytes by preserving shifted-operand fusion).
- **Fuzz-driven soundness & typechecking fixes (`selfhost/ssa/ssa_ir.ddr`, `ssa_lower.ddr`, `ssa_opt.ddr`, `selfhost/hir/hir_expr.ddr`)**:
  - Tagged `wrapping_add` / `wrapping_sub` / `wrapping_mul` with `BINARY_FLAG_WRAPPING` in SSA so `pass_check_elision`, `pass_loop_bce_version`, and `pass_loop_addr_lsr` never infer non-negativity or non-overflow across wrapping arithmetic (fixes unsound elimination of checked signed-to-unsigned casts found by differential fuzzing).
  - Rejected non-`bool` operands to unary `!` and non-signed-numeric operands to unary `-` in HIR typechecking with `E3001` instead of reaching SSA verification.
  - Fixed SysV x86-64 `ConstBlob(aux=4)` lowering (`selfhost/backend/x86_isel.ddr`) to store 16-byte `REPR_PAIR` SIMD constants via `store_pair_halves` instead of writing to `LOC_MEM_HOME` offset 0.
- **Performance roadmap (`docs/performance.md`, `docs/next-steps.md`)**: Updated clean-build target to **1M LOC/s** alongside C/C++-class runtime performance (**≤ 1.10× geomean** vs Clang `-O3`).

### 2.7.2

- **Expanded ARM64 SIMD register allocation (`selfhost/backend/regalloc.ddr`, `selfhost/backend/arm64_isel.ddr`)**: Unified physical FP/NEON register reservation (`fp_vec_busy`) so scalar FP (`d0..d15`) and 128-bit SIMD (`v0..v15`) never collide, expanding the ARM64 vector register pool from `v19..v31` (13 registers) to `v19..v31`, `v0..v7`, and `v8..v15` (29 allocatable non-call-crossing vector registers, automatically saving/restoring AAPCS64 callee-saved `d8..d15` when `v8..v15` are used).
- **Direct addressing-mode lowering for `.byte_add` / `.byte_sub` / `.byte_offset` (`selfhost/ssa/ssa_expand.ddr`, `selfhost/backend/regalloc.ddr`, `arm64_isel.ddr`, `x86_isel.ddr`, `wasm_isel.ddr`, `xtensa_isel.ddr`)**: Removed the checked `usize -> i64` expansion from `ssa_expand.ddr` and lowered byte-offset pointer arithmetic directly on par with `.add` / `.sub` / `.offset` across all backends, including ARM64 Fusion C (`[base, #imm]` / `[base, idx]`, optional noop pointer-cast passthrough, and `V128` load/store offset fusion) and x86-64 `lea`.
- **Loop field promotion across cold calls (`selfhost/ssa/ssa_opt.ddr`)**: Extended `pass_loop_field_promote` to register-promote hot `&mut Struct` and local stack-slot fields in loops containing cold/conditional calls (verified via call-free cycle analysis), emitting writebacks before cold calls and reloads on loop-internal continuations while keeping the fast path free of memory traffic, and increased the per-loop field cap to 10.
- **ARM64 NZCV flag reuse across `csel` / `cset` (`selfhost/backend/arm64_isel.ddr`)**: Added conservative per-block NZCV condition tracking across flag-preserving instructions to eliminate redundant `cmp reg, #0` before shared-condition `Select` / `!cond` sequences, and lowered `Select(bool_cond, 1, 0)` directly without redundant `cmp` + `cset`.
- **Constant-pool 16-byte SIMD literals & post-pruning `@inline` calibration (`selfhost/ssa/ssa_ir.ddr`, `ssa_opt.ddr`, `ssa_verify.ddr`, `ssa_fragments.ddr`, `arm64_isel.ddr`, `x86_isel.ddr`, `wasm_isel.ddr`, `xtensa_isel.ddr`)**:
  - Added `pass_const_vec_pool` and `ConstBlob(aux=4)` (`f.const_vecs_lo/hi`) to lower constant 16-byte SIMD constructors (`V128::new`, `U8x16::from_bytes`, etc., including across 16-byte aggregate load/store copies) to deduplicated 16-byte aligned `.rodata` loads (`adrp` + `ldr q` / `movi #0` on ARM64, RIP-relative loads on x86-64) with LICM hoisting, GVN CSE, and dead stack-slot/store elimination.
  - Added Stage A constant `Branch` folding (`fold_const_branches_stage_a`) and unreachable block pruning prior to `pass_inline`, excluded `Nop`s from inline instruction counts, and calibrated `INLINE_HINT` (`@inline`) thresholds so small `@inline` helpers guarded by `target_is(...)` are measured only on active-target code.
- **Regression tests (`tests/ssa_units.ddr`, `tests/arm64_isel_units.ddr`)**: Added SSA IR and live ARM64 execution coverage for 24-vector NEON allocation alongside callee-saved `f64`s, `.byte_add`/`.byte_sub` lowering, cold-call loop field promotion, multi-use NZCV reuse, constant-pool vector literals, and post-pruning `@inline`.

### 2.7.1

- **Scoped `TypeParam` trait-method resolution (`selfhost/hir/hir_builtins.ddr`, `selfhost/hir/hir_expr.ddr`)**: Fixed `resolve_type_param_method_ret` (`lower_method_call_expr`) to resolve method return types against the receiver type parameter's declared trait bounds (on the function/method, enclosing `impl`, owner `struct`/`enum`, `where` predicates, and `Self` in trait defaults, including supertraits) rather than scanning every trait in the compilation unit globally. Prevents return-type collisions when unrelated traits define same-named methods (such as `std.io.Write::flush` vs. a user `Backend::flush` trait).
- **Regression tests (`tests/hir_units.ddr`)**: Added `hir_type_param_trait_method_disambiguates_by_bound` verifying generic wrappers over distinct traits sharing method names resolve their exact return types without interference.

### 2.7.0

- **Versioned package registries & SemVer resolution (`selfhost/driver/semver.ddr`, `registry.ddr`, `manifest.ddr`, `git_dependencies.ddr`, `dependencies.ddr`)**:
  - Added full SemVer 2.0 parsing, comparison, and Cargo/npm-style version requirement matching (`^`, `~`, `=`, ordering comparators, wildcards, prereleases, and bare shorthand requirements in `[dependencies]`) for both flat names and scoped `@org/pkg` packages.
  - Added `[registries]` in project and virtual workspace `dunder.toml` manifests as well as `$DUNDER_HOME/config.toml` and `$DUNDER_HOME/credentials.toml` (`0600`), environment overrides, sparse NDJSON indexes with `ETag` / `If-None-Match` (`304`) caching, `dunder.lock` v2 (`[[package]]` + `[[git]]` with backwards-compatible v1 loading), transitive major-version-aware unification, `--offline` / `--locked` / `--update`, and mandatory SHA-256 tarball verification.
- **Custom stores & built-in HTTP/1.1 registry server (`selfhost/driver/tar.ddr`, `store_server.ddr`, `registry_cli.ddr`, `driver.ddr`, `shim.ddr`)**:
  - Implemented deterministic pure-Dunder USTAR `.tar.gz` archiving and extraction with path-traversal, duplicate, bomb-limit, and symlink defenses.
  - Added `file://` and HTTP/1.1 custom store support (`dunder store init`, `dunder store serve` with bearer-token auth, `--read-only`, `--public-url`, conditional `ETag` responses, yank/unyank, and search) alongside `dunder add`, `dunder pack`, `dunder publish`, `dunder yank`, `dunder login`, `dunder search`, and zsh completion updates.
- **Minimum compiler version enforcement (`manifest.ddr`, `cli.ddr`, `dependencies.ddr`)**:
  - Added optional `dunder = "2.7"` constraint checking across root projects, virtual workspaces, and local/Git/registry dependencies.
- **Verification & documentation (`tests/suites/test_registry.ddr`, `tests/all_units.ddr`, `tests/suites/test_tooling_cli.ddr`, `docs/dependencies.md`)**:
  - Added unit tests across the new driver modules and 12 end-to-end registry scenarios covering local `file://` stores, live HTTP `dunder store serve`, yanking, `--offline --locked`, tamper rejection, and mixed Git+registry workspaces.

## Dunder 2.6

### 2.6.8

- **`ptr` builtin methods (`selfhost/hir/hir_builtins.ddr`)**: Fixed an ICE (`trap 103`) when calling methods on opaque `ptr` values by handling `BuiltinReceiverKind.Ptr` in `plan_builtin_method` (allowing byte/pointer arithmetic, `.addr()`, `.is_null()`, and `.cast()`, while cleanly rejecting typed `.read()` / `.write()` / `.read_unaligned()` / `.write_unaligned()` diagnostics).
- **Integer `.clamp()`, value-range elision & `abs()` (`selfhost/mir2/mir_build.ddr`, `selfhost/ssa/ssa_opt.ddr`)**:
  - Lowered integer `.clamp(lo, hi)` directly to straight-line `BINOP_MAX` + `BINOP_MIN` in MIR2 instead of a trapped `IntrinsicCall`.
  - Expanded SSA value-range analysis (`bce_val_lo_hi`, `bce_max_nonneg_const`) across `MIN`/`MAX`/`ASHR`/`SHR`/`DIV`/`MOD`/`CLZ`/`CTZ`/`Cast`/`Select`, enabling narrowing integer cast-trap elision (e.g. `u8(x.clamp(0, 255))`), range-derived bounds-check elision, and branchless `BINOP_MAX(v, 0 - v)` lowering of overflow-free integer `.abs()`.
- **8-byte load/store combining, LICM & loop field promotion (`selfhost/ssa/ssa_opt.ddr`)**:
  - Extended byte-OR load combining and adjacent byte-store combining to 8-byte `u64`/`i64` little-endian and big-endian sequences (`Load(u64)` / `Store(u64)` + `UNOP_SWAP_BYTES`).
  - Improved scalar/container field LICM across non-aliasing stores, tightened `bce_bound_implies` Case 4a for hoisted `Array` handle loads, and added `pass_loop_field_promote` to register-promote loop-carried `&mut Struct` / local stack-slot scalar fields with sound exit and early-return writeback.
- **Regression & runtime tests (`tests/hir_units.ddr`, `tests/ssa_units.ddr`)**: Added coverage for `ptr` byte arithmetic and error diagnostics, `.clamp()` / value-range / safe `abs()` lowering and execution, 8-byte LE/BE load/store combining, and loop field promotion across zero-iteration, early `break`, and early `return` paths.

### 2.6.7

- Fixed an x86-64 codegen bug in `selfhost/backend/x86_isel.ddr` where the `Load + Binary` memory-operand fusion matched `string` values (`size == 8`, `REPR_GP`) and lowered `string + string` concatenation into an integer `add` instruction instead of calling `__dunder_str_concat`.
- Added regression coverage (`x86_load_binary_fusion_never_fuses_string_concat`) in `tests/x86_isel_units.ddr`.

### 2.6.6

`2.6.6` closes ownership, pattern-matching, closure inference, and constant-evaluation gaps across the frontend/HIR/MIR2 pipeline while adding spill-slot reuse, vectorized integer `min`/`max` reductions, alias-aware GVN stack-slot forwarding, and zero-libc standard library fast paths:

- **Ownership, pattern matching & ergonomics (`mir_drop_elab.ddr`, `mir_escape.ddr`, `hir_body.ddr`, `hir_expr.ddr`, `hir_builtins.ddr`, `hir_resolve.ddr`, `mir_build.ddr`, `parser.ddr`)**:
  - Generalized partial-move drop elaboration to track field drop flags recursively across arbitrary struct and tuple nesting depths.
  - Added inclusive/exclusive integer range patterns (`HirPatKind.Range`), strict literal pattern type-checking, sound recursive tuple exhaustiveness (`tuple_matrix_covers`), and 256-bit `u8`/`i8` exhaustiveness checks.
  - Added closure parameter and return type inference from call contexts, type annotations, and `Option`/`Result`/slice/map combinators.
  - Added constant evaluation of integer bitwise, shift, and wrapping methods (including fixed-array lengths in `eval_ast_const_i64_em`), struct-field or-patterns, recursive destructuring with `..` in `:=` and `for`, and tightened raw-pointer escape checks for composite return types and `&mut ptr` out-parameters.
- **Compiler, register allocator, SIMD & stdlib optimizations (`ssa_opt.ddr`, `ssa_fragments.ddr`, `arm64_isel.ddr`, `regalloc.ddr`, `loop_vec.ddr`, `arm64_neon.ddr`, `x86_sse.ddr`, `stdlib/{text,json,hash}.ddr`)**:
  - Eliminated the `O(nb²)` scan in `pass_loop_addr_lsr` via `ssa.ensure_preds` and reused `OptStageCScratch` and per-worker ISel scratch across parallel and serial fragment compilation.
  - Added liveness-based spill-slot reuse (`alloc_spill_slot`) and extended dying-operand coalescing hints to `REPR_FP` and `REPR_VEC128`.
  - Added vectorized `i32`/`u32` `min`/`max` reductions (for both `if`-based `Select` loops and `.min()`/`.max()`) on ARM64 NEON and `i32` on x86-64 SSE2, plus alias-aware stack-slot forwarding in GVN for non-escaped stack slots.
  - Optimized `std.text` (`find`, `replace`, `ascii_case`, `split`, `Lines::advance` with pure zero-libc `find_byte_fast` and bulk `bytes.extend_range`), `std.json` (`write_str` chunked copy, `skip_ws`), and `std.hash` (`Hasher::write_str`).

### 2.6.5

`2.6.5` adds general integer elementwise, reduction, and 4-lane loop-carried SLP auto-vectorization across ARM64 NEON and x86-64 SSE2, broad SSA/regalloc/backend codegen improvements, and LSP inlay hints, while keeping clean parallel self-host builds at ~0.27 s:

- **General integer elementwise, reduction & 4-lane loop-carried SLP auto-vectorization (`loop_vec.ddr`, `arm64_neon.ddr`, `x86_sse.ddr`, `arm64_isel.ddr`, `x86_isel.ddr`, `arm64_enc.ddr`, `x86_enc.ddr`)**:
  - Extended `loop_vec.ddr` with three general target-independent shapes: contiguous integer elementwise loops (`u8`/`i8`/`u16`/`i16`/`u32`/`i32`/`u64`/`i64` arithmetic, bitwise, shift, rotate, and `min`/`max` with runtime alias checks), contiguous `u32`/`i32`/`u64`/`i64` reductions (`wrapping_add`, `and`, `or`, `xor` over arbitrary elementwise DAGs such as dot products and XOR checksums), and general 4-lane loop-carried SLP (`u32`/`i32`/`f32`, 4..24 state variables) with DAG level-order pack discovery, recent-pack lane alignment, shuffle caching, and cycle-safe parallel backedge moves.
  - Added ARM64 NEON emitters (`rev32.8h`, `rev64.4s`, `ext.16b`, `addv.4s`, `shl`/`ushr`/`sshr`/`usra`, `smin`/`umin`/`smax`/`umax`, `mul.8h`/`4s`) and baseline x86-64 SSE2 emitters (`pshuflw`/`pshufhw`, `pshufd`, `pmullw`, `pmuludq` 32-bit multiply, `pcmpgtd` `i32` min/max, zero-STLF in-register GP→XMM packing) with target-aware SLP cost models.
  - Added transitive relational bounds-check facts (`a <= b`) in `ssa_opt.ddr` (`elide_walk` / `bce_bound_implies`) so guards such as `if b.len < n { return }` directly elide inner-loop `b[i]` bounds checks without loop versioning.
- **SSA, register allocation & backend codegen (`ssa_opt.ddr`, `regalloc.ddr`, `arm64_isel.ddr`, `x86_isel.ddr`, `stdlib/sha256.ddr`)**:
  - Promoted straight-line wrapping/rotate/min/max integer intrinsics (`BINOP_ROT_L/R`, `BINOP_MIN/MAX`, `wrapping_add/sub/mul`) into first-class SSA `Binary` instructions with `.rodata` GVN folding, 4-byte LE/BE store combining, max-offset `BoundsCheck` coalescing, and architecture-tuned partial loop unrolling.
  - Added simple-loop lifetime-hole (`dormant_gp`) reuse and spill-density eviction in `regalloc.ddr`, ARM64 pair-parallel `.2s` AoS NEON (`ldp d`/`str d`), `add_ext_uxtw` / `adds+cset` idioms, and leaf `R15` allocation on x86-64, while removing ~1,850 lines of dead code.
  - Fixed an ARM64 `X7` scratch clobber on stack-passed `Agg > 16` parameters.
- **LSP inlay hints (`selfhost/driver/lsp.ddr`, `tests/suites/test_lsp_and_dwarf.ddr`)**:
  - Added `textDocument/inlayHint` support for inferred binding types, closure parameter types, and call-site parameter names.

### 2.6.4

`2.6.4` adds general, overflow-safe loop and 32-bit codegen optimizations across SSA, ARM64, and x86-64 with unchanged self-host compile times, and fixes two x86-64 soundness bugs uncovered by live differential fuzzing:

- **Loop-carried shift-register forwarding, subtracted-index BCE & associative `min`/`max` tree-height reduction (`ssa_opt.ddr`)**:
  - Extended `pass_check_elision_with_dom_scratch` with positive (`>= 1`) value tracking, dominating `OverflowCheck` deduplication, safe `x - c` / `x ± 0` check elision, and `base - 1 < lim` bounds-check elision.
  - Generalized `pass_loop_bce_version` to counted loops starting at any constant `K >= 0`, promoted `a[i - 1]` loads fed by `a[i] = ...` or `a[i]` into loop-carried SSA block parameters guarded by runtime bounds and pointer-distance alias checks, and removed `DomTree` recomputation overhead via a zero-allocation single-block loop pre-filter.
  - Added `reassoc_loop_carried_minmax` to reassociate chained integer `min`/`max` `Select` trees so loop-carried recurrence operands enter at the outermost `Select`, cutting critical-path latency without altering evaluation or overflow-check order.
- **ARM64 32-bit `i32` codegen & `Select` fusion (`arm64_isel.ddr`)**:
  - Added `Binary(CMP) + Select` → `cmp + cset/csel` peephole fusion.
  - Added worker-scratch-reused `needs_sext64` analysis so `TY_I32` `ADD`/`SUB`, `Select`, and comparisons use 32-bit `w`-register instructions (`adds w`, `cmp w`, `cbz w`, `csel w`) and omit redundant `sxtw` whenever no 64-bit consumer reads the value.
- **x86-64 codegen & fuzz-discovered soundness fixes (`x86_isel.ddr`)**:
  - Added `Binary(CMP) + Select` → `cmp + setcc/cmovcc` fusion (with zero-`mov` operand-coalesced `cmovcc` when the destination already holds either branch), non-negative counted `i32` IV recognition to drop redundant `movslq` in SIB indexing, and `Binary(ADD/SUB, idx, c) + IndexAddr + Load/Store` SIB displacement folding.
  - Fixed `INTRINSIC_ARR_PUSH`, `INTRINSIC_ARR_TRY_PUSH`, `INTRINSIC_ARR_POP`, `INTRINSIC_ARR_REMOVE`, `INTRINSIC_PTR_READ`, and `Load`/`Store` for 9–15-byte `REPR_PAIR` and odd-sized (3/5/6/7-byte) structs to store and load exact byte widths instead of over-writing or over-reading 16 bytes across page boundaries.
  - Fixed `INTRINSIC_ARR_TRUNCATE` and `INTRINSIC_ARR_REMOVE` to sign-extend 32-bit `i32` lengths/indices via `load_idx64_into` before 64-bit bounds comparisons so ALU-computed negative `i32` lengths reliably trap `103`.
- **Verification & fuzzing (`tests/ssa_units.ddr`, `tests/suites/test_phase1_ergonomics.ddr`, `tools/fuzz/gen.ddr`)**:
  - Added SSA and runtime regression tests covering shift-register loop carry, `min`/`max` reassociation, signed negative `i32` arithmetic/casts/indexing, 6B/12B/14B struct arrays, and ALU-computed negative `arr.truncate`.
  - Expanded coverage-guided fuzzer grammar (`--fuzz-cov`) and verified `crashes=0` across 23,800 ARM64 multi-target iterations (`lexer`, `parser`, `fmt`, `frontend`, `ssa`, `stdlib`, `diff`, `diff-wasm`) and 1,500 live x86-64 Linux `diff`/`ssa` iterations.

### 2.6.3

`2.6.3` fixes x86-64 SysV `task scope` worker argument passing:

- **x86-64 SysV worker argument overflow (`x86_isel.ddr`)**:
  - The Linux task trampoline only loaded six GP slots and four XMM slots,
    so workers with more arguments than that (for example several 16-byte
    SIMD vectors, which travel as GP pairs) received garbage.
    `INTRINSIC_TASK_SPAWN` now places worker arguments exactly like a direct
    call: GP args in `rdi..r9` (`rsi..r9` after an sret pointer), FP args in
    `xmm0..xmm7`, and pairs that no longer fit, `REPR_MEM` aggregates, and
    further overflow on the stack in argument order.
  - `workspace` and `shared` pointers that overflow the GP registers are
    written to reserved trailing stack words, and the `TaskNode` grows to
    `256 B` to hold `xmm4..xmm7`.
- **Verification (`tests/suites/test_simd_vm_threads.ddr`)**:
  - The `task scope` overflow regression tests (`>8` GP / vector args with
    `workspace` and `shared`, `7 GP + 16B struct + fat slices`) that were
    limited to ARM64 now also run on x86-64 Linux.

### 2.6.2

`2.6.2` makes LSP navigation for enums and same-module items semantic instead
of purely textual:

- **Enum variant navigation (`lsp.ddr`)**:
  - The language server now records enum literal and variant pattern sites
    from HIR typing, so contextual `.Variant` shorthand (`return .Ok(.Never)`,
    `m: cfg.Mode = .Never`), qualified variants (`Mode.Never`,
    `cfg.Mode.Never`, `Self.Circle(r)`), and `match` / `if .X(v) :=` patterns
    resolve to their declaration for go-to-definition, hover, and references.
  - Hover on a variant shows `Enum.Variant` (with payload types, e.g.
    `Shape.Square(f64)`) instead of `Enum::Variant`.
  - When a file cannot be type-checked, go-to-definition on `.Variant` falls
    back to a uniquely named enum variant, and qualified `Type.member` lookups
    fall back to the qualifier name.
- **References from same-module uses (`lsp.ddr`)**:
  - Find-references now starts from same-module calls and type annotations,
    not only from declarations and cross-module uses.
  - Results include same-module type annotations, `impl` targets, and enum
    names that qualify variants in expressions and patterns; locally shadowed
    identifiers are skipped, and qualified ranges such as `cfg.Mode` are
    narrowed to the referenced name.
- **Verification (`tests/suites/test_lsp_and_dwarf.ddr`)**:
  - Added an end-to-end LSP probe covering variant shorthand definition and
    hover, variant references across expressions and patterns, enum type
    references, and same-module function references.

### 2.6.1

`2.6.1` fixes three additional backend soundness bugs uncovered by adversarial
and differential fuzzing across ARM64, x86-64, and Wasm32/WASI:

- **ARM64 `task scope` stack-overflow worker arguments (`arm64_isel.ddr`)**:
  - Extended `TaskNode` (`368 B`) and `__dunder_rt_pthread_trampoline` with a
    16-byte-aligned stack-argument buffer so workers taking `>8` GP args, `>8`
    FP/SIMD args, `7 GP + 16B struct/fat slice`, or `workspace`/`shared`
    pointers overflowing past `x7` follow AAPCS64 stack passing instead of
    dropping arguments.
- **`task scope` `&arr`/`&string` slice coercion (`arm64_isel.ddr`, `x86_isel.ddr`)**:
  - Fixed `INTRINSIC_TASK_SPAWN` on both ARM64 and x86-64 to dereference
    `&[]T`, `&string`, and borrowed fat-slice references when coercing arguments
    into `&[]T` / `&str` worker parameters (previously passed the raw pointer
    with `len = 0`).
- **Array `.truncate(n)` `@resource(dispose)` cleanup & Wasm32 bounds parity (`arm64_isel.ddr`, `x86_isel.ddr`, `wasm_isel.ddr`)**:
  - Fixed `INTRINSIC_ARR_TRUNCATE` on ARM64 and x86-64 to run element
    destructors for truncated elements `[new_len .. old_len]` (matching Wasm32)
    and registered `INTRINSIC_ARR_TRUNCATE` in ARM64 drop-helper collection.
  - Fixed Wasm32 `INTRINSIC_ARR_TRUNCATE` to trap `103` on negative lengths,
    matching native ARM64 and x86-64.
- **Verification & fuzzing (`tests/suites/test_simd_vm_threads.ddr`, `tools/fuzz/gen.ddr`)**:
  - Added regression tests covering all three fixes plus expanded `diff` /
    `diff-wasm` fuzzing (`crashes=0` across 59k+ multi-target iterations;
    `96/96` self-host suites passing).

### 2.6.0

`2.6.0` adds first-class **named binaries (`[bins]` & `default_bin`)** to
`dunder.toml` and the CLI (`--bin`, `--list-bins`) with multi-binary builds,
checks, and virtual workspace `--bin` resolution, alongside compiler SIMD,
ABI, and `task scope` correctness fixes:

- **Named binaries in `dunder.toml`, CLI, LSP & shell completion (`manifest.ddr`, `cli.ddr`, `driver.ddr`, `dependencies.ddr`, `lsp.ddr`, `shim.ddr`, `tests/suites/test_bins.ddr`)**:
  - Added `[bins]` table and top-level `default_bin` to `dunder.toml`, making
    `root` optional when `[bins]` is non-empty (dependencies imported via
    `[dependencies]` still require `root`).
  - Added `--bin <name>` / `--bin=<name>` to `build`, `run`, `check`, and
    `install`, plus top-level `dunder --list-bins` and zsh tab completion in
    `dunder shim zsh`.
  - Updated `dunder build` and `dunder check` (including `--tests` and
    `--workspace`) to build/check every entry in `[bins]` (plus `root`,
    allowing source-only library `root`s alongside `[bins]`) into
    `build/<target>/<name>`, and enabled `dunder run/build/check/install --bin
    <name>` directly from virtual `[workspace]` roots.
- **SIMD, ABI, `task scope` & fuzzing fixes (`arm64_isel.ddr`, `x86_isel.ddr`, `regalloc.ddr`, `stdlib/simd.ddr`, `tools/fuzz/`)**:
  - Fixed four fuzz-discovered SIMD, ABI, and `task scope` bugs and expanded
    coverage-guided fuzzer grammar and differential targets.

## Dunder 2.5

### 2.5.1

`2.5.1` replaces the legacy general-heap bump rewind used by lexical `region`
blocks with **isolated dynamic-hybrid scratch regions** across all targets
(ARM64, x86-64 Linux/Windows, Wasm32/WASI, and Xtensa), fixes `@no_alloc` and
native/WASI trap parity gaps, and expands coverage-guided differential fuzzing
with zero compile-time regression:

- **Dynamic-hybrid lexical scratch regions (`ssa_runtime.ddr`, `ssa_expand.ddr`, `ssa_ir.ddr`, `hir_resolve.ddr`, `mir_build.ddr`)**:
  - `region scratch { ... }` (uncapped) dynamically grows via isolated scratch
    chunks (4 KiB initial / 16 KiB growth chunks hitting the per-thread
    freelist, or dedicated `mmap`/`munmap` for oversized single allocations)
    and frees all chunks on block exit, `return`, `break`, or `continue`.
  - `region scratch(byte_count) { ... }` (capped) enforces `byte_count` as a
    strict byte budget and traps with status `109` on negative capacity,
    negative allocation count, `count * stride` overflow (`> 1 GiB`), or
    exceeding the remaining byte budget (`region r(0)` allows `r.alloc(0)` and
    traps `109` on non-empty allocations).
  - Decoupled region lifetimes from the general heap (`X19`/`X20` on ARM64,
    `R15` on Win64, `$hp` on Wasm), eliminating use-after-rewind corruption of
    escaped heap clones/strings and fixing large-`mmap` / Linux x86-64 scratch
    leaks.
  - Fixed nested cross-region handle attribution in `mir_build.ddr` (so
    `outer.alloc(...)` inside an inner region charges `outer`'s budget and
    lifetime) and removed the spurious 0-length `.Slice` guard allocation.
  - Kept `mut a: []T = scratch.alloc(n)` typed as a zero-copy `RegionSlice<T>`
    in `hir_expr.ddr`/`hir_subst.ddr` (avoiding redundant array headers/copies
    across backends while preserving `view_copy` escape checks).
- **`@no_alloc` & native/WASI trap parity (`hir_lower.ddr`, `wasm_isel.ddr`)**:
  - Rejected `region` blocks inside `@no_alloc` functions with `E5005`.
  - Updated Wasm `emit_rt_alloc_body` and `arr.reserve` to invoke
    `fn_rt_trap(109)` and `TaskScopeEnter` to validate `cap >= 1` (`112`) for
    consistent exit codes between native and `wasm32-wasi`.
- **Verification & fuzzing (`tests/suites/test_regions.ddr`, `tools/fuzz/gen.ddr`, `tools/fuzz/corpus.ddr`)**:
  - Added end-to-end native (`--mir=on`/`--mir=off`, `--verify-ssa`) and live
    WASI contract tests plus coverage-guided grammar/differential fuzzing for
    capped/uncapped/nested regions, escaped heap clones, bounded allocators,
    and trap modes `13..19`.
  - Zero compile-time regression on `selfhost/main.ddr` (once-per-program
    `__RegionState` lookup and demand-driven runtime synthesis).

### 2.5.0

`2.5.0` adds first-class **register-resident 128-bit SIMD** (`@repr(simd)` +
`REPR_VEC128` NEON `Q`-register allocation and AAPCS64 `q0..q7` ABI), expands
`std.simd` to value-based register-to-register intrinsics with `U8x16` search
primitives, and introduces zero-compile-overhead ARM64 codegen optimizations
while maintaining full self-host compilation speed (~255 ms on ~170k LOC):

- **First-class 128-bit SIMD register allocation & `@repr(simd)` (`hir_*.ddr`, `ssa_opt.ddr`, `regalloc.ddr`, `arm64_enc.ddr`, `arm64_isel.ddr`, `x86_isel.ddr`)**:
  - Added `@repr(..., simd)` (`TF_SIMD128`) for 16-byte-aligned 128-bit SIMD
    struct types, promoted to SSA values by `mem2reg` on ARM64 with zero
    stack slots or redundant copies.
  - Added the `REPR_VEC128` register class (`LOC_VEC_REG` / `LOC_VEC_SPILL`) to
    linear-scan register allocation with 13 dedicated 128-bit ARM64 NEON `Q`
    registers (`v19..v31`; `v16..v18` reserved as scratch), full AAPCS64
    `q0..q7` parameter passing, 16-byte-aligned stack overflow arguments, `q0`
    return values, 16-byte call-crossing spills, parallel edge copies, and full
    support in `Select`, `[]T`, `Option<T>`, `Result<T, E>`, `Closure`, and
    `task scope`.
  - Added ARM64 NEON `dup.{16b,8h,4s,2d}` register-splat encodings and value-based
    SIMD intrinsics (`__simd_v128_zero`, `__simd_*_splat`, `__simd_v128_store`,
    `__simd_v128_bitcast`, plus value-mode overloads for all arithmetic, FMA,
    bitwise, comparison, swizzle, and search intrinsics) with full x86-64 SSE
    and Wasm/Xtensa compatibility.
- **Value-based `std.simd` & `U8x16` search primitives (`stdlib/simd.ddr`)**:
  - Marked all 7 `std.simd` vector types (`V128`, `F32x4`, `F64x2`, `I32x4`,
    `U32x4`, `U16x8`, `U8x16`) as `@repr(C, align(16), simd)` and lowered all
    operations to direct value-based register-to-register NEON/SSE instructions.
  - Added `load_unaligned`, `store_unaligned`, `to_v128`/`from_v128`, `zero`,
    and `splat` across vector types, plus `U8x16` byte-scanning primitives
    (`eq`, `gt`, `bit_and`, `bit_or`, `bit_xor`, `bit_not`, `any_nonzero`,
    `movemask`) achieving ~59 GB/s in pure-Dunder 32-byte/iteration NEON loops
    on Apple Silicon.
- **Zero-compile-overhead ARM64 codegen optimizations (`arm64_enc.ddr`, `arm64_isel.ddr`, `regalloc.ddr`, `ssa_opt.ddr`)**:
  - Added ARM64 64-bit logical bitmask immediate encoding (`and`/`orr`/`eor`
    with repeating bitmasks), `bic`/`orn` instruction fusion (Fusion D),
    cross-block `[base, #offset]` addressing fusion including scaled 16-byte
    `ldr q`/`str q` loads/stores (Fusion E), chained no-op pointer-cast fusion,
    loop-hoisted 64-bit integer constants kept in registers across `ADD`/`SUB`,
    and `u8`/`u16` range-based bounds-check elimination.
  - Preserved zero compile-time regression on non-SIMD code via `any_vec`
    fast-path guards and `REPR_GP`-first hot-path dispatch (~255 ms full
    self-host native build vs ~256 ms in `2.4.0`).

## Dunder 2.4

### 2.4.0

`2.4.0` expands Dunder's pure Data-Oriented Design (DOD) language and standard
library, adds multi-package `[workspace]` support, native coverage-guided
fuzzing (`dunder fuzz` with `--fuzz-cov` and `diff-wasm`), symbolized zero-allocation
runtime trap backtraces, broad language/stdlib/CLI ergonomics, and a major
two-wave compiler and incremental build speedup (~643k LOC/s full native
self-host builds, ~1.26M LOC/s `dunder check`, and ~109 ms warm `--incremental`
on 169k LOC with zero codegen regression):

- **Pure Data-Oriented Design (DOD) language & stdlib (`hir_*.ddr`, `mir_*.ddr`, `stdlib/alloc.ddr`, `stdlib/sparse.ddr`, `packages/http/`)**:
  - Added first-class `Box<T>` (owned heap pointer for recursive types with
    auto-deref, `into_inner`, `into_raw`/`from_raw`, ZST & over-aligned support)
    and `std.mem.forget`.
  - Added flat struct composition (`using field: Base` with field/method
    promotion and `&Child -> &Base` / `&mut Child -> &mut Base` coercion, zero
    vtables), stack-scoped borrowing structs (`&T`/`&mut T`/`&Fn`/`&mut FnMut`
    fields with multi-origin borrow checking and `&T -> &mut FnMut` coercion
    rejection), `unsafe` raw-pointer dereference & field access (`*p`,
    `p.field`), and enum `.discriminant() -> i32`.
  - Added SoA `std.alloc.Pool<T>` / `Id<T>`, `std.sparse` (`SparseSet<T>`,
    `BitSet`), and plain-function HTTP servers (`http.serve_fn*`).
- **Language, modules & project tooling (`selfhost/frontend/`, `selfhost/hir/`, `selfhost/driver/`)**:
  - Added `@cfg(...)` conditional compilation (`os`, `target`, `arch`, `test`,
    `not`, `any`, `all`), `pub import` re-exports, `?` error conversion via
    `From<T>`, `if`/`while <pat> :=` pattern bindings, nested `&T`/`&mut T` enum
    patterns, `move` struct-literal shorthand (`Foo { move x }`), `ffi_fn<T>`,
    bidirectional numeric literal unification, primitive `.min`/`.max`/`.clamp`,
    and `Map`/`Set::retain`.
  - Added multi-package `[workspace]` manifests in `dunder.toml` (`--workspace`,
    `-p <pkg>`), reachability-scoped dependency `capabilities` & `native_libs`
    grants, `dunder test --all` with parallel worker pool and build receipts,
    `--verify-ssa`, `--profile-compiler`, `--timings=json`, and
    `--diagnostics-only`.
- **Native coverage-guided fuzzing (`tools/fuzz/`, `selfhost/ssa/`, `docs/fuzzing.md`)**:
  - Added `dunder-fuzz` (`dunder fuzz`) with process-isolated fuzzing,
    `--fuzz-cov` 64 KiB SSA edge-coverage instrumentation (`cov=edge64k`) and
    AFL feedback, cross-backend differential targets (`diff`, `diff-wasm`),
    stdlib oracles, and `ddmin` shrinking.
- **Runtime diagnostics & cross-target parity (`selfhost/backend/`, `selfhost/driver/`)**:
  - Added symbolized zero-allocation runtime trap diagnostics and frame-pointer
    backtraces across trap codes `101`–`112`.
  - Added Windows x86-64 multithreaded `task scope` PE32+ code generation
    (`CreateThread`, `WaitForSingleObject`, `CloseHandle`, `GetCurrentThreadId`)
    and fixed fuzzing-discovered compiler, LSP, formatter, and SSA verifier
    (`E9101`) edge cases.
- **Standard library & bundled packages (`stdlib/`, `packages/`)**:
  - Added `&str` APIs across `std.fs`, `std.text`, `std.process`, and `std.net`,
    streaming `std.sha256.Hasher` (~32% faster SHA-256), `fs.FileLock`,
    `process.Child::detach` / `set_env`, head-first streaming
    `http.serve_stream`, `sqlite.SqlParam` / `col_text` / `col_blob`, and
    `zlib.compress` / `crc32`.
- **Compiler & incremental build throughput (`selfhost/`)**:
  - Reached ~643k LOC/s parallel self-host native builds (~263 ms on 169k LOC),
    ~1.26M LOC/s `dunder check` (~135 ms), and ~109 ms warm / ~126 ms
    single-function leaf-edit `--incremental` builds via unified 1-wave frontend
    parsing, flat-cached `StringInterner`, parallel HIR arena scatter, fast
    `hir_mono`, fused `mir2 + ssa_lower + mem2reg`, bitset SSA/regalloc
    liveness, sound zero-copy `task scope (shared ...)` snapshot analysis,
    parallel Mach-O signing, and packed incremental fragment caching.

## Dunder 2.3

### 2.3.0

`2.3.0` adds zero-toolchain **fast local native shared-library linking** with
O(1) windowed binary inspection, compile-time target and symbol verification,
automatic `rpath` injection, O(1) build-ID build receipts, and kernel
Copy-on-Write staging across macOS, Linux, Windows, iOS, and Android:

- **Ergonomic CLI & `dunder.toml` native linking (`cli.ddr`, `manifest.ddr`, `driver.ddr`)**:
  - Added `-L <dir>` / `--lib-dir <dir>` (repeatable; accepts `-L=<dir>`,
    `-L<dir>`, `--lib-dir=<dir>`), `--link <path>` (repeatable), and
    `--no-stage` across `build`, `run`, `check`, `test`, `build-tests`, and
    `install`.
  - Added `[native]` / `[target.<t>.native]` `lib_dirs = [...]` and
    `stage = true|false`, plus per-library `[native.libs.<key>]` `stage`
    overrides resolved relative to `dunder.toml` (preserving `@rpath`,
    `@loader_path`, `@executable_path`, and `$ORIGIN` loader paths).
- **Sans-I/O O(1) windowed shared-library inspector (`selfhost/backend/link_inspect.ddr`)**:
  - Reads only headers and exact export/metadata ranges (bounded by 32 MiB
    window caps and 64-bit offsets; never reads `__TEXT`, `__DATA`, or
    `__DWARF`, keeping peak RSS ~6 MB even on 50+ MB libraries).
  - Supports **Mach-O** (thin 64-bit & Universal/Fat 32/64-bit, `LC_ID_DYLIB`,
    `LC_UUID`, `LC_DYLD_EXPORTS_TRIE` / `LC_DYLD_INFO` radix trie lookup,
    `LC_SYMTAB` fallback, and `LC_REEXPORT_DYLIB` umbrella detection), **ELF64**
    (program-header-only so stripped `.so` files work, `DT_SONAME`, `PT_NOTE`
    `NT_GNU_BUILD_ID`, `DT_GNU_HASH` + Bloom filter, SysV `DT_HASH`, and
    visibility-checked `.dynsym` fallback), and **PE32+ DLLs** (section-mapped
    Export Directory binary search including forwarders, plus CodeView `RSDS`
    debug GUID extraction).
- **Compile-time verification, auto-RPATH, O(1) receipts & kernel CoW staging (`native_link.ddr`, `bundle.ddr`, `modules.ddr`, `build_receipt.ddr`)**:
  - Zero-cost fast path for pure Dunder and standard system libraries (0 disk
    I/O).
  - Rejects architecture/format mismatches and missing non-weak symbols at
    compile time during both `dunder build` and `dunder check` (`E5003` with
    bounded Damerau-Levenshtein `"did you mean ...?"` suggestions, respecting
    `@weak` imports and Mach-O umbrella re-exports).
  - Automatically stages resolved local shared libraries next to outputs — or
    into `Contents/Frameworks/` (macOS) / `Frameworks/` (iOS) before code
    signing for `--app` bundles — and injects deduplicated runtime search paths
    (`@executable_path`, `@loader_path`, `@executable_path/../Frameworks`,
    `@executable_path/Frameworks`, or `$ORIGIN`).
  - Uses kernel zero-copy Copy-on-Write staging (`clonefile` on macOS APFS,
    libc-free `FICLONE` ioctl + `copy_file_range` on Linux, and bounded 64 KiB
    streaming fallbacks) with O(1) build-ID / exact-byte no-op skipping and
    `kind == 5` O(1) build-receipt validation so rebuilding or swapping libraries
    invalidates receipts and re-stages immediately.

## Dunder 2.2

### 2.2.0

`2.2.0` adds zero-external-toolchain **static and dynamic C-ABI library export**
across all seven native targets, seamless cross-platform shared-library linking
(including runtime-executable Windows `delay = true` DLL loading), and broad
Win64 runtime, ABI, and parallel compiler hardening:

- **Native staticlib & dylib export (`archive.ddr`, `macho.ddr`, `elf.ddr`, `pe.ddr`, `object_module.ddr`, `cli.ddr`, `manifest.ddr`, `driver.ddr`, `build_receipt.ddr`)**:
  - Added `--kind <bin|staticlib|dylib>`, `--staticlib`, and `--dylib` to
    `dunder build`, plus top-level `kind = "bin" | "staticlib" | "dylib"` in
    `dunder.toml` (with `build_receipt` cache-key invalidation, `dunder test`
    and `--example` remaining executables, and `arm64-android` supporting both
    `dylib` default and `--staticlib`).
  - Added built-in archive writers (`selfhost/backend/archive.ddr`) for BSD
    `__.SYMDEF SORTED` (8-byte aligned for Darwin), SysV `/` (Linux/Android),
    and Microsoft COFF `.lib` (first BE + second LE linker members with `//`
    longnames).
  - Implemented relocatable object emitters (`MH_OBJECT`, ELF64 `ET_REL` with
    `.note.GNU-stack`, COFF x86-64 `.obj` with `IMAGE_SCN_LNK_NRELOC_OVFL`)
    and dynamic library emitters (ad hoc-signed `MH_DYLIB` with `LC_ID_DYLIB`,
    `LC_DYLD_EXPORTS_TRIE`, `LC_DYLD_CHAINED_FIXUPS`, and deterministic
    `LC_UUID`; ELF64 `ET_DYN` for ARM64 & x86-64 Linux/Android with `DT_SONAME`;
    PE32+ `.dll` with sorted Export Directory, `.reloc` DIR64, and `DllMain`).
  - Exported only `@export` symbols with external linkage while keeping all
    internal functions and runtime helpers local/hidden so multiple Dunder
    static libraries link into one host binary with zero symbol collisions, and
    routed library-mode allocations through the host allocator (`calloc`/`free`
    on POSIX/Darwin, `GetProcessHeap`/`HeapAlloc`/`HeapFree` on Windows).
- **Cross-platform DLL / shared-library linking & `@export` C-ABI parity (`imports.ddr`, `pe.ddr`, `hir_resolve.ddr`, `arm64_isel.ddr`, `x86_isel.ddr`, `regalloc.ddr`)**:
  - Resolved bare `@link("<name>")` names uniformly across native targets:
    `@rpath/lib<name>.dylib` on macOS/iOS, `lib<name>.so` on Linux/Android, and
    `<name>.dll` on Windows (matching `dunder build --dylib` outputs while
    preserving explicit paths, SONAMEs, and `[native.libs.*]` overrides).
  - Implemented position-independent x86-64 `delay = true` resolver thunks in
    `pe.ddr` (`LoadLibraryA` + `GetProcAddress`, initialized `DelayIAT`, and
    `.reloc` DIR64 entries for rebased DLLs) so delay-loaded DLL calls execute
    lazily at runtime in both `.exe` and `.dll` images.
  - Extended `@export` to accept `@repr(<int>)` open C enums,
    `Option<extern "C" fn(...)>`, and `extern "system"` functions.
  - Fixed incoming/outgoing AAPCS64 HFA (`f32`/`f64` homogeneous float struct)
    register passing on ARM64 and Win64 odd-size (`3`/`5`/`6`/`7`-byte)
    aggregate pointer/`sret` ABI classification on x86-64.
- **Windows x86-64 runtime & parallel compiler hardening (`x86_isel.ddr`, `pe.ddr`, `ssa_opt.ddr`, `driver.ddr`, `stdlib/sys/win*.ddr`)**:
  - Fixed Win64 variadic floating-point ABI mirroring, resource/leaf drop paths,
    binary-mode `fd_write`, trap stderr output, runtime argv/allocator, `&str`
    comparison, 8 MiB PE stack reserve, and serial compiler passes on Windows.
  - Fixed a parallel `task scope` 0-worker trap (`112`) in
    `pass_inline_tracked_jobs` (`ssa_opt.ddr`) when a module with >= 64
    functions narrowed to a single non-callee inline candidate (`par_cands.len == 1`).

## Dunder 2.1

### 2.1.4

`2.1.4` is a compiler soundness, cross-backend parity, and hardening release
resolving differential codegen, optimizer, HIR/MIR, monomorphization, and
frontend issues while preserving full compile speed (~365k LOC/s self-host
builds on ARM64/macOS) and adding `default_example` support to `dunder.toml`:

- **Backend codegen & cross-target parity (`arm64_isel.ddr`, `x86_isel.ddr`, `wasm_isel.ddr`, `div_magic.ddr`)**:
  - Fixed ARM64 indirect `extern "C"` HFA `sret`-store fusion for `>16B` HFA
    returns (`4 x f64`) by sharing `is_extern_abi_call` across ABI emission and
    store fusion.
  - Fixed signed negative-divisor magic division (`compute_magic_s64`
    `anc = tm1 - (t % ad)` per Hacker's Delight Fig. 10-1), resolving off-by-one
    quotients/remainders on `i64::MIN / -3, -9, -11, -19, -27` across ARM64 and
    x86-64.
  - Fixed `saturating_add`/`saturating_sub`/`saturating_mul` across all 8/16/32/64-bit
    signed and unsigned widths on ARM64, fixed unsigned `u32::saturating_mul`
    overflow clamping on x86-64 (`CC_A`), and implemented full WASM32 integer
    intrinsic parity (`swap_bytes`, `reverse_bits`, `count_zeros`, `min`, `max`,
    `clamp`, `saturating_*`, narrow `rotate_left`/`rotate_right`, and logical
    `.shr()` on signed widths).
  - Fixed `@repr(i8/u8/i16/u16/u32/i64/u64)` enum signedness and scalar/array
    loads on ARM64 and WASM32 (while preserving 4-byte discriminants for payload
    `@repr` enums) and unified `<=32`-bit `.shl`/`.shr`/`.ashr` shift-count
    masking (`mod 32`) on ARM64 with x86-64 and WASM32.
  - Added WASM32 `&str.clone()` and `&[]T.clone()` (with deep element cloning),
    exact IEEE-754 ties-away-from-zero `f32`/`f64` `.round()`, checked integer
    narrowing/sign-change traps (`101`), `rune` scalar validation (`106`),
    closed-enum tag checks (`108`), and guarded float-to-int traps (`107`).
- **SSA optimizer & incremental cache soundness (`ssa_opt.ddr`, `ssa_fragments.ddr`)**:
  - Excluded allocating, non-commutative `string + string` from SSA GVN so
    repeated concatenations cannot be deduplicated across a drop or commuted.
  - Hardened SSA constant folding against compile-time overflow traps on
    guarded `-i64::MIN` and narrow `MIN / -1`, preserved `i64` receiver width
    on `UNOP_NEG`, normalized `UNOP_BIT_NOT`, and respected 32-bit `isize`/`usize`
    cast bounds on WebAssembly.
  - Hashed 64-bit `HirPat.int_val` in `ssa_fragments.ddr` so incremental cache
    fingerprints invalidate cleanly when `match` integer patterns change.
- **Frontend, HIR, MIR, monomorphization & tooling (`hir_*.ddr`, `mir_*.ddr`, `derive.ddr`, `modules.ddr`, `lsp.ddr`, `manifest.ddr`, `driver.ddr`)**:
  - Fixed parallel `dunder check --jobs N` stdlib generic template lowering,
    two-phase `MethodCall` function reference collection, and `Fn`/`FnMut`/`FnOnce`
    type remapping in `resolve_delta_ty`.
  - Eliminated compiler crashes, hangs, and `E9001` ICEs on adversarial inputs:
    fixed 6 parser/HIR/MIR crash paths (malformed expressions, enum/closure
    patterns, and error recovery), replaced `O(2^n)` `.TupleLit` double-visits
    in `derive.ddr`, `modules.ddr`, and `lsp.ddr` with linear traversal,
    iteratively flattened deep `else if` / binary / `.field` chains with a
    bounded expression depth guard (`E3099`), capped recursive generic
    specialization and generic `dispose` instantiation (`E3099`), rejected
    unsupported `@derive(Default)` / `@derive(Encode)` field types and
    shadowed method type parameters with structured diagnostics, and added
    strict `E3001` checks across assignments, loops, ranges, struct/enum
    literals, closure signatures, and `[val; N]` coercions.
  - Added full 64-bit `match` integer literal patterns, exact `size_of`/`align_of`/`offset_of`
    `<T>` diagnostics, consistent 64-bit integer literal widening and negative-cast
    lowering across `--mir=on`/`--mir=off`, and `default_example` support in
    `dunder.toml` for `dunder run`.

### 2.1.3

`2.1.3` accelerates compiler throughput across both desktop and low-power ARM64
hosts (~361k LOC/s self-host builds and ~552k LOC/s 50k-LOC builds on
ARM64/macOS), cuts peak compiler memory by 14–25%, and eliminates whole-binary
re-hashing on Linux incremental receipt-cache hits via standard ELF
`NT_GNU_BUILD_ID` notes:

- **Parallel scheduling & worker efficiency (`lex_modules.ddr`, `hir_lower.ddr`, `ssa_driver.ddr`, `ssa_opt.ddr`, `arm64_isel.ddr`, `sources.ddr`, `hir_builtins.ddr`)**:
  - Replaced per-file thread spawning in `lex_modules` and static LPT chunking
    in `hir_lower`, `ssa_driver`, `ssa_opt` Stage C, and `arm64_isel` with
    guided atomic work-stealing (pinning batch 0 to the main thread).
  - Removed 2× worker oversubscription across `ssa_lower`, `ssa_opt`, and
    `arm64_isel` so `-j N` honors exact worker limits.
  - Precomputed `line_starts` in parallel during parsing and replaced linear
    `assert_location_prefix` scans with `O(log L)` binary search.
- **SSA IR, optimizer & register allocation (`ssa_ir.ddr`, `ssa_opt.ddr`, `ssa_lower.ddr`, `regalloc.ddr`, `arm64_isel.ddr`, `driver.ddr`)**:
  - Replaced multi-branch `SsaInstKind` classifiers (`inst_uses_packed_aux_ty`,
    `inst_produces_val`, `inst_is_pure`, `inst_may_clobber`) with O(1) bitmask
    lookups; pre-reserved inline `compute_preds`/`compute_doms`/`compute_dom_frontiers`;
    introduced reusable `Mem2RegScratch` with monotonic timestamps and a
    single-block acyclic fast path; added tag-reusing `compact_func_ex` with
    sparse-only Stage C compaction; and gated per-instruction `inst_spans`
    tracking behind `track_spans` (debug/verify builds only).
  - Fused `RegAllocScratch` per-block and per-value metadata into AoS arrays
    (`RaBbMeta`/`RaValMeta`), added pre-interned `TY_*` fast paths, `O(B)`
    loop-depth difference arrays, active-interval min-end skipping, single-block
    and no-gen fast paths, and per-worker `RegAllocTargetConfig`/`Out`/`Plan`
    buffer reuse in `arm64_isel`.
  - Vectorized `__dunder_rt_alloc` freelist zeroing on ARM64 with 64-byte NEON
    `stp` stores and exact `req_bytes` rounding.
- **Lower peak compiler memory (`hir_lower.ddr`, `hir_body.ddr`, `ssa_driver.ddr`)**:
  - Freed parsed AST modules immediately after HIR lowering and flat HIR body
    arrays immediately after SSA lowering, and moved local/expr arenas in
    `commit_fn_arena` without dummy struct construction (-14% parallel and
    -25.6% single-threaded peak RSS on self-host builds; -13% to -22% peak RSS
    on constrained ARM64/Linux systems).
- **Linux ELF `NT_GNU_BUILD_ID` receipt-cache identity (`elf.ddr`, `cache_io.ddr`)**:
  - Emitted a standard 48-byte `PT_NOTE` `NT_GNU_BUILD_ID` (256-bit content
    digest) in dynamic ELF images (`arm64-linux`, `x86_64-linux`) and read the
    compiler's own build-id directly from memory via
    `getauxval(AT_PHDR/AT_PHENT/AT_PHNUM)` in `cache_io.compiler` (falling back
    to `/proc/self/exe` SHA-256 hashing when absent), speeding up unchanged
    incremental project builds by 4–6× on low-power ARM64/Linux SBCs.

### 2.1.2

`2.1.2` delivers a major x86-64 code-generation, auto-vectorization, and
register-allocation upgrade while preserving full bounds/overflow/UTF-8 safety
checks, baseline SSE2 portability, and ~345k LOC/s self-host compile speed on
ARM64/macOS:

- **x86-64 SSE2 + runtime CPUID-dispatched AVX2 auto-vectorization (`x86_sse.ddr`, `x86_enc.ddr`, `x86_isel.ddr`)**:
  - Added a one-time `_start` CPUID + `OSXSAVE` + `XGETBV` capability probe on
    both Linux ELF64 and Windows PE32+ (with zero-overhead fallback to baseline
    SSE2 on older CPUs and `vzeroupper` before exiting every 256-bit block).
  - Vectorized contiguous `i64` sum reductions (AVX2 32× `i64`/iter via `vpaddq`
    + SSE2 16×/iter via `paddq`) with an exact `[-2^51, 2^51 - 1]` high-dword
    range guard (`(v)shufps 0xDD` + bias `+2^19` + OR check) and chunk-start
    scalar fallback on overflow.
  - Vectorized contiguous `f32`/`f64` elementwise loops (`+`, `-`, `*`, `/`,
    unary `-`, runtime non-overlap alias check; AVX2 2× unrolled 64 B/iter,
    SSE2 32 B/iter + 2-`f32` alignment peel, bit-exact with scalar).
  - Vectorized contiguous 2- and 4-field `f32`/`f64` AoS struct loops, including
    2× unrolled pair-parallel AVX2 paths (`vshufpd` + `vblendps` for single-half
    updates, in-lane `vunpcklpd`/`vunpckhpd` + 32 B `vmovups` for full updates)
    and SSE2 pair/4×4-transpose paths.
  - Tightened vector wrapper register saving to live-only GP/XMM registers plus
    platform ABI callee-saved registers (`RBX`, and `RSI`/`RDI`/`XMM6..15` on Win64).
- **x86-64 scalar codegen, hot/cold layout, and runtime primitives (`x86_isel.ddr`)**:
  - Added Mersenne prime (`2^k - 1`) branchless modulo reduction, dense
    RIP-relative `Switch` jump tables, deferred cold bitmask `Switch` stubs,
    16-byte loop header alignment, and hot/cold loop-internal block placement
    that moves cold multi-block arms (such as multibyte UTF-8 decoding) out of
    line so hot loops fall straight through.
  - Added inline `arr.swap` fast paths (4 B, 8 B, 16 B SSE2, 24 B), 64 B/16 B
    SSE2 `memcpy`/`memzero`, 16 B SSE2 `mem_equal`, 8-byte word `str_cmp`, and
    Win64 callee-saved `XMM14`/`XMM15` preservation when inline SSE2 copies are used.
- **Shared register allocation & SSA optimizations (`regalloc.ddr`, `ssa_opt.ddr`)**:
  - Added backedge and short-block forward coalescing hints plus exact
    block-/point-level non-interference coalescing (`can_coalesce_with_active_loop_param`)
    for loop accumulators whose linear live intervals extend to loop-exit blocks.
  - Added loop-header fallthrough RPO ordering, `Select` triangle if-conversion,
    non-negative `i32` bounds/cast elision, and `ensure_preds` maintenance after
    loop BCE versioning.

### 2.1.1

`2.1.1` fixes WebAssembly (`wasm32`) code generation, dead-code elimination,
`@export` handling, and cross-target standard library linkage:

- **WebAssembly code generation (`wasm_isel.ddr`)**:
  - Fixed `*const T::as_ref` and `*mut T::as_mut` (`INTRINSIC_PTR_AS_REF`) to
    materialize a proper `Option<&T>` / `Option<&mut T>` enum (`{ tag, payload }`)
    on `wasm32` instead of copying the raw pointer into the enum tag slot.
  - Added frame-aware dynamic shadow-stack scaling (1 MiB baseline up to 8 MiB
    when functions allocate large aggregate stack frames), preserving compact
    memory footprints for small modules while preventing stack overflows in
    deep aggregate call trees.
  - Prioritized explicit `@export("...")` symbol names in the WebAssembly
    export section so exported entry points cannot be shadowed by internal names.
- **WebAssembly reachability pruning & library `@export` (`ssa_driver.ddr`, `hir_resolve.ddr`, `driver.ddr`)**:
  - Enabled MIR/SSA reachability pruning on `wasm32` rooted at `main`,
    `@export` functions, and top-level root-module functions, eliminating
    unreachable native code and dead platform imports from `.wasm` outputs.
  - Allowed `@export("...")` on concrete `extern "C"` functions in library
    modules as well as root modules, and recognized `@export` entry points when
    building `wasm32` modules without `main`.
- **Cross-target standard library linkage (`stdlib/fs.ddr`, `stdlib/process.ddr`, `stdlib/terminal.ddr`)**:
  - Scoped POSIX C variadic/extern blocks to `@link(darwin = "c", linux = "c", android = "c")`
    and Win32 blocks to `@link(windows = "kernel32")` so importing `std.fs`,
    `std.process`, or `std.terminal` type-checks cleanly on `--target wasm32`.

### 2.1.0

`2.1.0` adds major code-generation, SSA optimizer, and compile-time
improvements across ARM64 and x86-64, along with new standard library and CLI
features while remaining source-compatible with `2.0.0`:

- **Language, standard library, and CLI**:
  - Built-in agent documentation CLI (`dunder --skill [topic | --list | --all | --write [dir]]`)
    bundling the Dunder 2.x skill and reference guides directly in the compiler.
  - Signed arithmetic right shift (`.ashr(n)`) across HIR, SSA, and all four
    backends (ARM64, x86-64, WebAssembly, Xtensa).
  - Zero-copy borrowed-key `Map`/`Set` operations (`contains_ref`, `get_mut_ref`,
    `remove_ref`) with mutable borrow tracking and unrolled 16-byte SwissTable
    control fills.
  - `std.bytes` bulk allocations (`zeroed`, `uninit`) and `StringBuilder` with
    capacity retention across `.clear()`.
  - Allocation-free streaming UTF-8 decoding for `for r in s.runes()` with
    ASCII fallthrough.
  - Fixed generic enum constructor `FnRef` monomorphization in HIR lowering.
- **SSA optimizer**:
  - Natural-loop LICM, multi-array counted-loop BCE versioning, and affine
    add/mul BCE bounds.
  - Alias-safe scalar `Load` GVN, store-to-load forwarding with monotonic
    memory-epoch invalidation, chained `FieldAddr` offset folding, provably
    safe integer `Cast` overflow-check elision, and `ConstStr` drop elision.
  - Short-circuit boolean jump-threading, parameterized forwarding trampolines,
    small-set equality-chain folding to `Switch`, and pure GP-scalar diamond
    `Select` if-conversion.
- **ARM64 and x86-64 code generation**:
  - ARM64 NEON auto-vectorization (`arm64_neon.ddr`): `f32`/`f64` elementwise
    loops (including `fdiv`), contiguous 2-/4-field `f32`/`f64` AoS loops via
    `ld2`/`st2` and `ld4`/`st4`, and checked signed `i64` sum reductions via
    `sqshl` + `FPSR.QC`.
  - Shared Granlund–Montgomery constant division (`div_magic.ddr`) for signed
    and unsigned 32-/64-bit `div`/`mod`, constant power-of-2 `div`/`mod`,
    constant-divisor overflow-check elision, and fused
    `OverflowCheck(ADD/SUB/MUL)` + `Binary` on both ARM64 and x86-64.
  - Small-set bitmask `Switch` lowering on ARM64 (with deferred cold stubs for
    branch-free fallthrough) and x86-64 (`bt`), dense PC-relative jump tables
    on ARM64, and `O(log N)` binary search dispatch for sparse `Switch` on both
    targets.
  - ARM64 frame, copy, and peephole improvements: frameless leaf functions,
    SP-relative large-frame spills, NEON 64B/16B `memcpy`/`memzero`, direct
    `Load->Store`/`Load->Return`/`Call(sret)->Store` copy elision, `ubfx`,
    `tbz`/`tbnz`, `madd`/`msub`, `cbz`/`cbnz`, `XZR` `Select`, no-copy branch
    forwarding, and an inline `arr.push` fast path.
- **Compiler performance**:
  - ~11% faster parallel self-host builds (`selfhost/main.ddr`) via `O(1)`
    per-symbol AST validation lookup tables, `O(1)` `sem_tag`/`kind`
    fast-reject in `find_map_inst`/`find_gen_inst`, HIR arena pre-reservation,
    parallel `ssa_expand`, deterministic two-phase parallel inlining (byte-for-byte
    identical to `--jobs 1`), lazy GVN allocations, and zero-oversubscription
    worker pools.

## Dunder 2.0

`2.0.0` completes a full Data-Oriented Design (DOD) and ownership-driven
redesign across the self-hosted compiler, standard library, and bundled
packages:

- **Compiler architecture (`selfhost/`)**:
  - Central immutable `SourceStore` with lazy `line_starts` and `StringInterner`,
    typed `ErrorCode` diagnostics, 12-byte POD span-based `Token`s, compact
    `ast.Module`, AST-level `@derive`, single-lex `ParsedWorkspace`, and
    `ScopeIndex`-backed `dunder lsp`.
  - Phase-split HIR (`hir_resolve.ddr`, `hir_expr.ddr`, `hir_builtins.ddr`,
    `hir_subst.ddr`) with immutable `ResolvedWorld`, stack-owned `FnLowerCtx`,
    flat `HirProgram` arenas, and `TypeTableBuilder -> SealedTypeTable`.
  - Compact POD MIR2/SSA IR with zero-clone inlining and lowering passes,
    `IselSharedCtx` + `ChunkOutput` (eliminating sentinel symbol biases and
    redundant source/module clones), `ObjectModule` hash indexes and rodata
    string interning, `O(1)`-preamble incremental fragment caching, unified
    `ssa_expand` + read-only SwissTable `ssa_runtime` (zero-alloc `&str` `Map`
    lookup and single-hash `entry_or_*`), and shared `regalloc.ddr` shrinking
    the 4 ISel backends by ~8,700 lines.
- **Standard library and packages (`stdlib/`, `packages/`)**:
  - `std.sync`: lock-free `SyncSlab` allocator (replacing per-primitive OS page
    `mmap`), 64-byte cache-line-padded `@repr(C)` headers, OS futex wait/wake
    (`__ulock_wait`/`SYS_futex`/`SRWLOCK`) giving 0-FD channels and semaphores,
    and typed `Mutex<T>`/`MutexGuard<T>`/`Condvar<T>`.
  - DOD layouts and zero-copy improvements: compact `json.Doc` (`JsonNode` +
    `JsonKey` + `utf8.validate_range`, `Writer::into_bytes`), `@repr(C) []PollFd`
    in `std.net`, buffered `Child::read_stdout_line` and `[]ChildSlot` in
    `std.process`, `bytes.pad` / `io.Write` / `array.join` allocation fixes,
    `opaque Request` + `ConnPool` in `packages/http`, `ResultSet`/`RowView`/
    `Statement` in `packages/sqlite`, reusable `Client` in `packages/http_client`,
    and borrowing `Matches::subcommand` in `packages/cli`.

### Upgrading from 1.3 to 2.0

Several public standard library and package APIs were tightened for memory
safety and explicit ownership:

- **`std.net.PollSet`** is now `pub opaque struct`. Replace direct `poll.revents[i]`
  field reads with `poll.revents(i)`.
- **Raw OS file-descriptor / handle functions** in `std.sys` (`net_peek`,
  `net_set_nonblocking`, `net_set_nodelay`, `net_local_port`,
  `net_shutdown_write`), `std.signal` (`close_raw_watcher`), and `std.terminal`
  (`window_size`, `RawMode::enter_on`) are now `unsafe fn`; use the safe
  resource-borrowing methods where available.
- **`std.sync.Mutex<T>` and `Condvar<T>`**: `Mutex<T>` now owns its protected
  value and returns an RAII `MutexGuard<T>` from `.lock()`; access the payload
  through the guard (e.g. `guard.get()` / `guard.get_mut()`) and pass
  `&mut guard` to `Condvar::wait`.
- **RAII cleanup on `process.Child`, `process.ChildSet`, and `io.BufWriter<W>`**:
  all three are now `@resource(dispose)`. `ChildSet::insert` takes `move child`
  instead of `&mut Child`; `BufWriter::into_inner` consumes `move self`.
- **`packages/sqlite`**: `Database::begin(&mut self)` requires an exclusive
  borrow of `Database` while a `Transaction` is active, and query results use
  `ResultSet`/`RowView` borrowing accessors (`as_str`/`as_bytes`) rather than
  cloning column name arrays per row.
- **`packages/http` and `packages/cli`**: `http.Request` is now `opaque` (use
  its accessor methods), and `cli.Matches::subcommand(&self)` returns
  `Option<&Matches> from self` instead of cloning the subcommand tree.

## Dunder 1.3

`1.3.1` optimizes x86-64 code generation and runtime routines and fixes
ownership and bit-rotation bugs:

- **x86-64 register allocation and code generation**: pure inline intrinsics
  (bit operations, shifts, wrapping arithmetic, endian swaps, float bit casts,
  atomics, and 1/2-op SIMD) are no longer marked as calls, freeing 7 GP and 14
  XMM registers in hot loops; direct register reads without redundant `mov`,
  immediate folding (`cmp`/`add`/`sub`/`and`/`or`/`imul`), single-instruction
  `shl`/`shr` for constant shifts, branchless `cmov` for `Select`, out-of-line
  trap stubs for bounds/overflow checks, inline fast path for `arr.push()`,
  native `rol`/`ror`, and branchless SWAR `reverse_bits()`.
- **x86-64 runtime and `std.bytes`**: register-based, call-free fast path in
  `__dunder_map_find` and fast integer hash/comparison for 4/8-byte keys,
  16-byte SSE2 `movdqu` loops in `mem_copy`/`mem_zero`, 8-byte `mem_equal`,
  plus `.swap_bytes()` + `@inline` in `std.bytes` `read_u*_be`/`write_u*_be`.
- **Fixes**: `Map::get()` now deep-clones owned value types such as `[]T` via
  `clone_syms` on both ARM64 and x86-64 (preventing use-after-free when the
  returned value is dropped), and `u8`/`u16` `.rotate_left()`/`.rotate_right()`
  rotate within the exact bit width on ARM64.

`1.3.0` expands the standard library, borrow checker, optimizer, and developer
tooling:

- **`std.bytes`**: fast, bounds-checked block, search, and endian operations
  (`copy_range`, `copy_within`, `fill_range`, `fill`, `truncate`, `find_byte`,
  `find_byte_from`, `read_u{16,32,64}_{le,be}`, `write_u{16,32,64}_{le,be}`).
- **`std.sync`**: thread-safe one-time initialization primitives (`Once`,
  `OnceU64`, `OncePtr`, `OnceCell<T>`) plus zero-initialized static variants
  (`StaticOnce`, `StaticOnceU64`, `StaticOncePtr`).
- **Borrow checking and language ergonomics**: automatic `&mut` reborrowing at
  function calls, concurrent disjoint struct-field borrows, `type` aliases
  including `extern "C" fn(...)` function pointers, and module-global `static`
  and `static mut` placed in `.bss`.
- **Optimizer and hardware intrinsics**: native ARM64 and x86-64 lowerings for
  `.swap_bytes()`, `.trailing_zeros()`, `.leading_zeros()`, `.count_ones()`,
  `.count_zeros()`, and `.reverse_bits()`, `@inline` / `@inline(always)` /
  `@inline(never)` with tiered cross-module inlining, and sound bounds-check
  elimination (BCE) in counted loops.
- **CLI and tooling**: `dunder test --filter <pattern>` / `-f`, clearer
  `assert` failure diagnostics with file/line and captured `stderr`, and
  `dunder build`/`run`/`install --symbols` to retain symbols in Mach-O and ELF
  binaries.

## Dunder 1.2

`1.2.0` introduces low-level and systems primitives across the language,
compiler, and standard library:

- **`std.simd`**: explicit 128-bit `@repr(C, align(16))` vector types (`V128`,
  `F32x4`, `F64x2`, `I32x4`, `U32x4`, `U16x8`, `U8x16`) lowered to ARM64 NEON
  and x86-64 SSE, with scalar fallbacks on WebAssembly and Xtensa.
- **`std.vm`**: cross-platform virtual memory allocation and protection
  (`alloc_rw`, `alloc_jit` with `MAP_JIT` on macOS, `protect_*`,
  `jit_write_enable`, `icache_invalidate`, `page_size`).
- **`std.thread` and `std.sync`**: OS threads (`spawn_raw`, `join`, `detach`,
  `sleep_us`, `yield_now`, `available_parallelism`) as well as `AtomicU32`,
  `Mutex`, and `Condvar`.
- **Floats, integers, and `const` evaluation**: `.to_u32_bits()`,
  `.to_u64_bits()`, `f32.from_u32_bits()`, `f64.from_u64_bits()`, `.mul_add()`,
  `.cast_unsigned()`, `.cast_signed()`, `sys.fp_*` control for FPCR/MXCSR
  (flush-to-zero and rounding mode), and compile-time evaluated `size_of(T)`,
  `align_of(T)`, and `offset_of(T, field)` in `const` expressions.
- **ESP32 / Xtensa LX6**: improved IRAM placement (`@iram`), lowering of
  32-bit atomics/conversions, and verified firmware builds.

## Dunder 1.1

With 1.1.0, `dunder build` can create iOS apps for device and simulator on
ARM64, shared libraries for Android on ARM64, and firmware for ESP32 with Xtensa
LX6. External tools named like `dunder-flash` can be invoked as subcommands,
such as `dunder flash`. [Target platforms and build examples](targets.md)

`1.1.1` fixes ownership and cleanup handling for the `Option` and `Result`
methods `.unwrap_or(...)`, `.unwrap_or_default()`, `.ok()`, and `.err()`, and
updates drop flags when an enum payload is moved out of a struct field.

`@no_alloc` lets the compiler verify functions intended to run without heap
allocation. When a dynamic array has already reserved space, `try_push` can
append an element within the existing capacity. Run `dunder explain E5005` for
an example of the allocation diagnostics.

## Dunder 1.0

`1.0.0` marks the unified unidirectional native SSA compiler (`parser -> HIR -> MIR2 -> SSA MIR -> native/Wasm ISel`), with frozen seed binaries for ARM64/macOS, ARM64/Linux, and x86-64/Linux. Programs that follow the documented 1.0 syntax, ownership and borrow rules, and public standard library contracts continue to build and keep the same documented behavior in compatible 1.x releases on the three primary hosts. [Architecture overview](architecture.md) · [Target platforms](targets.md)

## Upgrading from 0.12 to 0.13 (historical)

Replace `id: TaskID<T> = spawn jobs worker(arg)` with
`task: Task<T> = jobs.spawn(worker, arg)`. Retrieve the result with
`value := task.join()`. The handle is consumed by the call. If code previously
used `await jobs(id)` multiple times, store the result in a local variable and
reuse it.

Replace `await! jobs(id)` with `task.join()` and `await_any jobs(ids)` with
`jobs.wait_any(&tasks)`. For a standalone job returning `()`, a single statement
`jobs.spawn(worker, arg)` suffices. Then run `dunder test` in the project.
[Parallel tasks and examples](tasks.md)

In generic declarations, `where storable(T)` is now written `where T: Storable`.
Replace a method constraint like `T.size: fn(T) -> i32` with a named trait and
implement it for the types used. A closure of type `Fn(...)` that captures
values has an owner. Use `.clone()` when two owners need to share the same
closure. [Generic types and closures](syntax.md)

## The 0.11 release series (historical)

Starting from `0.11.0`, programs that follow the documented syntax, type and
ownership rules, and public standard library contracts continue to build and
have the same documented behavior in later 0.11 releases. This promise applies
to ARM64/macOS and Linux on ARM64 and x86-64. Each candidate is tested with the
self-hosted compiler on all three hosts. Maintenance releases may add APIs and
fix bugs where the compiler previously accepted invalid programs. A change that
requires valid programs to be rewritten belongs to a new release series with
migration notes.

Binary compatibility between compiler versions, internal representation, and
exact diagnostic wording may change. Windows is a preview. WebAssembly and WASI
are cross-compilation targets with their own restrictions for system calls,
tasks, and similar features. Stable installations continue to follow the stable
release channel. [Target platforms](targets.md)

### Upgrading from 0.10

Run `dunder upgrade` and then `dunder test` in the project. Two checks may
produce new error messages in existing code.

- With `@derive(Eq)`, every struct field and every enum variant payload must
  satisfy the `Eq` trait. If a field type has its own `eq` method, place it in
  `impl Eq for Type` or apply `@derive(Eq)` to the field type as well.
- A closure that captures an owned array or resource by value takes ownership
  of it even when the same closure also contains borrows. If you need to keep
  using the owner afterward, you can borrow the value in the capture list, for
  example `fn[&values, &offset]() -> i32 { values.len + offset }`.

Rebuild FFI code that uses arrays of `@c_layout` structs. The byte stride
between two elements is now `size_of(Type)`, matching a C array. Supervised
HTTP calls require libcurl 7.66 or later to be cancellable even while waiting on
TLS or response headers. [C layout](ffi.md) · [The HTTP client](http.md)

## Installing a compiler

For ARM64/macOS and for ARM64 and x86-64 with glibc on Linux, installation
requires a POSIX shell, curl, gzip, awk, and either `sha256sum` or `shasum`, in
addition to standard file utilities.

```sh
curl -fsSLo install-dunder.sh https://raw.githubusercontent.com/Mik-pe/dunder/main/tools/install.sh && sh install-dunder.sh --release
export PATH="${DUNDER_HOME:-$HOME/.dunder}/bin:$PATH"
dunder --version
```

`--release` selects the latest stable version. For a specific tag, you can run,
for example, `sh install-dunder.sh --release v2.9.1`. The script verifies the
SHA-256 of the archive and the unpacked binary and checks that the compiler
reports the right version and host before replacing `dunder` in the
installation directory.

### Windows x86-64

Download the [Windows compiler](https://github.com/Mik-pe/dunder/releases/latest/download/x86_64-windows.exe)
and [its SHA-256](https://github.com/Mik-pe/dunder/releases/latest/download/x86_64-windows.sha256)
from the latest stable release. Run the following in PowerShell in the download
directory.

```powershell
$expected = ((Get-Content -LiteralPath .\x86_64-windows.sha256 -Raw).Trim() -split '\s+')[0]
if ((Get-FileHash -LiteralPath .\x86_64-windows.exe -Algorithm SHA256).Hash -ne $expected) { throw 'SHA-256 mismatch' }
.\x86_64-windows.exe --version
```

The version output should state the chosen version and `x86_64-windows`. Place
the `.exe` file as `dunder.exe` in a directory on `PATH`. With Git Bash, you can
also run the same `install.sh --release` as on the other hosts.

`dunder upgrade` on Windows uses `curl.exe`, verifies SHA-256, and runs the
downloaded file's `--version`. If Windows holds the installed file open and
blocks replacement, the command exits with status 3. It prints the paths and
SHA-256 of the already verified replacement. Close the processes using the
installed file. Then enter the paths and hash from the output in PowerShell.

```powershell
$candidate = Read-Host 'Path to verified replacement'
$installed = Read-Host 'Path to installed compiler'
$expected = Read-Host 'SHA-256'
if ((Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash -ne $expected) { throw 'SHA-256 mismatch' }
$backup = Join-Path ([IO.Path]::GetDirectoryName($candidate)) 'previous.exe'
[IO.File]::Replace($candidate, $installed, $backup)
& $installed --version
```

The previous compiler now resides in `previous.exe` next to the original
location of the specified replacement file.

## Building release packages

Build the project's release on ARM64/macOS. Specify the version number from
`compiler_version()` in `selfhost/driver/cli.ddr`. With the following command,
the built files land in `build/release/v2.9.1/`.

```sh
./tools/release.sh v2.9.1
```

With a local version tag, the commit pointed to by the tag is built. Without a
tag, `HEAD` is used. The script unpacks the committed sources into a temporary
directory and runs `tools/bootstrap.sh` there. The Mac compiler must reach a
fixed point and report the version from the tag. It then cross-compiles the
Linux and Windows compilers from the same entry point, `selfhost/main.ddr`. Run
the full test suite before publishing from the same committed revision. The
first command also tests release packaging on macOS. The other two run the
cross-compiled compilers in Kiri.

```sh
./tools/verify-selfhost.sh --all
./tools/verify-selfhost.sh --linux arm64 --all
./tools/verify-selfhost.sh --linux x86_64 --all
```

Before the x86-64 tests, the verifier checks that a program can choose
`argv[0]` on `exec`. If Kiri uses Rosetta without this support, the script
registers the same Rosetta with flags `P` and `F` (`PF`) in a private user and
mount namespace. Initialization requires `SYS_ADMIN` for the namespace and
`SETFCAP` for the root user's ID mapping. All Linux capabilities are dropped
before the tests, and the container's seccomp filter is active. With the
`release.sh` flag `--outdir DIR`, packages can be written to another directory.

## Publishing

When the build should become available to `dunder upgrade`, use Git with write
access to the repository and an authenticated GitHub CLI.

```sh
./tools/release.sh v2.9.1 --publish
```

If the tag was missing during the test build, set it on the commit value in
`release.txt` before running the publish command.

```sh
git tag v2.9.1 "$(sed -n 's/^commit=//p' build/release/v2.9.1/release.txt)"
```

An existing tag on GitHub governs the source revision. If the tag is missing,
the script creates it in `Mik-pe/dunder` at the built revision. Local annotated
tags keep their annotation. Next, the files are uploaded to a draft release and
downloaded back for byte comparison before the draft is published. A version
with a prerelease suffix, such as `v2.9.1-rc.1`, is published as a prerelease.

After an interruption, the same command can be run again. For a draft, upload
resumes with the files that are missing or differ. For an already published
release, the script compares the published files against the local build.

The script writes a short default description. Prepared release notes can be
placed in `build/release/v2.9.1/notes.md` and updated separately:

```sh
gh release edit v2.9.1 --repo Mik-pe/dunder --notes-file build/release/v2.9.1/notes.md
```

## Files read by the upgrader

`release.txt` specifies the version and source commit. Targets with gzip
archives have two SHA-256 values in the manifest. The `<target>.gz.sha256` key
applies to the gzip archive and `<target>.sha256` applies to the compiler
executable, including the directly downloadable Windows file.

| Target | Archive | Checksum file for archive |
| --- | --- | --- |
| ARM64 macOS | `arm64-macos.gz` | `arm64-macos.sha256` |
| ARM64 Linux | `arm64-linux.gz` | `arm64-linux.sha256` |
| x86-64 Linux | `x86_64-linux.gz` | `x86_64-linux.sha256` |
| x86-64 Windows | `x86_64-windows.exe` | `x86_64-windows.sha256` |

`dunder upgrade` reads the manifest from GitHub's latest stable release.
`dunder upgrade --version v2.9.1` selects the named release. `--check` checks
whether a newer version is available without writing to disk, and `--force`
installs even when that version is already installed.

`dunder run tests/suites/test_release.ddr` (or `./tools/verify-selfhost.sh --release`)
tests packaging, interrupted uploads, and reruns in a local Git copy with a
simulated GitHub CLI.

`dunder run tests/suites/test_upgrade.ddr -- COMPILER` tests the native
upgrader against local release files. Both named and latest releases must
replace the file atomically, preserve the symlink, and leave the previous
file's contents untouched for an already open reader. Even the fixture's
restoration uses a new temp file and rename: overwriting a previously executed
Mach-O file can leave macOS's signature cache inconsistent. See Apple's
[Updating Mac Software](https://developer.apple.com/documentation/security/updating-mac-software).
