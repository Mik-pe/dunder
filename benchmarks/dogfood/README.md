# Allocation & Value-Traffic Cohorts

Standalone consumer programs exercising value copies, decimal parsing, and map
operations that scalar runtime kernels do not cover.

| Program | Arguments | Workload |
| --- | --- | --- |
| `pod.ddr` | `<count> <seed>` | Produces a mixed POD record, copies and mutates fields, refines another copy, and consumes all four through value arguments. |
| `decimal.ddr` | `<count> <input-file>` | Parses every decimal spelling in `inputs/decimal.txt` (signs, separators, `i64` limits, malformed text, overflow) rotating positions each round. |
| `symbols.ddr` | `<count> <input-file>` | Populates, clones, updates, removes, and queries a `Map<string, i64>` using keys from `inputs/symbols.txt` (empty, Unicode, shared prefixes). |

## Reproduce

Build and run directly from the repository root (the frozen iteration counts from `workloads.json` are `593041` for `pod`, `14479` for `decimal`, and `445` for `symbols`):

```sh
d="$PWD/build/selfhost/arm64-macos/dunder"
"$d" build benchmarks/dogfood/pod.ddr -o build/dogfood-pod
"$d" build benchmarks/dogfood/decimal.ddr -o build/dogfood-decimal
"$d" build benchmarks/dogfood/symbols.ddr -o build/dogfood-symbols

./build/dogfood-pod 593041 1729
./build/dogfood-decimal 14479 benchmarks/dogfood/inputs/decimal.txt
./build/dogfood-symbols 445 benchmarks/dogfood/inputs/symbols.txt
```

## Allocation attribution (`--runtime-profile`)

To inspect allocation traffic counters instead of wall time, build the same
programs with `--runtime-profile`:

```sh
"$d" build --runtime-profile benchmarks/dogfood/symbols.ddr -o build/dogfood-symbols-prof
./build/dogfood-symbols-prof 3 benchmarks/dogfood/inputs/symbols.txt
```

The 16 counters in the emitted `runtime_profile` v1 JSON record describe executed
traffic over the whole invocation, including argument/input setup and checksum
output:

- Requested byte counts exclude the 16-byte allocator header but include runtime payload headers (such as a string length word).
- Size-class payload bytes exclude the allocator header; fresh and reused allocation counts sum modulo `u64` to the allocation total.
- Retain/release counts include null and immortal values; the profiler's own initial pool map and report formatting are excluded.
- Use uninstrumented builds for timing comparisons; `--runtime-profile` is for allocation attribution only.
