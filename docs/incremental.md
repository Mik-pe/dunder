# Snabba återbyggen och agentutdata

```sh
dunder check examples/functions.ddr --agent
dunder build examples/functions.ddr --incremental --timings
dunder check examples/functions.ddr --agent --timings=json
dunder test --affected
```

## Läs kontrollresultat som JSON

`dunder check --unused-functions` varnar med W1003 för privata toppnivåfunktioner som saknar referenser i paketet. Publika funktioner, metoder och funktioner med attribut undantas. En referens i ett test eller som funktionsvärde räknas också.

`check --agent` (liksom `build --agent`) skriver ett JSON-objekt per rad på
stdout. En lyckad kontroll rapporterar namn och typ för parametrar och lokala
bindningar, sedan en post med `kind: "ok"` och antal moduler. Varningar emitteras
som poster med `kind: "warning"`. Ett källfel ger en post med `kind: "error"`,
felkod, sökväg, meddelande och spann (samt valfria `note`-, `note_path`-,
`note_start`- och `note_end`-fält), följt av `kind: "failed"` med modul-, fel-
och varningsantal samt exitkod 1. `start` och `end` är nollbaserade
UTF-8-byteoffset i den angivna filen. Slutpositionen är exklusiv.
`--target wasm32` eller `wasm32-wasi` väljer Wasms pekarbredd även vid
typkontrollen.

## Bygg om ett projekt och återanvänd check/run

Vanlig `dunder build` från ett projekt, `dunder run` (oavsett argument efter
`--`) samt `dunder check` återanvänder tidigare resultat när kompilatorn,
byggargumenten, de upplösta källorna och inbäddade resurser är identiska.
Kompilatorn läser projektet på nytt och kontrollerar inmatningarnas (samt för
`build`/`run` den publicerade binärens) SHA-256. En ändrad eller borttagen
binär byggs om. Lyckade byggen och körningar sparar ett kvitto i användarens
cachekatalog under `dunder/builds`, och lyckade `check`-körningar sparar ett
kvitto under `dunder/checks`. Vid en träff skrivs eventuella varningar ut igen.

Byggen med `--timings`, `--agent`, `--debug`, `--app`, `--runtime-profile` eller
`--incremental` (och för `build` med explicit källfil) kör hela kedjan.
`dunder check` hoppar över kvittot vid `--timings`, `--agent` och
`--profile-compiler`.

## Återanvänd maskinkod

Modulen [`ssa_fragments.ddr`](../selfhost/backend/ssa_fragments.ddr) implementerar
en innehållshashad fragmentcache per funktion via `ssa_driver`s `cache_dir`-API
(lagrad som `.frag`-filer under `.dunder-ssa-cache`). Nyckeln i `ssa_fragments.ddr`
omfattar `"dunder-ssa-frag-v1"`, `FRAGMENT_VERSION`, målet, optimeringsläget
(`run_opt`), startflagga, funktionens kanoniska HIR, refererade typer, direkta
anropssignaturer och konstanter (däremot inte kompilatorbinärens identitet).
Återställda fragment innehåller färdiggenererade `ObjectModule`-delar med
rodata, importer och debuginformation som inte går genom SSA-optimeraren eller
ISel en andra gång.

I Dunder 1.0:s CLI-drivrutin (`selfhost/driver/driver.ddr`) skickas för
närvarande en tom `cache_dir` (`""`) till `ssa_driver`, så `--incremental`
hoppar över projektkvittot i `dunder/builds` och gör ett fullständigt
v2-bygge i stället för att aktivera per-funktionscachen.

## Mät byggkedjans faser

`--timings` skriver en sammanfattningsrad i textformat på stdout för `check`
(`check-v2 timings: load=... parse=... lower=... mono=... mir2=... total=...`) och för `build`
eller `install` (`build-v2 timings: load=... parse=... lower=... mono=... mir2=... emit=... image=... total=...`),
inklusive antal typer, funktioner och sänkta kroppar. Flaggan ger ingen
tidsutskrift för `run` eller `test` och redovisar inga återanvändningsantal.

Flaggorna `--timings=json` och `--profile-compiler` är ännu inte inkopplade
mot 1.0-drivrutinen: `--timings=json` dämpar textutskriften utan att ge någon
JSON-tidsrapport, och `--profile-compiler` tvingar enbart enkeltrådad
kompilering (`--jobs 1`) tillsammans med `--timings` (utan `compiler_detail`
eller `slowest_mir_functions`, som tillhörde det äldre gränssnittet i
`timings.ddr` och `compiler_profile.ddr`).

`--mir=off` stänger av SSA-optimeringspassen (`ssa_opts.run_opt = false`),
medan `--mir-opt=off` enbart påverkar kvittopolicyn för `test --affected`.
Även `-g` / `--debug` stänger av SSA-optimering och tvingar `--jobs 1`.

### Räkna allokeringar i det byggda programmet

```sh
dunder build examples/hello.ddr --runtime-profile -o build/profiled-hello
./build/profiled-hello
```

Efter en normal retur från `main` skriver programmet en `runtime_profile`
v1-JSON-post på stderr. Den räknar utförda allokeringar, begärda och
storleksklassade payloadbyte, nya och återanvända block, retain/release-anrop,
arraykloner, strängsnitt, postkonstruktion, postkloner och kopierade byte.
Heltalsräknarna är modulo 2^64. Retain/release räknar även anrop med noll och
odödliga strängar. Dessa trafikmått mäter inte levande minne eller toppminne.
Rapportformatet allokerar inget och dess poolinitiering räknas inte som en
vanlig allokering. Vanlig stdout och programmets exitstatus bevaras, även om
stderr är stängd. Fällor och explicita processavslut har ingen slutrapport.

Flaggan stöds för de tre POSIX-nativa målen (`arm64-macos`, `arm64-linux`,
`x86_64-linux`), inte för `x86_64-windows` eller WebAssembly. `check` accepterar
inte flaggan, och kompilatorn avvisar program vars kompilerade funktionskroppar
innehåller `task scope`. `test --affected` skiljer profilerade och vanliga byggen åt.
Kör allokering och kompilatorns fastider i separata observationer:
klockans egna temporära värden skulle annars ingå i allokeringstrafiken.
[Oberoende dogfood-fall](../benchmarks/dogfood/README.md) har ett verktyg för
validerad allokeringsattribuering och en separat vanlig tidsserie.

## Kör berörda tester

`test --affected` kör alla grupper första gången. Därefter återanvänder den
godkända resultat för grupper vars transitivt nåbara funktionskroppar och
typkontext matchar. Beroendena omfattar även funktionsvärden, jämförelsemetoder,
`for`-loopars `next`, `Display.str` vid utskrift och resursers städmetoder.
Om flera typer har en metod med samma namn kan en ändring köra om extra tester. En ändrad
tidsgräns eller ett ändrat skaläroptimeringsläge ger en ny körning.
Tester med nåbara systemanrop, råpekare eller
externa anrop körs varje gång eftersom omvärlden kan ha ändrats.
Misslyckade grupper behöver en ny godkänd körning. Vanlig `dunder test` kör
alltid hela sviten.

Resultatkvitton sparas under `.affected/` i den valda testutdatakatalogen
(`-o`). Sammanfattningen anger hur många grupper som hoppades över och hur
många som gick igenom eller misslyckades.
