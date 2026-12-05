# Build Time on Apple M5

| Program | Before | After | Shorter build time |
| --- | ---: | ---: | ---: |
| Dunder's parallel compiler | 677.5 ms | 625.8 ms | 7.6% |
| Generated program with 101,024 lines | 526.3 ms | 501.7 ms | 4.7% |
| Tabell | 14.91 ms | 14.03 ms | 5.9% |

The table shows the median of twelve builds per compiler and program on the same Mac.
Each build started a new compiler process with `build <source> -o <binary> --jobs 4`.
The measurement covered the entire process. The filesystem cache was warm and the incremental
build cache was disabled. Each compiler received one warm-up build per program.
The run order alternated between measurement pairs. [Raw times, machine, and SHA-256](samples.json)

Both compilers built the same sources. The self-build used
`selfhost/main_parallel.ddr` from `9011d86`. The generated program came from
`corpus()` in the same version's `tools/performance.py`. Tabell came from
`dunder-hundmat`, and the hashes of the four source files are included with the measurements.

The binaries for each program were byte-identical across all runs.
The self-build reproduced the reference compiler. The generated program printed
`595500`, and Tabell's output for `expenses.csv team cents` matched `expected.csv`.

[Phase profile and MIR traffic for the one million lines/s target](throughput.md)

[Implemented work distribution and comparison with unique function bodies](../2026-11-15-worker-lift/README.md)
