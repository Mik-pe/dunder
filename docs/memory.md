# Memory and ownership

Dunder frees strings, array buffers, and composite values at runtime.
The compiler inserts cleanup at assignment, block exit, return, `break`,
and `continue`. The generated code and memory pool are bundled with every
program on ARM64/macOS, ARM64/iOS (device and simulator), ARM64/Linux,
ARM64/Android, x86-64/Linux, x86-64/Windows, ESP32, and Wasm32 (`wasm32` and
`wasm32-wasi`).


In a program built with `-g`, standard error reports source file, line, column,
and operation on integer overflow (status 101) and out-of-bounds array or view
indexing (status 103). The location refers to the operator or the opening
square bracket, even when the error occurs in an imported module.

## Owners, borrows, and cloning

A binding is immutable without `mut`. Mutability specifies which modifications
are allowed; ownership specifies who must free the value.

| Usage | Rule |
| --- | --- |
| `b := a`, assignment, return, and construction | Moves resource-owning values to the recipient. |
| Regular function parameter | Borrows strings and aggregates for reading during the call. |
| `r := &place` | Names an immutable read borrow. Reads in a loop can repeat. A read in `defer` keeps the borrow alive until block exit. |
| `&mut value` | Exclusive write borrow of mutable storage, locally or at a call. |
| `move` parameter and `consume(move value)` | The function takes over ownership. |
| `value.clone()` | Explicitly creates an additional owner. |
| Regular `for value in values` | Read borrow of the collection during the loop. |

The move rule applies to `string`, dynamic arrays (`[]T`), iterators,
`&mut T`, capturing closures (`Fn`, `FnMut`, `FnOnce`), as well as fixed arrays `[T; N]`, structs, and enums containing
values with move semantics (including `Map`, `Set`, and `@resource`). Numbers, booleans, runes, pointers, pure
function pointers (`fn(...)`), shared views (`&T`, `&str`, `&[]T`), fieldless enums, and `Copy` values (nested structs,
tuples, data enums, and fixed arrays `[T; N]` whose elements are `Copy`) are instead copied on assignment and return.
`&str` and `&[]T` are first-class 2-word `Copy` values `(ptr, len)` (16 bytes on 64-bit native targets, 8 bytes on `wasm32`) passed and returned directly in registers without stack descriptors.
A regular `Fn(...)` may not capture a non-cloneable `@resource` by value (`E3099`;
use `move fn[...]` for `FnOnce` or `fn[mut ...]` for `FnMut` instead),
implements `Clone` via environment reference counting, and may not escape its
scope as an owned struct field when it contains borrowed captures (`E3001`). Calling
`FnMut` requires a `mut` binding or `&mut` access. `FnMut` and `FnOnce` are
never `Clone`. `Copy` structs, tuples, data enums, and fixed arrays `[T; N]`
of POD elements are stored as flat inline values on the stack (without heap allocation
or reference counting), and borrows (`&T`/`&mut T`) pass the buffer pointer directly
(`T*`) in the same way as for `@repr(C)`. The same flat POD values are also stored
unboxed and contiguously in the buffer for `[]T`, `[T; N]`, `Map`, and `Set`
without separate element allocations. The type's ownership determines the copy and
move rules.

### Unique external resources

`@resource` on a struct indicates that the value owns a unique external resource,
even when its representation consists only of integers or pointers. The value and
aggregates containing it are moved; `.clone()` and replication of such a
resource are rejected. Regular parameters still borrow for reading.
The annotation is distinct from `opaque`, which controls access to the representation.

```dunder
@resource
struct Handle { id: i32 }

fn forward(move handle: Handle) -> Handle { handle }

fn main() {
    original := Handle { id: 42 }
    next := forward(move original)
    print(next.id)
}
```

The standard library's `TcpListener`, `TcpStream`, `StreamSet`, `UdpSocket`, `File`,
`sqlite.Database`, channels (`Sender`/`Receiver`), `Child`,
`ChildSet`, `ChildStdin`, `ChildStdout`, `ChildStderr`, `FileReader`,
`FileWriter`, and the allocator containers `Bump`, `FixedBufAllocator`, `OwnedBuf`,
`Arena`, and `FrozenArena` are such resources. The allocator and buffer types in
`std.alloc` (`OwnedBuf<A>`, `Bump<A>`, `FixedBufAllocator`, `Arena<A>`,
`FrozenArena<A>`, `Capped<A>`, `Block`, `Layout`, `StrSpan`, `ArenaRef<T>`,
`ArenaSlice<T>`, `SliceMut<T>`, `Pool<T>`, and `SecondaryMap<T, U>`) are sealed as
`pub opaque struct` so that safe code cannot forge internal pointers, lengths, or
capacities (read access goes through safe methods such as `.len()`, `.cap()`,
`.size()`, `.align()`, `.used()`, and `.remaining()`).
Raw OS file descriptor calls in `std.sys` (`sys.net_read`, `sys.net_write`,
`sys.net_close`, `sys.net_poll`, and `sys.fd_*`) are `unsafe fn`; safe code
instead uses owned `@resource` handles in `std.net` and `std.fs`.
Handles such as `TcpListener`, `TcpStream`, `UdpSocket`, `File`, and `sqlite.Database`
implement `unsafe impl Sendable` with strict `move` transfer across threads
(no cloning; the sender's ownership slot is zeroed), while thread-safe handles
and containers such as `Sender<T>`, `Receiver<T>`, `Arc<T>`, `Published<T>`,
`Mutex<T>`, `RwLock<T>`, `Condvar`, `Barrier`, `WaitGroup`, `Semaphore`,
`CancelToken`, `AtomicI64`, `AtomicU32`, `AtomicBool`, inline `Atomic*Cell`,
`alloc.FrozenArena<A>`, `fs.Mmap`, and `net.Waker` also declare `unsafe impl Sync`.
`task scope` workspaces can also own `@resource(dispose)` fields that are closed on
the owner's thread when the scope exits. File and runtime capabilities that only
contain a path can, by contrast, be explicitly cloned.
Local resources in a worker follow the scope's granted capabilities and effect rules.
Transfer across an isolated task boundary requires `Sendable` values; frozen snapshots
in `std.sync.Published<T>` and `task scope (shared ...)` require `T: Sendable + Sync`
(see [Isolated tasks](tasks.md)). Resource types use Dunder's standard struct layout
and are stored as owned values.

### Automatic closing

With `@resource(dispose)`, the compiler calls the private instance method
`fn dispose(&self)` or `fn dispose(&mut self)` when the last owned value is
dropped. The method must be safe and return `()`. It runs synchronously before
the struct's fields are freed and can therefore block if the closing operation
blocks. The same rule applies at block exit, `return` (including returning an error value via `?`),
`break`, `continue`, value replacement, and when the owner resides in an aggregate.
Mutable `dispose(&mut self)` allows resources such as `FileReader`, `Bump`, and
`OwnedBuf` to also share an explicit `.close()` or `.release()` (while
`Arena` exposes `.release_all()`, `try_freeze()`, and `freeze()`, and
`FrozenArena` exposes `.thaw()` alongside `dispose(&mut self)`) and leave the
value empty without double freeing.

**Destructuring, `dropck`, and panic contract:**
- **Destructuring and partial move:** both partial field move (`r.field`) and
  full struct destructuring (`Res { ... } := move r`) of a `@resource(dispose)` struct
  are **forbidden in safe code everywhere** because `dispose()` would otherwise be skipped.
  Destructuring is allowed only inside `unsafe { ... }` in the declaring module
  (for example `OwnedBuf::into_allocator` and `Arena::freeze` in `std.alloc`, where
  the module itself guarantees the cleanup contract).
- **Drop-check (`dropck`):** if a `@resource(dispose)` type (directly or transitively)
  stores borrows, the compiler's `Drop` point keeps those origins alive until
  cleanup so that `dispose(&self)` can never read an already modified or freed
  owner. Regular structs, enums, and views without `dispose` are `may_dangle` — their
  implicit cleanup does not keep origins alive past their last use.
- **Panic and trap contract (abort-only):** `panic()`, `assert()`, and runtime traps
  (integer overflow `101`, integer division/remainder by zero `102`, out-of-bounds index `103`,
  failed `assert` `104`, `panic()`/string allocation `105`,
  `unreachable`/invalid UTF-8 `106`, floating-point trap `107`, unknown closed enum `108`,
  capacity/memory limit `109`, use-after-free / sentinel `-1` `110`,
  invalid callback `111`, task/descriptor trap `112`) abort the process immediately
  without stack unwinding — neither `defer` nor `dispose` runs on a panic.
  Recoverable errors are expressed with `Result<T, E>` and `?`, which always unwind
  in strict LIFO order (`task scope` awaiting before outer `defer` and `dispose`).

Moving the whole resource transfers closing responsibility. Use `replace` to
take over an owned field and leave a valid value for the closing method.
A separate explicit `close(&mut self)` can report the operation's
result. Have it mark the resource closed when responsibility leaves, and have
`dispose` check that marker. `TcpListener`, `TcpStream`,
`StreamSet`, and `UdpSocket` use a negative file descriptor as the marker.
`@resource` without a method name gives unique ownership with explicit closing.

```dunder
fn total(values: []i32) -> i32 {
    mut sum := 0
    for value in values { sum += value }
    sum
}

fn retain(move values: []i32) -> []i32 { values }

fn main() {
    mut values: []i32 = [1, 2, 3]
    values.reserve(32)
    _ := values.try_reserve(64) // fallible alternative with ReserveStatus
    print(total(values))
    print(total(values))
    independent := values.clone()
    saved := retain(move values)
    print(total(saved))
    print(total(independent))
}
```

Use after move produces a compile error. A `mut` local can be given a new
value after a move. After branches, the value must exist on every path that reaches
the use; a loop must restore values needed on the next iteration.
A borrowed resource value may not be moved into an owned binding, return, or container.
Choose a `move` parameter when the function should retain the input, or clone when
there should be two independent owners. Read borrows can be named locally according to the rules
below. Functions can also return read and write borrows from a parameter.

Moving a dynamic array preserves its buffer and capacity. `.clone()` produces an
independent buffer and clones owned children recursively; the clone's spare capacity
does not need to match the original's. Strings are immutable: their explicit
clones share UTF-8 data via reference counting. Cloning a string therefore
needs no character copy. Literals reside in the program image.

Assignment evaluates the new value before dropping the old one. Each owned
resource is freed once when its owner leaves scope. `pop` takes over the
removed element. `clear` drops the elements and keeps the capacity.

Elements may be structs, enums with payload, or other fixed and
dynamic arrays. These values use the same cloning and cleanup rules
inside a collection as outside it. Finite recursive values, for example
`Node { children: []Node }`, can be cloned. If any reachable child is a
`@resource`, cloning and repeated array literals are rejected statically.
`for element in values` and `for element in &values` borrow owned elements
(including `string` elements) directly without refcount retains or clones;
`for element in move values` moves them (and requires an owned array rather than
a borrowed slice, `E4001`). References and scratch views may not be stored as array elements.
Arrays of unmanaged `@repr(C)` structs and of POD values (copyable
structs, tuples, data enums, and fixed arrays `[T; N]`) store elements
unboxed and contiguously in the same buffer without separate per-element
heap allocations during `push`, `pop`, `remove`, `swap`, `replace`,
`clone`, slicing (`&values[a..b]`), `for` loops, or storage in `Map` and `Set`.
Fixed POD arrays `[T; N]` are also stored entirely on the stack even as standalone values and literals,
and copying or passing parameters such as `[f64; 2]` or `[f32; 4]` performs zero heap allocations.

Valid dynamic arrays hold up to `1 GiB / sizeof(T)` elements (or
`268,435,456` for zero-sized elements), regardless of the memory pool size.
The runtime checks the requested count before growing an allocation and caps
doubled capacity at this limit. When a valid existing capacity is sufficient,
it also proves that the count fits. Negative or excessive counts hit
the capacity trap, code 109 (or return `.Err`/error status from fallible
`try_reserve` with `ReserveStatus`).

Direct iteration with `for byte in text.bytes()` or
`for scalar in text.runes()` can stream from a retained string snapshot
without creating the conversion's intermediate buffer. The source is evaluated once;
replacing the string during the loop does not alter the remaining values.
A stored conversion is still an independent array. Hidden
intermediate buffers' allocation and resource usage are implementation details;
explicit capacity checks and errors for indices or UTF-8 are preserved.

Temporary resource owners are transferred directly to the recipient. Write `move value`
when an already stored value is passed to an owning function parameter.
A new owner created by a call or literal can be passed directly.
Optimization flags do not change the rules for borrowing, moving, or freeing.

The same rule applies to the private implementation storage of non-addressable
expression temporaries. The compiler may keep their values in registers;
resource failures for stack storage that is never created are not guaranteed.
This does not permit removing addressable source objects, explicit
allocations, or call arguments. Their valid addresses,
evaluation order, and explicit checks are
preserved. Raw machine code's stack accesses receive no such guarantee from their
instruction pattern. Unknown stack traffic, SP observations, and calls require
their own proofs before their physical stack behavior may be changed.

In `text + change(&mut text)`, the left-hand side retains the string that was read before
the function call. The same evaluation order applies to arguments, indices, and
slice bounds. A return preserves its result while the function cleans up its
locals. A fatal runtime error terminates the process or aborts the Wasm call.

### Local read borrows and range views

`r := &owner.field` and `r := &values[index]` create local references with an inferred or explicit type (`r: &i32 = &values[0]`), and `mut r: &T` can be rebound locally (`r = &other`), immediately releasing the previous origin upon full overwrite.
Borrow checking operates as non-lexical lifetime analysis (**CFG-NLL / Polonius-like** origin propagation over the control-flow graph without token scanning):
- A borrow ends immediately after its last reachable use in the control-flow graph. Mutually exclusive `if`/`else` branches (for example `if c { v.push(3) } else { print(r) }`) and colliding field or parameter names (`Foo { r: 1 }`) cause no false conflicts.
- Reads in loops preserve the borrow along back edges, and reads in `defer` keep both owners and borrows alive along **every** exit path (`return`, `?`, `break`, `continue`, and normal block exit).
- **Invariance behind `&mut`:** origins included in `T` behind `&mut T` or `&mut FnMut` are bidirectionally invariant (`O_a <-> O_b`). This prevents a short-lived local borrow from being written into a longer-lived owner through a mutable reference. Local rebinding (`mut r: &T` and `&mut` rebinding of local records within the same function) is allowed, while overwriting stored borrow fields through a `&mut` function parameter (e.g. `fn set(dst: &mut Holder, val: &i32)`) is rejected.
- **Two-phase borrows (`TwoPhaseMut`):** used strictly for implicit `&mut self` method receivers (e.g. `v.push(v.len)`). During argument evaluation, shared reads of the receiver are permitted, whereas writes, moves, `&mut`, and a second two-phase borrow (`v.push(v.pop())`) are rejected; at the call point, the borrow is activated to full `Mut` and re-checked against active borrows (so `v.push_ref(&v[0])` is rejected).
- **Reborrows and evaluation order:** compound expressions — call arguments, binary operators (including `&str ==`/`!=`), slice bounds, struct literals, and `replace` — are evaluated strictly left-to-right with live borrows in temporaries. Reborrows through a `&mut` alias (`&*r`, `&mut *r`, `&r[0]`) are linked to the underlying owner so that conflicting mutations via the alias are caught uniformly.

```dunder
fn main() {
    mut values: []i32 = [7, 20, 22, 9]
    {
        first := &values[1]
        middle: &[]i32 = &values[1..3]
        assert(first == 20 && middle.len == 2 && middle[1] == 22)
        independent := middle.clone()
        assert(independent[0] == 20)
    }
    values[1] = 21
    text := "xé🌍y"
    utf8: &str = &text[1..7]
    assert(utf8.len == 6 && utf8 == "é🌍" && utf8[0] == 195)
}
```

`&values[start..end]` has type `&[]T` for the array's element type. It works
for fixed and dynamic arrays and for subranges of an existing view.
`&text[start..end]` and `text.as_str()` produce a scope-bound borrowed UTF-8 string view
of type `&str` without lifetime annotations and without a new string allocation (with
`.as_bytes()` to inspect the corresponding `&[]u8`).
Both bounds are evaluated once in source order. The range must satisfy
`0 <= start <= end <= len`, otherwise runtime status is 103. Text additionally requires
UTF-8 boundaries, even for an empty range; a violation gives 106 after
the range bounds have been checked.

The view points to the original's elements, creates no heap buffer, and retains
no owner via reference counting. `len` and `cap()` for `&[]T` return the view's
length, while `&str.len` gives the number of UTF-8 bytes. Neither writing through the view,
resizing, nor `&mut str` is allowed. An explicit `.clone()` (or `.str()`/`.to_string()`)
on a `&str` creates an owned `string`, while `.clone()` on `&[]T` produces `[]T`. The view's lifetime is instead protected by the borrow.

An active borrow of a struct field permits modification and moving of independent
sibling fields. Moving, `replace`, writing, or a write borrow that overlaps
the borrowed place is rejected, including modifying the entire root. A borrow of
an array element or subrange conservatively locks the entire array.
Reborrows follow the original owner, even across multiple local aliases.

Temporary expressions may be borrowed during a call, for example `read(&f())` or
`sum(&[1, 2])`. The owner is then kept alive through argument evaluation and
the call. `r := &f()` and `r := &[1, 2]` are rejected: a local reference does not
extend a temporary's lifetime. The same rule applies to the result of a call
that returns a borrow from the temporary.

New local borrows may not be passed to a function that can expose their
storage as raw pointers, nor through indirect calls. Explicit `unsafe`
can observe the address directly, for example with `addr(&view[0])` in an
identity check; the raw pointer then follows the `unsafe` contract.

### Borrows in structs and enums

Shared and exclusive borrows may appear in struct fields and enum payloads, including via nested types (such as `Option<&mut T>`, `Result<&str, E>`, and user-defined markers).
A function returning such a value specifies the source with `from` when there are multiple possible source parameters.
Local values — even from `if` and `match` expressions producing views or borrowing structs/enums (for example `r := if c { &a[0..2] } else { &b[0..2] }` or `opt := if c { .Some(&a) } else { .Some(&b) }`) — may borrow from multiple owners; each owner remains borrowed until the last reachable use. On return, all origins must derive from the declared `from` source. Fieldless enum variants such as `.None` and `.Err` have no owner (and `Option<extern "..." fn(...)>` uses null-pointer optimization). Pattern matching and destructuring preserve the link to the original storage.

A value containing borrows may be bound locally and passed and returned between functions.
Array elements, owned `Fn` struct fields (`E3001`), escaping closures, and task boundaries require standalone values.
Because `&str` and `&[]T` are 2-word `Copy` values `(ptr, len)` without a local stack-frame descriptor, `Option<&str>`, `Result<&str, E>`, tuples, and structs storing slice views can also be returned directly when the underlying owner is specified with `from`.

### Fields, elements, and restrictions

An owned managed field may be moved out of a local or a fresh return value
without a data copy. Independent fields, including nested ones, may be moved separately. After a
field move, sibling fields may still be read and modified; reading, borrowing, or
moving the entire parent requires all of its fields to be initialized. Assigning
to a mutable field reinitializes that field's subtree; assigning to
the whole binding reinitializes everything. Branches and loop edges track the same
field places, and on conditional partial field moves or self-assignment
(`b.r = b.r`) on regular structs with `@resource(dispose)` fields, the
compiler elaborates per-field `FieldDropFlag` drops so that remaining fields are freed
exactly once at cleanup.
Moving out of a borrow is rejected.
Array elements may be moved out of a dynamic array with `pop` or
`remove(index)`. `remove` transfers ownership to the return value and shifts
subsequent elements left within the same buffer. Remaining elements
keep their order and their owners. `.clone()` creates an explicit copy
of an element or an inline field in C layout.
`values.swap(i, j)` swaps elements in place without cloning or reference counting.
`swap(&mut a, &mut b)` swaps two initialized owners of the same type, even behind mutable parameters. The places must be distinct and both index expressions are evaluated before the swap.

`replace(&mut place, replacement)` installs a new value and returns
the previous owner. The destination must be initialized and mutable and may
be a local, a field, an array element, or storage behind a `&mut` parameter.
An already stored resource-owning replacement value requires `move value`; a fresh
expression or an explicit clone can be passed directly. The destination and its
indices are evaluated once before the replacement expression. The latter may not
move or mutate the destination's root. Both operands are fully evaluated
before the swap itself, and no call observes an uninitialized gap.

For managed values, existing buffers, addresses, and capacities are transferred.
Inline C storage and fixed POD array borrows instead require an independent
byte copy of the return value. Scratch storage is not supported by `replace`.
There is no general `take` with an implicit default value: a replacement
must be an explicitly chosen valid value, even for `@resource`.

Regular `for` and `match` borrow. An active borrow under `for x in record.field`
or `match record.enum_field` locks only the borrowed field's path, so
independent sibling fields can still be modified or grown with `.push(...)`.
`for value in move values` and `match move value` transfer the owner directly.
The loop binding in `for value in move values` (as well as when iterating over an owned
temporary array, `for value in make_values()`) and a fresh field projection
from a temporary expression (`make_pair().left`) are recognized as fresh owned
values at `push`, `replace`, and owning parameters without needing an extra
`move`; stored locals and fields on named owners still require
`move value` (or `.clone()` for cloneable values).
`for value in values.iter()` also borrows; a stored owning iterator is created
from `(move values).iter()` or `values.clone().iter()`.

`match &mut pages[i]` borrows the variant's payload exclusively. In an arm such as
`.Ready(n) => { n.value += 1 }`, the record in the original array is modified.
A shared pattern can return a string view from a field when the receiver owns
the field and the return contract specifies `from self`.

A lookup with return type `Option<&mut i32> from self` can return
`.Some(&mut self.values[i])` or `.None`. The value inside `.Some` keeps
the owner exclusively borrowed until its last use. Match the result
directly or use `match move` for a named result; in `.Some(m) => { m.clear() }`,
`*m` is reborrowed for method calls and `&mut m` without moving `m`.
In a `match` arm with a guard, the match subject is held under a shared `Shared` borrow
throughout the guard, so the guard may neither mutate nor move out bindings (`if take(move v)` is rejected);
only after the guard succeeds do normal move rules apply in the arm body.

Even regular `match value` (or `match s.field`) over a named local or
an owned struct field allows an arm to move out an owned or `@resource` payload
through its pattern binding (for example `failure = e` in `.Err(e)`, `taken := c`,
or `out.push(move c)` in `.Ok(c)`), in the same way as a partial field move:
- The move itself consumes the corresponding ownership path from the matched root
  along that arm, while arms that only read or diverge (`return`,
  `break`, `continue`) leave the subject untouched.
- Boundary with field moves and borrowed sources: a move out of `match` requires an owned,
  unindexed subject (not a parameter/reference `fn f(r: Result<...>)`,
  `match &r`, `match arr[i]`, or fields inside a `@resource(dispose)` struct
  with automatic closing).
- `.Ok(mut x)` creates a mutable binding and requires `match move ...` or a
  fresh owned expression (otherwise `match move` or a local copy/`clone` is suggested for
  cloneable types). Non-cloneable `@resource` types never suggest `.clone()`
  in any ownership or borrow diagnostics.
Owners required by an active `defer` must be initialized and unlocked for moving
along every path that reaches the `defer` block — including early `return`, `?`, `break`, and `continue`.

Array repetition such as `[text; 4]` is an explicit replication: the initializer
is evaluated and consumed once, even if the count is zero. Write
`[text.clone(); 4]` when the existing string owner should remain.

## Returned read borrows

```dunder
fn window(data: &[]u8, start: i32, end: i32) -> &[]u8 {
    &data[start..end]
}
```

`window` can return part of the caller's buffer. A function with
multiple shared parameters specifies the source with `from name` after the return type.
All return paths must be derivable to the same parameter. A field,
an array element, a local alias to the parameter, or a forwarded
call can all satisfy that requirement. Local owners, raw pointers, and
`move` parameters provide no such lifetime.

If the caller binds the result to a local, the borrow remains active until
the reference's last reachable use in the control-flow graph, with the same rules for loops and
`defer` as for direct read borrows. That protects the entire
place passed as the source argument. A caller passing `&record.bytes` can
therefore still modify an independent field in `record`. An array slice
shares element storage with the original and is returned as a 2-word `Copy` value `(ptr, len)` in registers without a local stack descriptor. In
`unsafe`, `addr_of(&view[i])` observes the address of the original element and
`addr_of(&view)` observes the address of the view's own local cell. An explicit `.clone()` gives an owned copy.

A method that updates its collection can return a shared view with
`fn refresh(&mut self) -> &[]i32 from self`. The caller may read the view
and may modify the collection again after the view's last use.

A function can also return an exclusive borrow from a mutable parameter,
for example `fn first(a: &mut []i32) -> &mut i32 from a { &mut a[0] }` or
`fn left_half(xs: &mut [i32]) -> &mut [i32] from xs { (lo, _) := xs.split_at_mut(xs.len / 2); lo }`.
`&mut [T]` is a non-`Copy` exclusive 2-word `(ptr, len)` mutable slice created
with `&mut values[start..end]` (or coerced from `&mut []T`, `&mut [T; N]`, or
POD `region` slices, and auto-reborrowed on calls); `.split_at_mut(mid)` splits
an array or `&mut [T]` into two disjoint mutable halves `(&mut [T], &mut [T])`
(trapping `103` on OOB) while locking the parent until both halves end.
The caller can bind the result locally and write through it. Overlapping
access must wait until the borrow ends. The return contract applies to regular Dunder calls. C calls,
task results, and references stored in structs or arrays require their own
lifetime rules and are not included. For low-level containers storing raw pointers
(for example `OwnedBuf::as_bytes`, `Arena::bytes`, and `FrozenArena::bytes` in
`std.alloc`), `unsafe bytes_view(&owner, base, length)`,
`unsafe slice_view(&owner, base, length) -> &[]T`, and
`unsafe slice_view_mut(&mut owner, base, length) -> &mut [T]` create borrowed
views bound to `&owner` / `&mut owner`: the compiler keeps the source borrowed
as long as the view is used; see [FFI and raw memory](ffi.md).

## Pool and costs

On ARM64 (macOS/Linux/iOS/Android) and x86-64 (Linux/Windows), each thread uses
a lock-free thread-local `ThreadArena` (held in callee-saved register `X21` on
ARM64 and `R15` on x86-64) with exact `pow2 + 16B` size classes
(`(16 << idx) + 16`, so power-of-2 payloads fit without slab waste), a global
cross-thread freelist reclamation pool (`global_freelist[0..14]`), and a
`ThreadArena` recycling pool reused across `task scope` workers, `std.thread`
threads, and `extern "C" fn` callbacks (`__dunder_rt_arena_release` drains
local freelists and returns warm arenas on exit, keeping cross-thread
alloc/free RSS bounded):

- **ARM64**: 15 small/medium size classes (`0..14`, payloads `16 B` to
  `256 KiB`, plus 16-byte header) carved from `4 MiB` `mmap` slabs (with
  `64 KiB` reserved for out-of-memory); payloads `> 256 KiB` use direct
  16 KiB-aligned `mmap`/`munmap`.
- **x86-64/Linux and x86-64/Windows**: 12 small/medium size classes (`0..11`,
  payloads `16 B` to `32 KiB`, plus 16-byte header) backed by per-thread
  free-lists and slabs (`mmap` on Linux — `64 KiB` initial slab, `4 MiB` on
  refill with `64 KiB` reserved; `VirtualAlloc` on Windows); larger payloads
  `> 32 KiB` use direct OS page allocations and frees.
- **Over-aligned storage (`align > 16`, e.g. `@repr(align(32/64/128))` / `CachePadded<T>`)**:
  honored uniformly across stack locals (dynamic frame alignment), `[]T`
  dynamic arrays, `Box<T>`, and `region` scratch slices across native targets.
- **Wasm32**: a compact first-fit free list combined with the `$hp` bump
  pointer and 8-byte headers on top of `memory.grow`.

With `--runtime-profile`, the counters are saved in a static 128-byte `.bss` block
without any extra heap region at startup.

String and object layouts are backend-internal. Static string literals have
reference count `0`; dynamic strings (and owned `Fn` `ClosureEnv` headers) have
`rc > 0` updated atomically on native targets (`ldxr`/`stxr` and `ldaxr`/`stlxr`
on ARM64, `lock xadd` on x86-64) with a sound non-atomic `rc == 1` fast-path
drop (plain TSO load on x86-64, `ldar` acquire load on ARM64) that skips the
atomic RMW when dropping a uniquely owned string or closure, plus zero-retain
moves when unwrapping owned `Option<string>`/`Result<string, E>` values. The
sentinel `rc == -1` traps with status `110` on use-after-free/double-free.
Strings can share data without cycles because their contents contain no references
to other objects.

Dynamic concatenation and slicing allow at most `1 GiB - 1` bytes
(`1,073,741,823` UTF-8 bytes) on the native targets (status `105` when exceeded),
while Wasm32 is governed by linear memory and the `i32` allocation limit (`memory.grow`).
An invalid UTF-8 boundary or Unicode code point gives `106`. An invalid array capacity
or insufficient space for an array gives `109`. Wasm aborts the current
execution with a trap. For explicit block allocation without hidden traps,
[`std.alloc`](standard.md#general-purpose-allocation) provides `RawAllocator` (`Global`,
`System`, `Capped<A>`, `Tracking<A>`, `Bump<A>` with `mark()`/`rewind()`,
`@no_alloc FixedBufAllocator`), `OwnedBuf<A>`, `Arena<A>`/`FrozenArena<A>`
(`Sendable + Sync`, `thaw()`, `StrSpan`, `ArenaRef<T>`, `ArenaSlice<T>`),
SoA-backed generational `Pool<T>`/`Id<T>`, and `SecondaryMap<T, U>`, while
[`std.sparse`](standard.md#data-oriented-containers), `std.deque`, and
`std.intern` provide paged `SparseSet<T>`, `BitSet`, `Deque<T>`/`RingBuf<T>`,
and `StringInterner`/`Sym`.

## Data-oriented layout and handles

Dunder's ownership model is built around **data-oriented design**: there are no
vtables, no `dyn Trait` fat-pointer objects, and no OOP inheritance hierarchies.
Instead of cyclic reference graphs or heap-boxed base-class pointers, programs
model relationships with flat contiguous arrays and typed handles:

- **Unboxed POD storage and flat composition**: `Copy` structs, tuples, data
  enums, `[T; N]`, and `using` flat struct composition store inline in `[]T`,
  `Map`, `Set`, `std.alloc.Pool<T>`, `SecondaryMap<T, U>`, `std.sparse.SparseSet<T>`,
  and `std.deque.{Deque, RingBuf}` with zero per-element heap allocation; when a
  recursive type needs heap indirection, use explicit `Box<T>`.
- **Generational, sparse, and interned handles**: `std.alloc.Pool<T>` stores live
  values in a contiguous `[]T` column alongside `ids()` indexed through
  generation-checked `Id<T>` handles (preventing ABA reuse bugs while keeping
  `values()` and `values_mut()` contiguous for linear and `std.simd` scans),
  supports disjoint mutable access via `with_pair_mut` and in-place filtering via
  `retain`/`retain_mut`, and pairs with `SecondaryMap<T, U>` for auxiliary
  per-entity columns. `std.sparse.SparseSet<T>` maps integer entity IDs through
  2-level 4096-entry sparse pages to densely packed `ids()` / `values()` arrays
  with O(1) swap-remove, `with_pair_mut`, and `retain`, `std.sparse.BitSet` packs
  dense boolean masks into `[]u64` words with `ones()`, `next_set`/`prev_set`,
  and hardware `count_ones`, and `std.intern.StringInterner` interns UTF-8
  strings into 4-byte `Sym` handles.
- **Arena and scratch lifetimes**: `Arena<A>` / `Sendable + Sync` `FrozenArena<A>`
  return stable value `Span`, `StrSpan` (`.str() -> &str from self`),
  `ArenaRef<T>`, and `ArenaSlice<T>` handles backed by chunked buffers (with
  `try_freeze()`/`thaw()`), `Bump<A>` and `@no_alloc FixedBufAllocator` support
  O(1) `mark()`/`rewind()`, and lexical `region` blocks provide O(1) rewindable
  scratch storage for per-frame or per-pass work.
- **Explicit dispatch**: combine tagged `enum`s, statically monomorphized
  generics, borrowing structs, and plain `fn(...)` function values to keep
  layouts flat and borrow-checkable without hidden indirection.

## Verification

```sh
dunder_bin="$(./tools/bootstrap.sh)"
"$dunder_bin" run tests/suites/test_runtime_contracts.ddr -- "$dunder_bin"
"$dunder_bin" run tests/suites/test_array_moves.ddr -- "$dunder_bin"
"$dunder_bin" run tests/suites/test_resource_moves.ddr -- "$dunder_bin"
"$dunder_bin" run tests/suites/test_resource_ownership.ddr -- "$dunder_bin"
"$dunder_bin" run tests/suites/test_stdlib_ownership.ddr -- "$dunder_bin"
"$dunder_bin" run tests/suites/test_local_borrows.ddr -- "$dunder_bin"
"$dunder_bin" run tests/suites/test_returned_borrows.ddr -- "$dunder_bin"
"$dunder_bin" run tests/suites/test_io.ddr -- "$dunder_bin"
"$dunder_bin" run tests/suites/test_alloc.ddr -- "$dunder_bin"
```

The borrow suite cross-builds the three native targets and runs the host target's program.
`--runner TARGET=COMMAND` can be repeated for local target environments, for example
`--runner 'arm64-linux=/path/to/local-runner arm64'`. The command receives
the target binary's absolute path as its final argument. The suite checks addresses,
allocation and retain counts, lifetime errors, ranges, and UTF-8; it does not perform
benchmarks.

The contract and ownership suites are written in Dunder
(`tests/suites/test_runtime_contracts.ddr`, etc.) with Node for the Wasm tests. The memory tests keep
array copies, nested enum values, and string returns alive, among other things, while
other values are replaced or freed. On the host target, results and
peak RSS are checked for the memory-bounded cases. [Dunder programs](../tests/contracts/). For Wasm, Node runs separate tests for
memory operations and arrays, among other things. [Wasm target](targets.md#webassembly)

For integers, floating-point bits, UTF-8, and collections, there are
[runnable reference cases](../tests/fixtures/runtime_contracts/). The failure tests
check the exit status and exact output before the error. With `--case string_returns`,
a single case is run. When running with an emulator, `--runner` can specify
the program that launches the target binary. The RSS limit applies when the target binary is run directly.

## Lexical scratch regions

A lexical scratch arena is created with either `region name { ... }` (dynamically
growing) or `region name(byte_count) { ... }` (fixed byte budget). Each region owns
an isolated chain of scratch chunks (separate from the general heap) managed by
the target-independent SSA region runtime (`RegionEnter` / `RegionExit`):

- **`region name { ... }` (uncapped)**: grows automatically by chaining additional
  scratch chunks as needed, freeing every chunk on block exit, `return`, `break`,
  or `continue`.
- **`region name(byte_count) { ... }` (capped)**: evaluates `byte_count` (`i32`)
  once on entry and enforces it as a strict byte budget. Negative `byte_count`,
  negative allocation count, count×stride overflow (`> 1 GiB`), or exceeding the
  remaining byte budget traps with status `109`.
- **General-heap isolation**: normal heap values allocated or cloned inside a
  `region` (for example `values.clone()` or strings) live on the general heap and
  are unaffected when the region exits.
- **Nested regions & `@no_alloc`**: nested regions track each handle independently
  (`outer.alloc(...)` inside an inner region charges `outer`'s budget and lifetime).
  Because scratch regions allocate backing chunks from the runtime allocator,
  `region` blocks are rejected inside `@no_alloc` functions (`E5005`).

```dunder
struct Node { left: i32, right: i32, weight: i64 }

fn frame()->i64 {
    region scratch(4096) {
        mut nodes: []Node = scratch.alloc(32)
        nodes[3].weight = 12
        return nodes[3].weight
    }
}
```

A view has a fixed length. It allows indexing and `len`, and its elements
can be borrowed during a function call. Elements can be scalars or POD/aligned
structs (`!needs_drop(T)`), including nested value structs and fixed arrays;
drop-requiring types (`string`, `[]T`, `@resource(dispose)`) are rejected (`E3099`).
A copy of a node is a regular value. An entire view of scalars or POD structs
can be shared with functions taking `&[]T` or `&mut [T]` (`&nodes[0..32]` /
`&mut nodes[0..32]`), while resizable `&mut []T` is rejected (`E4005`).
The compiler rejects escaping the view (`E4003`/`E4005`) or exposing its raw
address outside `unsafe`, while out-of-bounds indexing gives status `103` and
capacity overflow, negative count, or allocation failure gives `109`.


The self-host compiler supports marker allocation for scalars and POD/aligned
structs (`!needs_drop(T)`), honoring `@repr(align(N))` alignment in region
allocations. Both read (`&[]T`) and exclusive mutable (`&mut [T]`) sub-slices
of scalar and POD region arrays borrow the region's storage directly. The
self-host compiler tracks borrows through function calls, reborrows, and
function pointers, and rejects borrows escaping the region (`E4003`/`E4005`).
A copy of a single element (as well as `.clone()` on an entire scratch view,
which creates an owned `[]T`) becomes a regular independent value, while direct
binding or return of the scratch view itself is rejected.
An inner region can shadow an outer one. The region's name and its direct
declarations belong to the same scope. See `tests/contracts/region_borrows.ddr`
and the invalid examples under `tests/fixtures/region_errors/`.


### Packed byte buffers

`[]u8` uses one byte per element. `std.bytes.append_utf8` and
`std.bytes.decode` operate on packed buffers. CSV parsing, SHA-256,
and the self-host compiler's code image and signature use the same representation.
`sys.write_u8` and `sys.decode_u8` take `&[]u8`. `&[]i32` buffers
are converted between representations with `std.bytes.from_i32` and
`std.bytes.to_i32`.

### Machine-width buffers

On native 64-bit targets, `std.alloc.layout_array<T>(count)` takes a count of
type `usize`. `System` can reserve a larger region than the memory pool's
block limit. A test with 536,870,913 `u32` values reserves 2,147,483,652 bytes,
writes the first and last element, and reads back the last.
The system allocator reserves virtual address space. The test touches only
the pages at either end.

`alloc.with_bytes(block, read)` borrows the entire block to a function
with parameter `&alloc.ByteView` and returns the function's result.
The call is `unsafe`. The caller is responsible for ensuring the block's memory is
initialized, readable, and stable throughout the call. `view.len()` and
the index in `view.get(index)` have type `usize`. At the end or beyond,
`get` returns `.None`. The view and borrows from it may only
be used during the call.

`view.window(first, end)` borrows the range as `&[]u8` without
copying data. The bounds must satisfy `first <= end && end <= view.len()`.
The number of bytes in the window must fit in `i32`. An empty window at the end
is valid, and local indices start at zero even when `first` is above
2 GiB.

`usize` is suitable for element counts and C's `size_t`. A backward loop with
unsigned indices can start at the exclusive end bound, test
`end > first`, and decrement before reading. A signed pointer-width difference
can also represent position -1 before the first element. On the native
64-bit targets, it can be expressed with `i64`. Such a C binding needs
`i32` on wasm32 to correspond to `ptrdiff_t`.

On wasm32, `Layout` checks both multiplication and padding against
2,147,483,647 bytes. For example, 536,870,911 `u32` values fit within
the layout limit. The next element yields `AllocError.InvalidLayout`.
Converting from `usize` to `i32` checks that the value fits.
An approved layout does not guarantee that the host's memory is sufficient.
An HTTP body byte limit and `Capped<A>` still restrict what
the caller may consume regardless of address width.

A synchronous callback can capture a record with borrowed fields via `fn[&record]`.
Both the record and the fields' owners remain borrowed while the callback can be called.
A closure that returns a borrow derived from its captured environment (e.g. `fn[&v]() -> &i32 { &v[0] }`)
binds the return origin to the environment's captured origin (`PARAM_ENV`), so `v` remains borrowed as long as
the return value is used even after the closure itself goes out of use.
A callback that must outlive the call needs to own its captured data, and a
borrowing closure may not be stored in an owned `Fn` struct field (`E3001`).

The `Iterator` trait is **non-borrowing**: an iterator carrying a stored borrow (for example
`std.text.Graphemes`) ties the result of `next(&mut self)` to a shared borrow field on the type
with `from self.text` — independent of the `&mut self` borrow. When the receiver is a local or temporary
iterator (such as `for g in text.graphemes(s.as_str())`), the borrowed source `s` is kept locked throughout
the loop while the cursor's own fields can be advanced, and two results from `Graphemes.next` can
be read concurrently. An iterator whose `next(&mut self)` attempts to return a borrow bound directly to
`&mut self` (`from self`, e.g. `&mut self.buf[i]`) is rejected from `Iterator` because repeated
`next()` calls would otherwise create overlapping `&mut` aliases.

Functions with `Option<&str> from value`, `Result<&str, E> from value`, or user structs
with `&str`/`&[]T` fields return 2-word `Copy` views `(ptr, len)` directly without stack-frame barriers;
the underlying data remains borrowed from `value`.
