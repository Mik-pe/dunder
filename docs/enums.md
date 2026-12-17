# Enums and match

Dunder has both named integer values and data-carrying variants. Plain enums
are closed, nominal types (while `@repr(<integer>) enum` declares open C-ABI
enums): two declarations are distinct types even if their variants happen to
have the same names. `enum` is private; `pub enum` exports the type and its
variants. Imports remain suffix-free.

## Named values

```dunder
enum FileKind {
    Other = 0,
    File = 1,
    Directory = 2,
}

fn main() {
    kind := FileKind.File
    expected: FileKind = .File
    assert(kind == expected)
    assert(i32(kind) == 1)
}
```

Omitted values start at zero and increment from the previous value. Explicit
values are signed `i32` integer literals, including negative values. Empty
enums, duplicate names, duplicate numbers, and values outside `i32` are
rejected. No implicit conversion to integer is performed. `i32(kind)` and
`i64(kind)` read the numeric value (and `.discriminant() -> i32` works on any
enum, including data-carrying enums, returning its variant discriminant);
`FileKind(number)` takes an `i32` and
checks that the value exists in the declaration. An unknown value exits the
process with status 108.

A plain enum without data is stored as four bytes and passed directly by value
in registers across function calls, function pointers, and `task` boundaries. An
open `@repr(<integer>) enum` uses the specified integer width and requires a
wildcard `_` in `match`. It supports `==` and `!=` against the same type and can
be a struct field or an element in a fixed or dynamic array. Integer arithmetic
and ordering comparisons require an explicit conversion.

## Variants with data

```dunder
struct Point { x: f64, y: f64 }
enum Command {
    Stop,
    Print(string),
    Move(Point),
    Pair(i32, i32),
}

@test {
    (.Pair(20, 22)) -> 42
    (.Print("Dunder")) -> 6
    (.Stop) -> 0
}
fn evaluate(command: Command) -> i32 {
    match command {
        .Stop => 0,
        .Print(text) => text.len,
        .Move(point) => i32(point.x + point.y),
        .Pair(x, y) => x + y,
    }
}

fn main() {
    command := Command.Pair(20, 22)
    print(evaluate(command))
}
```

Constructors are written `Command.Pair(20, 22)`. The shorthand `.Pair(20, 22)`
works when the type is clear from an annotation, parameter, return type, or
comparison. `value := .Pair(20, 22)`, on the other hand, lacks type context and
is rejected. Variants without data can be written with or without empty
parentheses. Imported constructors are written, for example,
`sys.IoError.Other(2)`.

Payloads can contain scalar types, function values, structs, fixed arrays,
dynamic arrays, and other enums. Directly recursive values such as
`enum Node { Next(Node) }` have no finite size and are rejected. A tree can
instead use typed values with index handles into a separate buffer or arena.
Enums do not introduce a new allocator or ownership/borrowing model.

## Control flow with match

`match` evaluates its argument once and tests the arms from top to bottom. A
pattern can be followed by `if` and a condition of type `bool`. The condition is
evaluated once when the whole pattern matches and can use the arm's payload
bindings. On `true`, the arm runs. On `false`, matching continues with the next
arm. A variant that contains another enum can be matched at both levels in the
same pattern.

```dunder
import sys

fn describe(result: Result<string, sys.IoError>) -> string {
    match result {
        .Ok(text) if text.len > 0 => text.clone(),
        .Ok(_) => "empty file",
        .Err(.NotFound) => "file not found",
        .Err(.Other(code)) => f"system error {code}",
        .Err(err) => err.message(),
    }
}

fn main() {
    assert(describe(.Ok("hello")) == "hello")
    assert(describe(.Ok("")) == "empty file")
    assert(describe(.Err(.NotFound)) == "file not found")
    assert(describe(.Err(.Other(123))) == "system error 123")
}
```

In `.Err(.Other(code))`, the payload type `sys.IoError` determines what `.Other`
means. The name `code` binds an immutable `i32` in the arm. `.Err(err)` binds
the full error value for the remaining errors. `.Err(_)` covers the same cases
and discards the payload. Nested patterns such as `.Err(.Other(code)) if code > 0`,
variants without a payload, and `_` can also have conditions. A bare `_` without
a condition covers all remaining cases and must appear last. Multiple patterns can also be combined with `|` in the same arm, for example
`.Stop | .Reset => 0`; integer patterns support half-open (`0..10`) and
inclusive (`0..=9`) ranges; in payload lists, `..` covers all remaining
payloads (at most one `..` per pattern).

For matching a single variant cleanly without a full `match`, use pattern
bindings in `if` and `while` conditions:

```dunder
if .Some(value) := maybe_value {
    print(value)
}

while .Some(item) := iter.next() {
    process(item)
}
```

The compiler requires the unconditional arms together to cover all possible
combinations of variants. This also applies when a condition is `if true`. If a
variant has two enum payloads, the combinations of their values must also be
covered (nested pattern exhaustiveness is checked up to depth 6). Arms may
overlap as long as the later arm can still match a new case. Moving `.Err(err)`
before `.Err(.NotFound)` makes the specific arm unreachable, and the build is
rejected.

A payload can be bound to a name (`v` or `mut v`) or skipped with `_` regardless
of type. To continue the pattern with a variant, the payload itself must have
an enum type. The compiler checks variant names and payload pattern counts at
every level.

When matching on a local owned variable or an owned struct field (`match value`,
`match s.field`), pattern bindings borrow by default when the arm only reads
them. If an arm moves out an owned payload (e.g., `failure = e`, `owned := v`,
or `list.push(move v)`), ownership is transferred out of the matched value along
that arm in the same way as a field move; non-moving arms leave the value live.
`match move value` and matching a fresh owned expression, by contrast, move
ownership directly into the arms after any guard condition succeeds, and also
allow `mut` pattern bindings such as `.Ok(mut x)` directly. See the boundaries
between field moves, pattern bindings, and borrowed sources in
[Memory and ownership](memory.md#fields-elements-and-restrictions). Commas
separate the arms.

As a statement, `match` can have blocks with multiple statements. A trailing
`match` can supply the function's return value via the final expression of its
arms. Explicit `return` also works. `break` and `continue` refer to an enclosing
loop.

### Match as an expression

```dunder
enum Delivery { Pickup, Ship(i32) }

fn total_price(price: i32, delivery: Delivery) -> i32 {
    shipping := match delivery {
        .Pickup => 0,
        .Ship(fee) => {
            packaging := 5
            fee + packaging
        },
    }
    price + shipping
}

fn main() {
    assert(total_price(100, .Ship(29)) == 134)
}
```

After `=>`, you can write an expression or a block with local bindings and
statements. The block's final expression without a semicolon supplies the value.
Arms that reach the end of the match must produce the same type. An arm that
exits the function with `return` or jumps with `break` or `continue` does not
need a final value. The type can come from an annotation or a function
parameter. When an enum is expected, the shorthand `.Variant` also works at the
end of a block. With `:=`, the compiler infers the type from the first arm that
produces a value.

## Typed errors with Result

`Result<T, E>` is a generic enum in the language's prelude with variants
`.Ok(T)` and `.Err(E)`. Use `.Ok` or `.Err` without parentheses when that
variant's type is `()`. Write `Result<i32, string>.Ok(42)` to choose the type
without an expected context. Each pair of concrete type arguments gets its own
static type.

```dunder
fn parse_port(text: string) -> Result<i32, string> {
    if text == "443" { return .Ok(443) }
    .Err("invalid port")
}

fn label(text: string) -> Result<string, string> {
    port := parse_port(text)?
    .Ok("port " + port.str())
}
```

The postfix operator `?` evaluates its `Result` expression once. On `.Ok`, it
yields the variant's value. On `.Err`, it returns the error from the enclosing
function through its normal return cleanup, automatically converting the error
when an `impl From<SourceErr> for TargetErr` is in scope (otherwise the error
types must match). The function's success type can be chosen independently.

`Result` follows the same ownership rules as other enums. When a `Result`
contains a resource, `?` moves out the selected variant. In a plain `match res`
on an owned local or an owned field, an arm can also move out `.Ok(v)` or
`.Err(e)` directly without `match move` (leaving `res` consumed after that arm),
while `.Ok` or `.Err` without parentheses is used when the payload type is `()`.
Methods on the value are called with parentheses: `.is_ok()`, `.is_err()`,
`.unwrap()`, `.expect(msg)`, `.unwrap_err()`, `.unwrap_or(...)`,
`.unwrap_or_else(...)`, `.ok()`, `.err()`, and `.unwrap_or_default()` (the last
requires `T: Default`). Corresponding methods exist on the prelude's
`Option<T>` (`Some`/`None`): `.is_some()`, `.is_none()`, `.unwrap()`,
`.expect(msg)`, `.unwrap_or(...)`, `.unwrap_or_else(...)`,
`.unwrap_or_default()`, and `.ok_or(err)`.

`map`, `and_then`, `map_err`, `ok_or_else`, and `unwrap_or_else` borrow the
callback as `&mut FnMut`. They accept named functions and closures that capture
owned or borrowed values. A selected call happens once, before the method
returns. Other variants skip the callback. A callback that receives the
variant's contents takes ownership of it via a `move` parameter.
[Runnable example with automatic resource closing](../tests/fixtures/results.ddr)

## Storage and dispatch

An enum with data contains a tag and space for the largest variant's payload
directly inside the value. All data enums — both `Copy` and
resource-owning, regardless of size — are stored inline as flat tagged unions
(without heap allocation and without static singletons for fieldless variants;
only `Option<extern "..." fn(...)>` uses null-pointer optimization). Tagging
itself requires no extra heap object or vtables. Payloads follow their types'
ownership rules. Moving transfers existing storage. An explicit `.clone()`
clones owned array children into independent buffers; immutable string text can
be shared with reference counting. Function values in payloads can be named
functions or closures.

`match` compiles to tag comparisons and direct branches. Resource-owning structs,
arrays, and resource-owning data enums are moved on binding, assignment, and
return, whereas copyable `Copy` enums are copied as ordinary values. Ordinary
parameters borrow for reading, where borrows of compound values pass the address
directly. The caller owns the result's storage, including with callbacks and
recursion. The memory layout is not yet a stable external ABI.

The model is close to the combination of
[Zig's tagged unions](https://ziglang.org/documentation/master/#Tagged-union)
and [Odin's explicit enum values and contextual shorthands](https://odin-lang.org/docs/overview/#enumerations).
Arena allocation and dispatch choice are separate concerns: closed variants with
statically checked `match` need no dynamic method table.

## Verification and current limits

```sh
dunder run tests/suites/test_results.ddr -- "$(command -v dunder)"
dunder run tests/suites/test_aggregate_arrays.ddr -- "$(command -v dunder)"
dunder run tests/suites/test_diagnostics.ddr -- "$(command -v dunder)"
```

`tests/suites/test_results.ddr` tests both enum forms, nested `Ok`/`Err`
results, the `?` operator, and error diagnostics. Native integration tests cover
type errors, module identity, private types, custom tag values, arrays/struct
fields, mixed payloads, function values, callbacks, recursive returns, stack
arguments, and real file I/O.

Fixed and dynamic arrays can contain enums with payloads. An element can in turn
own an array, a struct, or another enum. Ownership and cloning follow the
payload's type. [Runnable example](../tests/fixtures/aggregate_arrays/enums.ddr)

Overly deep recursive layout calculation is rejected. Alternative patterns are
written `.A | .B`. Equality, hashing, and printing for structs and data enums
are derived with `@derive(Eq)`, `@derive(Hash)`, and `@derive(Display)` (and
with `std.json` also `@derive(Encode, Decode)`), while `@derive(Default)`
applies to structs (enums implement `Default` manually); without derivation,
`match` is used to select a payload or text representation. [sys](sys.md) uses
concrete `Result<...>` and `IoError`. `Option<T>` (`Some`/`None`) is in the
prelude.
