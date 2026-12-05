# Build Time and Runtime Performance for Dunder's Function Pipeline

This comparison covers the compilers at `4585bc4fc` and `c355c2ad8` on Apple M5 (macOS 27.2). Both built the same locked program sources. Tabell came from dunder-hundmat at `e3b7310f6`.

The team paused other Dunder builds and verification jobs on the host during the measurement. macOS continued its background services. The 1-minute load average remained between 6.99 and 12.46 during the 73 seconds taken by the main series and controls. [Host log](host-load.csv)

## Compilation

Median and p95 are based on 12 sample pairs per program after one warm-up build per variant. Each build started a new process with four workers, a warm filesystem cache, and the incremental cache disabled. The time includes startup, source reading, machine code, Mach-O, signing, and publishing. The variants alternated start order between pairs. The RSS columns show the median of 4 separate measurements of the process's peak resident memory.

| Program | Before, ms | After, ms | Change | p95 before, ms | p95 after, ms | RSS before, MiB | RSS after, MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Identical bodies | 82.13 | 76.14 | −7.29% | 92.29 | 77.78 | 54.69 | 48.03 |
| Unique constants | 146.57 | 135.61 | −7.48% | 147.77 | 136.30 | 54.70 | 49.70 |
| Mixed expressions | 220.13 | 202.61 | −7.96% | 232.53 | 205.62 | 73.69 | 55.45 |
| Locked self-build | 468.17 | 359.79 | −23.15% | 481.94 | 364.07 | 79.16 | 51.72 |
| Tabell | 10.91 | 10.05 | −7.84% | 18.35 | 13.30 | 7.14 | 7.22 |
| Large single function | 87.95 | 66.26 | −24.66% | 99.49 | 67.42 | 59.42 | 52.25 |
| Calls with varied types | 53.09 | 49.71 | −6.37% | 64.97 | 50.41 | 17.63 | 13.43 |

The first three corpora each have 101,024 lines distributed across 1,000 helper functions. The large function performs 4,096 dependent integer updates. The varied-calls corpus contains 256 groups that create records with strings and arrays, mutate through borrows, and match an enum. Each self-build sample measures a build of the base revision's `selfhost/main_parallel.ddr` from a new process. After the warm-up build, each new compiler built and ran hello. The full bootstrap chain was run separately.

For the full build, the candidate's median corresponded to 498,606 lines/s for mixed expressions and 1,326,793 lines/s for identical bodies. The signed image went from 1,264,160 to 1,247,744 bytes for mixed expressions, from 2,905,760 to 2,380,448 bytes for the locked self-build, and from 65,792 to 49,376 bytes for Tabell.

For all seven build cases, output and identical binaries were verified between one and four workers within each revision. Every measured image had the same SHA-256 as its warm-up image. [Build samples, memory samples, and checksums](builds.json)

A separate build of the candidate's own sources from the frozen bootstrap seed reached a fixed point, and one and four workers produced the exact binary used in the benchmark. The SHA-256 was `3e4337a770eb7e3acd9d55049b2ccd697f6c75f9a9c066f08ceafaa64ead9382`. Hundmat's standard suites passed with this binary, including Tabell's CSV checks, HTTP integration, and graphics cross-builds.

## Runtime Performance

Each variant was run once for warm-up and then in 30 alternating sample pairs per program. Runtime includes process startup. Integer arithmetic, array scanning, UTF-8 text, and sorting were run at ten times the standard workload. Tabell grouped and summed 32,768 generated CSV rows with 402 groups, UTF-8, and quoted fields. Each program's standard output was compared against a separate reference calculation.

| Program | Before, ms | After, ms | Change | p95 before, ms | p95 after, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Integer arithmetic | 37.50 | 37.38 | −0.32% | 39.86 | 41.23 |
| Array scanning | 9.36 | 9.37 | +0.01% | 11.01 | 12.49 |
| UTF-8 text | 20.67 | 20.57 | −0.47% | 21.03 | 21.07 |
| Sorting | 9.76 | 9.50 | −2.64% | 11.56 | 12.07 |
| Tabell, 32,768 CSV rows | 25.03 | 22.72 | −9.25% | 25.49 | 23.16 |

The p95 of the four synthetic programs increased despite small changes in the median. Tabell's median and p95 decreased in this series. [Runtime samples](runtime.csv), [summary](runtime-summary.csv), and [inputs, binaries, and expected results](runtime-metadata.json).

## Scheduling Check

Three separate checks compared full compiler revisions on the locked sources in four alternating sample pairs after warm-up. The table shows the median of the paired time ratios for each workload. A value above one indicates a longer build time in the later revision.

| Comparison | Unique constants | Mixed expressions | Locked self-build | Tabell |
| --- | ---: | ---: | ---: | ---: |
| Two pools → shared limit | 1.68 | 1.40 | 1.12 | 1.05 |
| First shared pool → final revision | 0.63 | 0.72 | 1.05 | 1.08 |
| Serial reachable frontend → final revision | 0.92 | 0.92 | 1.22 | 1.11 |

- From `2853f52` to `52fa187`, the compiler moved from separate pools for frontend and backend to a shared pool with four outstanding jobs in total. [Raw data](control-two-pools.json)
- From `52fa187` to `c355c2a`, the coordinator began checking the first available body while the pool could check other function bodies and lower completed bodies. [Raw data](control-bounded-pool.json)
- From `3603267` to `c355c2a`, type checking of reachable bodies was moved to workers with ordered publishing at the coordinator. [Raw data](control-pre-frontier.json)

The three control series can be repeated using the same build command as the main series and the specified compiler revisions. Use four rounds and omit the flags for the two extra corpora and RSS.

## Reproduce

Build the compilers from the two revisions with `tools/bootstrap.sh`. `OLD_SRC` is a clean checkout of `4585bc4fc`, `OLD` and `NEW` are their absolute binary paths, and `TABELL` is the path to Tabell's project directory.

```sh
dunder run tools/performance.ddr -- "$OLD" "$NEW" runtime-out \
  --suite runtime --rounds 30 --runtime-scale 10 --tabell "$TABELL"
```

The build series' old run recipe is in Git. [Build commands](https://github.com/Mik-pe/dunder/blob/a771000d9dc813884a1ab3b1b6ca390ed5c0d7ac/benchmarks/compiler/2026-11-15-shared-frontend/README.md#reproducera)
