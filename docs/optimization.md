# Code Generation and SSA Optimization

Dunder compiles every program through a single unidirectional, typed pipeline
from source code to native machine code, WebAssembly, or ESP32 firmware —
without token rewriting, without lifting from ARM64 machine words, and without
target-platform emulation:

```text
parser -> HIR (hir_resolve + hir_expr + hir_builtins + hir_subst + hir_lower + hir_mono)
       -> MIR2 (mir_build + mir_verify + mir_init + mir_borrowck + mir_escape + mir_drop_elab)
       -> SSA MIR (ssa_ir + ssa_lower + ssa_expand + ssa_opt; optional ssa_verify / ssa_runtime)
       -> Shared regalloc / loop_vec / div_magic
       -> Native ISel (arm64_isel/neon | x86_isel/sse | wasm_isel | xtensa_isel)
          + encoders (arm64_enc | x86_enc | wasm_bytes | xtensa_enc)
       -> ObjectModule (+ optional ssa_fragments SHA-256 cache)
       -> {Mach-O | ELF64 | PE32+ | BSD/SysV/COFF ar | WASM32/WASI | ESP32}
```

Overflow, invalid array and slice indices, UTF-8 boundaries, and invalid
conversions preserve the same safety rules in all build profiles and across all
ten targets. The compiler may only remove a check when SSA analysis proves it
can never trigger.

## Unified whole-function pipeline

All reachable functions pass through the same target-independent whole-function
pipeline after drop elaboration in
[`selfhost/mir2/mir_drop_elab.ddr`](../selfhost/mir2/mir_drop_elab.ddr):

1. **Lowering to SSA MIR ([`ssa_lower.ddr`](../selfhost/ssa/ssa_lower.ddr)):**
   Converts each verified post-drop `MirBody` into a typed, target-independent
   [`SsaFunc`](../selfhost/ssa/ssa_ir.ddr) with virtual SSA values, basic
   blocks with block parameters, and explicit `StackSlot(size, align)` for
   addressable or composite values. First-class 2-word `Copy` views (`&str`,
   `&[]T`) are passed and returned directly as `(ptr, len)` without 48-byte
   stack descriptors.
2. **Intrinsic expansion ([`ssa_expand.ddr`](../selfhost/ssa/ssa_expand.ddr)):**
   Lowers high-level `INTRINSIC_*` operations and `Map`/`Set` equality in SSA
   MIR into regular `Call`s to synthesized runtime helpers and inline SSA CFG
   blocks, leaving only target primitives (`SYS_*`, `SIMD_*`, bit ops, float
   math, raw pointer loads/stores, tasks, sync, and leaf string/array ops) for
   ISel.
3. **Semantic verification ([`ssa_verify.ddr`](../selfhost/ssa/ssa_verify.ddr)):**
   Verifies CFG integrity, SSA dominance, block-parameter arity, strict type
   equality across instructions and calls, and `StackSlot` bounds when
   `--verify-ssa` is passed (and `verify_each` per pass in unit tests; regular
   CLI builds run without this extra pass).
4. **Optional SSA-synthesized runtime ([`ssa_runtime.ddr`](../selfhost/ssa/ssa_runtime.ddr)):**
   Synthesizes target-independent runtime helpers, `task scope` coordination,
   and the read-only `.rodata` table `TYPE_DESC_TABLE` (for frozen composite
   payloads with `rc <= -3`) when `BuildOptions.synthesize_runtime` is enabled
   (for example in the SSA runtime and E2E tests). In regular CLI builds, each
   ISel backend emits the runtime helpers directly.

## Unified SSA MIR optimizer

The optimizer in [`selfhost/ssa/ssa_opt.ddr`](../selfhost/ssa/ssa_opt.ddr) runs
composed, verified passes over `SsaProgram` / `SsaFunc` (disabled with
`--mir=off` or `-g`/`--debug`):

| Pass | Function in `ssa_opt.ddr` | Responsibility |
| --- | --- | --- |
| **Mem2Reg / SROA** | `pass_mem2reg` | Promotes unexposed scalar `StackSlot` locations and fields in POD structs to pure SSA values and block parameters. |
| **Unified SSA inlining** | `pass_inline` | Inlines small and leaf-like functions (including methods, generic instances, `Option`/`Result`, and views, and `@inline`/`@inline(always)` targets while honoring `@inline(never)`) directly in SSA MIR while preserving type and effect integrity. |
| **GVN, store-to-load forwarding & constant folding** | `pass_gvn_const_fold` | Dominator-based value numbering, alias-safe store-to-load forwarding, constant folding, algebraic simplifications, and copy propagation. |
| **LICM** | `pass_licm_with_dom_scratch` | Hoists loop-invariant pure computations and invariant loads out of natural loops into loop preheaders. |
| **Constant vector pooling** | `pass_const_vec_pool` / `pass_const_vec_pool_ex` | Pools repeated constant SIMD vector materializations into `.rodata`. |
| **Loop field promotion** | `pass_loop_field_promote` | Promotes loop-invariant or loop-carried struct field loads/stores to SSA loop values across cold calls. |
| **Bounds & overflow elimination + loop BCE versioning** | `pass_check_elision_with_dom_scratch`, `pass_loop_bce_version` | Proves redundant index-bounds and overflow checks in loops and straight-line blocks (including bitmask/shift upper-bound proofs and counted-loop versioning) and eliminates provably safe checks. |
| **Loop unrolling** | `pass_loop_unroll` | Unrolls small counted loops to expose instruction-level parallelism and reduce branch overhead. |
| **Fixed-array SROA** | `pass_fixed_array_sroa` | Scalarizes non-escaping fixed-size array stack slots into SSA registers when indexed statically or unrolled. |
| **Store coalescing** | `pass_combine_4byte_stores` | Combines adjacent 4-byte stores into wider 8-byte stores. |
| **Loop address LSR** | `pass_loop_addr_lsr` | Strength-reduces loop-indexed address arithmetic into post-incrementing pointers. |
| **ILP reassociation** | `pass_ilp_reassoc` | Reassociates independent reduction chains to break serial data dependencies. |
| **CFG simplification, canonical switches & DCE** | `pass_cfg_dce_track_cfg_ex_scratch` / `pass_cfg_dce_scratch` | Removes unused SSA values, folds constant branches and diamonds, merges forwarding jump blocks, coalesces dense `if`/`else` chains into canonical `Switch` terminators (for single-bitmask and dense jump-table lowering in ISel), and eliminates unreachable code. |

## Shared backend analyses, instruction selectors, and encoders

[`ssa_driver.ddr`](../selfhost/backend/ssa_driver.ddr) runs shared target-parameterized
backend components — linear-scan register allocation with sparse BFS liveness,
rematerialization, and loop-weighted spill eviction
([`regalloc.ddr`](../selfhost/backend/regalloc.ddr)), canonical counted-loop
auto-vectorization analysis ([`loop_vec.ddr`](../selfhost/backend/loop_vec.ddr)),
and constant integer division/modulo strength reduction
([`div_magic.ddr`](../selfhost/backend/div_magic.ddr)) — and lowers the
optimized SSA program directly to the target platform's instruction selector
and stateless encoder:

- **ARM64 (`arm64-macos`, `arm64-ios`, `arm64-ios-simulator`, `arm64-linux`, `arm64-android`):**
  [`arm64_isel.ddr`](../selfhost/backend/arm64_isel.ddr) (with
  [`arm64_neon.ddr`](../selfhost/backend/arm64_neon.ddr) NEON auto-vectorization
  for counted integer elementwise/reduction/`min`/`max` loops, 4-lane SLP,
  elementwise `f32`/`f64`, and strided AoS loops,
  plus single-bitmask and dense jump-table `Switch` lowering) →
  [`arm64_enc.ddr`](../selfhost/backend/arm64_enc.ddr) →
  [`object_module.ddr`](../selfhost/backend/object_module.ddr) →
  [`macho.ddr`](../selfhost/backend/macho.ddr) /
  [`elf.ddr`](../selfhost/backend/elf.ddr) /
  [`archive.ddr`](../selfhost/backend/archive.ddr) +
  [`dwarf.ddr`](../selfhost/backend/dwarf.ddr).
- **x86-64 (`x86_64-linux`, `x86_64-windows`):**
  [`x86_isel.ddr`](../selfhost/backend/x86_isel.ddr) (native System V AMD64 and
  Win64 ABI, shared linear-scan register allocation, 0 `%r15` register-bank
  emulation, single-bitmask and jump-table `Switch` lowering, plus
  [`x86_sse.ddr`](../selfhost/backend/x86_sse.ddr) baseline SSE2 and runtime
  CPUID-dispatched AVX2 auto-vectorization for elementwise, reduction, `min`/`max`,
  and 4-lane SLP loops) →
  [`x86_enc.ddr`](../selfhost/backend/x86_enc.ddr) →
  [`object_module.ddr`](../selfhost/backend/object_module.ddr) →
  [`elf.ddr`](../selfhost/backend/elf.ddr) /
  [`pe.ddr`](../selfhost/backend/pe.ddr) /
  [`archive.ddr`](../selfhost/backend/archive.ddr) +
  [`dwarf.ddr`](../selfhost/backend/dwarf.ddr).
- **WebAssembly (`wasm32`, `wasm32-wasi`):**
  [`wasm_isel.ddr`](../selfhost/backend/wasm_isel.ddr) →
  [`wasm_bytes.ddr`](../selfhost/backend/wasm_bytes.ddr) (native typed Wasm
  locals, structured control flow, only 2 globals, and per-signature
  `call_indirect`).
- **ESP32 (`esp32`):**
  [`xtensa_isel.ddr`](../selfhost/backend/xtensa_isel.ddr) →
  [`xtensa_enc.ddr`](../selfhost/backend/xtensa_enc.ddr) →
  [`esp_image.ddr`](../selfhost/backend/esp_image.ddr) (bare-metal Xtensa LX6
  `call0` ABI and ROM-bootable `0xE9` firmware image).

## Incremental fragment cache and verification

The module [`ssa_fragments.ddr`](../selfhost/backend/ssa_fragments.ddr)
implements a content-hashed fragment cache used by both `ssa_driver` and CLI
`--incremental` in [`driver.ddr`](../selfhost/driver/driver.ddr). Each function
fragment is keyed on the SHA-256 of `"dunder-ssa-frag-v1"`, `FRAGMENT_VERSION`,
target, `run_opt`, entry flag, compiler binary identity, plus the function's
canonical HIR, referenced types, direct call signatures, embedded bytes/statics,
and constants. Warm hits reuse prebuilt `ObjectModule` fragments without
rerunning SSA optimization or ISel and produce results byte-for-byte identical
to clean builds. In the CLI (`driver.ddr`), unchanged project builds without
`--incremental` reuse verified whole-build receipts via
[`build_receipt.ddr`](../selfhost/driver/build_receipt.ddr), while `--incremental`
enables `ssa_fragments.ddr` via `can_use_incremental_fragments_pre_mir` /
`can_use_incremental_fragments` (falling back to a full build for unsupported
configurations such as `-g`, `--symbols`, `--verify-ssa`, `--fuzz-cov`,
`--runtime-profile`, `--app`, library outputs, custom link configs, Wasm, ESP32,
or Android). Read more in [fast rebuilds and agent
output](incremental.md) and [architecture overview](architecture.md).

The entire SSA pipeline is verified via the [SSA unit
tests](../tests/ssa_all_units.ddr) (and
[`tests/ssa_units.ddr`](../tests/ssa_units.ddr)), [the FFI/task parity
suite](../tests/suites/test_build_v2_ffi_tasks.ddr), and
`./tools/verify-selfhost.sh`.
