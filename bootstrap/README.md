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

De tre fröna kommer från Dunder-källrevision `e59eea011234115334b8128dc5e767e1738222b4`
(Git-träd `67eb0e5b820b79f79c0fcc1b953004fb81c97bfe`). Kör
`./tools/bootstrap.sh` på den revisionen för att reproducera
den uppackade kompilatorn från föregående frö.
Komprimeringen är `gzip -9 -n`.
Tabellen anger SHA-256 för den **uppackade** kompilatorn. Syskonfilerna
`*.sha256` kontrollerar de komprimerade filerna.

| Värd | Ingångsfil | SHA-256 |
| --- | --- | --- |
| ARM64/macOS | `selfhost/main.ddr` | `69f4617c1e820ad8be21b88cab1c6d2ce54a7cd8dc2eb688f12e1292d67c663f` |
| ARM64/Linux | `selfhost/main.ddr` | `21647d80c7d0b85764bdc95e6e4a4e46441716ccd26b6c897a7caeb127114e09` |
| x86-64/Linux | `selfhost/main.ddr` | `f3eb3214e970944a6cf7611313493dbae1137fbb5c5331dfc8f993f819802475` |

Varje frö verifierades med byteidentiska självbyggen på ARM64/macOS, ARM64/Linux
i Kiri samt nativ x86-64/Linux (med 0 `(%r15)`-emuleringar). ARM64/Linux-fröt är
dessutom byteidentiskt med macOS-kompilatorns korsbygge.
