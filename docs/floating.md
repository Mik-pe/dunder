# Floating-point in Dunder

`f32` and `f64` are IEEE 754 binary32 and binary64, respectively. They work in
local bindings, parameters, return values, callbacks, arrays, iterators, struct
fields, and modules. Source files use the `.ddr` extension.

```dunder
@test {
    (3.0, 4.0) -> 5.0
}
fn length(x: f64, y: f64) -> f64 {
    (x * x + y * y).sqrt()
}

fn main() {
    narrow: f32 = 0.1
    wide := 6.022_140_76e23
    print(length(3.0, 4.0))
    print(narrow)
    print(wide)
}
```

## Literals and types

Decimals are written `1.25`, exponent form `1e3`, `1.25e-3`, or `1.25E+3`.
Underscores may separate digits. The decimal point requires digits on both
sides; use `0.5`, not `.5`. A range is still written `1..3`. An uncontextualized
floating-point expression gets the type `f64`.

An expected type from a declaration, parameter, return value, or another operand
can give a literal the type `f32`. Integer literals can also receive a
floating-point type in such context: `x: f32 = 1` and `x + 1` work. `1 + 0.5`
gives `f64`. An existing integer or floating-point value is never implicitly
converted to another numeric type.

```dunder
x: f32 = 1.25
y := x + 0.5
wide := f64(y)
count := 10
scaled := f64(count) * 0.25
```

An `f32` literal is rounded directly from its decimal spelling to binary32; it
does not pass through binary64 first. A literal in a `const` expression that
becomes infinite in its type is rejected with `E3003`. Very small literals can
round to zero. Use exponent form for very large or very small numbers; syntax
without a decimal point or exponent still uses the lexer's integer limit.

## Arithmetic and IEEE values

`+`, `-`, `*`, `/`, unary minus, and all comparisons work for both types. `%` is
so far only an integer operation. Operands must have the same type after
literals receive their context. Every operation rounds in its own type to
nearest, ties to even. No reassociation or automatic fusion into FMA is
performed.

Runtime overflow yields infinity; `1.0 / 0.0` yields positive infinity and
`0.0 / 0.0` yields NaN. Underflow supports subnormal numbers and then signed
zero. Floating-point does not use the integer overflow or division-by-zero traps.
NaN is not equal to anything, not even itself; `<`, `<=`, `>`, and `>=` are false
if either operand is NaN. `0.0 == -0.0` is true, though the sign bit is preserved.

| Method | Result |
| --- | --- |
| `x.abs()` | Absolute value of the same type. |
| `x.sin()`, `x.cos()`, `x.tan()` | Angle in radians. Import `std.math` for the methods on `f32` and `f64`. The result has the receiver's type. |
| `x.sqrt()` | Square root; a negative finite argument yields NaN. |
| `x.floor()`, `x.ceil()` | Rounding down and up, respectively, with the same floating-point type. |
| `x.trunc()` | Rounding toward zero, with the same floating-point type. |
| `x.round()` | Nearest integer value; halfway cases round away from zero. |
| `x.round_ties_even()` | Nearest integer value; halfway cases round to even. |
| `x.is_nan()`, `x.is_finite()`, `x.is_infinite()` | Classification as `bool`. |
| `x.is_sign_negative()` | The sign bit, including for negative zero. |
| `x.to_bits()` | Raw bits as signed `i32` for `f32` or `i64` for `f64`. |
| `f32.from_bits(bits)`, `f64.from_bits(bits)` | Reinterprets the integer's raw bits without numeric conversion. |
| `x.str()`, `print(x)` | Decimal formatting according to the section below. |

The exact payload of NaN after arithmetic is not a portable language guarantee.
`from_bits`/`to_bits` preserve raw bits when no computations are performed on
the value. For a little-endian field in a byte buffer,
`f32.from_bits(bytes.i32_le(&data, offset))` also reads negative numbers and
negative zero. For approximate comparisons, the program must choose a tolerance
explicitly; `==` uses standard IEEE equality.

## Explicit conversions

`f32(value)` and `f64(value)` take integers or floats. Widening from `f32` to
`f64` is exact. Other conversions may lose precision. Narrowing from `f64` can
yield infinity or signed zero according to IEEE rules.

Integer conversions (`i8`..`i64`, `isize`, `u8`..`u64`, `usize`) first truncate
toward zero and then require the result to fit. NaN, infinity, and a truncated
value outside the range exit the process with status **107**. For example,
`i32(3.9)` yields 3, `i32(-3.9)` yields -3, and `i32(-2147483648.9)` yields
-2147483648. `bool` and `rune` do not convert directly to floating-point.

## Decimal printing in Dunder

`.str()` uses Dunder's decimal formatter on all targets. On native targets and
`wasm32-wasi`, `print(x)` also uses the formatter. On `wasm32`, `print(x)` sends
the float to the host's `print_f32` or `print_f64`. Use `print(x.str())` to send
the formatted decimal text to the host. The compiler embeds the formatter in
programs that use it. [Formatter source code](../runtime/float.ddr)

The formatter builds exact decimal boundaries for the value's rounding interval
and searches for the shortest decimal representation that rounds back to the
same float. `0.1` is printed as `0.1` for both types. Fixed notation gets `.0`
for integer values, for example `1.0`. Powers of ten below -4 or from 16 onward
use exponent form, for example `1e-5` and `1e+20`. Special values are printed as
`nan`, `inf`, `-inf`, `0.0`, and `-0.0`.

The contract test reads back the decimal text with `strtod` and compares the bit
pattern at the original type's precision.
[Formatting tests](../tests/suites/test_runtime_contracts.ddr)

Printed strings use the shared heap. Direct printing frees its formatting string
after writing; `.str()` returns a reference-counted value. See
[the memory model](memory.md).

## Runtime decimal parsing

`std.parse.Float32::parse(text)` and `std.parse.Float64::parse(text)` read
decimals with an optional sign, fractional part, and exponent. Underscores may
appear between digits within the same numeric part. `range(text, start, end)`
reads a byte range and requires digits without underscores. The result has `ok`,
`value`, and `error` (1 for invalid syntax, 2 for overflow). Both use the same
direct rounding as source-code literals and preserve the sign on underflow to
zero.

## Executed programs and limits

```sh
# In Dunder's testbed dunder-hundmat:
dunder run dogfood/numeric/main.ddr
# 5.0
# 2.0
# true
dunder test dogfood/numeric/main.ddr
# 7 passed, 0 failed
```

The programs exercise typed vectors, scaled hypotenuse, tolerance comparisons,
compensated summation, bisection with a callback, and Runge–Kutta integration.
The helpers demonstrate how floating-point support works in Dunder programs. The
methods in `std.math.Trigonometry` use the same computation as the free
functions `math.sin`, `math.cos`, and `math.tan`. With `f32`, the angle is
widened before computation and the result is rounded to `f32`. A module using
the methods can write `import std.math`. Write `import std.math as _` to load
the methods without a local module name.

In Dunder 1.0's internal ABI, scalar floating-point arguments and returns pass in
each target's floating-point registers: `d0`–`d7` and `d0` on ARM64,
`xmm0`–`xmm7` and `xmm0` on x86-64/Linux (System V), and `xmm0`–`xmm3` (sharing
positional slots with `rcx`–`r9`) and `xmm0` on x86-64/Windows, with excess
arguments on the stack. External C calls have a separate
[FFI contract](ffi.md). Ordinary struct and array parameters use Dunder's
internal borrowing convention; `move` parameters and resource-owning returns
transfer ownership.

## Unsigned bit representations, FMA, and FPCR/MXCSR (1.2.0)

- `x.to_u32_bits() -> u32` and `f32.from_u32_bits(u32) -> f32`, as well as
  `x.to_u64_bits() -> u64` and `f64.from_u64_bits(u64) -> f64` provide direct
  unsigned bit conversions without sign extension.
- `x.mul_add(a, b)` computes fused `x * a + b` using hardware `fmadd` on ARM64
  and libm `fma`/`fmaf` on x86-64.
- `sys.fp_get_flush_to_zero()`, `sys.fp_set_flush_to_zero(bool)`,
  `sys.fp_get_rounding()`, and `sys.fp_set_rounding(FpRounding)` control hardware
  FPCR (ARM64) and MXCSR (x86-64).
