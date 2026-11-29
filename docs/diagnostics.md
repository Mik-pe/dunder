# Riktlinjer för kompilatordiagnostik och hjälpsystem

Dunders kompilator och verktygskedja ska aldrig lämna användaren eller en agent med bara en naken felkod eller ett kryptiskt internt meddelande. Varje fel och varning ska förklara **vad** som gick fel, **var** i källkoden det inträffade (samt relaterad orsak via `note:`), och **hur** problemet åtgärdas (`help:` och `dunder explain`).

## Riktlinjer för meddelanden

1. **Begripligt huvudmeddelande utan att kräva uppslagning**:
   - Skriv koncis, exakt prosa med användarens egna namn och typer (t.ex. `type mismatch: expected string, got i32`), aldrig enbart en kod (`E3001`) eller interna symbolnamn som `__dunder_module_*`.
   - Bevara exakta källspann (`path:line:col`) så att utdrag och understrykning (`^^^`) pekar på det felande uttrycket eller tokenet.
2. **Sekundära spann (`note:`) när orsaken finns på en annan rad**:
   - Vid flyttat värde (`E4001`): peka på raden där värdet flyttades (`note: value 'x' moved here`).
   - Vid lånekonflikt (`E4003`) eller livslängdsfel: peka på raden där det aktiva lånet startade (`note: mutable borrow of 'x' started here` eller `note: borrow of 'x' started here`).
   - Vid mutering av oföränderlig bindning (`E4002`): peka på bindningens eller parameterns deklaration.
   - Vid generiska fel: visa anropsplatsen och den specialiserade signaturen.
3. **Konkreta åtgärdsförslag (`help:`) och "menade du?"**:
   - Fånga vanliga språköverföringsfel direkt vid källan (t.ex. `let`/`var` → `:=`, `func`/`def` → `fn`, `int`/`String`/`Vec` → `i32`/`string`/`[]T`, `.len()` → `.len`, saknade parenteser vid metodanrop).
   - Ge typspecifika förslag vid typfel (`.str()`, `.as_str()`, `&...`, `&mut ...`, `.clone()`, `.Some(...)`/`.Ok(...)`, explicit konvertering `i64(x)`).
   - Använd redigeringsavstånd (`diag.closest_match`) vid felstavade kommandon, lokaler, typer, metoder, fält, varianter och kapabiliteter (`did you mean '...'?`).
4. **Enhetliga felkoder och inga falska kaskadfel**:
   - Klassificera varje diagnostik konsekvent (`E1xxx` syntax/lexer, `E2xxx` moduler/namn/synlighet, `E3xxx` typer/traits/generics/mönster, `E4xxx` ägarskap/lån/resurser/regioner, `E5xxx` `unsafe`/kapabiliteter/FFI/tasks, `W1xxx` varningar).
   - Undvik `E1000` och minimera följdfel efter parsning eller typsänkning (t.ex. återhämta `let x = 1` som lokalbindning efter att `E1002` rapporterats).
5. **Maskinläsbar paritet (`--agent` och `dunder lsp`)**:
   - `dunder check --agent` och `dunder build --agent` emitterar NDJSON-poster med `code`, `path`, `start`, `end`, `message`, samt valfria `note_path`, `note_start`, `note_end`, `note` och `help`.
   - `dunder lsp` delar samma analyskedja som `dunder check`, inkluderar `note:` och `help:` i diagnostiktexten, emitterar LSP `relatedInformation` med klickbar källposition för sekundära `note:`-spann, och använder exakt `immutable_binding_note` för att erbjuda automatisk `mut`-kodåtgärd endast på lokala bindningar där `mut` är giltigt.

## Hjälp direkt i kompilatorn

Kompilatorn tillhandahåller inbyggd hjälp i tre nivåer:

- **Översikt och kommandospecifik hjälp**:
  - `dunder --help` och `dunder help` grupperar kommandon efter uppgift (`build`, `run`, `check`, `test`, `init`, `fmt`, `explain`, m.fl.).
  - `dunder <kommando> --help` och `dunder help <kommando>` visar exakt användning och giltiga flaggor för kommandot. (`dunder run prog.ddr -- --help` skickar vidare `--help` till användarprogrammet.)
  - Vid felstavat kommando (t.ex. `dunder bild`) föreslås närmaste kommando med `did you mean 'build'?`.
- **Fördjupad felkodsförklaring (`dunder explain`)**:
  - `dunder explain <KOD>` (t.ex. `dunder explain E4003` eller skiftlägesokänsligt `dunder explain e4003`) visar förklaring, trasigt kontra korrigerat kodexempel och lösningsråd.
  - `dunder explain --list` listar samtliga diagnostikkoder med kort sammanfattning.
  - Vid mänskliga felutskrifter på `stderr` avslutar kompilatorn med en hänvisning: `For more information about this error, try 'dunder explain <KOD>'.`

## Diagnostikkoder

| Kod | Område | Betydelse |
| --- | --- | --- |
| `E1001` | Lexer & literaler | Oavslutad sträng/kommentar, ogiltig escape-sekvens, trasig f-sträng eller ogiltig UTF-8. |
| `E1002` | Syntax | Oväntat eller saknat token, t.ex. `let`/`var`, `func`/`def` eller saknad `}`/`else`. |
| `E1003` | Gränsvärden | Uttryck eller typparsning överskrider maximalt nästlingsdjup (128). |
| `E1004` | Deklarationsplacering | Felplacerad `capability`-deklaration, ogiltiga attribut eller `pub impl`. |
| `E1005` | Kontrollflöde | `break`/`continue` utanför loop eller hopp (`return`/`?`/`break`) inuti `defer`. |
| `E2001` | Moduler & importer | Saknad modul, filändelse i `import`, importcykel eller ogiltig importsökväg. |
| `E2002` | Okänt namn | Okänd lokal variabel, funktion, konstant eller lånekälla. |
| `E2003` | Okänd typ eller medlem | Okänd typ, metod, structfält, enumvariant eller trait. |
| `E2004` | Synlighet | Åtkomst till privat deklaration från en annan modul utan `pub`. |
| `E2005` | Dubblett | Dubblett av deklaration, lokal variabel, fält, variant, metod eller importalias. |
| `E2006` | Struktur & opaka gränser | Saknad `main`, åtkomst till fält/konstruktor i extern `opaque struct` eller reserverat `__`-namn. |
| `E3001` | Typfel | Typinkompatibilitet, felaktig operator eller otillåten closure-konvertering. |
| `E3002` | Retur & konstruktion | Funktion kan avslutas utan returvärde eller structkonstruktor saknar fält. |
| `E3003` | Anrop & index | Fel antal argument, heltalsliteral utanför intervall eller ogiltig indexering/anrop. |
| `E3004` | Traits & `@derive` | Saknad traitimplementation (`Eq`, `Ord`, `Display`, `Hash`, `Clone`, `Encode`, `Decode`) eller `@derive`-fel. |
| `E3005` | Generics | Fel antal typargument, ej härledbar typparameter eller ouppfyllt `where`-villkor. |
| `E3006` | Mönster & `match` | Icke-uttömmande `match`, oåtkomlig gren eller felaktigt mönster. |
| `E3007` | Konstanter & intervall | Ogiltigt `const`-uttryck, kompileringstids-overflow, division med noll eller ogiltig cast. |
| `E3099` | Övrig semantik | Cyklisk typ/konstant, icke-`Clone` `@resource` fångad i `Fn`, eller regelbrott för inbyggda traits/cleanup. |
| `E4001` | Flyttar & initiering | Användning av flyttat eller oinitierat värde, eller flyttning ur indexerat element. |
| `E4002` | Föränderlighet | Mutering av oföränderlig bindning, parameter, fält eller delat `&`-lån, eller `FnMut`-anrop utan `mut`. |
| `E4003` | Lån & alias | Åtkomst eller mutering under aktivt lån, aliasande `&mut`-argument eller ogiltigt returlån. |
| `E4004` | Resurser & `Copy` | Användning av `@resource` efter `dispose`, krav på konsumtion eller avsaknad av `Copy`. |
| `E4005` | Regioner & råpekare | Lån från `region` eller lokalt scope flyr ut eller når en råpekare (`addr(...)`). |
| `E5001` | `unsafe` | `unsafe`-operation eller `unsafe impl Sendable`/`Sync` utan `capability unsafe` eller `unsafe`-block. |
| `E5002` | Kapabiliteter | Användning av `filesystem`, `network`, `process` eller `stdio` utan modulkapabilitet, manifestgrant eller `with (...)`. |
| `E5003` | FFI & målplattform | Ogiltig C-ABI-typ, `@repr(C)`-fel, saknad `@link`-bindning eller målberoende begränsning. |
| `E5004` | Tasks & samtidighet | Brott mot `Sendable`, `Sync`, `Storable` eller task-isolering vid `spawn` / `Published<T>`. |
| `E9xxx` | Intern verifiering | Interna invariantfel i MIR2 (`E9001`) eller SSA (`E9100`, `E9101`) som aldrig ska förekomma för användarprogram. |
| `W1001` | Varning | Oanvänd lokal variabel. |
| `W1002` | Varning | Oanvänt importnamn. |
| `W1003` | Varning | Oanvänd privat toppnivåfunktion (med `dunder check --unused-functions`). |
