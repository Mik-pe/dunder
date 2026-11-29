# Isolerade uppgifter

`task scope`, `.spawn` och `.join()` använder OS-trådar (`pthread_create` /
`pthread_join`). På ARM64/macOS (`libc`, med 8 MiB stack per arbetartråd),
ARM64/Linux (`libpthread`) och x86-64/Linux (`libpthread`) skapas en ny tråd
per `.spawn(...)`-anrop. Flertrådig `task scope`-kodgenerering för
`x86_64-windows` är ännu inte inkopplad i backend (`!ctx.is_win64`). Nåbara
taskoperationer på wasm-målen (`wasm32`, `wasm32-wasi`) avvisas före
kodemission, och `--runtime-profile` avvisar varje kompilerad funktionskropp
som innehåller `task scope`.

```dunder
fn sum(values: []i64) -> i64 {
    mut total: i64 = 0
    for value in &values { total = total + value }
    total
}

fn main() {
    task scope jobs {
        first: Task<i64> = jobs.spawn(sum, [1, 2, 3])
        second := jobs.spawn(sum, [10, 20])
        print(first.join())
        print(second.join())
    }
}
```

Programmet skriver `6` och `30`. Om kapaciteten utelämnas i `task scope jobs { ... }`
(eller `task scope jobs(shared cfg) { ... }`) används standardvärdet `4`;
med explicit parameter anges ett positivt `i32`-värde `task scope jobs(N)`
(värden under `1` ger fällan `112`). Kapaciteten dimensionerar scopets
arbetsyteplatser (`clamp(N, 1, 16)`), medan varje `.spawn(...)` allokerar en
egen `TaskNode` och startar en arbetartråd som sedan inväntas vid `.join()`
eller vid scopets stängning (`TaskScopeJoin`). Ett fristående uttryckssatsanrop
`jobs.spawn(worker, arg)` (eller `jobs.spawn(worker)`) där `worker` returnerar
`()` körs utan resultat­handtag och inväntas vid `TaskScopeJoin`.
`jobs.wait_any(&tasks)` tar en `[]Task<T>` (eller lån därav) och returnerar
indexet för första färdiga jobbet, eller `-1` för en tom lista.

### Kapabilitetsstyrda I/O-scopes och konfigurerbar arenastorlek

Rena beräkningsscopes (`task scope jobs`) förbjuder I/O och osäkra anrop.
Ett scope kan i stället uttryckligen bevilja delmängder av modulens egna
kapabiliteter (`filesystem`, `network`, `process`, `stdio`) och valfri
arenastorlek per arbetare med:

```dunder
capability network, filesystem

fn worker() -> i32 { 42 }

fn main() {
    task scope workers(4) with (network, filesystem) arena 8 * 1024 * 1024 {
        task := workers.spawn(worker)
        print(task.join())
    }
}
```

Granskade bindningar i `std.net`, `std.fs`, `std.crypto`, `std.time`,
`std.sync` och paketet `sqlite` är märkta `@thread_safe` så de får anropas från
arbetare med motsvarande beviljade kapabilitet, medan godtycklig C-FFI fortfarande
avvisas utan `unsafe`. `arena <storlek>` kontrolleras av frontenden men fungerar
i 1.0.0 som en rådgivande klausul (varje arbetartråd allokerar i stället sin
egen `ThreadArena` vid behov). För koordinering i minnet utan delad muterbar heap
erbjuder [`std.sync`](standard.md#moduler) begränsade kanaler via `channel<T>(kapacitet)`
(`Sender<T>`/`Receiver<T>` samt `select2`/`select2_cancel`), uppdaterbara frysta
ögonblicksbilder (`Published<T>` och `ReadGuard<T>`), `Semaphore`, `CancelToken`
(kopplad till [`std.signal`](standard.md#moduler)) samt skalära `AtomicI64` och `AtomicBool`.

Resultatvärden sparas tills scopet avslutas eller tas över en gång av `.join()`.

## Ägare och resultathandtag

Scopet äger jobbens dispatchgrupper, workerarenor och väntande resultat.
Det väntar alltid in alla aktiva jobb och avmappar workerarenorna i strikt
**LIFO-upprullningsordning** — **innan** yttre `defer`-block och yttre
`@resource(dispose)`-metoder körs eller föräldraägda värden släpps.
Detta gäller vanlig blockutgång, `return`, `?`, `break` och `continue`. Ett
resultat som aldrig efterfrågas behöver inte kopieras tillbaka från arbetaren.

`Task<R>` är ett typat, 8 byte stort flyttbart handtag (`move_only`, ej `Clone`).
Det kräver ingen egen heapallokering, kan lagras i arrayer (`[]Task<R>`) och `Option<Task<R>>`
och flyttas in i funktioner som tar `move Task<R>`, medan `for t in move tasks` flyttar ut elementen ett i taget.
`task.join()` konsumerar handtaget enligt Dunders vanliga ägarskaps- och flyttregler:
ett andra `.join()`, försök att anropa `.join()` via `&Task<R>`, `tasks[i].join()` utan `.remove(i)`
eller `task.clone()` stoppas redan vid kompilering.
Resultatvärdet flyttas till anroparen och överlever scopet precis som andra ägda värden.

Om ett `Task<R>`-handtag lämnas tillbaka ut ur ett redan stängt `task scope` kontrollerar
`.join()` stängningsflaggan i scopehuvudet (`[scope_hdr + 72]`) och avslutar kontrollerat med status `112`
i stället för att läsa friat minne. Scope-namnet är en lexikal kapabilitet som bara får
användas med `.spawn(...)` och `.wait_any(...)`; det får inte kopieras, lånas eller
lämna sitt block.

Vanliga workerparametrar läser lånade snapshots. `move`-parametrar tar över
sin jobbägda indata. `.spawn` och delade taskdata är uttryckliga gränser för
isolering: runtime kan behöva kopiera data mellan separata workerarenor.
Dessa isoleringskopior är skilda från vanliga funktionsanrop, som lånar.

## Återanvändbar arbetsyta

```dunder
struct Workspace { values: []i32 }
fn initialize() -> Workspace { Workspace { values: [] } }

fn work(n: i32, ws: &mut Workspace) -> i32 {
    ws.values.clear()
    for i in 0..n { ws.values.push(i) }
    ws.values.len
}

fn main() {
    task scope jobs(2, initialize) {
        a := jobs.spawn(work, 20)
        b := jobs.spawn(work, 30)
        print(a.join() + b.join())
    }
}
```

Det andra argumentet till scopet är en namngiven säker funktion utan
parametrar som returnerar ett ägt record. Runtimen anropar den en gång per
skapad workerarena. När ett jobb i samma scope får en ledig arena får det
också exklusiv tillgång till dess arbetsyta genom sin andra parameter.
Fältens värden och arraykapacitet finns kvar när nästa jobb börjar. Vilken
arena ett jobb får beror på kapacitet och insamlingsordning. Beräkningar som
ska ge samma svar vid olika workerantal behöver återställa sitt lokala
analystillstånd inför jobbet.

Arbetsytan skapas och stannar i workerarenan. Kompilatorn kontrollerar
initialiserarens transitiva effekter och alla lagrade typer, även i opaque
records. Tal, lokala strängar, enums (inklusive payload-enums som `Result`),
tillåtna arrayer, recordfält samt `@resource(dispose)`-fält som ägs per
arbetare (exempelvis en egen `sqlite.Database`-koppling) stöds — de sistnämnda
får sin `dispose()` körd på ägartråden när scopet stängs. Däremot avvisas
adresser, lokala lån, callbacks och taskhandtag. Separata scope äger separata arbetsytor.

## Gemensam läsbar indata

`task scope jobs(limit, shared world)` (eller `task scope jobs(shared world)` med
standardkapacitet `4`) tar en egen isolerad snapshot av `world`
när scopet öppnas. Värdet måste uppfylla **`Sendable + Sync`** (exempelvis en
transparent post eller en `opaque struct` med verifierad `impl Sendable`/`impl Sync`,
som `Map<string, []string>`). Samma krav **`T: Sendable + Sync`** gäller
`std.sync.Published<T>` så att icke-trådsäkra resurser som `fs.File`, `TcpStream`
eller `sqlite.Database` aldrig kan delas via samtidiga `&T`-lån.
Varje worker får samma snapshot som sista parametern `world: &World`. För ett
scope med arbetsyta skrivs `task scope jobs(limit, initialize, shared world)`
och parametrarna blir `(input: Job, workspace: &mut Workspace, world: &World)`.

Föräldern kan ändra sitt ursprungliga värde efter öppningen. I den vanliga
nativa kodgenereringen (`arm64_isel.ddr` / `x86_isel.ddr`) djupklonas den
delade snapshoten isolerat vid `TaskScopeEnter` (och i den valfria
SSA-syntetiserade runtimen `ssa_runtime.ddr` fryses nåbara RC-huvuden via
`TYPE_DESC_TABLE` enligt tabellen nedan). På nativa mål uppdateras strängars
`rc > 0` atomärt (`ldaxr`/`stlxr` på ARM64, `lock xadd` på x86-64); i
runtimen används dessutom följande sentineltillstånd:

| RC-värde (`[ptr - 8]`) | Betydelse | `retain` | `release` |
| --- | --- | --- | --- |
| `rc > 0` | Aktiv referensräkning (atomär för strängar på nativa mål) | `rc += 1` | `rc -= 1`, frigör vid `0` |
| `rc == 0` | Statisk/odödlig literal | no-op | no-op |
| `rc == -1` | Frigjord-objekt-fälla (UAF/dubbel-free-skydd) | fälla (`110`) | fälla (`110`) |
| `rc == -2` | Fryst oföränderlig sträng (`ssa_runtime.ddr`) | `string_isolated_clone` till anroparens lokala arena | no-op |
| `rc <= -3` | Fryst sammansatt nyttolast (`desc_id = (-rc) - 3`) | gränskontrollerat uppslag i skrivskyddad `.rodata`-tabell `TYPE_DESC_TABLE[desc_id]` (status `112` vid ogiltigt index) | no-op |

**`Sync`- och isoleringsförutsättning:** `string`, `[]T`, `Map` och `Set` är
`Sync` därför att `Published<T>` och `task scope (shared ...)` isolerar eller
fryser delade ögonblicksbilder innan andra trådar observerar `&T`. Varje
`unsafe`-primitiv som exponerar `&T` över trådgränser för `T: Sync` måste
antingen isolera/frysa `T` först eller förhindra osynkroniserad kloning. När
scopet stängs inväntas alla jobb innan snapshoten frigörs.

## Vad en worker får använda

Spawn kräver en namngiven säker Dunder-funktion (inklusive specialiserade
generiska funktioner som `jobs.spawn(work<string>, arg)`). Utöver eventuell
`workspace: &mut Workspace` och `world: &World` från scopet tar en worker och
därmed `.spawn` **högst ett** säkert (`Sendable`) värdeargument (en vanlig
läsparameter `T` eller en ägande `move T`). När en uppgift behöver flera
indata samlas de i en `Sendable`-struct (eller en `Sendable`-tupel):

```dunder
struct JobInput {
    id: i32,
    label: string,
}

fn process_job(input: JobInput) -> string {
    f"{input.id}:{input.label}"
}

fn example() {
    task scope jobs {
        job := jobs.spawn(process_job, JobInput { id: 1, label: "dunder" })
        print(job.join())
    }
}
```

Indata och returtyp måste uppfylla den inbyggda kompilatorbevisade traiten
[`Sendable`](syntax.md#traits-och-impl-trait-for-type) (ägarskapsöverföring mellan
trådar), medan delade referenser över trådgränser (`Published<T>` och
`task scope (shared ...)`) dessutom kräver [`Sync`](syntax.md#traits-och-impl-trait-for-type):

- Primitiva tal, `bool`, `rune`, `()`, `string` och enums utan payload är både `Sendable` och `Sync`.
- Payload-enums (inklusive `Result<T, E>`), ägda/fasta arrayer (`[]T`, `[T; N]`), transparenta structar och tupler ärver `Sendable` respektive `Sync` strukturellt från sina delar.
- **Verifierad säker `impl Sendable / Sync for Typ {}`**: tillåts i säkra moduler (utan `capability unsafe`) för icke-`@resource` `opaque struct`-typer (t.ex. `Map<K, V>`, `Set<K>`, `MethodIndex`, `toml.Tree`, `alloc.Pool<T>`) och generiska omslag (`Reverse<T>`); kompilatorn kontrollerar strukturellt varje privat fält och avvisar `@resource` och råpekare (`ptr`).
- **`unsafe impl Sendable / Sync for Typ {}`** (kräver `capability unsafe`): krävs för okontrollerade åsidosättningar (`@resource`, råpekare eller interiör muterbarhet). Flyttbara handtagsresurser som `TcpStream`, `TcpListener`, `UdpSocket`, `fs.File` och `sqlite.Database` har `unsafe impl Sendable` med strikt `move`-överföring (sändarens ägarslot nollställs) men är **inte** `Sync`, medan trådsäkra synkroniseringshandtag som `sync.Sender<T>`, `sync.Receiver<T>`, `sync.Published<T>`, `sync.Semaphore`, `sync.CancelToken`, `sync.AtomicI64`, `sync.AtomicBool` och `net.Waker` deklarerar både `unsafe impl Sendable` och `unsafe impl Sync`.

Lån, råpekare (`ptr`), funktionsvärden/closures, scratch-vyer, `Task<R>`
och oklassificerade `@resource`- eller `opaque struct`-typer är varken `Sendable`
eller `Sync` och avvisas statiskt. Strängar, payload-enums och sammansatta arrayer går genom dedikerad
isolerad djupkloning så att varje tråd får helt egna allokeringar med egen
referensräkning i sin arena utan delade icke-atomära räknare.
Samtliga tvärtrådsprimitiver i `std.sync` (`AtomicI64`, `AtomicBool`, `Semaphore`,
`CancelToken`, `channel<T>` med `Sender`/`Receiver`, `Published`) och `std.net.Waker` allokerar sitt delade
tillstånd direkt från operativsystemets sidor (`mmap`/`munmap` på macOS/Linux,
`VirtualAlloc`/`VirtualFree` på `x86_64-windows`) — aldrig från en trådlokal
minnespool.

Arbetaren får använda lokala lån, strängar, scratch och allokering i sin
egen runtime samt de kapabiliteter som uttryckligen beviljats via scopets
`with (...)`-klausul. I övrigt avvisar den transitiva effektanalysen unsafe, FFI,
muterbar global lagring, callbacks, obeviljad I/O/argv,
okända indirekta anrop och nästlad task-scheduling. Även hjälpfunktionernas
anrop och semantiskt kontrollerad död kod ingår. Enbart en funktionssignatur
bevisar inte att en worker är tillåten.

Vid `.spawn` klonas (eller, för flyttbara `Sendable`-`@resource`, flyttas med
`move`) den typgodkända indatan till jobbnoden. Varje arbetartråd startas med
`pthread_create` (`libc` med 8 MiB stack på ARM64/macOS; `libpthread` på
ARM64/Linux och x86-64/Linux) med tomma arenaregister (`X19..X21 = 0` respektive
`R15 = 0`) och allokerar sin egen trådlokala `ThreadArena` vid behov.
Skalärer och upp till fyra flyttalsargument (`d0`–`d3` på ARM64) skickas
via jobbnoden. Efter avslutat jobb inväntas tråden med `pthread_join`, det
efterfrågade resultatet överförs till anroparen och `.join()` tar över
ägarskapet. `arena <storlek>` är för närvarande en rådgivande klausul utan
fast förallokerad 16 MiB-reservation eller 64-arenapool.

## Fel och kompilering

Felaktig kapacitet (`< 1`), stängt eller felaktigt scope vid `.join()`, ogiltigt
`TYPE_DESC_TABLE`-index samt fel vid `pthread_create` eller `pthread_join`
avslutar processen med status 112. En misslyckad inväntan bevisar inte att arbetaren
har avslutats; felvägen får därför inte läsa eller frigöra dess lagring.
Vanliga runtimefällor och `panic()` i en worker följer Dunder 1.0:s abort-only-kontrakt
(processavslut utan stackupprullning eller `defer`/`dispose`);
återhämtningsbara fel returneras via `Result<T, E>` och kooperativ avbrytning sker med `std.sync.CancelToken` och `std.signal`.

Typkontrollen registrerar direkta effekter, anrop och spawnplatser under
den vanliga kroppsvandringen. Både build och check certifierar grafen när
även onåbara kroppar har kontrollerats. Ett bygge binder taskruntimens
symboler efter godkänd certifiering, före publicering.

### Taskruntimens minneslayout

I standardbyggen emitterar [`arm64_isel.ddr`](../selfhost/backend/arm64_isel.ddr)
och [`x86_isel.ddr`](../selfhost/backend/x86_isel.ddr) två poster för varje
`task scope` och jobb (medan den valfria SSA-syntetiserade runtimen i
[`ssa_runtime.ddr`](../selfhost/ssa/ssa_runtime.ddr) använder en 64-bytes
`TASK_DESC_BYTES`-post):

| Post | Storlek | Fält vid byteoffset |
| --- | ---: | --- |
| `ScopeHdr` | 80 | 0 `task_head`, 8 `cap`, 16 `shared_val`, 24 `has_shared`, 32 `ws_slots`, 40 `ws_count`, 48 `next_ticket`, 56 `cur_ticket`, 64 `ws_drop_fn`, 72 `closed` |
| `TaskNode` | 208 | 0 `pthread_t`, 8 `joined`, 16 `fn`, 24–80 `arg0`–`arg7`, 88 `res_lo`, 96 `res_hi`, 104 `sret_buf`, 112 `next`, 120 `res_fp`, 128 `scope_hdr`, 136 `ws_arg_idx`, 144 `ticket`, 152 `res_drop_fn`, 160–184 flyttalsargument `D0`–`D3`, 192 `done` |

## Kompilatorn som taskkonsument

Kompilatorn utnyttjar språkets egna `task scope`-primitiver på alla tre nativa
värdar (ARM64/macOS, ARM64/Linux och x86-64/Linux). Utan `--jobs` väljs
arbetsbudgeten från värddatorns tillgängliga CPU-kapacitet via
[`budget.ddr`](../selfhost/driver/budget.ddr); `--jobs N` eller `--jobs=N`
väljer ett explicit tak på 1–256. Värddatorns kompilatorjobb kör på trådar även
vid korskompilering till andra mål eller Wasm, medan `--jobs 1`, `-g`/`--debug`
och `--profile-compiler` kör i enkelspår utan arbetartrådar.

1. **Parallell modullexning ([`lex_modules.ddr`](../selfhost/tasks/lex_modules.ddr)):**
   Lexar upptäckta moduler parallellt och bevarar diagnostikordningen.
2. **Parallell parsning ([`driver.ddr`](../selfhost/driver/driver.ddr)):**
   Parsar modulerna parallellt in i förlustfria AST:er.
3. **Parallell HIR-sänkning ([`hir_lower.ddr`](../selfhost/hir/hir_lower.ddr)):**
   Sänker funktionskroppar till typad HIR parallellt över den delade deklarationsbilden.
4. **Parallell MIR2-kontroll ([`mir_check.ddr`](../selfhost/mir2/mir_check.ddr)):**
   Kör `mir_build`, definitiv initiering, `mir_borrowck`, `mir_escape` och drop-elaborering parallellt per funktion.
5. **Parallell SSA-sänkning och -optimering ([`ssa_lower.ddr`](../selfhost/ssa/ssa_lower.ddr), [`ssa_opt.ddr`](../selfhost/ssa/ssa_opt.ddr), [`ssa_driver.ddr`](../selfhost/backend/ssa_driver.ddr)):**
   Sänker och optimerar nåbara SSA-funktioner parallellt (inklusive sammanslagen lower+fold+Mem2Reg) och stödjer per-funktionscache via `ssa_fragments.ddr` när `cache_dir` anges i `ssa_driver`-API:t (CLI `driver.ddr` skickar för närvarande `""`).
6. **Parallell nativ kodgenerering ([`arm64_isel.ddr`](../selfhost/backend/arm64_isel.ddr), [`x86_isel.ddr`](../selfhost/backend/x86_isel.ddr)):**
   Genererar målets maskinkod parallellt per funktion innan objekten länkas i deterministisk ordning.
7. **Parallell Mach-O-sidhashning ([`sign_macho.ddr`](../selfhost/tasks/sign_macho.ddr)):**
   Hashar kodsidorna i större Mach-O-bilder parallellt inom samma `--jobs`-budget och skriver digesterna i strikt sidordning för både fristående binärer och `.app`-paket.

Fulluttryckets exakt identifierade, unikt ägda recordtemporär kan överföras
utan en extra djupkopia inom samma runtime. Isoleringskopiorna vid spawn/join
behövs fortfarande mellan workerarenorna.

[Mätning av taskprogram](../benchmarks/tasks/README.md) · [Kompilatormätningar](../benchmarks/results.md)
