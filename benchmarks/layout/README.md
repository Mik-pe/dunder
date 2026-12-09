# Row and Column Motion

Two Dunder programs move 4,099 points in two dimensions. In `rows.ddr`,
position and velocity are in the same record. In `columns.ddr`, each field has
its own growable array. An update reads two velocities, multiplies
by the same time step, and adds to two positions for each point.
The points and coordinates are independent within a time step. The number of points
also provides a tail for vectors of two, four, or eight elements.

The first argument selects the number of time steps and the second selects starting values.
After each step, one point's position is folded into the checksum. After the final
step, all points are folded in. With arguments `101 1729`, the sum is
`16774246`. The time steps repeat as 1, −2, 1, so the total displacement can be computed
directly from the starting value even in the middle of a period. All floating-point values in
this workload are exactly representable as `f32`.

## Reproduce

Run from the repository root with the self-built compiler:

```sh
d="$PWD/build/selfhost/arm64-macos/dunder"
"$d" build benchmarks/layout/rows.ddr -o build/layout-rows
"$d" build benchmarks/layout/columns.ddr -o build/layout-columns
./build/layout-rows 101 1729
./build/layout-columns 101 1729
"$d" test benchmarks/layout/columns.ddr
```

To compare the generated code, both variants can be built with
`-g` to inspect the `advance` function on each target. The C reference
has separate buffers and the same update with `restrict`. It can also
verify whether another compiler vectorizes this point loop.

```sh
clang -O3 -ffp-contract=off -Rpass=loop-vectorize benchmarks/layout/reference.c -o build/layout-ref
./build/layout-ref 101 1729
```

The column program returns a borrowed view over the x positions. The test in
`columns.ddr` appends a point after the view's last read.
`tests/suites/test_local_borrows.ddr` checks that growing before the last
read produces a compile error. The same two cases apply if the row type's
column representation is later inferred automatically.
