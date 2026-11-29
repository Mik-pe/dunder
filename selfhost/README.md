# Dunderkompilatorn

Kör från projektets rot för att bygga kompilatorn och köra ett program.

```sh
dunder_bin="$(./tools/bootstrap.sh)"
"$dunder_bin" run examples/hello.ddr
```

[Bootstrap](../bootstrap/README.md) beskriver de frysta kompilatorerna och hur
självbyggena jämförs. Alla tre värdar bygger [samma kompilator](main.ddr).

## Från källfil till program

1. [Drivrutinen](driver/driver.ddr) läser [manifest](driver/manifest.ddr),
   löser beroenden och väljer mål. [Modulladdaren](driver/modules.ddr) löser
   importer och bevarar källpositionerna så att ett fel pekar på rätt fil, rad
   och kolumn. För oförändrade projektbyggen kontrollerar
   [byggkvittot](driver/build_receipt.ddr) inmatningarnas och kompilatorns SHA-256.
2. [Lexern](frontend/lexer.ddr) och [parsern](frontend/parser.ddr) bygger ett
   förlustfritt [AST](frontend/ast.ddr) och expanderar
   [`@derive`](frontend/derive.ddr). Vid syntaxfel synkroniserar parsern mot
   nästa sats så att flera diagnostikmeddelanden kan samlas i samma körning.
   [Diagnostiken](frontend/diagnostics.ddr) och
   [felkodsförklaringarna](frontend/explain.ddr) ger sekundära `note:`-spann,
   `help:`-råd och `dunder explain`. [Riktlinjer för diagnostik](../docs/diagnostics.md)
3. [HIR-sänkningen](hir/hir_lower.ddr) löser deklarationer, metoder och traits
   in i den gemensamma [typtabellen](hir/hir_types.ddr) och
   [HIR-representationen](hir/hir_body.ddr), och
   [monomorfiseraren](hir/hir_mono.ddr) specialiserar generiska funktioner och
   typer innan typinformationen fryses.
4. [MIR2-kedjan](mir2/mir_check.ddr) sänker varje funktionskropp via
   [`mir_build.ddr`](mir2/mir_build.ddr) till högnivå-CFG ([`mir_body.ddr`](mir2/mir_body.ddr))
   med delade `defer`-block och kör [`mir_verify.ddr`](mir2/mir_verify.ddr),
   [definitiv initiering](mir2/mir_init.ddr), [CFG-lånekontroll](mir2/mir_borrowck.ddr),
   [råpekarkontroll](mir2/mir_escape.ddr) och
   [drop-elaborering](mir2/mir_drop_elab.ddr). [Minnesmodellen](../docs/memory.md)
   beskriver språkreglerna.
5. [SSA-sänkningen](ssa/ssa_lower.ddr) omvandlar post-drop MIR2 till måloberoende
   typad [SSA MIR](ssa/ssa_ir.ddr), där [SSA-optimeraren](ssa/ssa_opt.ddr)
   optimerar nåbara funktioner och [SSA-verifieraren](ssa/ssa_verify.ddr) kan
   kontrollera invarianterna.
6. [SSA-drivrutinen](backend/ssa_driver.ddr) styr respektive måls
   instruktionsväljare ([`arm64_isel.ddr`](backend/arm64_isel.ddr),
   [`x86_isel.ddr`](backend/x86_isel.ddr), [`wasm_isel.ddr`](backend/wasm_isel.ddr))
   och tillståndslösa kodare ([`arm64_enc.ddr`](backend/arm64_enc.ddr),
   [`x86_enc.ddr`](backend/x86_enc.ddr), [`wasm_bytes.ddr`](backend/wasm_bytes.ddr))
   in i [`object_module.ddr`](backend/object_module.ddr) och formatemittrarna
   ([`macho.ddr`](backend/macho.ddr), [`elf.ddr`](backend/elf.ddr),
   [`pe.ddr`](backend/pe.ddr), [`dwarf.ddr`](backend/dwarf.ddr)). Drivrutinen
   publicerar programfilen först efter ett lyckat bygge.
   [`ssa_fragments.ddr`](backend/ssa_fragments.ddr) tillhandahåller
   per-funktionscachning via `ssa_driver`-API:t (CLI `--incremental` passerar
   ännu `""` som `cache_dir` i [`driver.ddr`](driver/driver.ddr) och använder
   i stället [byggkvittot](../docs/incremental.md)).

## Tasks i kompilatorn

Kompilatorn använder `task scope` för parallell bearbetning över flera arbetare i
[modullexning](tasks/lex_modules.ddr), parsning ([`driver.ddr`](driver/driver.ddr)),
[HIR-sänkning](hir/hir_lower.ddr), [MIR2-kontroll](mir2/mir_check.ddr),
[SSA-sänkning](ssa/ssa_lower.ddr) och [SSA-optimering](ssa/ssa_opt.ddr) via
[`ssa_driver.ddr`](backend/ssa_driver.ddr), nativ kodgenerering i
[`arm64_isel.ddr`](backend/arm64_isel.ddr) och [`x86_isel.ddr`](backend/x86_isel.ddr)
samt [Mach-O-sidhashning](tasks/sign_macho.ddr). Arbetarna delar den frysta
`TypeTable`- och `HirProgram`-bilden och returnerar resultat i deterministisk
ordning. `--jobs 1`, `-g`/`--debug` och `--profile-compiler` kör kedjan på en tråd.
`check` stannar efter semantisk kontroll och MIR2-verifiering.
[Arbetsbudget och funktionsjobb](../docs/tasks.md#kompilatorn-som-taskkonsument) ·
[SSA-pass och verifiering](../docs/optimization.md#gemensam-helfunktionskedja)

## Inbäddat standardbibliotek

Ändra källfilerna i [stdlib](../stdlib/), [preludiet](../runtime/prelude/) eller
[flyttalsformatteraren](../runtime/float.ddr).
[Modullistan](../stdlib/modules.txt) anger vilka standardmoduler som följer med
kompilatorn. Regenerera [bundled.ddr](bundled.ddr) innan kompilatorn byggs om.

```sh
"$dunder_bin" run selfhost/embed.ddr
```

## Verifiering

`./tools/dev.sh` gör ett inkrementellt bygge och kör kärnsviterna.
`./tools/verify-selfhost.sh` börjar med ett nytt självbygge från värdens frö.

Testverktygen i Dunder kör bland annat Node.js för Wasm och en C-kompilator för
ABI-proven. DWARF-proven använder `/usr/bin/dwarfdump` på macOS och
`/usr/bin/llvm-dwarfdump` på Linux (Debianpaketet `llvm`).
Git, curl, gzip och openssl används också. Biblioteksproven
använder libcurl, SQLite, OpenSSL 3 och Argon2. [HTTP](../docs/http.md) · [SQLite](../docs/sqlite.md)
· [Kryptobibliotek per plattform](../docs/crypto.md)

```sh
./tools/dev.sh --filter isel
./tools/verify-selfhost.sh
```

`--fast` kör kärnsviterna. Utan nivåflagga (eller med `--full` / `--exhaustive`)
körs den ordinarie verifieringen (på ARM64 väljer `--filter ssa` dessutom
`unit:ssa_all_units`). `--release` och `--all` lägger till releaseproven på
macOS. `--filter` väljer sviter med matchande namn.

På macOS bygger skriptet Dunder från det lokala fröet och korskompilerar
Linuxkompilatorn, verifieraren och kompilatorns API-fixtur. Öppna Kiri och
välj arkitektur. Alla efterföljande flaggor går till verifieringen.

```sh
./tools/verify-selfhost.sh --linux arm64 --all --jobs 2
./tools/verify-selfhost.sh --linux x86_64 --filter test-io
```

Kiri bygger testbilden från Debians `bookworm-slim` för den valda
arkitekturen och systempaketen i `tools/verify-selfhost.sh`. Oförändrade byggsteg återanvänds ur cachen. Med
`DUNDER_KIRI_IMAGE` kan du välja en förberedd bild för samma arkitektur.
Gästen läser källträdet och de färdigbyggda ELF-filerna skrivskyddat.
CLI-proven kompilerar sina testprogram i gästen med en egen tillfällig
byggvolym. Releasepaketeringen provas på macOS. På en Linuxvärd körs
`./tools/verify-selfhost.sh` direkt med värdens frö.

Enskilda testgrupper kan listas, byggas och köras från projektets rot.

```sh
"$dunder_bin" build-tests tests/suite.ddr --list
"$dunder_bin" build-tests tests/suite.ddr --group 0 -o build/group0
./build/group0
```

[Låneproven](../tools/test_local_borrows.ddr) och [fältflyttarna](../tools/test_partial_moves.ddr)
korsbygger de tre nativa målen och kör värdens bilder. Med
`--runner TARGET=COMMAND` kan de även köra en korsbyggd bild i en lokal
målmiljö. Kommandot får bildens absoluta sökväg som sista argument.
[Målplattformar och körmiljöer](../docs/targets.md)
