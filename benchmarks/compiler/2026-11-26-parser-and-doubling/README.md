# Formatting, Doubling, and Build Time on Apple M5

The self-built compiler from `b4bea71` was compared with Dunder 0.13.0
(`da8fcdb`) on ARM64/macOS. Each measurement pair ran both versions. The start order
alternated between pairs and an initial warm-up pair is excluded.
Other processes were active on the machine. [Raw times in nanoseconds](samples.csv)

| Workload | Pairs | 0.13.0, median | b4bea71, median | Pairs where b4bea71 was faster |
| --- | ---: | ---: | ---: | ---: |
| Format the compiler's `compile.ddr` | 20 | 131.21 ms | 106.48 ms | 18/20 |
| Run 125 million checked doublings | 16 | 461.25 ms | 338.02 ms | 14/16 |
| Build the compiler from the same source | 10 | 966.85 ms | 960.07 ms | 4/10 |
| Build the mixed corpus | 10 | 375.40 ms | 374.38 ms | 5/10 |

Formatting ran `fmt --stdout selfhost/frontend/compile.ddr` on the source
from `da8fcdb`. All 800,184 output bytes were identical. In a separate run
with `/usr/bin/time -l`, peak resident memory dropped from 81,854,464 to
72,269,824 bytes.

Both compilers built [the same loop](double.ddr). Running with the arguments
`104729 125000000` produced `494209340` for both binaries. The time in the table is for
running the finished program.

The full builds used an explicit source file and automatic worker count, ten on
this host. The self-build used `selfhost/main.ddr` from `da8fcdb`.
The mixed program from [the corpus generator](../../../tools/performance_mixed.ddr)
produced the checksum `474148`. Differences in full build time were under one percent
and varied in direction between measurement pairs.
