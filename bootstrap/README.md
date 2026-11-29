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

De tre fröna kommer från Dunder-källrevision `c1d5dace85665c334597f6f4b920548ecbbfdfdf`
(Git-träd `85babdf16f8f9e0526e03c58371b5880375f20d7`). Kör
`./tools/bootstrap.sh` på den revisionen för att reproducera
den uppackade kompilatorn från föregående frö.
Komprimeringen är `gzip -9 -n`.
Tabellen anger SHA-256 för den **uppackade** kompilatorn. Syskonfilerna
`*.sha256` kontrollerar de komprimerade filerna.

| Värd | Ingångsfil | SHA-256 |
| --- | --- | --- |
| ARM64/macOS | `selfhost/main.ddr` | `26b63deb01b17245dfb9a201d37dac0601d0ffd3d25fe5a3aa0920624782db46` |
| ARM64/Linux | `selfhost/main.ddr` | `afcf33e9931c9449ccbcd328c4cbca97131d40a19f26726e5c464f87eea17937` |
| x86-64/Linux | `selfhost/main.ddr` | `9d6523f993ff11448538524144923b5bd4c2512e00300d6a6477dd84c4998a91` |

Varje frö verifierades med byteidentiska självbyggen på ARM64/macOS, ARM64/Linux
i Kiri samt nativ x86-64/Linux (med 0 `(%r15)`-emuleringar). ARM64/Linux-fröt är
dessutom byteidentiskt med macOS-kompilatorns korsbygge.
