# Motion Simulation 2026-11-22

Each variant was built and run 30 times with the same Dunder revision
`030ff7d3f704e99fc1acccc22347364b1083ba1b`. All 120 runs produced
`16774246` for 101 steps and starting value 1729. Times are in milliseconds.
The median is the average of the two middle samples and p95 is the 29th sorted
sample in each group. [Workload and measurement method](../README.md)

| Host and target | Representation | Build median | Build p95 | Run median | Run p95 |
| --- | --- | ---: | ---: | ---: | ---: |
| Apple M5, macOS ARM64 | Array of records | 27.03 | 28.12 | 37.04 | 40.17 |
| Apple M5, macOS ARM64 | One array per field | 24.57 | 26.34 | 35.90 | 39.18 |
| Translated Linux x86-64 | Array of records | 492.87 | 835.66 | 17.93 | 28.85 |
| Translated Linux x86-64 | One array per field | 449.37 | 778.77 | 17.95 | 27.86 |
| Intel Core i5-1035G7, Linux x86-64 | Array of records | 497.57 | 556.95 | 19.29 | 20.34 |
| Intel Core i5-1035G7, Linux x86-64 | One array per field | 406.50 | 449.06 | 19.27 | 23.96 |

The ARM64 processes ran directly on macOS 27.2.1. The Linux processes ran in a
local Docker guest on the same M5. Both the compiler and the programs were x86-64 ELF.
The guest times include machine-code translation. [Raw samples native Linux x86-64](x86_64-linux-native.csv) · [Raw samples macOS](arm64-macos.csv)
· [Raw samples translated Linux](x86_64-linux-translated.csv)

The self-built compilers' SHA-256 hashes were
`98ba5b1194b8e3a02229354816dc260c67db1f53a3f796350caffa65fd99c870` on macOS
and `b79ec9a4d85db7e1814522d6d7879b999f980c23a3566c4da0b7110b09734e4b` on Linux.

The column program's update loop used scalar `fmul` and `fadd` with
S-registers on ARM64, and `mulss` and `addss` on x86-64, respectively. For the same
point loop in the C reference, Apple Clang 21 reported four elements per vector
and GCC 12.2 both 16- and 8-byte vectors with `-O3 -ffp-contract=off`.
The C reference also produced `16774246` on both targets.
