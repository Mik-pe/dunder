# Dunder's Function Pipeline on a Loaded Build Machine

This comparison covers the compilers at `4585bc4fc` and `cd3ad46ef` on Apple M5 (macOS 27.2). Both built the same locked program sources. Tabell came from dunder-hundmat at `e3b7310f6`.

During the measurement, other Dunder jobs were running verification suites on the same machine. File indexing and file synchronization were also active. A spot check during the mixed corpus showed a 1-minute load average of 50.25 across ten cores. For that corpus, baseline samples ranged between 286 and 2,285 ms and candidate samples between 267 and 3,118 ms. The ratio of the medians was 0.81 and the median of the twelve paired ratios was 0.94. The times describe this loaded run.

## Compilation

Median and p95 are based on 12 sample pairs per program after one warm-up build per variant. Each build started a new process with four workers, a warm filesystem cache, and the incremental cache disabled. The time includes startup, source reading, machine code, Mach-O, signing, and publishing. The variants alternated start order between pairs. The RSS columns show the median of 4 separate measurements of the process's peak resident memory.

| Program | Before, ms | After, ms | Change | p95 before, ms | p95 after, ms | RSS before, MiB | RSS after, MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Identical bodies | 93.81 | 82.52 | −12.04% | 117.80 | 117.05 | 54.70 | 47.72 |
| Unique constants | 223.24 | 225.61 | +1.06% | 259.32 | 291.34 | 54.70 | 47.78 |
| Mixed expressions | 1281.76 | 1041.79 | −18.72% | 2285.06 | 3118.19 | 73.69 | 56.45 |
| Locked self-build | 524.17 | 313.99 | −40.10% | 1156.98 | 820.72 | 79.16 | 56.52 |
| Tabell | 11.28 | 9.06 | −19.64% | 20.06 | 12.20 | 7.14 | 6.75 |
| Large single function | 88.59 | 63.56 | −28.25% | 102.81 | 64.32 | 59.42 | 53.09 |
| Calls with varied types | 56.35 | 39.58 | −29.77% | 64.55 | 40.93 | 17.62 | 13.97 |

The first three corpora each have 101,024 lines distributed across 1,000 helper functions. The large function performs 4,096 dependent integer updates. The calls corpus contains 256 groups that create records with strings and arrays, mutate through borrows, and match an enum. The self-build compiles the base revision's `selfhost/main_parallel.ddr` and then builds and runs hello with the new binary.

For all seven build cases, output and identical binaries were verified between one and four workers within each revision. Every measured image had the same SHA-256 as its warm-up image. The signed file for mixed expressions went from 1,264,160 to 1,247,744 bytes, the locked self-build from 2,905,760 to 2,396,864 bytes, and Tabell from 65,792 to 49,376 bytes. [Build samples, memory samples, and checksums](builds.json)

The candidate also built itself from a clean copy of its own revision to the exact measured binary with SHA-256 `232a1bf024ed4a7363bc9282ec132122bc6e6c2be753e00cc37af4c079ed9373`. Hundmat's standard suite ran 53 language/dogfood tests, 14 Tabell tests, 10 HTTP tests, and the programs' CSV and HTTP integrations, and verified generated Vulkan, Metal, and WebGPU artifacts.

## Native Programs

Each variant was run once for warm-up and then in 30 alternating sample pairs per program. Runtime includes process startup. Integer arithmetic, array scanning, UTF-8 text, and sorting were run at ten times the standard workload. Tabell grouped and summed 32,768 generated CSV rows with 402 groups, UTF-8, and quoted fields. Each program's standard output was compared against a separate reference calculation.

| Program | Before, ms | After, ms | Change | p95 before, ms | p95 after, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Integer arithmetic | 37.64 | 37.60 | −0.10% | 39.08 | 40.70 |
| Array scanning | 9.44 | 9.49 | +0.55% | 10.03 | 10.09 |
| UTF-8 text | 20.81 | 20.69 | −0.59% | 21.43 | 21.14 |
| Sorting | 9.78 | 9.49 | −2.91% | 10.80 | 11.27 |
| Tabell, 32,768 CSV rows | 25.32 | 23.25 | −8.18% | 26.29 | 23.74 |

[Runtime samples](runtime.csv), [summary](runtime-summary.csv), and [inputs, binaries, and expected results](runtime-metadata.json).

## Reproduce

Build the compilers from the two revisions with `tools/bootstrap.sh`. `OLD_SRC` is a clean checkout of `4585bc4fc`, `OLD` and `NEW` are their absolute binary paths, and `TABELL` is the path to Tabell's project directory.

```sh
dunder run tools/performance.ddr -- "$OLD" "$NEW" runtime-out \
  --suite runtime --rounds 30 --runtime-scale 10 --tabell "$TABELL"
```

The build series' old run recipe is in Git. [Build commands](https://github.com/Mik-pe/dunder/blob/a771000d9dc813884a1ab3b1b6ca390ed5c0d7ac/benchmarks/compiler/2026-11-15-function-pipeline-load/README.md#reproducera)
