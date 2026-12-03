# Målplattformar och korskompilering

Dunder väljer normalt den aktuella maskinens mål. `--target` väljer uttryckligen
formatet och ABI:t för bygget, oberoende av värddatorns OS och processor.

| Mål | Filformat | Körmiljö |
| --- | --- | --- |
| `arm64-macos` | Mach-O med ad hoc-signatur | macOS på Apple Silicon |
| `arm64-ios` | Mach-O med iOS-plattform | iPhone och iPad med iOS 17 eller senare |
| `arm64-ios-simulator` | Mach-O med simulatorplattform | iOS-simulator på Apple Silicon, iOS 17 eller senare |
| `arm64-android` | ELF64, AArch64, delat bibliotek | Android med `arm64-v8a` och Bionic |
| `arm64-linux` | ELF64, AArch64 | Linux på ARM64 |
| `x86_64-linux` | ELF64, x86-64 | Linux på x86-64 (SSE2-basnivå) |
| `wasm32` | WebAssembly-modul | Webbläsare eller fristående Wasm-värd med bulkminnesoperationer |
| `wasm32-wasi` | WebAssembly-modul (WASIp1) | WASI-värd (`wasi_snapshot_preview1`: `fd_write`, `proc_exit`) |
| `x86_64-windows` | PE32+ | Windows på x86-64 med Win64-anropskonvention, Unicode-sökvägar och systemtrådar. Kompilatorn distribueras som en korsbyggd `.exe`. |
| `esp32` | ESP32 ROM-bild (`0xE9`, `.bin`) | Bare-metal Xtensa LX6 (`call0`-ABI) på ESP32 med egen DRAM-heap och UART0-utskrift |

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

Utdata går till `build/<target>/<name>` om `-o` saknas. Wasm-filer får ändelsen `.wasm`, Windowsbinärer `.exe` och ESP32-bilder `.bin`. Samma regler gäller
projekt med `dunder.toml`. Måltripplarna `aarch64-apple-darwin`,
`aarch64-unknown-linux-gnu`, `x86_64-unknown-linux-gnu`, `wasm32-unknown-unknown`,
`wasm32-wasip1`/`wasi`, `x86_64-pc-windows-msvc`/`windows`, `xtensa-esp32`/`xtensa-esp32-none`,
`aarch64-apple-ios`, `aarch64-apple-ios-sim` och `aarch64-linux-android` accepteras också som
alias. Vanliga Linuxbinärer använder direkta systemanrop. Program med
nåbara externa anrop använder systemets dynamiska loader och de bibliotek
som programmet deklarerar.

På macOS kan du köra de två nybyggda Linuxprogrammen i Kiri. Båda ska
skriva `42` och `true`, en rad vardera.

```sh
kiri run --rm --platform linux/arm64 -v "$PWD/build/arm64-linux:/out:ro" arm64v8/debian:bookworm-slim /out/hello
kiri run --rm --platform linux/amd64 -v "$PWD/build/x86_64-linux:/out:ro" amd64/debian:bookworm-slim /out/hello
```

[Kompilatorns verifiering](../selfhost/README.md#verifiering) använder samma
uppdelning för att prova den korsbyggda Linuxkompilatorn och dess verktyg.

Alla tio mål ingår i samma kompilator. Den skriver maskinkod och binärformat
direkt. Kompilering kräver inga målpaket, headers, sysroot, externa kompilatorer,
assemblatorer eller länkare, och kör ingen kod från målplattformen.

`run` och `test` kör bara program för den egna plattformen. Ett annat mål ger
ett tydligt fel före publicering eller körning. Använd `build` och flytta
filen till målplattformen för att köra den där (eller `dunder flash` för ESP32). `check` behöver ingen native
backend, och `--list-targets` listar de stödda målen. Flaggan `-g` / `--debug` (stöds för `build`, `run` och `install`)
emitterar DWARF v4-debuginformation och symboltabeller för macOS och Linux.
För finstyrning av binärer finns även `--subsystem console|gui` (Windows),
`--rpath <sökväg>` (Darwin/Linux) och `--libc gnu|musl` (Linux). `dunder lsp`
startar en JSON-RPC-språkserver över standardströmmar. x86-64/macOS är ännu inte ett körmål.

Detaljer för Windows- och WASI-målen verifieras i
[WASI- och Windowsproven](../tests/suites/test_wasi_and_windows.ddr). På nativa mål
växer programheapen dynamiskt med extra allokeringssidor (slabs) utöver den
initiala mappningen (med upp till `1 GiB` per enskild allokering), och
`sys.read_u8`/`read_u8_limit`/`read_text_limit` stöder upp till `1 GiB` (`1 073 741 823` byte).

## WebAssembly

`wasm32` och aliaset `wasm32-unknown-unknown` använder 32-bitars pekare och
`usize`. `i64` och `u64` behåller 64 bitar. `@repr(C)` använder målets
fältstorlekar. Den självbyggda kompilatorn översätter samma typkontrollerade
funktioner och minnesoperationer som de nativa målen till Wasm. Modulen exporterar
`memory`, `__indirect_function_table`, `_start` (för `wasm32-wasi`) samt alla
icke-externa användarfunktioner (inklusive `main` och publika
biblioteksfunktioner). Tabellen kan användas av
värden för att anropa en Dunder-callback.

`@link("modul") extern "C" { ... }` blir typade funktioner i importtabellen när
deklarationerna används. Gränssnittet tar skalärer och pekare och skickar
`@repr(C)`-structar via pekare. JavaScript tar emot i64-värden som `BigInt`
och 32-bitars heltal som `Number`. Ett osignerat i32-format kan läsas med
`value >>> 0`. Värden tillhandahåller utskriftsfunktioner under importmodulen
`dunder`. Ett program som skriver ett heltal och en bool kan köras så här.

```sh
dunder build examples/hello.ddr --target wasm32 -o hello.wasm
node -e 'WebAssembly.instantiate(require("fs").readFileSync("hello.wasm"), {
  dunder: {print_i32: console.log, print_bool: x => console.log(Boolean(x))}
}).then(({instance}) => instance.exports.main())'
```

`print_string` får en pekare till strängens 64-bitars bytelängd i
little-endian-format, följd av UTF-8-texten på offset 8. Läs `instance.exports.memory.buffer`
i varje värdanrop eftersom `memory.grow` kan ge en ny buffert. Den kompakta
Dunder-runtimen använder en first-fit-frilista och en bump-pekare (`$hp`) med
8-byte-storlekshuvuden i linjärt minne (`memory.grow`) för dynamiska arrayer,
referensräknade strängar och scratch-regioner. Adresserbara lokaler ligger på
en kontrollerad värdestack i linjärt minne. En
Wasm-fälla avslutar anropet. Skapa en ny instans om programmet ska startas
om efter ett sådant fel. Program som behöver filer eller fönster anger
värdens API via importer. `std.sys.decode_u8` och `decode_u8_range` fungerar i
linjärt minne.

I `tools/verify-selfhost.sh` kör Node bland annat program för sammansatta
arrayer och byteoperationer. Proven kontrollerar både korrekta resultat och
Wasm-fällor för ogiltiga index eller intervall.
[Arrayprov](../tests/suites/test_aggregate_arrays.ddr) · [Byte- och minnesprov](../tests/suites/test_memory_bytes.ddr)

## Bootstrap och kodgenerering

Den självbyggda kompilatorn i `selfhost/` läser samma källspråk och
standardbibliotek för alla mål. Frysta Dunder-kompilatorer för de tre
nativa värdarna kan bygga om källorna offline. Bootstrap-skriptet
verifierar två byteidentiska självbyggen. [Återbyggnad](../bootstrap/README.md)

Samtliga sju mål kompileras genom Dunder 1.0:s gemensamma enkelriktade pipeline
(`parser -> HIR -> MIR2 -> SSA MIR`) och därefter direkt till respektive måls
nativa instruktionsväljare och binärformat:

- **ARM64 (`arm64-macos`, `arm64-linux`):**
  [`arm64_isel.ddr`](../selfhost/backend/arm64_isel.ddr) sänker verifierad SSA MIR
  direkt till AArch64-maskinkod via den tillståndslösa kodaren
  [`arm64_enc.ddr`](../selfhost/backend/arm64_enc.ddr) och
  [`object_module.ddr`](../selfhost/backend/object_module.ddr), som sedan skrivs som
  ad hoc-signerad Mach-O ([`macho.ddr`](../selfhost/backend/macho.ddr)) eller
  ELF64 ([`elf.ddr`](../selfhost/backend/elf.ddr)).
- **x86-64 (`x86_64-linux`, `x86_64-windows`):**
  [`x86_isel.ddr`](../selfhost/backend/x86_isel.ddr) sänker verifierad SSA MIR
  direkt till nativ System V AMD64- respektive Win64-ABI (utan emulerad
  `%r15`-registerbank) via den tillståndslösa kodaren
  [`x86_enc.ddr`](../selfhost/backend/x86_enc.ddr) och
  [`object_module.ddr`](../selfhost/backend/object_module.ddr) till
  ELF64 ([`elf.ddr`](../selfhost/backend/elf.ddr)) eller
  PE32+ ([`pe.ddr`](../selfhost/backend/pe.ddr)).
- **WebAssembly (`wasm32`, `wasm32-wasi`):**
  [`wasm_isel.ddr`](../selfhost/backend/wasm_isel.ddr) +
  [`wasm_bytes.ddr`](../selfhost/backend/wasm_bytes.ddr) sänker verifierad SSA MIR
  direkt till nativa typade Wasm-lokaler, strukturerade kontrollblock, endast
  två modulglobaler och per-signatur `call_indirect`. `wasm32` använder
  värdimporten `dunder` medan `wasm32-wasi` kopplar standardutskrift och exit
  till `wasi_snapshot_preview1`.
- **ESP32 (`esp32`):**
  [`xtensa_isel.ddr`](../selfhost/backend/xtensa_isel.ddr) sänker verifierad SSA MIR
  direkt till Xtensa LX6-maskinkod (`call0`-ABI) via
  [`xtensa_enc.ddr`](../selfhost/backend/xtensa_enc.ddr) och paketerar resultatet
  som en direkt ROM-bootbar ESP32-firmwarebild (`0xE9` utökat huvud med
  IRAM på `0x40080000` och DRAM på `0x3FFB0000`) via
  [`esp_image.ddr`](../selfhost/backend/esp_image.ddr). En egen bare-metal
  startsekvens stänger av WDT-timers, sätter stackpekaren i DRAM, initierar en
  DRAM-heap och skriver `print(...)` direkt till UART0 utan ESP-IDF eller GCC.

## Externa underkommandon (`dunder-<cmd>`) och ESP32

`dunder <cmd>` slår upp en körbar fil vid namn `dunder-<cmd>` i `dunder`-binärens
katalog, `$DUNDER_HOME/bin` (`~/.dunder/bin`) eller `$PATH` (motsvarande Cargo)
när `<cmd>` inte är ett inbyggt underkommando. Det gör att maskinvaruverktyg som
`dunder-flash` kan köras sömlöst med `dunder flash`, `dunder help flash` och listas
i `dunder --help`.

Kör heaptestet på ett anslutet ESP32-testkort med `dunder-flash` installerat.
Provet kontrollerar att heapen återgår till sitt utgångsläge och skriver
`ESP32_HEAP_OK` på UART när alla kontroller passerat.

```sh
dunder build tests/fixtures/esp32_heap.ddr --target esp32 -o build/esp32/esp32_heap.bin
dunder flash build/esp32/esp32_heap.bin --monitor --timeout 15000
```

Callback-bryggan sparar, nollar och återställer trådens arenaregister i
`extern`-funktioners prolog och epilog (`X19`–`X21` på ARM64, `R15` på SysV
x86-64), vilket isolerar allokeringar över nästlade anrop och främmande OS-trådar.
[SSA-drivrutin](../selfhost/backend/ssa_driver.ddr) · [ARM64-ISel](../selfhost/backend/arm64_isel.ddr) · [x86-64-ISel](../selfhost/backend/x86_isel.ddr) · [Wasm-ISel](../selfhost/backend/wasm_isel.ddr) · [Xtensa-ISel](../selfhost/backend/xtensa_isel.ddr) · [PE32+-skrivare](../selfhost/backend/pe.ddr)

Vanliga Linuxbilder innehåller egen startkod och direkta systemanrop, utan
dynamisk laddare eller libc. Compile-time-predikatet `target_is("...")` i
`if`/`else if`-grenar utvärderas vid kompilering och hoppar över onåbara
grenar innan `@link`/`extern`-symboler registreras; exempelvis bygger `std.process`
statiska ELF-binärer på Linux via `sys.linux_syscall` och `sys.envp` utan
`libc` eller `libdl`. Nåbara `extern`-deklarationer ger en dynamisk
ELF med deklarerade bibliotek och symboler, separata RX/RW-segment och
målets C-ABI. Grafikexemplen i testbädden
[dunder-hundmat](https://github.com/Mik-pe/dunder-hundmat) använder dessa
importer för att ladda och anropa grafiken. Stacken är inte körbar och
kodsegmentet är inte skrivbart. Linux-retur och runtimefel använder
`exit_group` så att även grafikdrivrutinens arbetstrådar avslutas.
Systembiblioteket anpassar anropsnummer, argument, metadata-layout och felkoder
till målet. Dunders interna funktions-ABI är inte ett publikt C-ABI.

## Mobilmål

`target_is("ios")` väljer både enheten och simulatorn. Använd
`target_is("ios-simulator")` för simulatorn och `target_is("darwin")` för
kod som delar Apple-ABI mellan macOS och iOS. `target_is("macos")` väljer
macOS och `target_is("android")` väljer Android. `target_is("linux")`
väljer Dunders två Linuxmål. Alla tre mobilmål ingår i `arm64` och `native`.
Använd motsvarande nycklar i `@link` och i `[target.<mål>.native]`.

`dunder build --app --target arm64-ios-simulator` skapar en installerbar
simulatorapp. Byt till `arm64-ios` för enhetsbygge. `.app`-katalogen följer
iOS layout med den körbara filen och `Info.plist` direkt i katalogen.
`[app].bundle_id` väljer appens identifierare. Körning på en fysisk enhet
kräver Apples signering och en provisioneringsprofil för appen och enheten.

```sh
dunder build examples/hello.ddr --app --target arm64-ios-simulator -o build/Hello.app
xcrun simctl install booted build/Hello.app
```

### Android

`dunder build --target arm64-android` skriver `build/arm64-android/lib<name>.so`.
Android laddar biblioteket med Bionic och anropar C-symboler som anges med
`@export`. Varje namn ska vara unikt och höra till en konkret `extern "C"`-funktion
i rotmodulen. Argumenten och returvärdet följer C-ABI:t. För en NativeActivity
kan rotmodulen börja så här.

```dunder
capability unsafe

@export("ANativeActivity_onCreate")
extern "C" fn on_create(_activity: ptr, _saved_state: ptr, _saved_size: usize) {}
```

Lägg biblioteket under `lib/arm64-v8a/` i APK:n och välj dess namn i manifestets
`android.app.lib_name`. Dunder skriver ELF-segment med 16 KiB-justering.
Androids byggverktyg paketerar manifest, resurser och bibliotek. För ett
okomprimerat bibliotek som laddas direkt från APK:n, kör `zipalign -P 16` före
`apksigner`. Installera sedan APK:n på en enhet eller emulator med `adb install`.
Välj lägsta API-nivå efter Android-funktionerna som Dunder-programmet importerar.
[NativeActivity](https://developer.android.com/ndk/reference/group/native-activity) · [APK-justering](https://developer.android.com/tools/zipalign)

`dunder check --target arm64-android` kontrollerar Android-källkoden från
värddatorn. Kör APK:n på Android för att prova systemets anrop. `dunder run`
och `dunder test` kör på värdplattformen.

## Lokal verifiering

Vid en vanlig körning av `tools/verify-selfhost.sh` ingår Skrifts pakettester
när repot finns bredvid Dunder som `../dunder-skrift`. De körs med den nybyggda
värdkompilatorn och väljs med `--filter ecosystem:`. Programmen i
`../dunder-hundmat` provas separat i Hundmats repo.

Kör interaktiva fönsterprov i en aktiv grafisk session. På Wayland kan en
compositor pausa presentation när sessionen låses. Ett prov över SSH kan
använda en separat renderingsväg utan fönster.

Bygg med `./tools/bootstrap.sh`, kör `dunder test tests/suite.ddr` på
värdplattformen och välj motsvarande testvärd för korsbyggd kod. QEMU kan
köra korsbyggda Linuxprogram och Node kan instansiera Wasm-moduler.
På macOS kontrollerar `codesign --verify --strict` signaturen på en
Mach-O-binär. [Körkommandon för kontrakt och testgrupper](../selfhost/README.md#verifiering)
