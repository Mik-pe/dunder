# Generics in Dunder's type system

A generic declaration describes a family of functions or types. An instance is
determined by **which declaration** is used and **which types** fill its
parameter slots. The same rule applies to user declarations and the standard
library's `Map`, `Set`, and `Result`. At call sites, the compiler can infer type
arguments from the arguments or the expected result type.
[Syntax and examples](syntax.md#generic-declarations)

## What makes two instances equal?

`Box<(i32, bool,)>` and `Box<(i32, bool)>` are the same type if both names refer
to the same `Box`. Two modules can simultaneously declare their own `Box<T>`
with identical fields. Those declarations produce distinct types, even if both
are instantiated with `i32`.

The module loader binds import aliases, local names, and type parameters in
their lexical scope. Therefore `Map < limit` is a comparison when `Map` is a
local variable. In a type annotation, `Map<i32, string>` is looked up as a type.
Source text passed directly to the compiler uses the same binding.
[Name binding](../selfhost/driver/modules.ddr)

The regular type parser represents, for example, `Box<[]T>` as an application
of the bound declaration to an array of a type parameter. When the argument for
`T` becomes known, the array gets its normal type ID. The compiler's instance
table uses the declaration's ID and the ordered sequence of the arguments' type
IDs. For function types, the identity includes calling convention, parameter
modes, and the return borrow's source parameter, among other things.
[Parser](../selfhost/frontend/parser.ddr) · [HIR type table](../selfhost/hir/hir_types.ddr) · [HIR monomorphization](../selfhost/hir/hir_mono.ddr)

## When is the code checked?

| Stage | What the compiler does |
| --- | --- |
| At declaration | Binds names, type parameters, and generic applications in the defining module. The regular type checker inspects closed bodies and independent parts of open bodies. An unknown free function name or `true + 1` can therefore reject an unused template. |
| When a type is used | Reserves the type's identity, checks its declared requirements, and determines fields, variant types, and method signatures. Thereafter, the type's usual rules for layout, borrowing, and cleanup apply. |
| When a function or method is used | Checks the entire concrete body with its actual types. A reference to a function value also counts as a use. Errors in a concrete body point to the definition and show which uses requested the instance. |

A type constraint belongs to all instances of the type. Dunder uses pragmatic,
demand-driven specialization combined with explicit contracts for public APIs
via named traits (`where T: Trait1 + Trait2` or `<T: Trait1 + Trait2>`) as well
as built-in structural traits (`Sendable`, `Sync`, `Storable`, `Clone`, `Copy`).
For example, `Map<K, V>` requires `K: Hash + Storable` and `V: Storable`, and
conditionally declares `impl Sendable for Map<K, V> where K: Sendable, V: Sendable {}`
and `impl Sync for Map<K, V> where K: Sync, V: Sync {}`. Conditional trait
implementations (`impl Trait for Box<T> where T: Trait`), including
implementations for compound types (`impl Eq for []T where T: Eq`,
`impl Ord for (A, B) where A: Ord, B: Ord`) and the standard library's
`impl Encode for []T`, are solved to a fixed point during declaration checking
and activated only when the conditions are satisfied, so for example
`Map<string, MyResource>` continues to work in single-threaded code without
becoming `Sendable`. Trait methods with a default body are synthesized per
active `impl` when the method is not overridden, and generic types in trait
signatures can contain `Self` (for example `Result<Self, string>`). Compound
trait instances are materialized on demand from the types in generic arguments,
comparison operators, and method calls. For a method that reads `self.value.len`,
the field type at the method's use site determines whether the operation is
valid. Therefore, another method on `Box<i32>` can be used even though `i32`
lacks `len`. An explicit constraint on a function or an `impl` block is also
checked when the function or a method in the block is selected. For public APIs,
shared requirements are placed on the declaration. A requirement needed by only
one operation belongs on that method's signature or a conditional `impl` block.
For example, `Map.get` requires the value to be cloneable, whereas
`Map.with_value` can borrow even a unique resource. The entire function body is
still checked during specialization.

A callback parameter such as `&Fn(&T, &T) -> Ordering` participates in type
inference even when the argument borrows local values. For a `[]i32`, both
`array.sort_by(&mut xs, cmp)` and `array.sort_by<i32>(&mut xs, cmp)` can use
the same borrowed comparison function.
[Collection contracts](standard.md#generic-collections) · [Traits](../tests/suites/test_traits.ddr) · [Runnable example](../tests/fixtures/generics/main.ddr)

The standard library's generic declarations and preloaded traits (`Ordering`,
`Eq`, `Ord`, `Hash`, `Display`, `Default`) as well as their implementations for
primitives, `Option<T>`, `Result<T, E>`, and compound types are embedded from
the Dunder source. The `?` operator uses the identity of the exported `Result`
to find its success and error types. A user-declared enum can have variants `Ok`
and `Err` with normal enum semantics.
[Option](../runtime/prelude/option.ddr) · [Result](../runtime/prelude/result.ddr) · [Combinators](../runtime/prelude/combinators.ddr) · [Compound](../runtime/prelude/compound.ddr) · [Traits prelude](../runtime/prelude/traits.ddr) · [Embedding](../selfhost/embed.ddr)

## From instance to executable code

The coordinator reserves each new instance before following its dependencies.
Recursion with the same key reuses the instance. A call with new type arguments
adds an instance to the work queue. Method bodies are pulled in when type
checking selects them. The bound source and its source positions are reused
between discovery rounds. Afterward, workers receive a frozen declaration
image. Instances receive regular machine code and normal cleanup rules on
native targets and Wasm.
[HIR monomorphization](../selfhost/hir/hir_mono.ddr) · [HIR lowering](../selfhost/hir/hir_lower.ddr) · [HIR resolution & expressions](../selfhost/hir/hir_resolve.ddr) · [`hir_expr.ddr`](../selfhost/hir/hir_expr.ddr) · [`hir_builtins.ddr`](../selfhost/hir/hir_builtins.ddr) · [`hir_subst.ddr`](../selfhost/hir/hir_subst.ddr)

The compiler distinguishes between recursion with the same arguments and a
recursive declaration that receives new arguments at each step. A chain of 70
different declarations and a cycle rotating 67 type arguments are accepted. Upon
repeated growth such as `grow<T>` to `grow<[]T>`, specialization aborts with a
diagnostic (`E3099`, when type nesting depth exceeds 32).

The generics suite builds for four of the targets (`arm64-macos`, `arm64-linux`,
`x86_64-linux`, `wasm32`) and runs the program on the host and in Wasm. For all
three native targets, it compares images from serial and parallel builds byte
for byte, and on the host target it also compares cold and warm `--incremental`
builds as well as modified template bodies.
[Generics tests](../tests/suites/test_generics.ddr) · [Function cache](incremental.md)
