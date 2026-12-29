# Dunder Syntax & Type System Reference (2.9.1)

## Declarations, constants, statics & visibility

```dunder
// Local bindings (always initialized; immutable by default; no `let` or `var`)
count := 42                     // inferred i32
wide: i64 = 42                  // explicit type
mut total := 0                  // mutable inferred
mut big: i64 = 0                // mutable explicit
_ := side_effect()              // discard value (repeatable in same scope)
(a, b) := pair()                // tuple destructuring (`mut (a, b) := ...`; supports nested `..`)

// Compile-time constants (rodata; scalars, strings, fixed arrays; no @resource)
const LIMIT: i32 = 64
pub const WEIGHTS: [i32; 4] = [10, 20, 30, 40]
const ZEROS: [u8; LIMIT] = [0; LIMIT]

// Module-level statics (.bss; MUST be zero-initialized, POD only — no string/[]T/@resource)
static GLOBAL_ONCE: sync.StaticOnce = sync.StaticOnce::new() // immutable static requires T: Sync
pub static mut COUNTER: i64 = 0 // reads & writes require `unsafe { ... }` (E5001)
static mut HOOK: Option<extern "C" fn(i32)> = .None // `.None` zero-init allowed on null-optimized `Option<extern fn>`

// Type aliases
pub type Step = state.Phase
pub type CAddFn = extern "C" fn(lhs: i32, rhs: i32) -> i32

// Visibility
struct Private { x: i32 }                // file-private
pub struct Point { x: i32, y: i32 }      // exported with public fields
pub opaque struct Counter { value: i32 } // exported type; construction & field access restricted to defining module (E2006)
```

- Re-declaring a name with `:=` in the same block is `E2005`; inner blocks may shadow outer names.
- Identifiers starting with `__` are reserved for the compiler (`E2006`).
- Statements end at newlines or optional `;`. Comments: `// ...` and `/* ... */`.

## Primitive & compound types

- **Signed integers**: `i8`, `i16`, `i32` (default literal), `i64`, `isize` (8B on 64-bit native, 4B on wasm32).
- **Unsigned integers**: `u8`, `u16`, `u32`, `u64`, `usize`.
- **Floats**: `f32`, `f64` (default literal).
- **Bool & unit**: `bool` (`true`/`false`), `()` (omitted `->` returns `()`).
- **Text & scalars**: `string` (owned immutable UTF-8, RC-backed), `&str` (2-word `Copy` `(ptr, len)` borrowed UTF-8 view), `rune` (Unicode scalar value).
- **Tuples**: `(A, B)`, `(A, B, C)`, ... (at least 2 elements); index with `.0`, `.1`.
- **Fixed arrays `[T; N]`**: inline stack/aggregate storage (max 1,048,575 bytes); `Copy` if `T: Copy`; repeat literal `[val; N]`.
- **Dynamic arrays `[]T`**: heap-owned, move-only, POD elements stored unboxed/contiguously. Empty `[]` requires a type annotation (`mut xs: []i32 = []`).
- **Owned heap pointer `Box<T>`**: pointer-sized, move-only heap allocation (`Box::new(move v)`, `b.as_ref()`, `b.as_mut()`, `Box::into_inner(move b)`, `Box::into_raw(move b) -> *mut T`, `unsafe Box::from_raw(p)`). Breaks recursive type cycles (`struct Node { next: Option<Box<Node>> }`), auto-derefs for fields/indexing/methods, runs inner `dispose`, and handles ZSTs and over-aligned types (`align > 16`).
- **Borrowed slices `&[]T` & `&mut [T]`**: 2-word `(ptr, len)` views created with `&arr` / `&arr[a..b]` (`&[]T`, `Copy`) or `&mut arr` / `&mut arr[a..b]` (`&mut [T]`, exclusive non-`Copy`, auto-reborrowing on calls). `&mut []T`, `&mut [T; N]`, and `&mut` POD `region` slices coerce to `&mut [T]`; `&mut [T]` coerces to `&[]T`. Both expose `.len`, `.cap()`, `.clone()`, `.iter()`, `.as_ptr()` (`&mut [T]` adds `.swap(i, j)`, `.as_mut_ptr()`, and bounds-checked `.split_at_mut(mid) -> (&mut [T], &mut [T])`, trapping `103` on OOB; resizing methods like `.push()` are rejected `E2003`). Bare `arr[a..b]` without `&`/`&mut` is rejected.
- **Flat struct composition (`using`)**: mark an inline struct field with contextual `using` (`struct Button { using base: WidgetHeader, label: string }`) to promote fields & methods and coerce `&Button -> &WidgetHeader` / `&mut Button -> &mut WidgetHeader` with zero vtables and `@repr(C)` compatibility (direct fields shadow; ambiguous diamond `using` is `E3001`; `using` remains valid as a variable/parameter name).
- **Enum discriminant & compile-time type queries**: `e.discriminant() -> i32` returns the integer tag of any unit, payload (without moving), `@repr(<int>)`, `Option`, or `Result` enum (auto-derefs `&Enum`/`Box<Enum>`). `size_of(T)`, `align_of(T)`, `offset_of(T, field)`, and `needs_drop(T) -> bool` fold at compile time (valid in `const`, `@no_alloc`, and generics).
- **Ranges**: `a..b` (half-open), `a..=b` (inclusive) over `i32` (and integer range patterns in `match`).
- **Numeric rules**:
  - No implicit conversions: write `i64(x)`, `f64(n)`, `u8(v)`. Untyped numeric literals unify bidirectionally across `if`/`match` branches (e.g. `if x > 10.0 { 10.0 } else { x }` for `x: f32`). Narrowing checks range and traps (`101`); float-to-int traps (`107`) on NaN/Inf/out-of-range.
  - Arithmetic is overflow-checked by default (trap `101`; div/rem by zero `102`; OOB index `103`). Explicit wrapping/saturating: `.wrapping_add/sub/mul`, `.saturating_add/sub/mul`. Primitive numeric helpers: `.min(other)`, `.max(other)`, `.clamp(lo, hi)` on integers and floats.
  - No infix bitwise operators: use `.bit_and`, `.bit_or`, `.bit_xor`, `.bit_not`, `.shl`, `.shr`, `.rotate_left`, `.rotate_right`, `.swap_bytes`, `.reverse_bits`, `.leading_zeros`, `.trailing_zeros`, `.count_ones`, `.count_zeros` (supported in `const` evaluation too).

## Strings, literals & compile-time embedding

```dunder
s1 := "hello"                // string
s2 := 'hello'                // ALSO string (single quotes are NOT char/rune)
r1 := `å`                    // rune (backticks, exactly one Unicode scalar)
b1 := b'A'                   // u8 byte literal (`s[i]` also yields u8)
cs := c"dunder"              // &ffi.CStr (static NUL-terminated UTF-8)
ws := w"WinClass"            // &ffi.WStr (static NUL-terminated UTF-16LE)

raw1 := r"no \n escape"
raw2 := r#"contains "quotes""#       // up to 64 `#` delimiters
ml   := """
    auto-dedented to closing delimiter
    """
rml  := r#"""raw multiline"""#

// F-strings borrow operands (do not move) and call .str() by default
msg := f"{name}: {count + 1}, hex=#{color:04X}, pad={3:02}, flt={1.25:.3f}"
aln := f"left={name:<6}, right={name:>6}, literal_braces={{{count}}}"

// Compile-time embedding (resolved relative to package's dunder.toml root)
const HELP: string = @embed_file("assets/help.txt")       // UTF-8 validated
const ICON: []u8   = @embed_bytes("assets/icon.bin")      // []u8 or [u8; N]
```

- `s[a..b]` allocates a new `string` (UTF-8 boundary checked; traps `106` mid-char, `103` OOB).
- `&s[a..b]` and `s.as_str()` return `&str`; `view.as_bytes()` returns `&[]u8`; `s.as_ptr()` / `view.as_ptr()` return `*const u8`.
- `+` concatenates owned `string + string` only (not `&str`; use `f"..."` or `.clone()`).
- Direct `for` over `string`/`&str` is rejected; use `s.bytes()`, `s.runes()`, `text.lines(s.as_str())`, or `text.graphemes(s.as_str())`.

## Functions, methods, traits, `@derive`, generics & closures

```dunder
// Methods & associated functions (`impl` itself is never `pub`; mark each method `pub`)
impl Counter {
    pub fn new(start: i32) -> Self { Self { value: start } } // call: Counter::new(0)
    pub fn get(&self) -> i32 { self.value }
    pub fn inc(&mut self) { self.value += 1 }
    pub fn into_val(move self) -> i32 { self.value }
}

// Traits (supertraits, default bodies, orphan rule: trait or type must be local)
pub trait Describe {
    fn describe(&self) -> string
}
pub trait Ordered: Describe {
    fn rank(&self) -> i32
    fn is_high(&self) -> bool { self.rank() > 10 }
}
impl Describe for Item {            // omit `pub` inside `impl Trait for Type`
    fn describe(&self) -> string { self.name.clone() }
}

// Derive macros
@derive(Eq, Hash, Display, Default) // Default is structs only (enums impl manually)
@derive(Encode, Decode)             // requires `import std.json` (also Decode(deny_duplicate_fields))
struct User { name: string, age: i32 }

// Generics, const generics & where bounds (monomorphized; no `dyn Trait` / vtables)
struct Wrapper<T> where T: Storable { value: T }
impl Wrapper<T> where T: Display {
    pub fn show(&self) -> string { self.value.str() }
}
fn label<T: Ordered + Display>(x: T) -> string { f"{x.describe()}:{x}" }

@repr(align(64))
struct CacheLine<T> { value: T }                    // generic @repr(align(N)) (power-of-two N; E3099 otherwise)
struct FixedVec<T, const N: usize> { data: [T; N], len: usize }
impl<T, const N: usize> FixedVec<T, N> {            // shorthand `impl FixedVec<T, N>` also supported
    pub fn cap(&self) -> usize { N }
}
struct Grid<T, const R: usize, const C: usize> { cells: [T; R * C] }
fn sum_arr<const N: usize>(a: &[i32; N]) -> i32 { ... } // N inferred from &[i32; 4] or passed as sum_arr<4>(&a)
fn choose<const FLAG: bool>(a: i32, b: i32) -> i32 { if FLAG { a } else { b } } // brace exprs: FixedVec<i32, {2 + 3}>

// Function values & closures (parameter/return types inferred from call contexts & combinators)
raw_fn: fn(i32) -> i32 = double                          // non-capturing fn(...) is Copy
anon_fn := fn(x: i32) -> i32 { x * 2 }                   // non-capturing
cap_fn: Fn(i32) -> i32 = fn[base](x: i32) -> i32 { x + base } // explicit capture list [...]
inferred := opt.map(fn[base](x) { x + base })            // types inferred from expected signature
mut_cl := fn[mut acc](x: i32) -> i32 { acc += x; acc }   // FnMut (non-Clone; needs mut/&mut)
once_cl := move fn[handle]() { close(move handle) }      // FnOnce (can capture @resource)
borrow_cl := fn[&v, &mut out]() { out.push(v.len) }      // borrowing closure (cannot escape/store)
```

- Regular `Fn(...)` is move-only, implements `Clone`, and cannot capture a non-`Clone` `@resource` by value (`E3099`; use `move fn[...]` or `fn[mut ...]`).
- Accept callbacks as `&Fn(...)` or `&mut FnMut(...)`.

## Control flow

- **`if` / `else if` / `else`**: condition must be `bool`, or a pattern binding `if <pat> := <expr> { ... } [else ...]` (e.g. `if .Some(v) := opt { ... }`). In expression position, trailing `else` is required. Wrap direct struct literals in conditions in parens: `if (Point { x: 1, y: 2 }) == p { ... }`. Struct literals support `move` field shorthand: `Holder { move items, count }`.
- **`match`**: exhaustive (up to pattern depth 6, including integer range patterns `0..10` / `0..=9`, struct-field or-patterns, and nested patterns through `&T`/`&mut T` such as `.Some(.Text(v))` on `Option<&Val>`), comma-separated arms:
  ```dunder
  res := match value {
      .Ok(s) if s.len > 0 => s.clone(),             // guard borrows subject (cannot move/mutate in guard)
      .Ok(_) => "empty",
      .Err(.NotFound | .PermissionDenied) => "access",
      .Err(.Other(1..=99, ..)) => "transient",      // inclusive/exclusive integer range patterns
      .Err(.Other(code, ..)) => f"err {code}",
      _ => "fallback",                              // required for @repr(<int>) open enums
  }
  ```
  - `match val` borrows by default, while arms may move owned payloads out of locals/fields.
  - `match move val` transfers ownership and allows `mut` pattern bindings (`.Ok(mut x)`).
  - `match &mut arr[i]` mutates enum payloads in place.
- **`for`**:
  - `for i in 0..n`, `for i in 0..=n`
  - `for x in values` / `for x in &values` (borrows collection)
  - `for x in &mut values` (exclusive element borrow; sibling struct fields remain accessible)
  - `for x in move values` (consumes collection and yields owned elements)
  - `for (i, x) in values.enumerate()`, `for (k, v) in &map`, `for v in &set`
  - Any type implementing `Iterator` (`fn next(&mut self) -> Option<Item>`).
- **`while`**: `while cond { ... }` or pattern binding `while <pat> := <expr> { ... }` (e.g. `while .Some(x) := iter.next() { ... }`; `while true { ... }` for infinite loops; there is no `loop` keyword). `break` / `continue` target the innermost loop.
- **`defer`**: `defer expr` or `defer { ... }` runs LIFO on every normal/early exit (`return`, `?`, `break`, `continue`, block exit). `return`/`break`/`continue`/`?` are forbidden inside `defer` (`E1005`/`E4001`). Does not run on trap/panic.
- **`?`**: works on `Option<T>` and `Result<T, E>`; converts `InnerErr -> OuterErr` automatically when `impl From<InnerErr> for OuterErr` is in scope (exact-match `?` has zero overhead).
- **`return`**: explicit `return expr` or final expression without `;`. Put a fallback return after loops that exit only via `return` (`E3002`).

## Modules, imports & capabilities

```dunder
// Must be at the very top of the file, at most once (E1004). Never inherited across imports.
capability filesystem, network, process, stdio, unsafe

// Dot-separated paths, no quotes, no .ddr extension (E2001)
import math                         // ./math.ddr -> alias `math`
import .sys as local_sys            // leading `.` forces local sibling
import ..shared.config              // `..` parent dir, `...` grandparent
import .sub.{Foo, bar as baz}       // grouped imports
pub import .sub.Foo                 // re-export public symbol or module facade (`pub import .sub`)
import geometry.vector as vec       // explicit alias
import std.fs as fs                 // standard library module
import std.json.Doc                 // capitalized final segment imports pub type/const directly
import std.math as _                // load trait/method impls without binding a name

// Conditional compilation (`@cfg` on imports, items, extern blocks, struct/union fields, enum variants)
@cfg(all(os = "linux", not(arch = "wasm32")))
import .linux_impl as os_impl
@cfg(test)
fn test_helper() -> i32 { 1 }
```

- Use `pub import` to build facade modules (cycles -> `E2001`; re-exporting private items -> `E2004`). Circular imports and mutual recursion are supported.
- `@cfg(...)` supports `test`, `target = "..."`, `os = "..."`, `arch = "..."`, `not(...)`, `any(...)`, `all(...)`, and stacked `@cfg(...)` (ANDed); pruned items and imports are stripped before file loading and `@derive`.

## Testing syntax (`@test` & `assert`)

```dunder
// Attached table/block test (immediately before a module-level fn; not inside impl)
@test {
    (20) -> 4                        // checks div_by_five(20) == 4 (requires Eq)
    (10 + 5) -> 3
    div_by_five(0) == 0              // standalone bool expression acts as assertion
    assert(div_by_five(5) == 1, "five divides to one")
}
fn div_by_five(x: i32) -> i32 { x / 5 }

// Standalone test function (no params, returns ())
@test fn parses_header() {
    assert(1 + 1 == 2)               // prints file:line, expr, and scalar operands on failure (exit 104)
    assert(true, "custom message")   // 2nd arg: string or &string
}
```
