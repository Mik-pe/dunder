# Runtime Benchmarks

The suite compares two compilers using the same four programs. `numeric` uses
checked integer arithmetic, `scan` reads and modifies an array, `text`
traverses UTF-8, and `sort` sorts integers. Each program's result is
verified before the timing comparison. `--c-compiler` adds the
[C reference](reference.c).

```sh
dunder run tools/performance.ddr -- /path/to/baseline /path/to/candidate \
  build/runtime-report --suite runtime --rounds 30 --c-compiler /usr/bin/clang
```

[Measurement method and targets](../../docs/performance.md) · [November 10 report with raw data and original tools](https://github.com/Mik-pe/dunder/blob/e67fa3d887be84a99707c20d5266105c43edb93a/benchmarks/runtime/README.md)
