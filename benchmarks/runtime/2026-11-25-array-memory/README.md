# Array Literals and Memory Routines on Apple M5

A dynamic array literal with one integer reserved one slot. For 16,384
rows, total capacity dropped from 131,072 to 16,384. After
1,024 `push` calls on a clone, the original still retained its single value.

| macOS ARM64 | Before | After |
| --- | ---: | ---: |
| Peak RSS for 16,384 short integer rows | 4,240 KiB | 3,984 KiB |
| Peak RSS for 16,384 text documents with one span | 10,992 KiB | 9,440 KiB |
| Time to append 1,024 integers after the first | 1,096 ns | 1,101 ns |

RSS is the median of peak RSS across three new processes according to `getrusage`.
The push test checks the last value of each array. The time is the median
of three process medians, with 100 measured rounds of 32 arrays per process.
[RSS samples](rss.tsv) · [Push test](push.ddr)

| Target | Zero two planes, ns | Compare two planes row-wise, ns | Compare one integer plane row-wise, ns |
| --- | ---: | ---: | ---: |
| macOS ARM64 | 838 → 835 | 1,059 → 1,054 | 698 → 704 |
| Linux ARM64, Kiri | 846 → 846 | 1,145 → 1,041 | 701 → 701 |
| Linux x86-64, translated in Kiri | 26,015 → 276 | 40,862 → 3,195 | 28,235 → 1,503 |

The table shows the median of three process medians for 24 rows of width 96.
For the separate integer plane on macOS, 15 processes per variant were used.
The test with both planes also ran widths 95 and 97 and checked
differences in the last cell of each plane. The checksums were 45,120
and 330,880, respectively, across all runs. The TSV file contains median and p95
from each process, including the control cases with a typed loop and system
`memcmp`. Native Linux and Windows x64 remain for performance verification.
[All times](samples.tsv)

Values were measured on Apple M5, 24 GiB, and macOS 27.2.1 (26B131). Linux ran
with kernel 6.18.58 in Kiri. The baseline compiler was built from `f93b8a1`. The candidate
was built from the same revision with the changes for dynamic array literals
and x86 memory routines. Builds used standard optimization. First the
baseline compiler's program ran, then the candidate's. The order alternated on each
round. The workloads come from a fixed source revision.
[Short arrays](https://github.com/Mik-pe/dunder-tui/blob/e281b84f6943a96e004a2160c4ea2835c8ce08f8/benchmarks/language/short_arrays.ddr) ·
[Text storage](https://github.com/Mik-pe/dunder-tui/blob/e281b84f6943a96e004a2160c4ea2835c8ce08f8/benchmarks/text_storage.ddr) ·
[Cell planes](https://github.com/Mik-pe/dunder-tui/blob/e281b84f6943a96e004a2160c4ea2835c8ce08f8/benchmarks/language/cell_planes.ddr) ·
[Row equality](https://github.com/Mik-pe/dunder-tui/blob/e281b84f6943a96e004a2160c4ea2835c8ce08f8/benchmarks/language/row_equality.ddr)
