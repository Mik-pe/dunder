# Iterating Over Parsed JSON

Apple M5, 24 GiB, macOS 27.2.1, and Linux ARM64 in Kiri on the same machine.
The default profile builds [the benchmark program](iterate.ddr). It reads every value
in an already parsed document from start to finish. For objects, it also counts
the UTF-8 length of the key. Each size is run three times for warm-up
and then 30 times with a checksum verification after each timing.

| Collection | Child count | Checksum | macOS median / p95, µs | Linux median / p95, µs |
| --- | ---: | ---: | ---: | ---: |
| Array | 1,024 | 523,776 | 35 / 36 | 35.6 / 41.7 |
| Array | 2,048 | 2,096,128 | 71 / 73 | 71.1 / 78.0 |
| Array | 4,096 | 8,386,560 | 143 / 147 | 144.1 / 149.7 |
| Object | 1,024 | 527,786 | 66 / 68 | 63.6 / 69.3 |
| Object | 2,048 | 2,105,258 | 140.5 / 149 | 129.9 / 130.9 |
| Object | 4,096 | 8,405,930 | 274 / 286 | 268.0 / 276.4 |

The median is the average of observations 15 and 16, and p95 is observation 29
in the sorted series. [Raw data from macOS](macos-arm64.tsv) · [Raw data from Linux](linux-arm64.tsv)
