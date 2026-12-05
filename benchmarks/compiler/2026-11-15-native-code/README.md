# Native Machine Code and Self-Build on Apple M5

The same compiler source code built itself in 477.19 ms with the new machine code and in 548.22 ms with the old. The two compilers wrote byte-identical executables across all five build cases. Thus, the 13.0% shorter self-build time can be attributed to how the existing compiler runs. Its ARM64 code section shrank from 2,900,116 to 2,822,412 bytes.

## Build Time

Both benchmark series use locked inputs from Dunder at `9bab837` and the same CSV program. The table shows the median of twelve builds per variant with four workers. Total process time is included, including Mach-O signing. In the control series, the new code generator first compiled the old compiler source. In the second series, the fully rebuilt new compiler is used.

| Source | Control before (ms) | Control after (ms) | Full build before (ms) | Full build after (ms) | Shorter build time | Lines/s after |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Identical function bodies | 91.42 | 80.59 | 92.11 | 80.87 | 12.2% | 1,249,269 |
| Unique constant per function | 166.51 | 147.16 | 167.70 | 148.74 | 11.3% | 679,219 |
| Unique bodies with mixed expressions | 262.79 | 220.88 | 264.35 | 221.86 | 16.1% | 455,348 |
| Dunder's compiler | 548.22 | 477.19 | 547.51 | 458.91 | 16.2% | — |
| Tabell (CSV) | 12.78 | 11.25 | 12.65 | 11.11 | 12.1% | — |

Each synthetic case comprises 101,024 lines and 1,000 helper functions. Identical bodies benefit from the compiler's reuse of function models. Each build writes a new file with incremental compilation disabled and a warm filesystem cache. The order alternates after each pair. The programs' outputs are checked, and the self-build compiles and runs `examples/hello.ddr`. [Raw data for the control](control.json) and [for the new compiler](builds.json).

## Program Runtime

Thirty paired runs per variant, with one warm-up and ten times the workload of the standard runtime suite. Times include process startup. Each run's result is compared against an independent reference calculation.

| Program | Before (ms) | After (ms) | Median change | p95 before (ms) | p95 after (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Integer arithmetic | 35.43 | 35.48 | +0.1% | 35.91 | 38.58 |
| Repeated array summation | 9.58 | 9.04 | −5.6% | 16.89 | 12.46 |
| UTF-8 text | 20.46 | 20.36 | −0.5% | 20.85 | 20.77 |
| Sorting | 13.11 | 9.66 | −26.3% | 14.19 | 11.34 |

The sorting median decreased by 26.3%. For integer arithmetic and text, the medians were within one percent of the baseline. Integer arithmetic's p95 rose from 35.91 to 38.58 ms. [Individual runs](runtime.csv) and [summary](runtime-summary.csv).

## Code Generation

The expression compiler and the optimizing scalar path use `integer_emit.ddr` for checked addition, subtraction, and comparison conditions. The caller determines evaluation order and registers, while the emitter determines instruction width, when overflow must be tested, and how the result is extended. Constant bitwise operations can use the destination register directly. Array element width is chosen at the typed call site. All widths share the same growth path and capacity check.

ARM64 can load and store via base and scaled index in a single instruction where register lifetimes allow. MIR describes base, index, value, and memory effect in its existing columns. Counted loops can test their condition at the back branch. Constant loading chooses between MOVZ and MOVN followed by the needed MOVK instructions. MIR stores the final constant value, independent of which sequence formed it.

## Reproduce

Run on ARM64/macOS from the new source directory. `OLD_SRC` is a separate checkout of `9bab837`. `OLD` and `NEW` are absolute paths to the respective self-built compilers, `CONTROL` is the name of a new executable file, and `TABELL` is the external Tabell directory. The build measurement JSON files contain SHA-256 hashes for compiler binaries, corpora, and Tabell's source files. The measurement machine ran macOS 27.2.

```sh
(cd "$OLD_SRC" && "$NEW" build selfhost/main_parallel.ddr -o "$CONTROL")
dunder run tools/performance.ddr -- "$OLD" "$NEW" runtime-results --suite runtime --runtime-scale 10 --rounds 30
./tools/verify-selfhost.sh --jobs 4
```

The build series' old run recipe is in Git. [Build commands](https://github.com/Mik-pe/dunder/blob/a771000d9dc813884a1ab3b1b6ca390ed5c0d7ac/benchmarks/compiler/2026-11-15-native-code/README.md#reproducera)

The frozen bootstrap compiler built the toolchain to a byte-identical fixed point. One and four workers produced the same compiler. All 80 verification suites passed.
