# Parallel Build Time on Apple M5

Both compilers were built from the frozen seed with `tools/bootstrap.sh`.
The baseline and self-build sources are locked at `c6773583e4fa`.
Tabell is locked at `d0c9dbc8903b` in dunder-hundmat.
The benchmark was run on an Apple M5 with 10 CPU cores.

| Program | Target | Job budget | Before, median ms | After, median ms | Shorter build time |
| --- | --- | --- | ---: | ---: | ---: |
| Locked self-build | `arm64-macos` | 4 | 1039.52 | 598.16 | 42.46% |
| Locked self-build | `arm64-macos` | auto | 675.42 | 510.08 | 24.48% |
| Locked self-build | `arm64-macos` | 2 | 1448.62 | 876.57 | 39.49% |
| Locked self-build | `x86_64-linux` | auto | 705.61 | 564.40 | 20.01% |
| Tabell | `arm64-macos` | auto | 18.07 | 17.65 | 2.35% |
| Generated program with mixed expressions | `arm64-macos` | 4 | 321.56 | 249.45 | 22.43% |
| Generated program with mixed expressions | `arm64-macos` | auto | 308.33 | 237.20 | 23.07% |

With the automatic job budget, module loading, lexing, and name resolution went from 188.0 to 152.5 ms. The compilation phase went from 436.7 to 341.8 ms, and Mach-O formatting including signing went from 44.6 to 9.0 ms.

Each value is based on twelve alternating measurement pairs after one warm-up pair.
Each sample started a new process with a warm filesystem cache and disabled
incremental cache. The run command was `dunder build <source> --target <target> --timings=json -o <new file>`,
with `--jobs 2` or `--jobs 4` for the series with an explicit job budget.
The time covers the entire process. All images were byte-identical between
compilers and between samples in the same series. The self-built macOS compilers
built and ran hello. Tabell and the generated program were run with
verified standard output. The format and architecture of the ELF images were verified.
[Raw values](samples.csv) · [Compilers, source revisions, and SHA-256](metadata.json)

The generated program is based on `corpus()` in `tools/performance.py`
and `make_unique(..., True)` in the earlier benchmark tool for function-local MIR.
[Mixed-expression generator in Git](https://github.com/Mik-pe/dunder/blob/a771000d9dc813884a1ab3b1b6ca390ed5c0d7ac/benchmarks/compiler/2026-11-15-worker-lift/corpus.ddr)
