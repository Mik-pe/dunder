# Local Benchmarks

Standalone benchmark workloads for measuring Dunder runtime, layout, standard library, and task-parallel code generation. Earlier pre-1.0 benchmark snapshots and legacy runner scripts are preserved in Git history.

- [Row and column motion](layout/README.md) — array of structs (`rows.ddr`) vs. struct of arrays (`columns.ddr`) with C reference
- [Runtime kernels](runtime/README.md) — integer arithmetic, array scanning, UTF-8 traversal, and sorting with C reference
- [Source task throughput](tasks/README.md) — `task scope` CPU and array scaling across worker capacities
- [Allocation & value-traffic cohorts](dogfood/README.md) — POD records, decimal parsing, and map mutations with `--runtime-profile`
- `stdlib/` — micro-benchmarks for `std.array.append_move`, `std.bytes.ByteQueue`, and `std.text.lines` (`append_move.ddr`, `byte_queue.ddr`, `line_scan.ddr`)

[Measurement method and targets](../docs/performance.md)
