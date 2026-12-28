# Dunder Ownership, Borrowing, Resources & Performance (2.9.0)

## Copy vs move semantics

- **`Copy` types**: primitives (`i8`..`i64`, `u8`..`u64`, `isize`, `usize`, `f32`, `f64`, `bool`, `rune`), raw pointers (`*const T`, `*mut T`), non-capturing `fn(...)`, shared borrows (`&T`, `&str`, `&[]T`), fieldless enums, and structs/tuples/data-enums/`[T; N]` whose fields/elements are all `Copy`.
- **Move-only types**: `string`, `[]T`, `Box<T>`, `Map<K, V>`, `Set<K>`, `&mut T`, `&mut [T]`, `Fn`/`FnMut`/`FnOnce`, `Task<R>`, `@resource` types, and any aggregate containing them.
- **Explicit `.clone()`**:
  - `string.clone()` is an O(1) atomic refcount retain.
  - `[]T.clone()` allocates an independent copy of the buffer.
  - `Copy` types do not need `.clone()`.

## Parameter passing & `move`

Unlike Rust, **plain parameters borrow for reading by default**:

```dunder
fn inspect(name: string, items: []i32) -> i32 {
    items.len + name.len
}

fn store(dst: &mut []string, move label: string) {
    dst.push(move label)
}

fn demo() {
    title := "report"
    nums: []i32 = [1, 2, 3]
    _ := inspect(title, nums)     // borrows both; `title` and `nums` remain usable
    mut list: []string = []
    store(&mut list, move title)  // `move` required at BOTH parameter & call site for locals
    store(&mut list, "inline")    // fresh literals/temporaries omit `move`
}
```

- Using a moved binding triggers `E4001`.
- Passing `&items` to a `&[]T` parameter, `&mut items` / `&mut items[lo..hi]` to `&mut [T]`, or `s.as_str()` to `&str` is zero-cost and preferred for generic/view APIs.

## Borrowing rules (CFG-NLL / Polonius-style)

- **Shared (`&T`) & exclusive (`&mut T`, `&mut [T]`)**: Multiple shared borrows may coexist; an exclusive `&mut` borrow forbids any other read or write to the same place while active (`E4003`). Split an array or `&mut [T]` into two disjoint mutable halves with `.split_at_mut(mid) -> (&mut [T], &mut [T])` (traps `103` on OOB; locks the parent until both halves end).
- **Non-lexical lifetimes**: A borrow ends immediately after its last reachable CFG use (loops extend borrows across back edges; `defer` extends borrows across all block exits).
- **Rebindable borrows**: `mut r: &T = &x; r = &y` releases the borrow on `x` when rebound.
- **Automatic `&mut` reborrowing**: Passing an existing `&mut T` or `&mut [T]` local or parameter `h` to a call expecting `&mut T`, `&mut [T]`, `&T`, `&[]T`, or `&str` automatically reborrows `h` instead of moving it:
  ```dunder
  fn step(buf: &mut []u8) {
      append_header(buf)  // auto-reborrows `buf`
      append_body(buf)    // `buf` is still usable
  }
  ```
  Explicit `move h` still moves it. Passing an owned `mut x` still requires `&mut x`.
- **Disjoint struct-field borrows**: Borrowing `&mut s.a` allows concurrent reads, `&`, or `&mut` of sibling fields (`s.b`, `&mut s.c`), including `for e in &mut self.items` while reading or mutating `self.count`. Indexing an array conservatively locks the entire array field.
- **Partial field moves**: Moving an owned field leaves sibling fields usable (tracked recursively across nested structs and tuples); reassigning the field restores the whole aggregate. Forbidden on `@resource(dispose)` structs in safe code.
- **In-place mutation & drop control** (`std.mem` / prelude): `prev := replace(&mut slot, move next_val)`, `val := mem.take(&mut slot)`, `swap(&mut a, &mut b)`, `needs_drop(T) -> bool` (compile-time drop query), and `std.mem.forget(move val)` (consumes a value without running its `dispose`/drop).
- **Borrowing structs & tuples**: Stack-scoped structs, enums, and tuples may store `&T`, `&mut T`, `&str`, `&[]T`, `&mut [T]`, `&Fn(...)`, and `&mut FnMut(...)` fields (e.g. `struct Pass { state: &mut State, emit: &mut FnMut(i32) }`, `Option<(&mut T, &mut T)>`). Immutable owned `p: Pass` allows mutating through `p.state.x = 1` and calling `p.emit(v)` while forbidding rebinding `p.state = ...`; shared `&Pass` blocks mutation and `FnMut` calls (`E4002`). `@repr(C)` structs and `union`s still reject borrow fields (`E3099`).
- **Heap ownership (`Box<T>`)**: `Box::new(move v)` allocates a single owned heap value (rejected in `@no_alloc` `E5005` and `@repr(C)`/`extern "C"` `E3099`). Immutable `b: Box<S>` forbids mutating `b.x = 1` (`E4002`), auto-deref borrows tie loans to `b`, and dropping `b` runs inner `T::dispose` before freeing.
- **Returned borrows (`from`)**: Multi-origin return types (`PairMut`, `Option<(&mut T, &mut T)>`, `(&mut [T], &mut [T])`) link all return origin slots to their `from` source(s); `Iterator::next` rejects `from self.<field>` when the field contains `&mut` (`E4003`).

## Returned read borrows (`from`)

```dunder
fn tail(v: &[]i32) -> &[]i32 { &v[1..] }                 // single source inferred
fn first(a: &i32, b: &i32) -> &i32 from a { a }          // explicit source when ambiguous
fn pair(a: &i32, b: &i32) -> Pair from (a, b) { ... }    // multiple sources
fn next(&mut self) -> Option<&str> from self.text { ... } // field-projected origin
```

- Function types use 1-based parameter indices: `fn(&i32, &i32) -> &i32 from 1`.
- Returning a borrow of a local binding fails with `E4003` / `E4005`.

## `@resource` and `@resource(dispose)`

- `@resource struct Handle { fd: i32 }` marks a type as uniquely owned (non-`Copy`, non-`Clone`, even if all fields are scalar).
- `@resource(dispose)` adds automatic RAII cleanup by invoking a private safe `fn dispose(&self)` or `fn dispose(&mut self)` on every exit (block end, `return`, `?`, `break`, `continue`, reassignment).
  ```dunder
  @resource(dispose)
  pub opaque struct LockFile { fd: i32 }

  impl LockFile {
      fn dispose(&mut self) {
          if self.fd >= 0 { /* close fd */ self.fd = -1 }
      }
      pub fn close(move mut self) -> Result<(), sys.IoError> {
          // explicit error-reporting close, then mark closed so dispose is a no-op
          ...
      }
  }
  ```
- Destructuring or partial moves of `@resource(dispose)` structs are forbidden outside `unsafe` in the defining module (`E4004`). Inside `unsafe` in the defining module, `Self { f1, f2 } := move self` suppresses `self.dispose()` while still dropping ignored `_` non-`Copy` fields and enforcing use-after-move (`E4001`).
- Drop-check ensures any borrowed field stored inside a `@resource(dispose)` value stays alive through `dispose`.
- Cleanup (`dispose` and `defer`) runs on normal returns and `?`, **not** on runtime traps/panics (abort-only).

## Lexical scratch regions (`region`)

```dunder
region scratch {                    // uncapped: dynamically grows isolated scratch chunks, freed on exit
    mut tmp: []i64 = scratch.alloc(1024)
    tmp[0] = 42
}
region bounded(4096) {              // explicit byte budget: traps 109 if allocations exceed 4096 bytes
    mut nodes: []Node = bounded.alloc(32)
    nodes[0].weight = 12
    process_slice(&mut nodes[0..32]) // POD structs (!needs_drop) support &[]Node and &mut [Node]
    return nodes[0].weight          // copying a scalar/value out is OK; the slice itself cannot escape (E4003/E4005)
}
```

- Isolated from the general heap (cloning or allocating owned `[]T`/`string` inside a region is safe) and freed automatically when the `region` block exits (`return`, `break`, `continue`, or fallthrough).
- Supports scalars and POD/aligned structs (`!needs_drop(T)`) including `&[]Pod` and `&mut [Pod]` views; drop-requiring/resource elements are rejected (`E3099`), resizable `&mut []Pod` is rejected (`E4005`), and region slices cannot escape the lexical scope or raw pointers (`E4003`/`E4005`). `region` is rejected in `@no_alloc` (`E5005`).

## Allocation-free verification & inlining (`@no_alloc`, `@inline`)

- **`@no_alloc`** (on `fn`, `impl`, or `extern`): statically rejects any heap allocation inside the boundary (`E5005`) — including `f"..."`, `string +`, `.str()`, `.push()`, `.reserve()`, non-empty `[]T` literals, non-`Copy` `.clone()`, `Map`/`Set` growth, escaping closures, `region`, unannotated `extern` calls, and calls to functions that transitively allocate. Non-allocating Dunder helpers are inferred automatically across the call graph (including recursion), and non-allocating `@export` functions automatically elide arena-register setup and unused host allocator imports.
  - Inside `@no_alloc`, use `[T; N]`, pre-reserved buffers with `.try_push()`, `&str`, `&[]T`, and `.as_bytes()`.
- **`@inline`**, **`@inline(always)`**, **`@inline(never)`**: inlining hints for hot paths or cold error paths.

## Data-Oriented Design (DOD) idioms

Dunder intentionally has **no `dyn Trait`, no vtables, and no OOP inheritance hierarchies**:

- Prefer **compact POD structs/enums** (`Copy`) in contiguous `[]T` arrays, SoA-backed **`std.alloc.Pool<T>` / `Id<T>` / `SecondaryMap<T, U>`** (exposing contiguous `ids()`/`values()`/`values_mut()` + `with_pair_mut`/`retain`), 2-level paged **`std.sparse.SparseSet<T>`** (contiguous `ids()`/`values()`, O(1) swap-remove, `with_pair_mut`/`retain`), **`std.sparse.BitSet`** (`ones()`, `count_ones`, `next_set`/`prev_set`, set ops), power-of-2 **`std.deque.{Deque, RingBuf}`**, **`std.intern.{StringInterner, Sym}`**, and **`Arena<A>` / `Sendable + Sync` `FrozenArena<A>`** (`StrSpan`, `ArenaRef<T>`, `ArenaSlice<T>`, `thaw()`), plus `Bump::mark()/rewind()` and `@no_alloc FixedBufAllocator`.
- Compose structs flat with **`using base: Header`** instead of inheritance, and express closed polymorphism with tagged `enum`s (plus `.discriminant() -> i32`).
- Use **borrowing structs** (`&T` / `&mut T` / `&mut FnMut(...)` fields), **plain function values (`fn(...)`)**, and **`from self`** views to pass behavior and hot slices with zero hidden indirection or cloning.
- Use **`Box<T>`** only when genuinely needed (recursive tree/list nodes or large infrequent heap indirection), and pre-size growing buffers (`reserve(n)` + `clear()`).
- Follow the **DOD concurrency priority ladder**: (1) `task scope` (`shared &x` / `shared handle` + per-worker `Workspace`) -> (2) `thread.scope_ref` / `scope_bytes` / `scope_slice` / `scope_mut_slice` / `par_for*` -> (3) `channel<T>` / `Published<T>` / inline `Atomic*Cell` + `CachePadded<T>` -> (4) `Arc<T>` *only* for coarse-grained immutable shared state outliving lexical scope. **Never write `Arc<Mutex<T>>` or wrap any refcounted `std.sync` handle (`Mutex`, `RwLock`, `Barrier`, `WaitGroup`, `Atomic*`, `Sender`, `Receiver`, `Published`, `Condvar`, `Semaphore`, `CancelToken`, `Once*`, `Arc`) in `Arc<...>` (`W1009`)**: share handles directly with `.clone_handle()` (`.clone_sender()` / `.clone_receiver()` for channels); inline `Atomic*Cell` and `CachePadded<T>` are value types and do not trigger `W1009`.
