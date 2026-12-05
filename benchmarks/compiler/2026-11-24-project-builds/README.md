# Build Time for Dunder Projects

Median in milliseconds for the full `dunder build` from process start to finished binary.
The self-built compiler from `731db56` is compared against 0.12.0. Apple M5 had 10 jobs in auto mode and Intel Core i5-1035G7 had 8.
After one warm-up pair, seven measurement pairs were run on the Mac and five on Linux, with alternating run order and a warm filesystem cache. [Source revision](https://github.com/Mik-pe/dunder/commit/731db56)

| Host | Project | Jobs | Build | 0.12.0, ms | 731db56, ms |
| --- | --- | --- | --- | ---: | ---: |
| arm64-macos | Tabell | auto | Clean | 51.80 | 50.83 |
| arm64-macos | Tabell | auto | Unchanged | 52.22 | 12.16 |
| arm64-macos | Tabell | 4 | Clean | 56.75 | 54.64 |
| arm64-macos | Tabell | 4 | Unchanged | 56.76 | 12.17 |
| arm64-macos | Compiler | auto | Clean | 2192.19 | 1897.75 |
| arm64-macos | Compiler | 4 | Clean | 2519.28 | 2253.32 |
| x86_64-linux | Tabell | auto | Clean | 888.17 | 865.42 |
| x86_64-linux | Tabell | auto | Unchanged | 887.49 | 163.12 |
| x86_64-linux | Tabell | 4 | Clean | 928.68 | 914.99 |
| x86_64-linux | Tabell | 4 | Unchanged | 927.04 | 161.27 |

Tabell was built with `dunder build -o <file>` from the project directory. For clean builds, the output file was removed before each run. For unchanged builds, the same command was run again. The old and new compilers each had their own output file. On both hosts, the built Tabell binary produced the exact contents of `expected.csv` for the `expenses.csv` test. [Tabell's locked sources](https://github.com/Mik-pe/dunder-hundmat/tree/b08de81602a5a70bd5cebd19f88b6a7763946cb8/tabell)

The self-build used `dunder build selfhost/main.ddr -o <file>` from the same source tree in both cases. With four jobs, `--jobs 4` was added. The resulting binaries were compared byte for byte. [Compiler's locked sources](https://github.com/Mik-pe/dunder/tree/4721c31) · [All measurement pairs](samples.csv)

A project with only `fn main() { print("hello") }` took 14.98 ms for a clean build on Linux with 0.12.0 and 14.53 ms with `731db56` (eleven measurement pairs). Projects under 512 resolved tokens are compiled directly.
