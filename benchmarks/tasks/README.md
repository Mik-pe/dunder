# Source Task Throughput

Two standalone programs measure source-language `task scope` throughput on native
targets. Capacity 1 uses one-worker task scheduling with real OS thread creation,
not a direct-call serial baseline.

Each case builds **one binary**, and runtime worker capacity (`1`, `2`, or `4`) is
passed on the command line. All capacities execute 32 jobs in 8 batches of 4
with identical inputs, kernel code, work counts, and deterministic output order.
Workers perform no I/O, ambient state mutation, or nested task scheduling.

| Case | Arguments | Work |
| --- | --- | --- |
| `cpu.ddr` (`cpu_worker.ddr`) | `<capacity 1..4> <steps>` | Each job advances an integer recurrence from a distinct seed and prints its full sum and final state. |
| `array.ddr` (`array_worker.ddr`) | `<capacity 1..4> <passes> <length>` | Each job copies and updates a primitive array snapshot across `passes` iterations and prints its weighted sum, first, and last elements. |

## Reproduce

Build each binary once from the repository root and compare wall time across worker capacities (every capacity must produce identical stdout):

```sh
d="$PWD/build/selfhost/arm64-macos/dunder"
"$d" build benchmarks/tasks/cpu.ddr -o build/tasks-cpu
"$d" build benchmarks/tasks/array.ddr -o build/tasks-array

for cap in 1 2 4; do
  ./build/tasks-cpu "$cap" 500000 > "build/tasks-cpu-${cap}.out"
  ./build/tasks-array "$cap" 192 1024 > "build/tasks-array-${cap}.out"
done
diff -u build/tasks-cpu-1.out build/tasks-cpu-4.out
diff -u build/tasks-array-1.out build/tasks-array-4.out
```

Use `--timings` on `dunder build` or `/usr/bin/time -l` (macOS) / `time` around the compiled binaries for paired timing and peak RSS comparisons.
