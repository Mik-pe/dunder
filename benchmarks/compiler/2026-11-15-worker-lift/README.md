# Build Time with Function-Local MIR on Apple M5

| Program | Full build before (ms) | Full build after (ms) | Up to finished machine code after (ms) | Full build lines/s after |
| --- | ---: | ---: | ---: | ---: |
| Reference corpus | 505.2 | 92.4 | 84.7 | 1,093,694 |
| Unique constant per body | 505.3 | 166.9 | 159.4 | 605,336 |
| Unique bodies with mixed expressions | 513.7 | 263.6 | 219.4 | 383,299 |
| Dunder's compiler | 641.2 | 541.4 | 445.2 | — |
| Tabell | 14.7 | 12.7 | 8.2 | — |

The last time column sums the compiler's timers for module loading,
build preparation, and compilation. Process time also includes startup,
Mach-O formatting, standard signing, and publishing the executable file.

## What Was Actually Built

The first three programs are 101,024 lines each and call 1,000
helper functions. In the reference corpus, all helper bodies are identical after
name resolution. In the second variant, each body has its own constant. The
third mixes dependencies on the parameter with addition and subtraction and
also has its own constant per body. The executables must print `595500`,
`1095000`, and `24000`, respectively. The self-build compiles the locked version of
`selfhost/main_parallel.ddr` and then builds and runs `examples/hello.ddr`.
Tabell is run on its CSV file and the result is compared against `expected.csv`.

A separate instrumented compiler counted 998 hits
in the build-local scalar model cache for the reference corpus. The two variants
with unique bodies had 0 and 0 hits,
respectively. The optimized reference functions have their own labels and binary
addresses. Model reuse and coalescing of safe arithmetic
updates therefore account for part of the difference between the workloads.

## Data Volume at the Work Boundary

With the same 498,017 MIR operations and byte-identical output, changing the
work boundary reduced the input volume from 80,790,264 bytes to 6,539,668 bytes.
To isolate the format, the older scalar code generation was used in the
compact variant. When the new scalar optimizations were also used, there were
18,017 MIR operations and 419,668 bytes on the reference corpus.
The measurement sums the contents of the batches' machine-word, metadata, and
descriptor columns before sending. Task headers and responses are not included.
[Baseline transport measurement](../2026-11-15-build-latency/throughput.md)

## Measurement Setup

The benchmark tool starts a new process for each build and alternates between the two
compilers. The medians are based on twelve measurement pairs after one warm-up build
per variant. Four workers, a warm filesystem cache, and a disabled incremental
build cache are used in both cases. All measured images are compared against the same
compiler's warm-up image. [Raw data and checksums](samples.json)

The series used compiler sources from `6dffea8` and Tabell from `978af73`.
[The run recipe in Git](https://github.com/Mik-pe/dunder/blob/a771000d9dc813884a1ab3b1b6ca390ed5c0d7ac/benchmarks/compiler/2026-11-15-worker-lift/README.md#reproducera-mätningen)
