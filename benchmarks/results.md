# Benchmark Results

Collect new benchmark results here with revision, workload, and measured values.
Earlier run recipes are preserved in Git history. *(The benchmark series below from November 10–26,
2026 apply to revisions before Dunder 1.0.0 and the switch to the HIR/MIR2/SSA pipeline.)*

On November 26, formatting, a loop with checked doubling, and two clean builds were
compared on Apple M5. [Measurements and raw samples](compiler/2026-11-26-parser-and-doubling/README.md)

On November 25, array memory and JSON encoding at runtime were measured on Apple M5 and
translated Linux x86-64.
[Array memory and zeroing](runtime/2026-11-25-array-memory/README.md) ·
[JSON encoding and decoding](runtime/2026-11-25-json/README.md)

On November 25, clean and unchanged builds of Tabell, the HTTP server,
and a terminal counter were measured. The series also covers private edits, a mixed
corpus of 123,188 lines, and the compiler's self-build.
[Project builds with median, p95, and raw samples](compiler/2026-11-25-project-builds/README.md)

On November 24, early project builds of the mixed corpus and self-build were measured.
[Project builds November 24](compiler/2026-11-24-project-builds/README.md)

Rows and columns were run with the same compiler revision on Apple M5 and in
a local, translated Linux guest for x86-64. [Measurements and raw samples](layout/2026-11-22/README.md)

[Parallel build time on Apple M5](compiler/2026-11-18-parallel-build-latency/README.md) measures module lexing, function scheduling, and Mach-O signing against the same locked sources.

[Build time, runtime performance, and scheduling with the shared function representation](compiler/2026-11-15-shared-frontend/README.md) compares seven build corpora, five native programs, and three scheduling changes on Apple M5.

[Function pipeline benchmark under concurrent verification load](compiler/2026-11-15-function-pipeline-load/README.md) covers seven build corpora, peak resident memory, and five native programs including Tabell.

Function-local MIR on Apple M5 with sources locked to `6dffea8` and Tabell to `978af73`. The build median went from 505.2 to 92.4 ms for the reference corpus and from 641.2 to 541.4 ms for the self-build. [Results and raw data](compiler/2026-11-15-worker-lift/README.md)

On Apple M5, a self-build with the new compiler took 458.91 ms. The control series with unchanged compiler source isolates the gain from the generated machine code. [Native machine code and self-build, 2026-11-15](compiler/2026-11-15-native-code/README.md)

On Apple M5, the self-build went from 677.5 to 625.8 ms after changes in the lexer, parser, and MIR. [Benchmark series for three clean builds, 2026-11-15](compiler/2026-11-15-build-latency/README.md)

The benchmark series from November 10–12 and earlier benchmarking tools are preserved in Git history.
To reproduce an older result, use the tools and source copies belonging to that
measurement. [Historical results register with run records](https://github.com/Mik-pe/dunder/blob/e67fa3d887be84a99707c20d5266105c43edb93a/benchmarks/results.md)
