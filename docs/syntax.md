# Dunder Syntax

Source files use **`.ddr`**, for example `main.ddr` and `functions.ddr`.

## Declarations and mutability

```dunder
count := 42
wide: i64 = 42
ready: bool = true

mut total := 0
mut big: i64 = 0
total += 1
```

`:=` declares a new name in the current block and infers its type.
`: Type =` does the same with an explicit type. Another `:=` with the same name in
the same scope is an error. `_ := expr` discards a return value without binding
a readable name and may be repeated in the same scope. Both `ping()` and
`_ := ping()` execute a call that returns `()`. An inner block may shadow an
outer name.

In value expressions, an active local binding is chosen before a named type name.
An array parameter `Values` can therefore use `Values.len` even if there is an
enum named `Values`. Type annotations use type-name lookup directly. This rule
applies to both file-based builds and the compiler's direct source and token
API, regardless of optimization mode.

Bindings and function parameters are immutable by default. `mut` is the
explicit opt-in to mutability. A variable's type never changes after declaration.
Every declaration requires initialization; there are no uninitialized locals in
this subset. Immutability does not require the expression to be computable at
compile time. `var` is an ordinary identifier and may be used for locals,
parameters, and import aliases.

### Module-level constants

Constants can be declared at module level with `const` (and exported with
`pub const`), either as scalars or constant fixed-size arrays in the program
image:

```dunder
const LIMIT: i32 = 64
pub const WEIGHTS: [i32; 4] = [10, 20, 30, 40]
const ZEROS: [u8; LIMIT] = [0; LIMIT]
```

Integer constants can also specify the length in fixed-size array types such as
`[u8; LIMIT]`, and compile-time layout queries (`size_of(T)`, `align_of(T)`,
and `offset_of(T, field)`) can be evaluated directly inside `const`
expressions. Constant arrays are built at compile time and shared as
read-only data without allocating a new array on each call. `@resource` types
and runtime-dependent expressions are not allowed in `const`.

### Module-level static storage

Module-level zero-initialized static variables are declared with `static` or
`static mut` (and exported with `pub static` / `pub static mut`):

```dunder
import std.sync as sync

static INIT: sync.StaticOnce = sync.StaticOnce::new()
static mut COUNTER: i64 = 0
```

- Static types must be statically storable (no heap allocations, borrows, or
  `@resource`/`dispose` types).
- Initializers must be zero-initialized (`0`, `false`, `zeroed()`, an all-zero
  literal, or a zero-init constructor such as `sync.StaticOnce::new()`; calling
  `zeroed()` on an `opaque` static requires `capability unsafe` or a safe
  constructor).
- Immutable `static` items require a `Sync` type (`E4004`) and can be read from
  safe code without `unsafe` (they cannot be assigned to or mutably addressed).
- Reading, writing, or taking the address of a `static mut` item requires an
  `unsafe` block (in a module with `capability unsafe`).

## Types and expressions

| Type | Meaning |
| --- | --- |
| `i8` .. `i64`, `isize` | Signed integers (8–64 bits plus pointer-sized `isize`); `i32` is the default for uncontextualized integer literals. |
| `f32` | IEEE 754 binary32. |
| `f64` | IEEE 754 binary64; default for uncontextualized floating-point literals. |
| `bool` | `true` or `false`; no implicit conversion to/from integers. |
| `string` | Immutable, valid UTF-8. |
| `&str` | Scope-bound borrowed, immutable UTF-8 view of a string (e.g. `&text[a..b]`, `text.as_str()`; may be stored in a struct or enum within the borrow's lifetime). |
| `u8` .. `u64`, `usize` | Unsigned integers (including `b'a'` byte literals and `text[i]: u8`). |
| `rune` | A Unicode code point; distinct from integers and strings. |
| `()` | No return value; implicit return type for functions without `->`. |
| `fn(i32) -> i32` | A function value with specified parameter and return types. |
| `[i32; 8]` | An array of eight elements; the length is part of the type. |
| `[]i64` | A dynamically sized typed array. |
| `&Point` | A read borrow as a parameter or immutable local reference. |
| `&mut Point` | An exclusive write borrow in a parameter, local binding, or return from a mutable parameter. |
| `Point` / `geometry.Point` | A named struct in the current or an imported module. |
| `Command` / `sys.IoError` | A nominal enum with named values or payload variants. |
| `Option<T>` | [The prelude's option type (`Some(T)`, `None`)](enums.md). |
| `Result<T, E>` | [Typed enum for success and error](enums.md#typed-errors-with-result). |
| `Box<T>` | Owned heap pointer for recursive types (`Box::new(move v)`, auto-deref, `into_inner`, `into_raw`/`from_raw`). |
| `range` | An interval with `i32` bounds; `a..b` is half-open, `a..=b` includes both bounds. |
| `Task<R>` | A movable result handle (`move_only`) to an [isolated task](tasks.md), consumed with `.join()`. |

Numeric literals can take their type from an annotation, the function's
parameter or return type, or a typed operand on either side. If `n` is an `i64`,
both `1 + n` and `n + 1` become `i64`. Existing values are never implicitly
converted between different integer widths (`i8`..`i64`, `isize`, `u8`..`u64`,
`usize`). Converting to a narrower type, such as `i16(value)`, checks that the
value fits. A literal outside its type's range is a type error. Floating-point
literals, conversions, NaN, rounding, and numeric methods are described in
[the floating-point rules](floating.md).

```dunder
small := 42
large := i64(small) + 1
ok := large == 43
```

Operators in descending precedence: unary `-`/`!`, `*`/`/`/`%`, `+`/`-`,
`<`/`<=`/`>`/`>=`, `==`/`!=`, `&&`, `||`. `&&` and `||` short-circuit.
`bool` supports equality/inequality and logical operations. Integer operations
require matching types. Division truncates toward zero; the remainder has the
sign of the dividend. For composite and user-defined types, `==`/`!=` dispatch
to the `Eq` trait (`eq`/`ne`) and `<`/`<=`/`>`/`>=` dispatch to the `Ord` trait
(`lt`/`le`/`gt`/`ge`) by borrowing the operands without moving ownership.

Overflow in `+`, `-`, `*`, unary minus, division `MIN/-1`, and narrowing
conversions terminates the process with exit status 101. Division/remainder by
zero exits with 102. Out-of-bounds array indices exit with 103, and a failed
`assert` exits with 104. Converting from `i32` to a payloadless enum checks
declared values and exits with 108 for unknown values; see
[enums and match](enums.md). These rules also apply to optimized builds. For
explicit wrapping or saturating arithmetic, the methods `.wrapping_add`,
`.wrapping_sub`, `.wrapping_mul`, `.mul_hi` (upper half of the widening
product, e.g. `umulh`/`smulh`), `.saturating_add`, `.saturating_sub`, and
`.saturating_mul` are provided (there are no wraparound infix operators). Bit
operations use `.bit_and`, `.bit_or`, `.bit_xor`, `.bit_not`, `.shl`, `.shr`
(logical right shift on all targets), and `.ashr` (arithmetic sign-extending
right shift on signed integers).

### Assertions

On native targets, a failed `assert` prints the source file, line number, and
original expression to stderr before exiting with status 104. When the
condition's outermost operation is a comparison of scalar values, both values
are printed. A payloadless enum, a `rune`, and a raw pointer are shown as their
integer value.

```text
src/main.ddr:7: assertion failed: answer == 42
  left = 41
  right = 42
```

The same diagnostics apply to boolean test expressions in `@test`. The
condition is evaluated once, and passing assertions print nothing. WebAssembly
traps on failed assertions.

### String interpolation

`f"..."` and `f'...'` contain ordinary Dunder expressions between `{` and `}`:

```dunder
name := "å 🌍"
count := 3
message := f"{name}: {count + 1} objects, ready={true}"
label := f"status: {if count > 0 { "active" } else { "empty" }}"
escaped := f"{{{count}}}"
```

Holes may contain calls, field access, indexing, `if`, `match`, and nested
interpolated strings. They are evaluated exactly once in source order. Earlier
string values are kept alive even if a later hole replaces their original
variable. The result is an ordinary owned `string`.

Without a format specifier, `f"{value}"` calls `value.str()`. This works for
strings, string views, numbers, `bool`, and `rune`, as well as custom types with
an accessible `str()` returning `string`. With `impl Display` or
`@derive(Display)`, the same type can also be printed directly with
`print(value)`.

Integers can be formatted with `:d` for decimal, `:x` for lowercase hexadecimal
digits, and `:X` for uppercase. A width before the format code pads with
spaces or, if it starts with `0`, with zeros. If the letter is omitted, decimal
format is used. The width is a minimum and includes any minus sign. Negative
values are shown with a minus sign even in hexadecimal form.

```dunder
name := "å 🌍"
color := 0xaf
hex := f"#{color:04X}"      // "#00AF"
position := f"{-7:04d}"    // "-007"
count := f"{3:02}"         // "03"
left := f"{name:<6}"       // left-aligned to width 6
right := f"{name:>6}"      // right-aligned to width 6
```

For `f32` and `f64`, `:.Nf` produces fixed-point decimal form with exact `N`
decimal places (0–1074). `f"{1.25:.3f}"` produces `1.250` and `f"{2.5:.0f}"`
produces `2`. Rounding uses the exact floating-point value and rounds half to
even. Negative zero preserves its sign. Special values are formatted as `nan`,
`inf`, and `-inf`.

For strings, the format specifier supports width and alignment with `:<N`
(left-aligned) and `:>N` (right-aligned), padding with spaces up to at least `N`
code points if the string is shorter.

`{{` and `}}` produce literal braces. In the example, `escaped` becomes the
string `"{3}"`. Other escapes work as in ordinary strings, including Unicode and
NUL. In a single-line `f"..."`, text segments may not contain raw newlines,
though expressions may span multiple lines; multiline `f"""..."""` allows raw
newlines in text segments. An empty hole, a lone `}`, unbalanced delimiters, or
an unterminated interpolation produces a compile error at the original source
location. Nested interpolated strings have a limit of 64 levels. A string
without `f` always keeps its normal interpretation, even when it contains
braces.

## Generic declarations

Module-level functions, structs, and enums can declare one or more type
parameters. When calling generic functions, type arguments can either be
written explicitly between `<` and `>` or inferred automatically from the
arguments (or an expected return type) when all type parameters are determined,
for example `array.reverse(&mut v)`, `array.contains(&v, 42)`, or
`identity("Dunder")`. The same applies to associated functions on generic types,
such as `Box::new(42)` or via a type annotation on a variable or return type
(`mut m: Map<string, i32> = Map::new()` and
`fn mk() -> Map<string, i32> { Map::new() }`). Explicit `<TypeArguments>` are
required when types cannot be determined locally — for example, in an
unannotated `mut m := Map::new()` (`Map<string, i32>::new()`) — or when the
function is used as a function value without being called. An `impl` for a
generic type binds the type's parameters in the same order.

```dunder
struct Box<T> { value: T }
enum Maybe<T> { Some(T), None }

impl Box<T> {
    fn new(move value: T) -> Self { Self { value: move value } }
}

fn identity<T>(move value: T) -> T { value }

fn main() {
    box := Box::new(identity("Dunder"))
    maybe := Maybe<Box<string>>.Some(move box)
    match maybe {
        .Some(b) => { print(b.value) },
        .None => {},
    }
}
```

The compiler generates a specialization for each combination of declaration and
concrete type arguments used by the program. The body is type-checked with the
concrete types. A method called on a value of type `T` must therefore exist and
be accessible for the chosen type. Moves, borrows, and resource cleanup follow
the usual rules in each specialization. A specialized function can be passed as
a function value, for example `identity<i32>`. Imported declarations are used in
the same way, for example `lib.Box<[]i32>`.
[Runnable two-module example](../tests/fixtures/generics/main.ddr)

A `where` clause after the type's parameter list specifies requirements that
apply whenever the type is used. Requirements are expressed as trait bounds
(`T: Trait1 + Trait2`) or directly in the parameter list (`<T: Trait1 + Trait2>`),
including built-in structural traits such as `T: Storable`, `T: Clone`,
`T: Copy`, `T: Sendable`, and `T: Sync`.

On a generic function, `where` can follow the signature. On an `impl` block, it
follows the receiver type, for example `impl Box<T> where T: Measurable` or
`impl Describe for Box<T> where T: Describe`. For ordinary `impl` blocks,
requirements are checked when one of their methods is used. For conditional
trait implementations, the implementation is enabled only for type arguments
that satisfy the requirements.

Generic declarations also support compile-time **`const` parameters** (integer
types such as `const N: usize` and `const FLAG: bool`) on structs, enums,
functions, and `impl` blocks (`impl<T, const N: usize> FixedVec<T, N>` or
shorthand `impl FixedVec<T, N>`). Const parameters may size fixed arrays
(`[T; N]`, `[T; R * C]`) and repeat initializers (`[0; N]`), accept literal,
named `const`, or braced constant expressions (`FixedVec<i32, {2 + 3}>`), and
are inferred from fixed-array arguments (`fn sum_arr<const N: usize>(a: &[i32; N])`)
or supplied explicitly (`add_consts<3, 7>()`, `choose<true>(a, b)`). Type/const
kind mismatches are rejected (`E3001`).

## Traits and impl Trait for Type

A `trait` declaration names a static contract with zero or more method
signatures (safe `fn` or `unsafe fn` in a module with `capability unsafe`) and
optional supertraits after `:`. Method signatures may contain `Self` even inside
generic types such as `Result<Self, string>`, and a trait method may have a
default body (`fn ne(&self, other: &Self) -> bool { ... }`) that is synthesized
automatically when an implementation does not override it. An implementation in
`impl Trait for Type` must match the safety (`fn` vs. `unsafe fn`) of the trait
declaration. Implementation is explicit with `impl Trait for Type`:

```dunder
pub trait Describe {
    fn describe(&self) -> string
}

pub trait Ordered: Describe {
    fn rank(&self) -> i32
}

struct Item { name: string, weight: i32 }

impl Describe for Item {
    fn describe(&self) -> string { self.name.clone() }
}

impl Ordered for Item {
    fn rank(&self) -> i32 { self.weight }
}

fn label<T: Ordered>(x: T) -> string {
    x.describe() + "#" + x.rank().str()
}
```

Methods in `impl Trait for Type` inherit visibility from the trait and are
written without `pub`. Either the trait or the target type must be declared in
the same module (local traits may be implemented for primitive, composite, and
imported types). The compiler provides five built-in structural traits:

- `Sendable` (safe ownership transfer across threads) and `Sync` (safe
  concurrent sharing of `&T` across thread boundaries, e.g., in `Published<T>`
  and `task scope (shared ...)`) are derived automatically for ordinary
  transparent structs, enums, tuples, and arrays whose parts satisfy the
  respective trait (including `string`, `Result<T, E>`, and composite arrays).
  For a non-`@resource` `opaque struct`, verified safe
  `impl Sendable for Type {}` / `impl Sync for Type {}` (or conditionally, such
  as `impl Sendable for Map<K, V> where K: Sendable, V: Sendable {}`) is
  allowed, whereupon the compiler checks all private fields and rejects
  `@resource` and raw pointers. For `@resource` types, raw pointers, or interior
  mutability, **`unsafe impl Sendable for Type {}`** and
  **`unsafe impl Sync for Type {}`** respectively are explicitly required in a
  module with `capability unsafe`. Unclassified `@resource` or `opaque struct`
  types, raw pointers, borrows, and `Task<R>` are neither `Sendable` nor
  `Sync`. A non-borrowing closure (`ClosureEnv`) structurally inherits
  `Sendable` (and `Fn` also `Sync`) from its captured values for trait bounds,
  but `task scope` isolation rejects all closures across `task` boundaries.
- `Storable` indicates that the type may be stored as an array element or struct
  field.
- `Clone` applies structurally to types without `@resource` fields and without
  built-in borrows (`Result<T, E>`, `[]T`, tuples, structs, and enums whose
  parts are `Clone`).
- `Copy` applies to values without heap or ownership cleanup (`bool`, integers,
  `f32`, `f64`, `rune`, pointers, raw `fn(...)` function values, shared views
  `&T`/`&str`/`&[]T`, fieldless enums, and aggregates, tuples, and fixed arrays
  `[T; N]` whose parts are `Copy`, but not `string`, `[]T`, `&mut T`, or
  capturing closures `Fn(...)`). Fixed arrays `[T; N]` are always stored inline
  on the stack or in aggregates (up to 1,048,575 bytes) without heap
  allocation.
- Values of type `Fn(...)` follow move semantics. An ordinary `Fn` closure may
  not capture a non-`Clone` `@resource` by value (`E3099`; use `move fn[...]`
  for `FnOnce` or `fn[mut ...]` for `FnMut` instead), and `Fn` implements
  `Clone` via a reference-counted environment. `FnMut` and `FnOnce` are never
  `Clone`.
- `Clone` and `Copy` are structural and cannot be implemented manually.

The prelude provides `Eq`, `Ord: Eq`, `Hash: Eq`, `Display`, `Default`, and
`From<T>` (used automatically by `?` for error conversion) without an import.
The `cmp` method in `Ord` returns the enum type `Ordering` with variants `Less`,
`Equal`, and `Greater`. Integers, `bool`, `rune`, and `string` support `Eq`,
`Ord`, `Hash`, `Display`, and `Default`. Floating-point types support `Display`
and `Default`.
[Floating-point comparisons](floating.md#arithmetic-and-ieee-values)

`Option<T>` and `Result<T, E>` support `Eq`, `Ord`, `Hash`, and `Display` when
their inner types satisfy the corresponding requirements. The default value for
`Option<T>` is `.None`. Dynamic arrays and tuples of two or three elements
support `Eq`, `Ord`, and `Hash` under the same conditions. The default value for
`[]T` is an empty array when `T: Storable`. A two- or three-tuple (`(A, B)` or
`(A, B, C)`) can be constructed with `Default` when each element type has a
default value.

A trait can be implemented for all fixed array lengths with
`impl Trait for [T; N] where T: ...`. The element type `T` and length `N` are
available inside the method. `Self::from_array(move values)` takes an owned
`[]T` of the same length. A length mismatch triggers the program's assertion
check.

Structs and enums can also automatically derive implementations with
`@derive(Eq, Hash, Display)` as well as JSON serialization with
`@derive(Encode, Decode)` (requires `std.json`); `@derive(Default)` is
supported for structs (enums implement `Default` manually). For `@derive(Eq)`,
every struct field and every value in an enum variant must have a type that
implements `Eq`. Expressions like `Result<T, ()>` and `Result<(), E>` can be
constructed with just `.Err` and `.Ok` respectively when the payload type is
`()`.

```dunder
trait Measurable { fn size(&self) -> i32 }
struct Sized<T> where T: Storable + Measurable { item: T }
struct Sample { n: i32 }
impl Measurable for Sample { fn size(&self) -> i32 { self.n } }

fn main() {
    x := Sized<Sample> { item: Sample { n: 42 } }
    print(x.item.size())
}
```

Two import aliases to the same declaration yield the same type instance when the
argument types match. A method that requires additional operations on `T` is
checked for the concrete receiver when the method is used.
[Type identity and checking phases](generics-design.md)

## Functions and control flow

[The Fibonacci example](../examples/fibonacci.ddr) shows a function with a typed
parameter, a return value, and a loop over a range.

Parameter and return types in function signatures are explicit. Forward calls,
recursion, and mutual recursion are allowed. Parameters are immutable. Ordinary
string and aggregate parameters borrow the input for reading during the call;
scalars can be passed as cheap values. Explicit `&T` also works for read
borrows. `&mut T` requires an explicit write borrow at the call site. Local read
references can be named with `r := &value` or `r: &T = &value` and can be
locally rebound with `mut r: &T` (where a new assignment releases the previous
origin). Fields and array elements can also be borrowed. Borrows follow
non-lexical lifetimes over the control-flow graph (CFG-NLL) and end after their
last reachable use. A read inside a loop is preserved along the back edge, and a
read in `defer` keeps the borrow alive along every exit path (`return`, `?`,
`break`, `continue`, and end of block). Independent sibling fields may be
mutated; an element borrow locks the entire array. Moves, `replace`, and
conflicting writes to borrowed storage are rejected. Origins behind `&mut T` are
invariant, and overwriting stored borrow fields via an `&mut` function parameter
is forbidden.

Temporary expressions may be borrowed directly in a call, such as `read(&f())`
and `sum(&[1, 2])`, and are kept alive until the call completes. They may not
be bound as local references. Local write borrows are written `r := &mut value`.
A function may return a borrow from a parameter. A returned write borrow
requires a mutable source parameter. When there are multiple possible sources,
`from name` specifies which parameter the return value borrows from; a method on
a type with stored borrows can project a specific field's origin with
`from self.field`, and a struct or enum that borrows from multiple shared
parameters can specify them together with `from (a, b)`. The caller keeps all
specified sources borrowed until the return value is no longer used. A function
type or closure type specifies the same contract using 1-based positions, for
example `fn(&i32, &i32) -> Pair from (1, 2)`.

```dunder
fn tail(values: &[]i32) -> &[]i32 { &values[1..] }
fn first(a: &i32, b: &i32) -> &i32 from a { a }
```

Shared and exclusive borrows (`&T`, `&mut T`, `&str`, `&[]T`, `&Fn`, `&mut FnMut`)
may appear in both stack-scoped borrowing struct fields and enum payloads
(including `Option<&mut T>` and `Result<&mut T, E>`). The origin propagates
through calls, field accesses, pattern bindings, and `?`. In the example, the
caller may keep the result as long as `values` is alive and its elements remain
in place.

```dunder
fn first_if_present(values: &[]i32) -> Option<&i32> from values {
    if values.len == 0 { return .None }
    .Some(&values[0])
}
```

In a function type, the source is specified with a one-based parameter index,
for example `fn(&i32, &i32) -> &i32 from 1`. Calls through a function variable
or closure also check the relationship between arguments, captured environment,
and result. Lexical scratch arenas are declared as blocks with
`region name { ... }` (dynamically growing scratch chunks) or
`region name(byte_count) { ... }` (strict `byte_count` budget, trapping with
status `109` if exceeded), where allocations via `name.alloc(n)` are bound to
the region's lifetime and may not escape the block.
[Borrow and escape bounds](memory.md#local-read-borrows-and-range-views) ·
[Lexical scratch regions](memory.md#lexical-scratch-regions).

A function that takes ownership of a resource declares `move`:

```dunder
fn keep(move values: []i32) -> []i32 { values }
fn length(values: []i32) -> i32 { values.len }

fn main() {
    mut a: []i32 = [1, 2, 3]
    print(length(a))
    b := a
    c := keep(move b)
    print(length(c))
}
```

The assignment moves the array from `a` to `b`, and the call transfers it to
`keep`. Literals and fresh owned return values can be passed directly to a
`move` parameter. A `move` parameter of a copyable scalar type behaves like an
ordinary scalar value. Function types follow the same rule:
`fn([]i32) -> i32` borrows, whereas `fn(move []i32) -> []i32` takes ownership
of an array. These function types are distinct and cannot be interchanged.

`replace(&mut place, replacement)` returns the previous value and installs the
replacement. It also works behind an `&mut` parameter and for fields and array
elements. The replacement follows the same rule as a `move` parameter:

```dunder
fn drain(values: &mut []i32) -> []i32 { replace(&mut values, []) }

fn main() {
    mut values: []i32 = [20, 22]
    previous := drain(&mut values)
    assert(previous.len == 2 && values.len == 0)
    next: []i32 = [42]
    empty := replace(&mut values, move next)
    assert(empty.len == 0 && values[0] == 42)
}
```

The destination must already be initialized. The replacement expression must not
move or mutate the same root as the destination.
[Memory and evaluation order](memory.md#fields-elements-and-restrictions).

Arguments are passed in the target platform's registers (`x0`–`x7` and `d0`–`d7`
on ARM64, six integer registers and eight `xmm` registers on x86-64/Linux, and
four argument slots on x86-64/Windows) with spill to the stack. Native C FFI
follows the declared C ABI.

`main` takes no arguments and returns `()` or `i32`. An `i32` return becomes
the process's exit status according to standard operating system rules. All
other functions with a return value must return on every path. The checker
treats loops conservatively: place a return after the loop if the function
returns a value.

A function's final expression without a semicolon may provide the return value:

```dunder
fn div_by_five(x: i32) -> i32 {
    x / 5
}

fn maximum(a: i32, b: i32) -> i32 {
    if a > b { a } else { b }
}
```

This also applies to final branches in `if/else` and final nested blocks. A
semicolon turns the expression into an ordinary statement and produces no return
value. A plain block in a function with no return value continues to the next
statement.

### Conditional expressions

An `if` expression can supply the value for a binding, a function argument, or
an operand. Each branch has its own block. Its final expression without a
semicolon produces the branch's value.

```dunder
fn ticket_price(age: i32, base_price: i32) -> i32 {
    price := if age < 18 {
        discount := base_price / 2
        base_price - discount
    } else { base_price }
    return price + 5
}
```

Conditions have type `bool` and are tested in order. Only the selected branch
runs. An `if` in expression position requires a trailing `else`. All paths
reaching the end of the expression must produce values of the same type. A
`return` exits the entire function. Inside a loop, a branch may also exit the
iteration with `break` or `continue`. If all branches exit the expression, a
binding requires an explicit type, such as `x: i32 = ...`.

An owned final value is moved out before the branch's `defer` runs and its
locals are cleaned up. A branch may use local borrows and return borrowed views
(`&[]T`, `&str`). Outside a function's return position, the compiler rejects
explicit `&x`/`&mut x` references as the final value of an `if` branch
(`E4003`).

A qualified variant with a payload can be used as a function. For
`enum Width { Fixed(u16), Fill }`, `Width.Fixed` has the type
`fn(u16) -> Width`. Constructors take owned payloads with `move`.

For an enum, a `match` expression can select a value by variant and bind the
variant's payload (`v` or `mut v` when the value may be owned/mutated), or
discard unused values with the wildcard `_` (for example `.Err(_)`). Integer
patterns also support half-open (`0..10`) and inclusive (`0..=9`) ranges, and
`if .Some(x) := opt { ... }` / `while .Some(x) := iter.next() { ... }` provide
single-pattern conditional and loop bindings. Any enum also supports
`.discriminant() -> i32`.
[Enums and match](enums.md#control-flow-with-match) ·
[Match as an expression](enums.md#match-as-an-expression)

### Function values and callbacks

```dunder
fn double(value: i32) -> i32 {
    return value * 2
}

fn selected() -> fn(i32) -> i32 {
    return double
}

fn apply(transform: fn(i32) -> i32, value: i32) -> i32 {
    return transform(value)
}

fn main() -> i32 {
    transform := selected()
    explicit: fn(i32) -> i32 = double
    print(apply(transform, 21))
    print(explicit(21))
    print(selected()(21))
    return 0
}
```

A named function without `(...)` is a value. `:=` infers the full function
type. The type is written `fn(ParameterTypes) -> ReturnType`, without parameter
names; `fn(i32)` means `fn(i32) -> ()`.

Parameter and return types must match exactly when a function is stored,
passed, returned, or assigned. Function values are immutable by default;
`mut transform := double` allows reassigning to another function of the same
type. Functions can take and return other function values, even across multiple
levels. Calls evaluate the function first and then the arguments from left to
right. Built-in operations like `print` are not yet function values; write a
regular `fn` wrapper if needed. Function values do not have an equality
operator.

An anonymous function is written `fn(x: i32) -> i32 { x * 2 }`. Add a list in
square brackets to capture local values. Types can be inferred. A closure with
no captured values has the same function type `fn(...)` as a named function,
whereas a closure that captures values has the function type `Fn(...)` (with
variants `&Fn(...)`, `&mut FnMut(...)`, `FnMut(...)`, and `FnOnce(...)`) and
cannot be converted to a raw `fn(...)` pointer.

```dunder
fn plus(base: i32) -> Fn(i32) -> i32 {
    fn[base: i32](x: i32) -> i32 { x + base }
}

fn main() {
    ten := plus(10)
    print(ten(32))  // 42
}
```

The capture list is evaluated when the closure is created. `fn[x]` follows
ordinary ownership rules: copyable values are copied, while resource-owning
values are moved in. A regular capturing `Fn(...)` is move-only (`move_only`),
may not capture a non-`Clone` `@resource` by value (`E3099`), and supports
`.clone()` via a shared reference-counted environment. A raw `fn(...)` without
captures is `Copy`. `fn[mut x]` produces an `FnMut` (can capture `@resource`,
never `Clone`) that lets the body mutate its own captured value between calls.
`move fn[x]` produces an `FnOnce` (can capture `@resource`, never `Clone`) that
is consumed when called. Resources still owned by the environment are cleaned
up when the environment is dropped.

`fn[&x]` and `fn[&mut x]` borrow the original storage. The latter can mutate
the caller's value. Such a closure may be bound locally or passed to a
synchronous callback. The borrows remain active as long as the closure is used.
The compiler rejects attempts to return or store these closures in a container.
The `&Fn(...)` parameter type allows read calls; `&mut FnMut(...)` also allows
callbacks that write to their environment.
[Runnable examples](../tests/suites/test_closures.ddr)

### Multi-value returns

A function can return multiple values as a typed tuple. The return type
specifies the types and order. Bind the whole result or destructure it with a
name or `_` for each component.

```dunder
fn read_tag(offset: i64) -> (i64, string) {
    (offset + 4, "DATA")
}

fn main() {
    (next, tag) := read_tag(12)
    print(next)  // 16
    print(tag)   // DATA
    pair := read_tag(20)
    print(pair.0)  // 24
}
```

Components are accessed with zero-based fields such as `.0` and `.1`. A tuple
has at least two components, can be nested, and can be stored as an ordinary
value. In `pair := (42, "tag")`, the type `(i32, string)` is inferred from the
components. A return type, parameter type, or local type annotation also
provides the component types, for example for an empty array in
`pair: (i32, []string) = (42, [])`.

Every component must be storable. A tuple that owns a string, array, or resource
is moved when bound or destructured. The binding `(value, _) := read()`
immediately drops the owner of the skipped component.
`mut (value, status) := read()` makes both bindings mutable.

### Entry point and return values

`fn main()` runs at program startup and exits with code 0. With
`fn main() -> i32`, the return value is used as the process's exit code. For
example, `return 7` yields exit code 7, including through `dunder run`.
Executable builds (`dunder build` with default `kind = "bin"`, and `dunder run`)
require `fn main()` in the root file. Library builds (`dunder build --staticlib`
or `--dylib`, or `kind = "staticlib" | "dylib"` in `dunder.toml`) require no
`main` and instead export concrete `@export("...") extern "C" fn` or
`extern "system" fn` symbols.
`dunder check` can also check a library module without `main`. A regular
function without `->` returns `()`; it may use `return` without a value or
reach the end of its body. A function with a return type must return a value of
the matching type on all paths according to the rule above.

### Function attributes

- `@inline`, `@inline(always)`, and `@inline(never)` control inlining hints on
  functions and `impl` methods.
- `@no_alloc` statically enforces (`E5005`) that a function, method, or `impl`
  block performs no heap allocation: non-empty `[]T` literals, string `+`,
  escaping capturing closures, allocating intrinsics/methods, `region`,
  `task scope`, unverified indirect calls, unannotated `extern` calls, and
  calls to functions or `dispose` cleanups that transitively allocate are
  rejected at compile time. Non-allocating Dunder helpers are inferred
  automatically across the call graph, so `@no_alloc` acts as a boundary
  contract without requiring manual coloring of every helper (pre-reserved
  buffers with `.try_push(val)` are permitted, and non-allocating `@export`
  functions elide arena-register setup and unused host allocator imports).
- `@export("c_symbol")` exports a concrete `extern "C" fn` or
  `extern "system" fn` with C-ABI compatible parameters and return type for
  `--staticlib` and `--dylib` builds (requires `capability unsafe`).
- `@requires(...)` attaches module capability requirements, and `@thread_safe`
  certifies an `unsafe`/FFI function for `task scope` workers (see
  [FFI](ffi.md) and [Isolated tasks](tasks.md)).
- `@cfg(...)` conditionally includes or excludes items (functions, structs,
  enums, `impl` blocks, `const`, `static`, `import`) based on compile-time
  predicates (`os`, `target`, `arch`, `test`, combined with `not(...)`,
  `any(...)`, and `all(...)`).

`dunder run [file.ddr]` builds and runs the new binary. Build diagnostics go to
stderr and the program's stdout is preserved. A compilation error never launches
a previous binary from the same output path.

`if` and `while` require `bool`, never an integer. `else if`, `else`, `break`,
and `continue` are supported. Blocks create lexical scopes. `print` writes a
line with a number, `bool`, `rune`, `string`, `&str`, or a type implementing
`Display`. An enum, for example, can use `@derive(Display)`.
`assert(condition)` requires `bool` and terminates the process on `false`.

Simple statements are terminated by a newline or an optional semicolon. `}` may
terminate the last statement in a block. Parentheses allow multiline calls and
expressions; a line may continue after a binary operator. Comments are written
`// ...` or `/* ... */`. Source files are UTF-8 and identifiers may contain
letters such as `å`, `ä`, and `ö`, including in local bindings and parameters.
Keywords are in English.

## Modules and imports

Each file is a module. Names in the module are local to that file. Write a
top-level import using **dots, without quotes or a file extension**:

```dunder
import math
import geometry.vector as vector
import ..shared.config
import std.map
import std.Map
import std.json.Doc
import std.alloc.{ Id, Pool }
pub import .types.Point
```

`import sys` selects the built-in system library; see [sys](sys.md). It can be
aliased and deduplicated just like other modules. A local file of your own with
the same name is imported explicitly as `import .sys as local`.

The final segment can also refer to an exported capitalized type or constant in
the module instead of binding the entire module as an alias: `import std.Map`
(or `import std.Map as HashMap`), `import std.json.Doc`, `import std.alloc.Pool`,
grouped brace imports such as `import std.alloc.{ Id, Pool }`, and
`import .geometry.Point`. Such a direct import provides the same usage
without a module prefix, including method calls like `Map::new()`, and follows
the module's normal `pub` visibility and capability checking. Lowercase paths
continue to import the module. Prefix an import with `pub import` to re-export
the imported module or symbols to downstream callers.

With `pub type Step = state.Phase`, a module can export a named struct or enum
under a different name. The alias refers to the same type in signatures,
constructors, and patterns. Without `pub`, the alias is local.

The first import reads `math.ddr` next to the importing file. The second reads
`geometry/vector.ddr` relative to the same file. Lookup does not depend on the
process's working directory. Dot notation is translated to directories when the
file is read.

| Import | Where the module lives |
| --- | --- |
| `std.map` | The built-in standard library (`import std.Map` directly imports `Map`). |
| `std.json.Doc` | Directly imports the public type `Doc` from `std.json`. |
| `geometry.vector` | `geometry/vector.ddr` relative to the importing file. |
| `.sys` | `sys.ddr` in the same directory, even when the name exists in the standard library. |
| `..shared.config` | `shared/config.ddr` one directory up. |
| `...shared.config` | `shared/config.ddr` two directories up. |

A leading dot explicitly selects the local directory; each additional leading
dot moves one directory up. Absolute paths and file extensions in imports are
rejected. Without `as`, the alias comes from the last path segment;
`import geometry.vector` gets the alias `vector`. An alias must be a valid,
unreserved identifier. For example, `import foo-bar as foo` requires an
explicit alias because hyphens are not allowed in identifiers.

The module path is written continuously without spaces around dots. Put a space
before `as` or a trailing comment: `import std.map // lookup table`. Empty
segments inside the path, such as `std..map`, and a trailing dot are rejected.
Legacy imports with slashes or quotes are supported for compatibility; they are
still treated as file paths and are unnecessary for new imports.

In `math.ddr`, the public function `double` calls the private function `scale`.

```dunder
pub fn double(value: i32) -> i32 {
    scale(value, 2)
}

fn scale(value: i32, factor: i32) -> i32 {
    value * factor
}
```

In `main.ddr`, `math.double` is used as a function value.

```dunder
import math

fn main() {
    transform: fn(i32) -> i32 = math.double
    print(transform(21))
}
```

`fn` is private; `pub fn` exports a named function. The same file can call its
private functions. Other modules may only access its public functions through
their import alias. `struct`/`pub struct` and `enum`/`pub enum` follow the same
visibility rule; fields and variants inherit the type's visibility. Function
values and their structural types work identically across module boundaries and
within a single file.

A module import binds a module alias. With `import math`, the function is called
as `math.double`. A local binding such as `double := math.double` gives it a
shorter name. With `import std.math as _`, the module is loaded without binding
a name, allowing you to call e.g. `angle.sin()` on a floating-point number.
Aliases must not collide with another import alias or a top-level function in
the same file. Local values may shadow an alias; the shadowed name then no
longer provides access to the module in that scope. Plain `import` bindings are
private to the module; write `pub import` to re-export an import explicitly.

Modules may contain constants, functions, type declarations, and `impl` blocks.
Constant values are evaluated at compile time. Executable statements belong
inside functions. Types and signatures from the entire module graph are resolved
before function bodies. Circular imports are therefore allowed and may contain
mutual recursion. The canonical file path identifies a module: multiple aliases,
shared dependencies, and symbolic links load the same file once. The order of
files and functions is determined by the source import/declaration order.

The root file is the file passed to the command or specified by the manifest's
`root`. Only its `main` is the entry point; an imported `main` never substitutes
for a missing root `main`. Errors in imported files report their own file, line,
and column. A missing or unreadable dependency reports the import site.
`dunder check`, `build`, and `run` read the entire explicitly imported tree and
ignore other files in the directory. A fresh build re-reads dependencies. The
manifest can specify [local directories and Git sources](dependencies.md); Git
sources are locked to commits in `dunder.lock`. Unchanged project builds reuse
[build receipts](incremental.md).

The entire program is linked by Dunder's own backend. Modules are source
namespaces, not dynamic libraries. No GCC/LLVM, assembler, or linker process is
spawned during Dunder compilation.

## Structs and expressions as arguments

```dunder
pub struct Point {
    x: i32,
    y: i32,
}

fn length_squared(p: Point) -> i32 {
    p.x * p.x + p.y * p.y
}

fn main() {
    original := Point { x: 6 / 2, y: 2 + 2 }
    mut moved := original
    moved.x = moved.x + 1
    print(length_squared(Point { x: 3, y: 4 }))
    print(original.x)
}
```

Structs are nominal: separate declarations produce distinct types even with
identical fields. Imported types retain their identity across modules and in
callbacks. All fields must be specified exactly once; their order in the
expression is arbitrary, and field shorthand works for both plain bindings and
moves (`Holder { move items, count }`). Field expressions are evaluated in
source order. Each field may be a scalar type, a function value, a fixed/dynamic
array, a struct, an enum, or `Box<T>` (for recursive types). Shared and
exclusive borrows (`&T`, `&mut T`, `&Fn`, `&mut FnMut`) may also appear in
stack-scoped borrowing structs. Inline value cycles are rejected. Flat struct
composition uses `using` (`struct Body { using pos: Transform, vx: i32 }`),
promoting the embedded struct's fields and methods with automatic `&Body -> &Transform`
/ `&mut Body -> &mut Transform` coercion and zero vtables.

A struct with only copyable fields can be copied on binding and assignment.
Resource-owning structs are moved instead. Ordinary function parameters borrow
the struct for reading. Independent resource fields can be moved separately,
even in nested structs. A moved field in mutable storage can be reinitialized by
assignment; the whole struct can be used again once all fields are initialized.
`@resource` marks a unique external resource even when its fields are only
scalars. Such a struct and aggregates containing it are moved and cannot be
cloned. Write `@resource(dispose)` to specify an
[automatic closing method](memory.md#automatic-closing). Changes to `moved`
therefore do not affect `original`. Parameters are immutable; copy into a `mut`
binding to mutate fields. Structs can also be returned from functions. The
caller owns the result's storage, so returning a local leaves no pointer to
exited stack storage. This also works for callback returns, recursion, and
imported nominal types.

In `if`/`while` conditions and `for` headers, a direct struct literal needs
parentheses around it to distinguish it from the control-flow block. In ordinary
call arguments, declarations, and test cases, no extra parentheses are needed.

### `impl` blocks and methods

Associated functions and methods for a struct or enum can be split across
multiple `impl` blocks within the package that declares the type.

```dunder
pub opaque struct Counter {
    value: i32,
}

impl Counter {
    pub fn new(start: i32) -> Self {
        Self { value: start }
    }

    pub fn get(&self) -> i32 {
        self.value
    }

    pub fn inc(&mut self) {
        self.value = self.value + 1
    }

    pub fn into_value(self) -> i32 {
        self.value
    }
}
```

- A sibling module can use `import .model as m` and `impl m.Type { ... }`, or
  import `Type` directly. The module containing the methods must be part of the
  import graph. The package's root module can include it with
  `import .methods as _`, allowing users of the package to call the public
  methods as well.
- Visibility is specified per method with `pub fn`. A private method is
  accessible in the module where the method is declared. The fields of an
  `opaque struct` are private to the module where the type is declared. Any
  private cleanup method specified by the type via `@resource` must also be
  defined there. Two ordinary `impl` blocks for the same type may not declare
  the same method name.
- Inside an `impl` block, `Self` refers to the target type in type annotations,
  struct literals (`Self { ... }`), enum variants (`Self.Variant`), and
  associated calls (`Self::new(...)`).
- The first parameter may be `&self` (shared borrow), `&mut self` (mutable
  borrow), `self` or `move self` (value transfer; `mut self` / `move mut self`
  also allow mutating `self`), or explicit `self: &Self`, `self: &mut Self` /
  `self: Self`.
- Functions without `self` are called with `Type::name(...)` (or via a module
  alias `mod.Type::name(...)`) and can be taken as function values
  (`Type::name`). Methods with `self` are called with `val.name(...)` or with
  UFCS `Type::name(&val, ...)`.
- `@requires(...)` and `unsafe fn` are supported on individual methods in
  `impl`, while `@test` is reserved for module-level functions (both attached
  `@test { ... }` blocks and standalone `@test fn ...`).

A field access or method call may continue on the next line. Indent the line
with the dot further than the line where the statement began. Subsequent calls
in the same chain may share the same indentation.

```dunder
fn tag(a: u8, b: u8, c: u8, d: u8) -> u32 {
    u32(a).shl(24)
        .bit_or(u32(b).shl(16))
        .bit_or(u32(c).shl(8))
        .bit_or(u32(d))
}
```

A dot at the statement's original indentation can start a separate expression,
such as an enum variant like `.Ok(text)`. A semicolon always ends the
statement.

## Arrays, ranges, and iterators

```dunder
fn sum(values: [i32; 4]) -> i32 {
    mut result := 0
    for value in values { result = result + value }
    result
}

fn main() {
    mut values: [i32; 4] = [0; 4]
    for i in 0..len(values) { values[i] = i + 1 }
    snapshot := values.clone().iter()
    values[0] = 99
    for value in snapshot { print(value) }
    print(sum([1, 2, 3, 4]))
}
```

`[a, b, c]` constructs an array. `[value; N]` evaluates `value` once and repeats
the value. The length is given by an integer literal or a named integer
constant. The element type is a storable type such as a primitive value, a
struct, an enum, or another array. It is inferred or taken from the expected
array type. A fixed array may use at most 1,048,575 bytes. Empty array literals
require an explicit type.

When the context provides an array type, its element type is used for the
integer literals. Otherwise, the first typed numeric element can also type
earlier integer literals. `[0, u8(255), 1]` gets the type `[u8; 3]`. An array
of only integer literals gets `i32` if all fit, otherwise `i64`. The same rule
applies to `[value; N]` when `value` is an integer literal. Literals must fit
in the chosen type, and typed elements must have the same type.

Dynamic arrays `[]T` and fixed arrays `[T; N]` with move-only elements are
moved on binding and return. A fixed array `[T; N]` of `Copy` elements is
itself `Copy` and is automatically copied on binding and return (fixed arrays
are stored inline on the stack or in aggregates without heap allocation).
Ordinary parameters borrow for reading. `mut` is required to assign to an
element. Indices have type `i32`; negative indices and indices at or beyond the
length cause a runtime error. `len(values)` and `values.len` return the length
as `i32`. Fixed arrays of move-only elements can be returned by transferring
ownership in the same way as other resource-owning values. A local variable or
parameter may be named `len`. It shadows the standalone `len(a)` call in its
block. Member access like `a.len` is resolved by the receiver's type, so a
user-defined struct field can also be named `len`. `values.swap(i, j)` swaps two
elements without cloning and requires mutable storage. `values.remove(i)` moves
out and returns the element at index `i` in a mutable dynamic array. Subsequent
elements shift left while preserving order.

`middle := &values[start..end]` creates a borrowed `&[]T` without heap
allocation or retain (note the difference from `text[start..end]` on a string,
which creates a new owned `string`, whereas `&text[start..end]` yields a
borrowed `&str` view). An explicit annotation,
`middle: &[]i32 = &values[1..3]`, also works. The view uses the original's
address, and its `len` and `cap()` equal the range length. Fixed arrays and
already-borrowed views can be sliced in the same way. Bounds are evaluated once
from left to right; a range outside `0 <= start <= end <= values.len` exits
with status 103. The view is immutable and borrows the entire array until its
last read; `values[start..end]` without `&` or `&mut` is rejected for arrays — use
`(&values[start..end]).clone()` when an independent owned array is needed.

Mutable sub-slices are written `s := &mut values[start..end]` (type `&mut [T]`,
an exclusive non-`Copy` 2-word `(ptr, len)` fat slice). `&mut []T`, `&mut [T; N]`,
and `&mut` POD `region` slices coerce automatically to `&mut [T]`, `&mut [T]`
coerces to `&[]T`, and existing `&mut [T]` bindings auto-reborrow on calls.
`&mut [T]` supports indexing, `.len`, `.cap()`, `.swap(i, j)`, `.clone()`,
`.iter()`, `.as_ptr()`, `.as_mut_ptr()`, and bounds-checked
`.split_at_mut(mid) -> (&mut [T], &mut [T])` (splitting into two disjoint mutable
halves while locking the parent until both halves end, trapping `103` if
`mid < 0` or `mid > len`), while rejecting resizing methods like `.push()` (`E2003`).

For iteration, `for` borrows by default but locks only the field's own
ownership path (so `for x in record.left` allows mutating `record.right`), and
`for x in move values` marks each element binding as a fresh owned value for
e.g. `out.push(x)`.

`start..end` has type `range`, including `start` and excluding `end`;
`start..=end` includes both bounds. The bounds are `i32`, evaluated once, and
iteration proceeds upward. When the bounds are equal, `a..a` runs zero
iterations and `a..=a` runs one iteration. If `start` is greater than `end`,
zero iterations run. Ranges can be stored, passed, and returned as ordinary
values.

`for` supports ranges, arrays, `.iter()` values, maps, and sets
(`for (k, v) in &map`, `for v in &set`), as well as any type that implements
the built-in `Iterator` trait (see below). The loop variable is immutable and
local to the loop. `break` exits the innermost loop; `continue` advances to the
next element. Ordinary iteration borrows the collection for reading and rejects
mutating or moving the same collection during the loop.
`for value in move values` consumes the owner. `.enumerate()` yields a tuple
pattern: `for (i, x) in values.enumerate()`.

`for value in values.iter()` also borrows. A stored owning iterator is created
with `(move values).iter()` or from an explicit clone, as in the example above.
The iterator can be read-borrowed multiple times; binding it to a new owner
moves it. A custom type is made iterable with `impl Iterator for Type` and the
method `fn next(&mut self) -> Option<T>`; `for` loops then accept the value
directly (also with `&mut` borrows to pull multiple elements at a time).

## Tagged tests

```dunder
@test {
    (20) -> 4
    (10 + 5) -> 2 + 1
    mut x := 0
    for i in 0..4 { x = x + i }
    div_by_five(x + 14) == 4
}
fn div_by_five(x: i32) -> i32 {
    x / 5
}
```

`@test { ... }` applies to the immediately following function. Each
`(arg1, arg2, ...) -> expected` row calls that function and checks equality.
All arguments and the expected value are ordinary type-checked expressions.
Struct literals work directly:

```dunder
struct Point { x: i32, y: i32 }

@test {
    (Point { x: 3, y: 4 }) -> 25
    point := Point { x: 6 / 2, y: 2 + 2 }
    length_squared(point) == 25
}
fn length_squared(p: Point) -> i32 {
    p.x * p.x + p.y * p.y
}
```

The test block has its own scope and may use ordinary declarations, expressions,
calls, conditionals, and loops. A standalone `bool` expression becomes an
assertion; `assert(...)` also works. Unused numeric expressions are errors.
Expected table results must support equality (`==`, including types that
implement `Eq` such as `[]T`, tuples, `Result<T, E>`, and user-defined
structs/enums with `impl Eq`). The shorthand always calls the annotated
function, even if a local binding in the test block shadows its name.

Standalone tests are written `@test fn descriptive_name() { ... }`. Such a
test function must take no parameters and return `()`. It is included only in
test builds; the regular function after an attached test block is included in
both test builds and regular builds.

`dunder test [file.ddr]` collects tests across the entire explicitly imported
tree, once per canonical file (use `dunder test --all [dir]` to discover `@test`
files recursively). A missing `main` is allowed, and an existing `main` is not
executed. On POSIX hosts, test groups run across a persistent worker pool
(respawning workers on traps or timeouts; pass `--isolate` to force a separate
OS process per `@test`). The first failing assertion aborts that block;
subsequent tests still run. The runner prints each test's stdout before its
result in test order, even when the test passes. Stderr is forwarded directly.
On a failing assertion, stderr includes the source line and operand values.

The default timeout is five seconds per test, configurable with
`--timeout-ms 1000`. The runner terminates and waits for any process that
exceeds the limit. `-o directory` chooses the base directory for temporary test
binaries; each run gets its own subdirectory that is cleaned up afterward. The
exit status is 0 when all tests pass, otherwise 1. Finding zero tests is
reported explicitly.

`dunder check` type-checks both functions and tests in the selected root file
and in imported project modules. This covers standalone test functions and
table cases. The command runs neither the program nor the tests. A test root
may omit `main`.

Without a file argument, `dunder check`, `build`, and `run` select the
manifest's `root`. `dunder check --tests` and `dunder test` select `test_root`
when specified and `root` otherwise. For an explicit test file, use
`dunder check file.ddr`.

## UTF-8 strings and runes

A local view can borrow directly from a string constant with `LABEL.as_str()`.
The `hash()` method on `&str` uses the same UTF-8 bytes as an owned string.
`std.text.view.scalar_at(view, byte_index)` returns
`.Some((scalar, next_byte_index))` at the start of a scalar. At the end of the
string, out of bounds, or on a continuation byte, the result is `.None`.

```dunder
fn greet(name: string) -> string { "Hello, " + name + "!" }

fn main() {
    text := 'åäö 🌍'
    print(greet(text))
    assert(text.len == 11)
    assert(text.runes().len == 5)
    assert(text[7..11] == "🌍")
    for r in text.runes() { print(r) }
    for byte in text.bytes() { print(byte) }
}
```

Strings are always valid UTF-8 and their bytes are immutable.
`mut text := "a"; text = "b"` replaces the entire value; direct mutation of a
byte is forbidden. Strings can be passed and returned, including through
callbacks, and stored in arrays and struct fields. Bindings and returns move
ownership; an explicit `.clone()` shares the immutable text with a new owner.

`"..."` and `'...'` produce the same type `string`. Backticks produce the type
`rune`, for example `` `å` `` or `` `🌍` ``. Such a literal must contain exactly
one Unicode scalar. `rune` is a distinct type supporting comparisons (`==`,
`!=`, `<`, `<=`, `>`, `>=`), `print`, `.str()`, and explicit integer conversion
with `i32(r)`/`i64(r)` (though not arithmetic such as `+`/`-`/`*`/`/`/`%`).
`rune(number)` checks that the number is in 0–0x10FFFF and is not a surrogate.
No implicit conversion occurs between `rune`, integer, and `string`.

Escape sequences: `\\`, `\"`, `\'`, `` \` ``, `\n`, `\r`, `\t`, `\0`,
`\xHH`, `\uHHHH`, and `\u{H...}` with one to six hex digits. Byte escapes are
validated together: `"\xC3\xA5"` is `"å"`, whereas `"\xFF"` is a compile error.
Surrogates and values above the Unicode range are rejected. NUL is allowed in
string data; length determines the end, and no null termination is used.

Raw strings are written `r"..."`, `r'...'`, `r#"..."#` (with at most 64 `#`), as
well as multiline `"""..."""` and `r#"""..."""#` (and `f"""..."""` with
interpolation). Multiline literals apply automatic dedent based on the closing
line's indentation; unescaped newlines are allowed in multiline and raw
literals. In addition, compile-time embedding is available via
`@embed_file("relative/path")` (`string`, UTF-8 validated) and
`@embed_bytes("relative/path")` (`[]u8` / `[u8; N]`), strictly restricted to
files inside the package root and tracked by the incremental build cache. The
path is resolved relative to the directory containing the library's
`dunder.toml`, even when the library is built as a dependency and the
manifest's `root` lies in a subdirectory.

`f"Hello {name}, {count + 1}!"` and `f'Hello {name}!'` interpolate expressions
from left to right (as well as on `&str` views, with width/alignment such as
`f"{v:>8}"`). Holes without a format code use `.str()`. Expressions borrow
their operands; formatting a string does not move its owner. `{{` and `}}`
produce literal braces. Plain string literals do not interpolate. Errors in
expressions point to their original source positions.

| Operation | Meaning |
| --- | --- |
| `text.len`, `len(text)` | Number of bytes, `i32`, constant time (works on both `string` and `&str`; `.len` is a field, not a method). |
| `text.as_ptr()`, `view.as_ptr()` | Raw pointer `*const u8` to the UTF-8 byte buffer (on `string` and `&str`). |
| `text[i]`, `view[i]` | One byte as `u8` (consistent with `b'a'` literals). |
| `text[start..end]` | New owned `string` from half-open byte bounds (unlike arrays, which require `&arr[start..end]` for a borrowed `&[]T` or `(&arr[start..end]).clone()` for a copy). Both bounds must be UTF-8 boundaries. |
| `&text[start..end]`, `text.as_str()` | Borrowed UTF-8 string view of type `&str`, without allocating a new string or retain (`view.as_bytes()` returns `&[]u8`). |
| `text.runes()[i]` | One `rune` after decoding from the start; linear time. |
| `text.runes().len` | Number of code points; linear time (`len(text.runes())` also works). |
| `for r in text.runes()` | Decodes code points in one linear pass (on both `string` and `&str`). |
| `for byte in text.bytes()` | Iterates `u8` bytes in one linear pass (on both `string` and `&str`). |
| `a + b` | Builds a new string from two owned `string` values (not on `&str`; use `.clone()` when needed). |
| `a == b`, `a != b` | Compares contents (also between `string` and `&str`), including any NUL bytes. |
| `<`, `<=`, `>`, `>=` | Lexicographical order by UTF-8 bytes (works between `string` and `&str`), without locale-specific collation. |
| `value.str()` | String from an integer, float, `bool`, or `rune`; on `&str`, both `.str()` and `.to_string()` create an owned `string`. |

`.bytes()` and `.runes()` return independent arrays of type `[]u8` and `[]rune`
respectively. Direct iteration can stream from a retained string snapshot or an
`&str` view without an intermediate array. If the original binding is assigned a
new string, the conversion or iteration retains its old values. `for` directly
over a `string` or `&str` is rejected: choose `.bytes()` or `.runes()`
explicitly. `break` and `continue` work for both. Stored array iterators own
their collection; create them with `(move values).iter()` or
`values.clone().iter()`. Index ranges are written directly inside the brackets
(`text[start..end]`); a stored or returned `range` value is not accepted as an
index. A named string view, such as `utf8 := &text[1..7]` for `"xå🌍y"`,
points directly into the original with type `&str` and supports zero-allocating
helpers in [`std.text.view`](standard.md#modules). Both bounds must be UTF-8
boundaries even when the view is empty. Range errors exit with 103 before the
UTF-8 check, which exits with 106. `.clone()` on `&str` yields an owned
`string`, while `utf8.as_bytes()` yields the corresponding `&[]u8` byte view.

A `rune` is a Unicode code point, not a grapheme cluster. For example, `"é"` has
one rune and `"e\u{301}"` has two; the strings compare unequal. Grapheme cluster
iteration (UAX #29) and Unicode lowercase are available in
[`std.text`](standard.md#modules) (`std.text.graphemes` and
`std.text.lower_unicode`), whereas normalization, full case folding, and general
Unicode classification are not yet supported.

Literals reside in the program image. Dynamic strings share a memory pool with
arrays and are freed when the last owner disappears. Concatenation, slicing, and
integer or rune conversions create new strings. Temporaries retain their values
across later side effects in the same expression. `.bytes()` and `.runes()` keep
their original elements if the source string is replaced during iteration.

Invalid indices and ranges exit with status 103. String operators exit with 105
on allocation failure and 106 for a slice in the middle of a UTF-8 sequence or
an invalid `rune(number)`. [Memory contract and runnable tests](memory.md).

## Raw types, capabilities, and C layout

`i8`, `i16`, `i32`, `i64`, `isize`, `u8`, `u16`, `u32`, `u64`, `usize`, as well
as typed raw pointers (`*const T`, `*mut T`) and opaque `extern type`
declarations, can be used in variables, fields, and collections. `@repr(align(N))`
(power-of-two `N`, including on generic structs) raises type alignment, `@repr(C)`
on `struct` and `union` (as well as the modifiers `packed`, `packed(N)`,
`align(N)`, and `simd` for register-resident 128-bit vectors) specifies C field
layout, and `@repr(<integer>) enum` declares open C-ABI enums. Compile-time
layout queries `size_of(T)`, `align_of(T)`, `offset_of(T, field)`, and
`needs_drop(T) -> bool` fold in `const`, `@no_alloc`, and generic contexts.
Static C and UTF-16 string literals are written `c"..."`
(`&ffi.CStr`) and `w"..."` (`&ffi.WStr`). A module with `capability unsafe` can
use `unsafe fn` (also in `trait` and `impl Trait for Type`), `unsafe { ... }`,
`unsafe impl Sendable` / `unsafe impl Sync`,
`addr_of(&place)` / `addr_of(&mut place)`, `bytes_view(&owner, base, length)`,
`slice_view(&owner, base, length) -> &[]T`,
`slice_view_mut(&mut owner, base, length) -> &mut [T]`,
`@link(...) extern "<abi>" { ... }` (including `"C"` and `"system"` calling
conventions, variadic `...` parameters, and `static`/`static mut` data symbols),
`@export("name")` C-ABI entry points, module-level `static mut`, as well as
top-level callbacks with `extern "<abi>" fn` and `Option<extern "<abi>" fn(...)>`.
`capability filesystem`, `network`, `process`, and `stdio` govern access to
delegable OS handles (all `sys.fd_*` as well as `sys.net_read`,
`sys.net_write`, `sys.net_poll`, `sys.net_set_nonblocking`,
`sys.net_set_nodelay`, `sys.net_shutdown_write`, and `sys.net_close` in
`std.sys` are `unsafe fn`). `@resource(dispose)` supports the cleanup method
`fn dispose(&self)` or `fn dispose(&mut self)`; destructuring a
`@resource(dispose)` struct is rejected in safe code and allowed only inside
`unsafe { ... }` in the declaring module (suppressing `dispose()` while dropping
ignored `_` non-`Copy` fields and enforcing use-after-move `E4001`). A
`pub opaque struct` exposes the type while letting the defining module own
construction and field access — in `std.alloc`, `OwnedBuf<A>`, `Bump<A>`,
`FixedBufAllocator`, `Arena<A>`, `FrozenArena<A>`, `Capped<A>`, `Block`, and
`Layout` are sealed as `pub opaque struct` with safe read methods (`.len()`,
`.cap()`, `.size()`, `.align()`, `.used()`, `.remaining()`). [Language contract and examples](ffi.md)
