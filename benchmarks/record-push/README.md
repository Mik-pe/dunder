# Small Records in an Array

Four rounds fill 4,096 records with an integer and a floating-point number and read both fields back. All six variants yield the sum 33,595,386. In the first two, the owned array retains its capacity between rounds. The other four use the same pre-allocated region with 4,096 slots. On that storage, assigning a whole record is compared with constructing the value by writing its two fields directly.

| Representation and write | Allocation calls | Fresh | Pool reuse | Median µs | p95 µs |
| --- | ---: | ---: | ---: | ---: | ---: |
| Plain record, push | 16,387 | 4,099 | 12,288 | 99.4 | 101.8 |
| C-layout, push | 16,387 | 4 | 16,383 | 148.1 | 173.2 |
| Plain record, region and literal | 2 | 2 | 0 | 82.9 | 100.1 |
| Plain record, region and fields | 2 | 2 | 0 | 82.7 | 96.5 |
| C-layout, region and literal | 16,386 | 3 | 16,383 | 242.3 | 257.9 |
| C-layout, region and fields | 2 | 2 | 0 | 90.9 | 94.8 |

A plain record with these two scalar fields is constructed on the stack. On `push`, it is copied into a separate owned object that the array takes over. The profile records 16,384 record copies. A C-layout literal instead receives its own temporary buffer. `push` copies its 16 bytes into the array element and frees the temporary. The profile records 16,384 constructions and 262,144 copied record bytes.

On the same region storage, direct field writes reduced the median time for C-layout by 62.5% and eliminated one allocation per record. For plain records, the two medians are within 0.2 µs. The region's length is known at entry. A future attempt at direct construction in a growable array must also preserve evaluation order if a field expression modifies the array.

The measurement was run on Apple M5 with macOS 27.2.1. The profile counters above apply to a separate process per variant. The times apply to the same work in a build without profile counters. After one warm-up round, the tool rotates the order across 30 rounds of 32 runs per variant. The table shows time per run. p95 is the 29th sorted sample. [Workload](records.ddr) · [Raw samples](arm64-macos.csv)

```sh
d=$(tools/bootstrap.sh)
"$d" build --runtime-profile benchmarks/record-push/records.ddr -o build/record-profile
for variant in plain flat plain-literal plain-fields flat-literal flat-fields; do build/record-profile "$variant"; done
"$d" build benchmarks/record-push/records.ddr -o build/record-timings
build/record-timings timings
```
