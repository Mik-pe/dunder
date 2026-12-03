# sys på macOS, Linux och Windows

`import sys` laddar Dunders medföljande systembibliotek. Implementationen
stöder ARM64/macOS, ARM64/Linux, x86-64/Linux och x86-64/Windows med Dunders
egen native-backend. Källfiler har ändelsen `.ddr`; importer skrivs utan suffix.

```dunder
capability filesystem
import sys

fn greeting(path: string) -> Result<string, sys.IoError> {
    sys.write(path, "Hej från Dunder 🌍")?
    sys.read(path)
}

fn main() -> i32 {
    match greeting("hello.txt") {
        .Ok(text) => { print(text); 0 },
        .Err(error) => { print(error.message()); 1 },
    }
}
```

Biblioteket är inbäddat i kompilatorn. Projektet behöver ingen lokal
`sys.ddr`, installerad standardbibliotekskatalog eller nätverksåtkomst.
Programmet behöver inte kompilatorn eller bibliotekets källfiler vid körning.
API:t finns i [stdlib/sys.ddr](../stdlib/sys.ddr); den lilla OS-gränsen
implementeras i [SSA-runtimen och nativa ISel-stubbar](../selfhost/ssa/ssa_runtime.ddr).

## Funktioner och resultat

| Funktion | Returtyp | Beteende |
| --- | --- | --- |
| `sys.read(path)`, `sys.read_limit(path, max_bytes)` | `Result<string, IoError>` | Läser en UTF-8-fil. Den andra formen sätter en bytegräns. |
| `sys.read_bytes(path)`, `sys.read_bytes_limit(path, max_bytes)` | `Result<[]u8, IoError>` | Läser filens byte. Den andra formen sätter en bytegräns. |
| `sys.write(path, text)`, `sys.write_bytes(path, &data)` | `Result<(), IoError>` | Skapar filen eller ersätter innehållet. |
| `sys.read_text(path)` | `sys.TextResult` | Läser en vanlig fil och validerar UTF-8. |
| `sys.write_text(path, text)` | `sys.Status` | Skapar filen eller ersätter hela dess innehåll. |
| `sys.write_stderr(text)` | `sys.Status` | Skriver textens exakta UTF-8-byte till stderr, utan radbrytning. |
| `sys.eprint(text)` | `sys.Status` | Skriver text till stderr följd av en radbrytning. |
| `sys.append_text(path, text)` | `sys.Status` | Skapar filen eller lägger till text sist. |
| `sys.metadata(path)` | `sys.Metadata` | Storlek och fil-/katalogtyp; följer symboliska länkar. |
| `sys.mkdir(path)` | `sys.Status` | Skapar en katalog, ett steg åt gången. |
| `sys.rename(from, to)` | `sys.Status` | Döper om/flyttar enligt operativsystemets regler. Kan ersätta en befintlig destination. |
| `sys.remove_file(path)` | `sys.Status` | Tar bort en fil eller själva den symboliska länken. |
| `sys.remove_dir(path)` | `sys.Status` | Tar bort en tom katalog. |
| `sys.pid()` | `i32` | Processens ID. |
| `sys.error_message(error)` | `string` | Kort meddelande för vanliga fel; annars `"OS error N"`. |
| `sys.file_kind(info)` | `sys.FileKind` | `Other`, `File`, `Directory` eller `Symlink` från en `Metadata`. Kontrollera först `info.ok`. |
| `sys.error_from_code(code)` | `sys.IoError` | Namngivet fel eller `Other(code)` för en okänd kod. |
| `sys.error_code(error)` | `i32` | Dunders felkod, även för `Other(code)`. |
| `sys.io_error_message(error)` | `string` | Feltext för ett typat `IoError`. |
| `sys.write_u8(path, &bytes)` | `sys.Status` | Skriver `[]u8` som råa byte till fil. |
| `sys.read_u8(path)` / `read_u8_limit(path, max)` | `sys.BytesResult` | Läser upp till 1 GiB (`1 073 741 823` byte) som `[]u8`. |
| `sys.read_text_limit(path, max_bytes)` | `sys.TextResult` | Läser UTF-8-fil med explicit bytegräns. |
| `sys.decode_u8(&bytes)` / `decode_u8_range(&bytes, start, length)` | `sys.TextResult` | Validerar byteintervallet (`start` + `length: i64`) i `[]u8` och avkodar giltig UTF-8. |
| `sys.arg_count()` | `i32` | Antal programargument, inklusive programnamnet. |
| `sys.arg(index)` | `string` | Kopierar och UTF-8-validerar ett argument; `arg(0)` är programnamnet. |
| `sys.same_file(first, second)` | `bool` | Jämför device/inode, följer länkar. Falskt om stat eller sökvägskontroll misslyckas. |
| `sys.make_executable(path)` | `sys.Status` | Sätter läge 0755; används för färdigbyggda program. |
| `sys.now_ms()` | `i64` | Monoton klocka i millisekunder. |
| `sys.sleep_ms(ms)` | `()` | Pausar aktuell tråd minst `ms` millisekunder. |
| `unsafe sys.envp()` | `ptr` | Aktuell miljövektor på Linux: libc:s levande `environ` när programmet importerar libc, annars startstackens `envp`. `null` på macOS och Windows. |
| `unsafe sys.linux_syscall(nr, a0..a5)` | `i64` | Rått Linux-systemanrop via ARM64-kanoniskt anropsnummer (`nr: i64, a0..a5: i64`; översätts automatiskt på `x86_64-linux`). |
| `unsafe sys.memory_copy(destination, source, count)` | `()` | Kopierar `count: usize` byte mellan giltiga minnesområden; överlappning är tillåten. |
| `unsafe sys.memory_equal(lhs, rhs, count)` | `bool` | Jämför `count: usize` byte i giltiga minnesområden. |
| `unsafe sys.memory_zero(dst, count)` | `()` | Nollställer `count: usize` byte säkert med kompilatorbarriär. |
| `unsafe sys.atomic_*_i64` | `i64` / `()` | Hårdvaruatomiska `atomic_load_i64`, `atomic_cas_i64` och `atomic_fetch_add_i64` (returnerar `i64`), samt `atomic_store_i64` (returnerar `()`). |

Samtliga sökvägar och textargument har typen `string`:

```dunder
pub enum FileKind { Other = 0, File = 1, Directory = 2, Symlink = 3 }
```

`IoError` har bland annat `NotFound`, `PermissionDenied`, `InvalidUtf8` och
`Other(i32)`. Den sistnämnda bevarar fel som ännu saknar ett eget namn.
Hela deklarationen finns i [sys.ddr](../stdlib/sys.ddr).

```dunder
capability filesystem
import sys

fn append_line(path: string, line: string) -> Result<(), sys.IoError> {
    sys.append_text(path, line + "\n").into_result()
}
```

Vid migrering från `sys.read_text(path)` till `sys.read(path)?` följer
fel och läsgränser med. Motsvarande skrivning är `sys.write(path, text)?`.
`Status`, `TextResult` och `BytesResult` kan också omvandlas med
`.into_result()`. UTF-8-avkodning med `bytes.decode(&data)?` ger
`.InvalidUtf8` direkt till anroparen. Text- och byteresultaten
överför sina ägda värden. Följande poster används vid systemgränsen.

```dunder
pub struct Status { ok: bool, error: i32 }
pub struct TextResult { ok: bool, value: string, error: i32 }
pub struct BytesResult { ok: bool, value: []u8, error: i32 }
pub struct Metadata {
    ok: bool,
    size: i64,
    is_file: bool,
    is_dir: bool,
    error: i32,
    is_symlink: bool,
    mode: u32,
    uid: u32,
    gid: u32,
    nlink: u64,
    dev: u64,
    ino: u64,
    mtime: i64,
}
```

`.ok` är sant exakt när `.error` är noll. `Metadata` har även metoderna
`.kind() -> FileKind` och `.permissions() -> u32`. Vid fel är `TextResult.value`
tom och metadatafält noll/falska. Det skiljer en tom fil som lästes korrekt
från ett misslyckat anrop. `.size` räknar byte, inte Unicode-kodpunkter.
Ett normalt I/O-fel är ett resultat; det avbryter inte processen.
Koden väljer själv hur felet hanteras. För generella typade fel finns
`Result<T, E>` i det fördefinierade biblioteket tillsammans med
`?`-operatorn; se [typade fel med Result](enums.md#typade-fel-med-result).
Konkreta enums och `match` fungerar också; se [enumreglerna](enums.md).

`write_stderr` och `eprint` låter ett CLI-program skilja diagnostik från
maskinläsbar stdout. Båda returnerar `Status`; bind resultatet och kontrollera
`.ok` när programmet behöver hantera ett skrivfel. De använder processens
befintliga filhandtag 2, öppnar eller stänger det inte och bevarar inbäddad NUL.
Korta skrivningar fortsätter från rätt byte och avbrott försöks igen.
Ett stängt handtag ger fel 9; ett fullt icke-blockerande handtag ger fel 35.
Vid ett senare fel kan en del av texten redan ha skrivits. `eprint` använder
den vanliga strängarenan för att lägga till radbrytningen.

`write_u8` (och `write_bytes` med `Result`) följer samma fil-/skrivregler som
`write_text`, men UTF-8 krävs inte för innehållet eftersom `[]u8` skrivs som
råa byte. `decode_u8`/`decode_u8_range` har samma intervallkontroll, ger 92
för ogiltig UTF-8 och har tom `.value` vid fel.
Sökvägar är fortsatt UTF-8 även vid binär utdata.

Argument exponeras som vanliga oföränderliga Dunder-strängar. Felaktigt
index ger status 103; ett argument med ogiltig UTF-8 ger 106. Vid `dunder run`
skickas programargument efter `--`, exempelvis `dunder run main.ddr -- hello`.

## Bytebuffertar och rått minne

`std.bytes.equal(&lhs, &rhs)` jämför packade bytebuffertar och lånade
delvyer direkt i befintlig lagring. Båda argumenten kan vara intervall
i andra vyer, exempelvis `bytes.equal(&data[1..4], &part[..3])`.
`equal_ranges(&lhs, lstart, lend, &rhs, rstart, rend)` jämför halvöppna
intervall och ger `false` för ogiltiga gränser eller olika längd. Tomma,
giltiga intervall är lika. Funktionerna kräver ingen `unsafe`-behörighet.
`extend`, `extend_range` och `append_utf8` reserverar utrymme en gång och
kopierar byte i bulk; `extend_range` avbryter vid ogiltiga intervall.

`unsafe sys.memory_copy`, `unsafe sys.memory_equal` och `unsafe sys.memory_zero`
tar råa pekare och ett antal byte av typen `usize`. Anroparen ansvarar för
läsbart källminne och, vid kopiering eller nollställning, skrivbart målminne
under hela anropet. Överlappande kopiering fungerar i båda riktningarna. Noll
byte läser eller skriver inget minne och tillåter därför nullpekare; jämförelsen
ger då `true`. Jämförelsen har inget kontrakt om konstant körtid. `memory_copy`
och `memory_equal` finns även som `std.bytes.copy_memory` och
`std.bytes.equal_memory`. Samtliga stöds av alla native-mål och WebAssembly utan
en C-biblioteksimport.

För generell allokering finns dessutom `unsafe sys.pool_alloc_try(size)` och
`unsafe sys.pool_free(pointer)`. Till skillnad från automatiska array- och
strängtillväxter fäller `pool_alloc_try` aldrig: på ARM64 och x86-64/Linux
allokerar den via `mmap`/`munmap` och returnerar null vid `size <= 0`,
storleksöverflöd eller OS-minnesbrist; på x86-64/Windows returnerar
`pool_alloc_try` för närvarande alltid null (`pool_free` är en no-op); och i
WebAssembly avrundas `0` byte uppåt till `8` byte (icke-null) upp till cirka
`2 GiB` (`2 147 483 632` byte) innan `memory.grow`-gränsen ger null.
[Generell allokering](standard.md#generell-allokering).

## Sökvägar och filer

Relativa sökvägar utgår från programmets arbetskatalog, inte källfilens
katalog. Absoluta sökvägar fungerar också. Sökvägar måste vara giltig UTF-8;
filnamn med andra byteföljder kan inte uttryckas med denna första API-version.
Inbäddad NUL avvisas före OS-anropet så att en sökväg aldrig tyst kapas
(skrivning ger fel `22`; `read_all` på ARM64 ger för närvarande `63`). På ARM64
ryms högst 4095 UTF-8-byte i en sökväg (fel `63`), medan x86-64/Linux överlåter
`ENAMETOOLONG` direkt till kärnan; OS:et kontrollerar också komponenter.

`read_text`, `write_text` och `append_text` hanterar vanliga filer.
Kataloger, enheter och FIFO:er används inte som textströmmar. Öppning är
icke-blockerande, filtypen kontrolleras och filhandtaget stängs både vid
lyckat anrop och vid fel. Råa filbeskrivare stöds på låg nivå genom `unsafe`
funktionerna `fd_read`, `fd_write`, `fd_close`, `fd_poll` och
`fd_set_nonblocking`, som ligger till grund för ägda strömhandtag som
`Stdin`/`Stdout`/`Stderr` i `std.io`, `FileReader`/`FileWriter`/`File` i
`std.fs` samt `ChildStdin`/`ChildStdout`/`ChildStderr` i `std.process`; se
[Strömmar och standardinmatning](standard.md#strömmar-och-standardinmatning).
Textinnehåll får innehålla NUL. Byteföljden måste vara giltig UTF-8 vid läsning.

`write_text` trunkerar en befintlig vanlig fil innan skrivningen. Den är
inte en atomisk publicering; ett senare skrivfel kan lämna delvis data.
`append_text` använder OS:ets append-läge. Skrivloopar hanterar korta
skrivningar och avbrott, men hela strängen är inte en transaktion gentemot
andra processer. Nya filer begär läge 0644 och nya kataloger 0755,
begränsat av processens umask. Befintliga filers behörigheter bevaras.

Läsning/skrivning och metadata följer symboliska länkar. `remove_file`
tar bort länken själv. Borttagning är inte rekursiv. `rename` kan misslyckas
över filsystemsgränser och följer målplattformens regler för befintliga destinationer.

## Gränser och fel

`read_text`, `read_u8` och `read_u8_limit`/`read_bytes_limit` tillåter högst
**1 GiB per fil** (`1 073 741 823` byte, så intern buffert + NUL ryms inom 1 GiB),
baserat på filens storlek efter öppning. En större fil ger fel 27. En fil som
krymper kan ge ett kortare lyckat resultat. Växer den utöver den uppmätta
storleken under läsningen försöker läsningen igen (upp till fyra gånger) och
ger till slut fel 35 i stället för tyst trunkering. Läsningen är inte
en atomisk snapshot gentemot samtidiga skribenter.

Lästa strängar använder samma återanvändbara heap som andra strängar och arrayer.
[Allokering och ägarskap](memory.md).

`.error` använder Dunders ursprungliga Darwin-kompatibla felkoder. På Linux
översätts de vanligaste errno-värdena till samma koder i `sys`-runtimen
(och i högnivåmodulerna `std.fs`, `std.net` och `std.process` representeras
övriga okända Linuxfel som `10000 + errno` så att de blir `Other(code)` och
inte råkar få betydelsen av ett annat Darwinfel; `sys`-runtimens lågnivåhjälpare
släpper övriga Linux-errno igenom oförändrade). Vanliga värden:

| Fel | Betydelse |
| --- | --- |
| 2 | Fil eller katalog saknas. |
| 4 | Avbruten (`Interrupted`, EINTR). |
| 12 | Minne/strängarena räcker inte. |
| 13 | Åtkomst nekad. |
| 17 | Finns redan. |
| 21 | En katalog användes som textfil. |
| 22 | Ogiltigt argument, bland annat NUL i sökvägen. |
| 27 | Filen är för stor. |
| 28 | Slut på utrymme (`NoSpace`, ENOSPC). |
| 35 | Tillfälligt otillgänglig (`WouldBlock`); kan också betyda tillväxt under läsningen. |
| 45 | Filtypen stöds inte för text-I/O. |
| 63 | Sökvägen är för lång. |
| 66 | Katalogen är inte tom. |
| 92 | Filinnehållet är inte giltig UTF-8. |
| 93 | Oväntat filslut (`UnexpectedEof`). |
| 94 | Skrivning skrev noll byte (`WriteZero`). |

`IoError::would_block()` konstruerar motsvarande fel och `.is_would_block()`
provar om felet betyder att anropet skulle ha blockerat. OS:et kan ge andra
felkoder; `error_message` är en liten Dunder-tabell, inte hela systemets
lokaliserade felkatalog.

## Importer och verifiering

Det exakta importnamnet `sys` väljer det medföljande biblioteket och kan
aliaseras med `import sys as os`. Flera importer laddar det en gång och
delar samma typidentitet, också genom `import std.sys as os`.
För en egen lokal fil med samma namn används
exempelvis `import .sys as local`. Vanliga moduler söks fortsatt relativt
den importerande filen. De privata `__sys_*`-intrinsics är endast tillgängliga
inne i det medföljande biblioteket.

```sh
dunder test tests/net_loopback.ddr
```

Testsviten `tests/net_loopback.ddr` provar klocka (`sys.now_ms`), begränsade
byte-läsningar (`ReadFile.read_bytes_limit`, `fs.ReadDir` + `.resolve_read`),
filflöde, felkoder och icke-blockerande TCP-sockets. [Filhandtagsprov](../tests/suites/test_files.ddr).

Implementationens syscallnummer och stat-layout är verifierade mot
[Apples XNU-anrop](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/syscalls.master)
och [stat-definitioner](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/stat.h),
samt tidigare macOS-körningar. Linux använder direkta systemanrop och respektive
arkitekturs stat-layout; `sys.linux_syscall` tar Linux ARM64-kanoniska
systemanropsnummer (som mappas om till x86-64 i x86-backend och returnerar
`-38` för okända nummer på Linux samt `-78` på macOS). På Linux följer
`sys.envp` libc:s aktuella `environ` när programmet redan importerar
libc som `c` eller `libc.so.6`. Därmed ser `std.process.env`, `spawn`, `replace` och PATH-sökning
också ändringar genom `setenv`, `unsetenv` och `clearenv`. En nullpekare
betyder tom miljö; tidigare borttagna variabler återinförs inte från
startstacken. Program som enbart använder systemanrop använder startstackens
bevarade `envp` och behåller sitt statiska ELF-format. `sys.envp` ger fortsatt null
på macOS och Windows, där `std.process` använder plattformens miljö-API. Se
[målplattformarnas verifiering](targets.md).
Systemanropen är en plattformsdetalj som anpassas per mål.
Binärläsning finns som `sys.read_u8`/`read_u8_limit`/`read_u8_into` och
katalogverktyg, länkfri öppning, metadata (`lstat`/`fstat`), `sync_dir`,
atomiska privata filer (`temp_file`, `write_private_atomic`) samt rättighetsändringar
(`chmod`/`set_permissions`) finns i [`std.fs`](standard.md#moduler).

### Filrättigheter på Windows

Win32-porten använder UTF-16 för sökvägar och binära fildeskriptorer.
En vanlig fil som skapas med standardinställningen för `OpenOptions`
(`mode` 0644) får katalogens ärvda Windows-ACL. Om `create` eller
`create_new` kombineras med ett annat `mode` returneras
`IoError.Unsupported` före skapandet. Detta omfattar `temp_file`,
`write_private_atomic` och `write_private_text_atomic`, som begär 0600.

`fs.chmod`, filhandtagens `set_permissions` och `fs.sync_dir` returnerar
också `Unsupported` på Windows. `sys.make_executable` kontrollerar att
sökvägen finns. Windows använder filformatet när en PE-binär startas.
Vanliga källfiler och körbara Windows-program kan läsas och skrivas med
`sys.read_text`, `sys.write_u8` och motsvarande filhandtag.

Ett privat Windowskontrakt behöver en skyddad DACL vid skapandet som ger
den skapande användarens SID läs- och skrivrätt. Innan kontraktet aktiveras
behöver ett andra vanligt konto prova både den öppna temporära filen och
den publicerade filen i en katalog där det kontot annars har åtkomst.
[File security and access rights](https://learn.microsoft.com/en-us/windows/win32/fileio/file-security-and-access-rights)

Dunders Windowsbyte använder `MoveFileExW` med `MOVEFILE_REPLACE_EXISTING`
och `MOVEFILE_WRITE_THROUGH`. Microsoft beskriver uttryckligen spolning
för byten som utförs genom kopiering följd av borttagning.
`REPLACEFILE_WRITE_THROUGH` saknar stöd i `ReplaceFileW`. Dunder lämnar
därför tills vidare ingen garanti om att katalognamnet överlever strömavbrott.
[MoveFileExW](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-movefileexw) · [ReplaceFileW](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-replacefilew)

En Apple-bundle kräver att utdatafilsystemet kan lagra POSIX-lägena
0755 för programmet och 0644 för resurserna. Bygg bundlen på en värd
och ett filsystem som kan sätta de rättigheterna. Windows-porten
rapporterar fel när publiceringen begär privat mellanlagring eller
POSIX-rättigheter.

## Kapabilitetsöversikt

Moduler i Dunder deklarerar använda privilegier med `capability ...` högst upp
i källfilen, och publika funktioner kan dessutom märkas `@requires(...)`: en
anropande modul måste då själv deklarera kapabiliteten. Själva `sys`-modulen
deklarerar `capability unsafe, filesystem, stdio`, och dess funktioner är
märkta därefter. Fil-, text- och klockfunktionerna i `sys` kräver alltså
kapabiliteter: fil-I/O kräver `filesystem`, stderr kräver `stdio`, medan
klocka, argument och process-ID inte kräver någon kapabilitet.
Råa filbeskrivare (`sys.fd_*` och `io.fd_*_chunk`) samt råa socketanrop med
filbeskrivare (`sys.net_read`, `sys.net_write`, `sys.net_poll`, `sys.net_close`)
kräver `capability unsafe`, medan nätverksanropen (`sys.net_*`) kräver
`capability network`.
Högre standardmoduler skyddar bredare OS-operationer med uttryckliga kapabiliteter
(`@requires(...)`) så att beroendebibliotek inte tyst kan skaffa behörighet.

| Modul / API | Krävd kapabilitet | Exempel på operationer |
| --- | --- | --- |
| `sys` (fil-I/O) | `capability filesystem` | `sys.read`, `sys.read_text`, `sys.write_text`, `sys.append_text`, `sys.metadata`, `sys.mkdir`, `sys.rename`, `sys.remove_file`, `sys.remove_dir`, `sys.same_file`, `sys.read_u8`, `sys.write_u8`, `sys.make_executable` |
| `sys` (stderr, klocka, argument) | `capability stdio` för `write_stderr`/`eprint`; ingen för klocka/argument | `sys.write_stderr`, `sys.eprint`, `sys.now_ms`, `sys.sleep_ms`, `sys.pid`, `sys.arg`, `sys.arg_count` |
| `sys` & `std.io` (råa FD, råminne & systemanrop) | `capability unsafe` | `sys.fd_read`/`fd_write`/`fd_close`/`fd_poll`/`fd_set_nonblocking`, `io.fd_read_chunk`/`fd_write_chunk`, `sys.envp`, `sys.linux_syscall`, `sys.memory_copy`, `sys.memory_equal`, `sys.memory_zero`, `sys.pool_alloc_try`, `sys.pool_free` |
| `sys` (låg-nivå-sockets) | `capability network` (samt `capability unsafe` för `net_read`/`net_write`/`net_poll`/`net_close`) | `sys.net_listen`, `sys.net_accept`, `sys.net_connect`, `sys.net_read`, `sys.net_peek`, `sys.net_write`, `sys.net_poll`, `sys.net_set_nonblocking`, `sys.net_set_nodelay`, `sys.net_local_port`, `sys.net_shutdown_write`, `sys.net_close` |
| `std.fs` | `capability filesystem` | `fs.list_dir`, `fs.mkdir_all`, `fs.remove_all`, `fs.temp_dir`, `fs.cwd`, `fs.realpath`, `fs.symlink`, `fs.hard_link`, `fs.is_symlink`, samt skapande av handtagen `ReadFile::grant`, `WriteFile::grant`, `ReadDir::grant`, `FileWriter::create`, `File::create` och `File::open` |
| `std.io` (standardströmmar) | `capability stdio` | `io.stdin()`, `io.stdout()`, `io.stderr()`, `io.read_stdin`, `io.read_stdin_bytes`, `io.read_stdin_limit` |
| `std.net` | `capability network` | `TcpListener::listen`/`listen_addr`, `TcpStream::connect*`, `UdpSocket::bind`, `net.resolve` |
| `std.process` | `capability process` | `Command::spawn`/`exec`, `Executable::grant`, `process.run`, `process.replace`, `process.env` |
| `std.dl`, `std.alloc.RawAllocator`, FFI | `capability unsafe` | `dl.open`/`dl.symbol` (`Library::open`/`symbol`), `RawAllocator::alloc`/`dealloc`, `extern`, `addr`, `ptr`, `bytes_view` |

Observera att även `sys.read_text` och `sys.write_text` nu kräver
`capability filesystem` hos anroparen (`@requires(filesystem)` i
`sys.ddr`): filåtkomst är inte längre fri bara för att den sker som ett
öppna/stäng-engångsanrop. `std.fs` exponerar dessutom katalogtraversering,
rekursiv radering och delegeringsbara fil-/kataloghandtag
(`ReadFile`, `WriteFile`, `ReadDir`). För att välja sökväg med `grant`
behöver modulen `capability filesystem`. En annan modul kan sedan ta
emot handtaget och använda dess läs- eller skrivmetoder direkt. Dessa
returnerar `Result<T, sys.IoError>`. Byt exempelvis `input.read().value`
mot `input.read()?` och `output.write(text).ok` mot
`output.write(text).is_ok()` eller `output.write(text)?`.
[Filhandtag och deras sökvägssemantik](ffi.md#filåtkomst-genom-delegerade-handtag)
