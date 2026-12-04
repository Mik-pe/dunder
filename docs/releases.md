# Distribuera Dunder

## Dunder 1.3

`1.3.1` optimerar x86-64-kodgenereringen och körmiljön samt rättar ägarskaps-
och bitrotationsbuggar:

- **x86-64-registerallokering och kodgenerering**: rena inline-intrinsiker
  (bitoperationer, skift, wrapping-aritmetik, endian-byten, flyttalsbitar,
  atomiker och 1/2-op SIMD) markeras inte längre som anrop, vilket frigör
  7 GP- och 14 XMM-register i heta loopar; direktregisterläsning utan
  onödiga `mov`, immediate-folding (`cmp`/`add`/`sub`/`and`/`or`/`imul`),
  enkelinstruktions `shl`/`shr` för konstantskift, grenfritt `cmov` för
  `Select`, out-of-line trap-stubs för gräns-/overflowkontroller, inline
  fast-path för `arr.push()`, nativ `rol`/`ror` och grenfritt SWAR
  `reverse_bits()`.
- **x86-64-körmiljö och `std.bytes`**: registerbaserad, anropsfri fast-path i
  `__dunder_map_find` och snabb heltalshash/jämförelse för 4/8-bytes nycklar,
  16-bytes SSE2 `movdqu`-loopar i `mem_copy`/`mem_zero`, 8-bytes
  `mem_equal`, samt `.swap_bytes()` + `@inline` i `std.bytes`
  `read_u*_be`/`write_u*_be`.
- **Rättelser**: `Map::get()` djupklonar nu ägda värdetyper som `[]T` via
  `clone_syms` på både ARM64 och x86-64 (förhindrar use-after-free när
  returvärdet droppas), och `u8`/`u16` `.rotate_left()`/`.rotate_right()`
  roterar inom exakt bitbredd på ARM64.

`1.3.0` breddar standardbiblioteket, lånekontrollen, optimeraren och
utvecklarverktygen:

- **`std.bytes`**: snabba och gränskontrollerade block-, sök- och
  endian-operationer (`copy_range`, `copy_within`, `fill_range`, `fill`,
  `truncate`, `find_byte`, `find_byte_from`, `read_u{16,32,64}_{le,be}`,
  `write_u{16,32,64}_{le,be}`).
- **`std.sync`**: trådsäkra engångsprimitiv (`Once`, `OnceU64`, `OncePtr`,
  `OnceCell<T>`) samt nollinitierade statiska varianter (`StaticOnce`,
  `StaticOnceU64`, `StaticOncePtr`).
- **Lånekontroll och språkergonomi**: automatisk `&mut`-återlåning vid
  funktionsanrop, samtidiga disjunkta structfältlån, `type`-alias inklusive
  `extern "C" fn(...)`-funktionspekare samt modulglobala `static` och
  `static mut` placerade i `.bss`.
- **Optimerare och hårdvaruintrinsiker**: nativa ARM64- och x86-64-sänkningar
  för `.swap_bytes()`, `.trailing_zeros()`, `.leading_zeros()`,
  `.count_ones()`, `.count_zeros()` och `.reverse_bits()`, `@inline` /
  `@inline(always)` / `@inline(never)` med nivåindelad inlining över moduler
  samt sund gränskontrollseliminering (BCE) i räknade loopar.
- **CLI och verktyg**: `dunder test --filter <mönster>` / `-f`, tydligare
  `assert`-feldiagnostik med fil/rad och fångad `stderr`, samt
  `dunder build`/`run`/`install --symbols` för att behålla symboler i
  Mach-O- och ELF-binärer.

## Dunder 1.2

`1.2.0` introducerar låg-nivå- och systemprimitiv i språk, kompilator och
standardbibliotek:

- **`std.simd`**: explicita 128-bitars `@repr(C, align(16))`-vektortyper
  (`V128`, `F32x4`, `F64x2`, `I32x4`, `U32x4`, `U16x8`, `U8x16`) sänkta till
  ARM64 NEON och x86-64 SSE, med skalära reserver på WebAssembly och Xtensa.
- **`std.vm`**: korsplattformsallokering och skydd av virtuellt minne
  (`alloc_rw`, `alloc_jit` med `MAP_JIT` på macOS, `protect_*`,
  `jit_write_enable`, `icache_invalidate`, `page_size`).
- **`std.thread` och `std.sync`**: OS-trådar (`spawn_raw`, `join`, `detach`,
  `sleep_us`, `yield_now`, `available_parallelism`) samt `AtomicU32`, `Mutex`
  och `Condvar`.
- **Flyttal, heltal och `const`-evaluering**: `.to_u32_bits()`,
  `.to_u64_bits()`, `f32.from_u32_bits()`, `f64.from_u64_bits()`, `.mul_add()`,
  `.cast_unsigned()`, `.cast_signed()`, `sys.fp_*`-kontroll för FPCR/MXCSR
  (flush-to-zero och avrundningsläge), samt kompileringstidsevaluerade
  `size_of(T)`, `align_of(T)` och `offset_of(T, fält)` i `const`-uttryck.
- **ESP32 / Xtensa LX6**: förbättrad IRAM-placering (`@iram`), sänkning av
  32-bitars atomiker/konverteringar och verifierade firmware-byggen.

## Dunder 1.1

Med 1.1.0 kan `dunder build` skapa iOS-appar för enhet och simulator på
ARM64, delade bibliotek för Android på ARM64 och firmware för ESP32 med
Xtensa LX6. Externa verktyg med namn som `dunder-flash` kan anropas som
underkommandon, till exempel `dunder flash`. [Målplattformar och byggexempel](targets.md)

`1.1.1` rättar ägarskaps- och städhanteringen för `Option`- och `Result`-metoderna
`.unwrap_or(...)`, `.unwrap_or_default()`, `.ok()` och `.err()`, samt
uppdaterar droppflaggor när en enum-payload flyttas ut ur ett structfält.

`@no_alloc` låter kompilatorn kontrollera funktioner som ska köras utan
heapallokering. När en dynamisk array redan har reserverat utrymme kan
`try_push` lägga till ett element inom den befintliga kapaciteten.
Kör `dunder explain E5005` för ett exempel på allokeringsdiagnostiken.

## Dunder 1.0

`1.0.0` markerar den gemensamma enkelriktade native SSA-kompilatorn (`parser -> HIR -> MIR2 -> SSA MIR -> native/Wasm ISel`), med frysta fröbinärer för ARM64/macOS, ARM64/Linux och x86-64/Linux. Program som följer den dokumenterade 1.0-syntaxen, ägarskaps- och lånereglerna samt standardbibliotekets publika kontrakt fortsätter att bygga och behålla samma dokumenterade beteende i kompatibla 1.x-utgåvor på de tre primära värdarna. [Arkitekturöversikt](arkitektur.md) · [Målplattformar](targets.md)

## Uppgradera från 0.12 till 0.13 (historisk)

Byt `id: TaskID<T> = spawn jobs worker(arg)` mot
`task: Task<T> = jobs.spawn(worker, arg)`. Hämta resultatet med
`value := task.join()`. Handtaget förbrukas vid anropet. Om koden tidigare
använde `await jobs(id)` flera gånger, spara resultatet i en lokal variabel
och använd den igen.

Ersätt `await! jobs(id)` med `task.join()` och `await_any jobs(ids)` med
`jobs.wait_any(&tasks)`. För ett fristående jobb som returnerar `()` räcker
en egen sats, `jobs.spawn(worker, arg)`. Kör sedan `dunder test` i projektet.
[Parallella uppgifter och exempel](tasks.md)

I generiska deklarationer skrivs `where storable(T)` nu `where T: Storable`.
Ersätt ett metodkrav som `T.size: fn(T) -> i32` med en namngiven trait
och implementera den för de typer som används. En closure av typen `Fn(...)`
som fångar värden har en ägare. Använd `.clone()` när två ägare behöver dela
samma closure. [Generiska typer och closures](syntax.md)

## Versionsserien 0.11 (historisk)

Från `0.11.0` ska program som följer den dokumenterade syntaxen,
typ- och ägarskapsreglerna och standardbibliotekets publika kontrakt fortsätta
att bygga och ha samma dokumenterade beteende i senare 0.11-versioner.
Löftet gäller ARM64/macOS och Linux på ARM64 och x86-64. Varje kandidat provas
med den självbyggda kompilatorn på alla tre värdarna. Underhållsversioner får lägga till API:er
och rätta fel där kompilatorn tidigare accepterade ogiltiga program. En ändring
som kräver att giltiga program skrivs om hör till en ny versionsserie med
migrationsanvisningar.

Binärkompatibilitet mellan kompilatorversioner, intern representation och exakt
diagnostiktext kan ändras. Windows är en förhandsversion. WebAssembly och WASI är
korskompileringsmål med egna begränsningar för bland annat systemanrop och tasks.
Stabila installationer följer fortsatt den stabila releasekanalen.
[Målplattformar](targets.md)

### Uppgradera från 0.10

Kör `dunder upgrade` och sedan `dunder test` i projektet. Två kontroller kan
ge nya felmeddelanden i befintlig kod.

- Med `@derive(Eq)` måste varje structfält och varje enumvariants nyttolast
  uppfylla traiten `Eq`. Om en fälttyp har en egen `eq`-metod, lägg den i
  `impl Eq for Typ` eller använd `@derive(Eq)` även på fälttypen.
- En closure som fångar en ägd array eller resurs genom värde tar över den
  även när samma closure också innehåller lån. Behöver du fortsätta använda
  ägaren efteråt kan du låna värdet i fångstlistan, till exempel
  `fn[&values, &offset]() -> i32 { values.len + offset }`.

Bygg om FFI-kod som använder arrayer av `@c_layout`-structar. Avståndet i
byte mellan två element är nu `size_of(Typ)`, som i en C-array. Övervakade
HTTP-anrop behöver libcurl 7.66 eller senare för att kunna avbrytas även
under väntan på TLS eller svarshuvuden. [C-layout](ffi.md) · [HTTP-klienten](http.md)

## Installera en kompilator

För ARM64/macOS och för ARM64 och x86-64 med glibc på Linux behöver
installationen ett POSIX-skal, curl, gzip, awk och antingen
`sha256sum` eller `shasum`, utöver vanliga filverktyg.

```sh
curl -fsSLo install-dunder.sh https://raw.githubusercontent.com/Mik-pe/dunder/main/tools/install.sh && sh install-dunder.sh --release
export PATH="${DUNDER_HOME:-$HOME/.dunder}/bin:$PATH"
dunder --version
```

`--release` väljer senaste stabila version. För en bestämd tagg kan du
exempelvis köra `sh install-dunder.sh --release v1.1.1`. Skriptet kontrollerar
SHA-256 för arkivet och den uppackade binären samt att kompilatorn rapporterar
rätt version och värd innan den ersätter `dunder` i installationskatalogen.

### Windows x86-64

Ladda ner [Windowskompilatorn](https://github.com/Mik-pe/dunder/releases/latest/download/x86_64-windows.exe)
och [dess SHA-256](https://github.com/Mik-pe/dunder/releases/latest/download/x86_64-windows.sha256) från den senaste stabila releasen.
Kör följande i PowerShell i nedladdningskatalogen.

```powershell
$expected = ((Get-Content -LiteralPath .\x86_64-windows.sha256 -Raw).Trim() -split '\s+')[0]
if ((Get-FileHash -LiteralPath .\x86_64-windows.exe -Algorithm SHA256).Hash -ne $expected) { throw 'SHA-256 mismatch' }
.\x86_64-windows.exe --version
```

Versionsutskriften ska ange den valda versionen och `x86_64-windows`.
Lägg exe-filen som `dunder.exe` i en katalog på `PATH`. Med Git Bash går
det också att köra samma `install.sh --release` som på de andra värdarna.

`dunder upgrade` på Windows använder `curl.exe`, kontrollerar SHA-256 och
kör den hämtade filens `--version`. Om Windows håller den installerade filen
öppen och hindrar bytet får kommandot slutstatus 3. Det skriver ut sökvägar
och SHA-256 för den redan verifierade ersättningen. Stäng processerna som
använder den installerade filen. Ange sedan sökvägarna och hashen från
utskriften i PowerShell.

```powershell
$candidate = Read-Host 'Sökväg till verifierad ersättning'
$installed = Read-Host 'Sökväg till installerad kompilator'
$expected = Read-Host 'SHA-256'
if ((Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash -ne $expected) { throw 'SHA-256 mismatch' }
$backup = Join-Path ([IO.Path]::GetDirectoryName($candidate)) 'previous.exe'
[IO.File]::Replace($candidate, $installed, $backup)
& $installed --version
```

Den tidigare kompilatorn ligger nu i `previous.exe` bredvid den angivna
ersättningsfilens ursprungliga plats.

## Bygg releasepaket

Bygg projektets release på ARM64/macOS. Ange versionsnumret från
`compiler_version()` i `selfhost/driver/cli.ddr`. Med följande kommando
hamnar de färdiga filerna i `build/release/v1.1.1/`.

```sh
./tools/release.sh v1.1.1
```

Med en lokal versionstagg byggs den commit som taggen pekar ut. Utan tagg
används `HEAD`. Skriptet packar upp de incheckade källorna i en tillfällig
katalog och kör `tools/bootstrap.sh` där. Macens kompilator måste nå
fixpunkt och rapportera versionen från taggen. Den korskompilerar sedan
Linux- och Windowskompilatorerna från samma ingång, `selfhost/main.ddr`.
Kör hela testsviten inför publicering från samma incheckade revision.
Det första kommandot provar även releasepaketeringen på macOS. De andra
två kör de korsbyggda kompilatorerna i Kiri.

```sh
./tools/verify-selfhost.sh --all
./tools/verify-selfhost.sh --linux arm64 --all
./tools/verify-selfhost.sh --linux x86_64 --all
```

Inför x86-64-proven kontrollerar verifieraren att ett program kan välja
`argv[0]` vid processbyte. Om Kiri använder Rosetta utan detta stöd
registrerar skriptet samma Rosetta med flaggorna `P` och `F` (`PF`) i en privat
användar- och monteringsnamnrymd. Initieringen behöver `SYS_ADMIN` för
namnrymden och `SETFCAP` för rotanvändarens id-mappning. Alla
Linux-capabilities släpps före proven och containerns seccomp-filter är aktivt.
Med `release.sh`-flaggan `--outdir KATALOG` kan paketen skrivas till en annan katalog.

## Publicera

När bygget ska bli tillgängligt för `dunder upgrade`, använd Git med
skrivrättighet till repot och en autentiserad GitHub CLI.

```sh
./tools/release.sh v1.1.1 --publish
```

Om taggen saknades vid provbygget, sätt den på
commitvärdet i `release.txt` innan publiceringskommandot körs.

```sh
git tag v1.1.1 "$(sed -n 's/^commit=//p' build/release/v1.1.1/release.txt)"
```

En befintlig tagg på GitHub styr källrevisionen. Om taggen saknas skapar
skriptet den i `Mik-pe/dunder` på den byggda revisionen. Lokala annoterade
taggar behåller sin annotation. Därefter laddas filerna upp till ett
releaseutkast och hämtas tillbaka för bytejämförelse innan utkastet
publiceras. En version med förhandssuffix, exempelvis `v1.1.0-rc.1`,
publiceras som en förhandsrelease.

Efter ett avbrott kan samma kommando köras igen. För ett utkast fortsätter
uppladdningen med de filer som saknas eller skiljer sig. För en redan
publicerad release jämför skriptet de publicerade filerna med det lokala
bygget.

Skriptet skriver en kort standardbeskrivning. En förberedd versionstext kan
läggas i `build/release/v1.1.1/notes.md` och uppdateras separat:

```sh
gh release edit v1.1.1 --repo Mik-pe/dunder --notes-file build/release/v1.1.1/notes.md
```

## Filer som uppgraderaren läser

`release.txt` anger version och källcommit. Mål med gzip-arkiv har två SHA-256-värden i manifestet. Nyckeln `<mål>.gz.sha256` gäller gzip-arkivet och
`<mål>.sha256` gäller kompilatorns körbara fil, även för den direkt hämtbara Windowsfilen.

| Mål | Arkiv | Kontrollfil för arkivet |
| --- | --- | --- |
| ARM64 macOS | `arm64-macos.gz` | `arm64-macos.sha256` |
| ARM64 Linux | `arm64-linux.gz` | `arm64-linux.sha256` |
| x86-64 Linux | `x86_64-linux.gz` | `x86_64-linux.sha256` |
| x86-64 Windows | `x86_64-windows.exe` | `x86_64-windows.sha256` |

`dunder upgrade` läser manifestet från GitHubs senaste stabila release.
`dunder upgrade --version v1.1.1` väljer den namngivna releasen.
`--check` kontrollerar om en nyare version finns utan att skriva till disk och
`--force` installerar även när versionen redan är installerad.

`dunder run tests/suites/test_release.ddr` (eller `./tools/verify-selfhost.sh --release`) provar paketering, avbruten uppladdning och
omkörning i en lokal Git-kopia med simulerad GitHub CLI.

`dunder run tests/suites/test_upgrade.ddr -- KOMPILATOR` provar den nativa uppgraderaren
mot lokala releasefiler. Både namngivna och senaste releaser måste ersätta
filen atomiskt, bevara symlänken och lämna den tidigare filens innehåll
orört för en redan öppen läsare. Även fixturens återställning använder en
ny tempfil och namnbyte: skrivning över en tidigare körd Mach-O-fil kan
lämna macOS signaturcache inkonsekvent. Se Apples
[Updating Mac Software](https://developer.apple.com/documentation/security/updating-mac-software).
