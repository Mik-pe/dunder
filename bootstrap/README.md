# Återbygg Dunder

Kör från reporoten på ARM64/macOS, ARM64/Linux eller x86-64/Linux.

```sh
dunder_bin="$(./tools/bootstrap.sh)"
"$dunder_bin" run examples/hello.ddr
```

Skriptet kontrollerar SHA-256 för värddatorns frö och packar upp det. Fröet
bygger `selfhost/main.ddr`. Den nya kompilatorn bygger sedan samma källa med
automatiskt antal jobb. Om binärerna skiljer sig görs ett tredje bygge.
Två på varandra följande byggen måste vara byteidentiska innan skriptet
atomiskt ersätter `build/selfhost/<värdmål>/dunder`.
[Arbetsbudget och kompilatorjobb](../docs/tasks.md#kompilatorn-som-taskkonsument)

Återbyggnaden kan köras offline med POSIX-shell, gzip, en SHA-256-kontroll
och vanliga filverktyg. Linuxkompilatorerna använder systemets glibc.
Program som enbart använder Dunders native-runtime kan fortfarande byggas
som fristående ELF-binärer.

## Frönas ursprung

De tre fröna kommer från Dunder-källrevision `64a7d713ae9b4c4a428ea0ee642d94c46d19e909`
(Git-träd `a994004270d53b64c916bb3eaa873c86455195fc`). Kör
`./tools/bootstrap.sh` på den revisionen för att reproducera
den uppackade kompilatorn från föregående frö.
Komprimeringen är `gzip -9 -n`.
Tabellen anger SHA-256 för den **uppackade** kompilatorn. Syskonfilerna
`*.sha256` kontrollerar de komprimerade filerna.

| Värd | Ingångsfil | SHA-256 |
| --- | --- | --- |
| ARM64/macOS | `selfhost/main.ddr` | `b11b6aaf3a3f3f8afff65fb297ebb532604d780760cb0c05f08c630270a73f13` |
| ARM64/Linux | `selfhost/main.ddr` | `69bb26eb14d874f0980ebfca18e5b7df191e8f5a6c41b55789eaf9e5932b3220` |
| x86-64/Linux | `selfhost/main.ddr` | `6d4628172a8061e1f3a4069efebfcdd8310c59a7e8dbebcdb7909bc7626921a8` |

ARM64/macOS-fröt verifierades med byteidentiskt självbygge från det uppdaterade fröt,
och ARM64/Linux- samt x86-64/Linux-fröna korsbyggdes direkt från den fastpunktsverifierade
ARM64/macOS-kompilatorn.
