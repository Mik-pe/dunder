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

De tre fröna kommer från Dunder-källrevision `4d22168e6205bff87c6b9c0ec953d67fee2491f8`
(Git-träd `f380ed8d008cc1fab4b89cca2181f68348c9bb8f`). Kör
`./tools/bootstrap.sh` på den revisionen för att reproducera
den uppackade kompilatorn från föregående frö.
Komprimeringen är `gzip -9 -n`.
Tabellen anger SHA-256 för den **uppackade** kompilatorn. Syskonfilerna
`*.sha256` kontrollerar de komprimerade filerna.

| Värd | Ingångsfil | SHA-256 |
| --- | --- | --- |
| ARM64/macOS | `selfhost/main.ddr` | `062d7d133ff001f9072dbd9f6f82c92d83083ae5b5bc0e5d20ee0aacbe2d07ee` |
| ARM64/Linux | `selfhost/main.ddr` | `9e2eb8460ba9e92e5ddd388800ad7bf1f187ed5b8797df4c0dcc318e18ec8d08` |
| x86-64/Linux | `selfhost/main.ddr` | `43bc90a0e2975706a3e75f7d50e7fa7d85c4948774736bb30e722505aef5d5f4` |

Varje frö verifierades med byteidentiska självbyggen på ARM64/macOS, ARM64/Linux
i Kiri samt nativ x86-64/Linux (med 0 `(%r15)`-emuleringar). ARM64/Linux-fröt är
dessutom byteidentiskt med macOS-kompilatorns korsbygge.
