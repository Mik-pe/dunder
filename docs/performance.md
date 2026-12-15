# How We Measure Dunder

The target for the default profile is at least **1,000,000 source lines per
second (1M LOC/s)** on a clean build and competitive runtime performance with
safety checks enabled. Because Dunder is self-hosted, code generation quality
and compile speed reinforce each other: tighter machine code, denser allocator
classes, and lower runtime overhead directly accelerate the compiler itself,
while disciplined pass engineering avoids paying compile-time cost for dead or
redundant IR work. Use the same compiler revision and profile for both
measurements.
[Benchmark tools](../benchmarks/README.md) · [Incremental compilation](incremental.md) · [Code generation and SSA optimization](optimization.md)

## From command to finished ARM64 binary

Start the clock outside the process immediately before `dunder build`. Stop it
when the command has exited and the finished signed file is on disk. Module
discovery, reading, parsing, type and borrow checking, optimization, code
generation, linking, and signing are all included. Then run the binary and
verify a known result. An incorrect binary fails the test.

The initial reference machine is an Apple M5 with 24 GiB of memory. Publish the
machine model, OS version, number of build workers, compiler revision, corpus
revision, and build flags with every result. Run from a fresh process every
time. Report single-worker results separately from the default setting so that
scaling with parallelism is visible.

| Workload | Measurement and initial target |
| --- | --- |
| Clean optimized build | Empty Dunder cache and empty output directory per trial. The OS file cache may be warm and is labeled as such. On a corpus of at least 100,000 source lines, even the p95 build time must achieve at least 1,000,000 lines/s (0.1 s per 100,000 source lines, or 1.0 s for a 1,000,000-line corpus). |
| First run after reboot | Report separately. This also captures cold disk I/O. |
| Build with no changes | Measure latency in milliseconds from a fresh process. Suggested interactive target is p95 ≤ 50 ms on the reference corpus. |
| A private function body changes | Measure end-to-end to a new executable, including relinking and signing. Suggested target is p95 ≤ 100 ms on the same corpus. |
| Shared type layout changes | Report time and number of rebuilt functions. Compare byte-for-byte with the output of a clean build from the modified tree. |

Count physical source lines containing at least one language token in the
modules actually included. Blank lines and pure comments never contribute to the
numerator. Each file is counted once. Also publish byte, token, and function
counts, final binary size, peak memory, and per-phase timings. For incremental
builds, milliseconds and actually rebuilt functions are more meaningful than
lines/s.

Freeze a corpus with imports, external and internal calls, integer code,
slices, structs, branches, loops, temporaries, and borrows. Have an executable
test driver call code from all parts and check the result. Label generated
stress code separately and report a build of the self-hosted compiler from the
same revision separately. A tokenizer or 100,000 identical declarations can help
with debugging, but does not qualify as evidence for the full compiler.

Run at least 30 trials for standard workloads. Publish raw values, median, and
p95 as well as the execution order. Reset edits, cache, and output according to
the workload before each trial. Use content changes that affect the output.
Build times using only a warm Dunder cache invalidate a claim of clean build
performance.

The mixed generated corpus in earlier benchmark series has 22 modules with
internal and imported calls, borrowed arrays, shared struct layout, integer
code, branches, and loops. Its 1,042 functions yield the sum 474,148. The
following test runs one worker and auto mode from fresh processes with a warm OS
file cache. Each round starts with an empty compiler cache and an empty output
directory. First, the return value in a private function with one caller is
changed. Next, a small private function that can be inlined into 50 callers is
changed. Each round uses new return values. A modified struct layout is
compared byte-for-byte with a clean build of the same sources. Locked
dependency sources may remain in Dunder's Git directory. *(Unchanged project builds reuse the verified receipt in `build_receipt.ddr` — including O(1) compiler-identity and native-library stamps — while CLI `--incremental` routes eligible native builds through the content-hashed per-function fragment cache in `ssa_fragments.ddr`, and clean `private-edit` / `private-inline-edit` runs exercise the full parallel pipeline with shared linear-scan register allocation and NEON/SSE2/AVX2 auto-vectorization.)*

## What it means to compete with C and C++

The proposed initial threshold is a geometric mean of at most **1.10×** the
reference runtime and no single workload above **1.25×**. A factor of 1.10 means
ten percent longer runtime for Dunder. The limit applies to the published suite.
It makes a broad ambition testable without letting one fast inner loop
represent all programs.

Start with summation over a slice, a vectorizable numeric loop, a parser over
real UTF-8 source code, sorting structs, and tree building in an arena. The
suite must capture register pressure and branches as well as allocation and
memory bandwidth. Add a real program, such as Dunder's lexer over its own
source, with an equivalent C or C++ implementation. Freeze inputs and reference
code before using the results as acceptance evidence.

Build the references with an optimizing C/C++ compiler, such as Apple Clang with
`-O3`. That is a measurement tool for the reference programs. Match the target
CPU, allowed instructions, algorithm, layout, allocation strategy, and numeric
rules. Dunder's ordinary safety checks remain enabled. Document any explicit
checks in the reference programs and show a separate comparison if such a check
changes the result noticeably. Restrict valid inputs so that C/C++ has defined
behavior in all runs.

Verify identical results on the same inputs first. Use runtime inputs and
observable outputs so that no compiler can constant-fold or discard the work at
build time. Interleave the execution order between programs, use at least 30
observations per variant, and report spread and ratio for each workload. When a
target is missed, inspect the machine code and per-phase timings first.
Re-measure the entire suite after the change so runtime gains can be weighed
against compile-time cost.
