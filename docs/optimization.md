# Code Generation and SSA Optimization in Dunder 1.0

Dunder 1.0 compiles every program through a single unidirectional, typed
pipeline from source code to native machine code or WebAssembly — without token
rewriting, without lifting from ARM64 machine words, and without target-platform
emulation:

```text
parser -> HIR (hir_lower + hir_mono)
       -> MIR2 (mir_build + mir_verify + mir_init + mir_borrowck + mir_escape + mir_drop_elab)
       -> SSA MIR (ssa_ir + ssa_lower + ssa_opt; optional ssa_verify / ssa_runtime)
       -> Native ISel (arm64_isel | x86_isel | wasm_isel) + encoders (arm64_enc | x86_enc | wasm_bytes)
       -> ObjectModule (+ optional ssa_fragments SHA-256 cache)
       -> {Mach-O | ELF64 | PE32+ | WASM32/WASI}
```

Overflow, invalid array and slice indices, UTF-8 boundaries, and invalid
conversions preserve the same safety rules in all build profiles and across all
six targets. The compiler may only remove a check when SSA analysis proves it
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
2. **Semantic verification ([`ssa_verify.ddr`](../selfhost/ssa/ssa_verify.ddr)):**
   Verifies CFG integrity, SSA dominance, block-parameter arity, strict type
   equality across instructions and calls, and `StackSlot` bounds when
   verification is enabled (`verify_ssa` and `verify_each` per pass, for
   example in the unit tests; regular CLI builds run without this extra pass).
3. **Optional SSA-synthesized runtime ([`ssa_runtime.ddr`](../selfhost/ssa/ssa_runtime.ddr)):**
   Synthesizes target-independent runtime helpers, `task scope` coordination,
   and the read-only `.rodata` table `TYPE_DESC_TABLE` (for frozen composite
   payloads with `rc <= -3`) when `BuildOptions.synthesize_runtime` is enabled
   (for example in the SSA runtime and E2E tests). In regular CLI builds, each
   ISel backend emits the runtime helpers directly.

## Unified SSA MIR optimizer

The optimizer in [`selfhost/ssa/ssa_opt.ddr`](../selfhost/ssa/ssa_opt.ddr) runs
five composed, verified passes over `SsaProgram` / `SsaFunc` (disabled with
`--mir=off` or `-g`/`--debug`, replacing the older scalar optimizer and
lifting-based MIR pipeline):

| Pass | Function in `ssa_opt.ddr` | Responsibility |
| --- | --- | --- |
| **Mem2Reg / SROA** | `pass_mem2reg` | Promotes unexposed scalar `StackSlot` locations and fields in POD structs to pure SSA values and block parameters. |
| **Unified SSA inlining** | `pass_inline` | Inlines small and leaf-like functions (including methods, generic instances, `Option`/`Result`, and views) directly in SSA MIR while preserving type and effect integrity (and avoids inlining functions containing `INTRINSIC_STATIC_BYTES`). |
| **GVN & constant folding** | `pass_gvn_const_fold` | Dominator-based value numbering, constant folding, algebraic simplifications, and copy propagation. |
| **Bounds & overflow elimination** | `pass_check_elision` | Proves redundant index-bounds and overflow checks in loops and straight-line blocks and eliminates provably safe checks. |
| **CFG simplification & DCE** | `pass_cfg_dce` | Removes unused SSA values, simplifies constant branches, merges empty jump blocks, and eliminates unreachable code. |

## Native instruction selectors and encoders

[`ssa_driver.ddr`](../selfhost/backend/ssa_driver.ddr) lowers the optimized SSA
program directly to the target platform's own instruction selector and stateless
encoder:

- **ARM64 (`arm64-macos`, `arm64-linux`):**
  [`arm64_isel.ddr`](../selfhost/backend/arm64_isel.ddr) →
  [`arm64_enc.ddr`](../selfhost/backend/arm64_enc.ddr) →
  [`object_module.ddr`](../selfhost/backend/object_module.ddr) →
  [`macho.ddr`](../selfhost/backend/macho.ddr) /
  [`elf.ddr`](../selfhost/backend/elf.ddr) +
  [`dwarf.ddr`](../selfhost/backend/dwarf.ddr).
- **x86-64 (`x86_64-linux`, `x86_64-windows`):**
  [`x86_isel.ddr`](../selfhost/backend/x86_isel.ddr) (native System V AMD64 and
  Win64 ABI, linear register allocation, 0 `%r15` register-bank emulation) →
  [`x86_enc.ddr`](../selfhost/backend/x86_enc.ddr) →
  [`object_module.ddr`](../selfhost/backend/object_module.ddr) →
  [`elf.ddr`](../selfhost/backend/elf.ddr) /
  [`pe.ddr`](../selfhost/backend/pe.ddr) +
  [`dwarf.ddr`](../selfhost/backend/dwarf.ddr).
- **WebAssembly (`wasm32`, `wasm32-wasi`):**
  [`wasm_isel.ddr`](../selfhost/backend/wasm_isel.ddr) →
  [`wasm_bytes.ddr`](../selfhost/backend/wasm_bytes.ddr) (native typed Wasm
  locals, structured control flow, only 2 globals, and per-signature
  `call_indirect`).

## Incremental fragment cache and verification

The module [`ssa_fragments.ddr`](../selfhost/backend/ssa_fragments.ddr)
implements a content-hashed fragment cache via `ssa_driver`'s `cache_dir` API.
Each function fragment is keyed on the SHA-256 of `"dunder-ssa-frag-v1"`,
`FRAGMENT_VERSION`, target, `run_opt`, entry flag, plus the function's canonical
HIR, referenced types, direct call signatures, and constants (though not the
identity of the compiler binary). Warm hits reuse prebuilt `ObjectModule`
fragments without rerunning SSA optimization or ISel and produce results
byte-for-byte identical to clean builds. In the CLI (`driver.ddr`), an empty
`cache_dir` is currently passed, so `dunder build --incremental` awaits wiring
to `ssa_fragments.ddr`. Read more in [fast rebuilds and agent
output](incremental.md) and [the 1.0 architecture
specification](memory-safety-1.0.md).

The entire SSA pipeline is verified via the [SSA unit
tests](../tests/ssa_all_units.ddr) (and
[`tests/ssa_units.ddr`](../tests/ssa_units.ddr)), [the FFI/task parity
suite](../tests/suites/test_build_v2_ffi_tasks.ddr), and
`./tools/verify-selfhost.sh`.
