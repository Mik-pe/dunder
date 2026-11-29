# Kodgenerering och SSA-optimering i Dunder 1.0

Dunder 1.0 kompilerar varje program genom en enda enkelriktad, typad pipeline
från källkod till nativ maskinkod eller WebAssembly — utan tokenomskrivning,
utan lyft från ARM64-maskinord och utan målplattformsemulering:

```text
parser -> HIR (hir_lower + hir_mono)
       -> MIR2 (mir_build + mir_verify + mir_init + mir_borrowck + mir_escape + mir_drop_elab)
       -> SSA MIR (ssa_ir + ssa_lower + ssa_verify + ssa_opt + ssa_runtime)
       -> Nativ ISel (arm64_isel | x86_isel | wasm_isel) + kodare (arm64_enc | x86_enc | wasm_bytes)
       -> ObjectModule (+ ssa_fragments SHA-256-cache)
       -> {Mach-O | ELF64 | PE32+ | WASM32/WASI}
```

Overflow, ogiltiga array- och sliceindex, UTF-8-gränser och ogiltiga
konverteringar behåller samma säkerhetsregler i alla byggprofiler och för alla
sex mål. Kompilatorn får bara ta bort en kontroll när SSA-analysen bevisar att
den aldrig kan utlösas.

## Gemensam helfunktionskedja

Alla nåbara funktioner passerar samma måloberoende helfunktionskedja efter
drop-elaborering i [`selfhost/mir2/mir_drop_elab.ddr`](../selfhost/mir2/mir_drop_elab.ddr):

1. **Sänkning till SSA MIR ([`ssa_lower.ddr`](../selfhost/ssa/ssa_lower.ddr)):**
   Omvandlar varje verifierad post-drop `MirBody` till en typad, måloberoende
   [`SsaFunc`](../selfhost/ssa/ssa_ir.ddr) med virtuella SSA-värden, basblock
   med blockparametrar och explicita `StackSlot(size, align)` för adresserbara
   eller sammansatta värden. Förstklassiga 2-ords `Copy`-vyer (`&str`, `&[]T`)
   passeras och returneras direkt som `(ptr, len)` utan 48-bytes
   stackbeskrivare.
2. **Semantisk verifiering ([`ssa_verify.ddr`](../selfhost/ssa/ssa_verify.ddr)):**
   Verifierar CFG-integritet, SSA-dominans, blockparameteraritet, strikt
   typlikhet över instruktioner och anrop samt `StackSlot`-gränser efter
   sänkning och efter varje optimeringspass.
3. **SSA-syntetiserad runtime ([`ssa_runtime.ddr`](../selfhost/ssa/ssa_runtime.ddr)):**
   Syntetiserar måloberoende runtimehjälpare, `task scope`-samordning och den
   skrivskyddade `.rodata`-tabellen `TYPE_DESC_TABLE` (för frysta sammansatta
   nyttolaster med `rc <= -3`) i samma SSA MIR-representation, så samtliga
   nativa mål delar samma verifierade hjälplogik.

## Enad SSA MIR-optimerare

Optimeraren i [`selfhost/ssa/ssa_opt.ddr`](../selfhost/ssa/ssa_opt.ddr) kör fem
sammansatta, verifierade pass över `SsaProgram` / `SsaFunc` (ersätter den äldre
skaläroptimeraren och lyftbaserade MIR-kedjan):

| Pass | Funktion i `ssa_opt.ddr` | Ansvar |
| --- | --- | --- |
| **Mem2Reg / SROA** | `pass_mem2reg` | Främjar oexponerade skalära `StackSlot`-platser och fält i POD-poster till rena SSA-värden och blockparametrar. |
| **Enad SSA-inlining** | `pass_inline` | Inlinar små och lövliknande funktioner (inkl. metoder, generiska instanser, `Option`/`Result` och vyer) direkt i SSA MIR med bevarad typ- och effektintegritet (och undviker inlining av funktioner med `INTRINSIC_STATIC_BYTES`). |
| **GVN & konstantvikning** | `pass_gvn_const_fold` | Dominatorbaserad värdenumrering, konstantvikning, algebraiska förenklingar och kopiepropagering. |
| **Gräns- & overfloweliminering** | `pass_check_elision` | Bevisar redundanta indexgräns- och overflowkontroller i loopar och raka block och eliminerar bevisat säkra kontroller. |
| **CFG-förenkling & DCE** | `pass_cfg_dce` | Tar bort oanvända SSA-värden, förenklar konstanta grenar, slår ihop tomma hoppblock och rensar onåbar kod. |

## Nativa instruktionsväljare och kodare

[`ssa_driver.ddr`](../selfhost/backend/ssa_driver.ddr) sänker det optimerade
SSA-programmet direkt till målplattformens egen instruktionsväljare och
tillståndslösa kodare:

- **ARM64 (`arm64-macos`, `arm64-linux`):**
  [`arm64_isel.ddr`](../selfhost/backend/arm64_isel.ddr) →
  [`arm64_enc.ddr`](../selfhost/backend/arm64_enc.ddr) →
  [`object_module.ddr`](../selfhost/backend/object_module.ddr) →
  [`macho.ddr`](../selfhost/backend/macho.ddr) /
  [`elf.ddr`](../selfhost/backend/elf.ddr) +
  [`dwarf.ddr`](../selfhost/backend/dwarf.ddr).
- **x86-64 (`x86_64-linux`, `x86_64-windows`):**
  [`x86_isel.ddr`](../selfhost/backend/x86_isel.ddr) (nativ System V AMD64- och
  Win64-ABI, linjär registerallokering, 0 `%r15`-registerbankemulering) →
  [`x86_enc.ddr`](../selfhost/backend/x86_enc.ddr) →
  [`object_module.ddr`](../selfhost/backend/object_module.ddr) →
  [`elf.ddr`](../selfhost/backend/elf.ddr) /
  [`pe.ddr`](../selfhost/backend/pe.ddr) +
  [`dwarf.ddr`](../selfhost/backend/dwarf.ddr).
- **WebAssembly (`wasm32`, `wasm32-wasi`):**
  [`wasm_isel.ddr`](../selfhost/backend/wasm_isel.ddr) →
  [`wasm_bytes.ddr`](../selfhost/backend/wasm_bytes.ddr) (nativa typade
  Wasm-lokaler, strukturerat kontrollflöde, endast 2 globaler och per-signatur
  `call_indirect`).

## Inkrementell fragmentcache och verifiering

Med `--incremental` cachar [`ssa_fragments.ddr`](../selfhost/backend/ssa_fragments.ddr)
färdigsänkta funktionsfragment nycklade på SHA-256 av funktionens SSA-innehåll,
mål, layout och kompilatoridentitet. Varma byggen återanvänder sänkta fragment
direkt i `ObjectModule` utan att köra om SSA-optimering eller ISel, och ger
byteidentiska binärer med rena byggen. Läs mer i
[snabba återbyggen och agentutdata](incremental.md) och
[1.0-arkitekturspecifikationen](memory-safety-1.0.md).

Hela SSA-kedjan verifieras via [SSA-enhetstesterna](../tools/test_ssa_source.ddr),
[paritetssviten](../tools/test_build_v2.ddr),
[FFI-/task-paritetssviten](../tools/test_build_v2_ffi_tasks.ddr) och
`./tools/verify-selfhost.sh`.
