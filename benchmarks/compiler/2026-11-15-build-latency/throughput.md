# What Does It Cost to Compile One Line?

On Apple M5, an optimized macOS build of 101,024 lines at revision
`326ee46` took a median of 504 ms, roughly 201,000 lines/s. For one million lines/s,
the entire process must fit within 101 ms.

## Scaling and Phases

The corpus was generated with `tools/performance.py` and has 50 functions per
module with 96 additions in each function. With 5, 10, and 20 modules plus
the main module, the builds took 131, 255, and 503 ms for 25,259, 50,514,
and 101,024 lines, respectively. This is near-linear for this distribution of
function sizes. Large individual functions may have a different cost profile.

| Run on full corpus | Total process time | Reading, lexing, and name resolution | Compilation | Mach-O and signing |
| --- | ---: | ---: | ---: | ---: |
| Default, four workers | 504 ms | 75 ms | 361 ms | 60 ms |
| One worker | 839 ms | 72 ms | 704 ms | 59 ms |
| Eight workers | 496 ms | 74 ms | 359 ms | 60 ms |
| Type check with `check` | 172 ms | 75 ms | 94 ms | — |

Each cell is a separate median of seven runs with a warm file cache and without
the incremental cache. The phase values come from `--timings=json`. Process time
also includes startup and shutdown. Diagnostic runs with `--mir-opt=off` took
503 ms and with `--mir=off` 330 ms. The latter goes through the serial
code-generation path and produces different machine code. Both programs printed `595500`.

## Where the Intermediate Representation Costs Time

The main thread emits machine code and then builds an intermediate representation
(MIR) by decoding it. On the corpus, 498,017 MIR operations were created.
Each operation has 29 mandatory column entries for operands,
register effects, source location, and more. The main thread packed the functions into
138 batches totaling 80,790,264 bytes of payload to the worker threads,
which unpacked the columns again. The responses contained 7,407,844 bytes.
[Definition and construction of MIR](../../../selfhost/mir/mir.ddr) ·
[Packing and unpacking](../../../selfhost/tasks/mir_task.ddr)

Separate timing probes on the main thread showed about 145 ms for emitting the
function bodies, 109 ms for building MIR, and 52 ms for packing it.
Independent probes can affect runtime. The worker threads run concurrently, so
these times must not be added to the table's compilation phase. An experiment with
compact encoding for constant and sequential columns changed the median from
501 to 497 ms across six alternating pairs and produced byte-identical machine code.

In the frontend, copying the flat token list alone, with 607,062
entries and 9.71 MB of column data, cost about 1.1 ms. The lexer, module scanning, and
constructing the resolved token list took significantly longer. In the
Mach-O step, SHA-256 over 123 pages of 16 KiB took about 54 ms out of 60 ms.
The probes for these substeps reproduced the exact same executable binary as the standard build.

The next experiment is to let each worker thread build its MIR from machine words,
labels, relocations, and source metadata. The counted arrays for these inputs
occupy about 6.1 MB before message headers and any extra information
about external labels. That would move decoding off the main thread and
avoid packing the wide MIR table. Both the frontend and image signing also
need to become faster for the whole build to fit within 101 ms.

[Raw measurements and counters](throughput.json)
