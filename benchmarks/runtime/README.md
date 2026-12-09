# Runtime Benchmarks

Four standalone runtime kernels with a matching [C reference](reference.c):

- `numeric.ddr` — checked integer arithmetic (`<count> <seed>`)
- `scan.ddr` — repeated array updates and `std.array.sum` (`<count> <seed>`)
- `sort.ddr` — repeated 256-element `std.array.sort` (`<count> <seed>`)
- `text.ddr` — UTF-8 scalar traversal with `.runes()` (`<count> <text>`)

Each Dunder kernel and its C counterpart print the same 64-bit checksum for matching arguments.

## Reproduce

Build and compare directly from the repository root:

```sh
d="$PWD/build/selfhost/arm64-macos/dunder"
for k in numeric scan sort text; do
  "$d" build "benchmarks/runtime/${k}.ddr" -o "build/rt-${k}"
  clang -O3 "-DCASE_${k}" benchmarks/runtime/reference.c -o "build/rt-${k}-c"
done

./build/rt-numeric 2000000 1729
./build/rt-numeric-c 2000000 1729
./build/rt-scan 10000 1729
./build/rt-scan-c 10000 1729
./build/rt-sort 1000 1729
./build/rt-sort-c 1000 1729
./build/rt-text 5000 "the quick brown fox jumps over åäö"
./build/rt-text-c 5000 "the quick brown fox jumps over åäö"
```

[Measurement method and targets](../../docs/performance.md)
