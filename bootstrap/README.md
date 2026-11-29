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

De tre fröna kommer från Dunder-källrevision `b12bc90f7672b6a14929a1fd73ebd70c992e88a6`
(Git-träd `907a9a30ddb0da7db20b47eabca6bc06b483d5ca`). Kör
`./tools/bootstrap.sh` på den revisionen för att reproducera
den uppackade kompilatorn från föregående frö.
Komprimeringen är `gzip -9 -n`.
Tabellen anger SHA-256 för den **uppackade** kompilatorn. Syskonfilerna
`*.sha256` kontrollerar de komprimerade filerna.

| Värd | Ingångsfil | SHA-256 |
| --- | --- | --- |
| ARM64/macOS | `selfhost/main.ddr` | `71b522f2d58a838e31ff42766ef8e0563f8650d506f91e74ea0e0916c81d088d` |
| ARM64/Linux | `selfhost/main.ddr` | `bde8dfb1548c2bdd2952f213c439a476a1663e267045cfe17027bd41cfb07724` |
| x86-64/Linux | `selfhost/main.ddr` | `005ee7780bde7defe92766e5ea50a7e439ad9354beb5f49a82998665f94f521a` |

Varje frö verifierades med byteidentiska självbyggen på ARM64/macOS, ARM64/Linux
i Kiri samt nativ x86-64/Linux (med 0 `(%r15)`-emuleringar). ARM64/Linux-fröt är
dessutom byteidentiskt med macOS-kompilatorns korsbygge.
