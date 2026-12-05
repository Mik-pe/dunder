# Build Times on Apple M5 on November 25, 2026

**325,666 lines/s at p95 in auto mode** on the mixed corpus. The target is 100,000 lines/s. With one worker, the result was 77,174 lines/s. An unchanged build met the 50 ms target in auto mode. Editing a private function body exceeded the 100 ms limit with a p95 of 104.334 ms in auto mode and 120.008 ms with one worker. For the private inlined function, p95 was 131.685 ms with auto and 214.289 ms with one worker.

## Targets on the Mixed Corpus

| Build case | Auto median, ms | Auto p95, ms | 1 job median, ms | 1 job p95, ms | Peak RSS auto / 1, MiB | Target at p95 |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Clean | 364.542 | 378.265 | 1,584.043 | 1,596.238 | 75.1 / 75.7 | ≥ 100,000 lines/s |
| Unchanged | 6.042 | 6.481 | 6.056 | 6.316 | 5.5 / 5.5 | ≤ 50 ms |
| Private function body | 101.502 | 104.334 | 117.442 | 120.008 | 61.5 / 69.4 | ≤ 100 ms |
| Private inlined function | 126.004 | 131.685 | 200.012 | 214.289 | 73.7 / 69.8 | ≤ 100 ms |
| Shared record layout | 381.303 | 400.186 | 1,599.160 | 1,615.607 | 76.9 / 77.5 | Identical to clean build |
| Clean after layout change | 363.691 | 372.843 | 1,585.129 | 1,592.178 | 75.1 / 75.7 | Control |

The corpus has 123,188 token-bearing lines across 22 modules, 2,793,880 bytes, 680,124 tokens, and 1,042 functions. The generated program makes internal and imported calls, passes borrowed arrays, and uses shared records, loops, and conditionals. The clean program must print `474148`. Each measurement after a source edit verified the modified sum. [Corpus generator](../../../tools/performance_mixed.ddr) · [Targets and measurement method](../../../docs/performance.md)

The first private edit affected a final computation. The second modified a function inlined at 50 call sites. A separate run of the same project builds with a counter in the compiler showed 1 and 51 rebuilt functions, respectively. The programs then produced 474,149 and 474,199. Reordering two fields in the shared record type rebuilt 1,042 functions and produced the exact same binary byte for byte as a clean build from the modified sources. On an unchanged build, the project receipt was accepted before function compilation started. All counter tests produced the same binary as the standard compiler. [Number of reused and rebuilt functions per case](function-counts.json)

On the previous compiler revision `7a989c664203`, the same corpus in auto mode yielded p95 values of 121.218 ms for the private function body and 145.744 ms for the inlined function. The reference series had 30 trials per case and was run earlier the same day. [Raw samples for the reference](mixed-reference.csv)

## Projects and Self-Build

| Project | Case | Auto median, ms | Auto p95, ms | 1 job median, ms | 1 job p95, ms | Peak RSS auto / 1, MiB |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Tabell | Clean | 33.546 | 34.053 | 41.010 | 41.315 | 22.3 / 12.7 |
| Tabell | Unchanged | 2.508 | 2.648 | 2.423 | 2.655 | 2.7 / 2.6 |
| Tabell | Private function body | 37.388 | 38.393 | 40.366 | 41.022 | 22.0 / 12.7 |
| Tabell | Clean control build after edit | 47.280 | 49.346 | 55.295 | 56.321 | 22.3 / 12.7 |
| HTTP server | Clean | 97.497 | 98.932 | 126.110 | 127.346 | 56.5 / 26.3 |
| HTTP server | Unchanged | 2.936 | 3.020 | 2.885 | 2.985 | 2.8 / 2.8 |
| HTTP server | Private function body | 102.006 | 104.704 | 122.439 | 124.745 | 54.3 / 26.4 |
| HTTP server | Clean control build after edit | 107.232 | 108.614 | 136.304 | 141.192 | 56.6 / 26.3 |
| TUI counter | Clean | 355.504 | 360.511 | 509.791 | 516.252 | 73.7 / 43.1 |
| TUI counter | Unchanged | 3.460 | 3.555 | 3.500 | 3.581 | 2.9 / 2.9 |
| TUI counter | Private function body | 380.206 | 384.254 | 501.545 | 507.194 | 77.7 / 43.0 |
| TUI counter | Clean control build after edit | 386.430 | 388.561 | 539.233 | 544.962 | 73.9 / 43.2 |
| Compiler | Clean | 905.990 | 925.260 | 2,477.755 | 2,495.290 | 391.7 / 185.3 |

Tabell, HTTP server, and the TUI counter met the 50 ms target for an unchanged build in auto mode. Tabell met the 100 ms target for a private edit in auto mode. HTTP server and the TUI counter exceeded 100 ms for a private edit in auto mode.

Tabell's six unit tests and CLI check passed. The built binary produced the expected CSV file byte for byte. The HTTP server's four unit tests and network check passed, including the health check and concurrent requests. The TUI's 118 unit tests, motion test, and terminal test passed. The counter displayed `0 → 1 → 0` on arrow keys and exited with `q`. For each private edit, one string was replaced. Tabell received a new header on the sum column, the HTTP server a new response on `GET /healthz`, and the counter a new label before the digit. The test read back `QA1000` through `QA1029` for auto and `QA2000` through `QA2029` for one worker. Each modified project binary was compared byte for byte against a separate clean control build. The same project suites passed on Linux ARM64, where the HTTP check returned 128 responses for eight concurrent clients. The timing measurements were performed on macOS. The self-build produced the same SHA-256 as the running compiler.

## Input Sources

| Project | Modules | Token-bearing lines | Source bytes | Tokens | `fn` tokens | Emitted functions | Binary, bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Mixed corpus | 22 | 123,188 | 2,793,880 | 680,124 | 1,042 | 1,042 | 2,889,344 |
| Tabell | 16 | 2,628 | 103,820 | 27,562 | 329 | 50 | 49,376 |
| HTTP server | 31 | 9,035 | 367,728 | 88,317 | 1,038 | 159 | 164,288 |
| TUI counter | 41 | 10,532 | 516,687 | 117,092 | 1,320 | 279 | 246,368 |
| Compiler | 197 | 74,287 | 4,536,921 | 1,009,129 | 5,096 | 3,828 | 5,302,496 |

Each loaded module was counted once. Blank lines and comment-only lines were omitted. The `fn` tokens column also counts function types and anonymous functions. The adjacent column indicates how many functions the compiler actually generated during the clean build. Tabell and HTTP were taken from Hundmat at `b08de816`. The counter was taken from Dunder TUI at `e281b84f`. [Hundmat](https://github.com/Mik-pe/dunder-hundmat/tree/b08de81602a5a70bd5cebd19f88b6a7763946cb8) · [The counter](https://github.com/Mik-pe/dunder-tui/tree/e281b84f6943a96e004a2160c4ea2835c8ce08f8/examples/counter)

## Compiler Verification

The self-built compiler passed 86 of 86 test suites on macOS ARM64, 81 of 81 on Linux ARM64, and 81 of 81 on Linux x86-64. The cross-built Windows program and four self-builds across two generations with one and three workers respectively produced the same PE file under Wine 8, SHA-256 `12f276e7c22c9f7aeeb51043128a825b8bdec0a4562109def780d376df57fb86`. The published build times apply to macOS.

## Methodology

The measurements were run on a Mac17,2 with Apple M5, 24 GiB, and macOS 27.2.1 (26B131). Auto selected 10 build workers. One worker was selected with `--jobs 1`. The self-built compiler at revision `8c82aa0ecd4c` had SHA-256 `ea2b51feb3f3127169eb57f445ee2ed2ddaa074b84d5972f5e8053709ddf5bed`. The mixed corpus SHA-256 was `10fbdedb002723ca4fac9a5aa6923f881e6f9c2c8d0784821f8e7f5800bbc5a3`. [Compiler sources](https://github.com/Mik-pe/dunder/tree/8c82aa0ecd4c93e861fc7ca154dc81ddf0ee23d9)

Each combination has 30 trials with a warm OS file cache. The machine had normal background load and other build work, especially during the self-build. All observations are included. Time is measured in the parent process from before launching `dunder build -o <file>` until process exit with the signed binary on disk. RSS comes from `wait4` for the compiler process. The median is the average of the 15th and 16th sorted samples. p95 is the 29th sample. The first build after a machine reboot does not yet have a benchmark series.

For clean builds, each run received an empty compilation cache and output directory. The subsequent unchanged build used the same command, source, cache, and output file. Auto went first in odd rounds and one worker first in even rounds. The self-build used `dunder build selfhost/main.ddr -o <file>`. The project edits were run in a separate series. Project order rotated, job modes alternated, and each project and job mode kept its own cache between new edits. Each clean control build received an empty cache and a new output file.

Phases were measured in separate clean runs with `--timings=json`. They measure time inside the compiler. The checksum for the loaded sources was computed across the modules in serial load order, with the length preceding each module's contents. [Phases per project and job count](phases.csv) · [Sources and binaries](corpora.csv) · [All time and memory samples](samples.csv) · [Exact medians, p95, and peak RSS](summary.csv) · [Build tool](../../../tools/performance_project.ddr)
