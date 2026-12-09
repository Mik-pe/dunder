# Dunder Ownership, Borrowing, Resources & Performance (2.3.0)

## Copy vs move semantics

- **`Copy` types**: primitives (`i8`..`i64`, `u8`..`u64`, `isize`, `usize`, `f32`, `f64`, `bool`, `rune`), raw pointers (`*const T`, `*mut T`), non-capturing `fn(...)`, shared borrows (`&T`, `&str`, `&[]T`), fieldless enums, and structs/tuples/data-enums/`[T; N]` whose fields/elements are all `Copy`.
- **Move-only types**: `string`, `[]T`, `Map<K, V>`, `Set<K>`, `&mut T`, `Fn`/`FnMut`/`FnOnce`, `Task<R>`, `@resource` types, and any aggregate containing them.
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
- Passing `&items` to a `&[]T` parameter or `s.as_str()` to `&str` is zero-cost and preferred for generic/view APIs.

## Borrowing rules (CFG-NLL / Polonius-style)

- **Shared (`&T`) & exclusive (`&mut T`)**: Multiple shared borrows may coexist; an exclusive `&mut` borrow forbids any other read or write to the same place while active (`E4003`).
- **Non-lexical lifetimes**: A borrow ends immediately after its last reachable CFG use (loops extend borrows across back edges; `defer` extends borrows across all block exits).
- **Rebindable borrows**: `mut r: &T = &x; r = &y` releases the borrow on `x` when rebound.
- **Automatic `&mut` reborrowing**: Passing an existing `&mut T` local or parameter `h` to a call expecting `&mut T`, `&T`, `&[]T`, or `&str` automatically reborrows `h` instead of moving it:
  ```dunder
  fn step(buf: &mut []u8) {
      append_header(buf)  // auto-reborrows `buf`
      append_body(buf)    // `buf` is still usable
  }
  ```
  Explicit `move h` still moves it. Passing an owned `mut x` still requires `&mut x`.
- **Disjoint struct-field borrows**: Borrowing `&mut s.a` allows concurrent reads, `&`, or `&mut` of sibling fields (`s.b`, `&mut s.c`), including `for e in &mut self.items` while reading or mutating `self.count`. Indexing an array conservatively locks the entire array field.
- **Partial field moves**: Moving an owned field leaves sibling fields usable; reassigning the field restores the whole struct. Forbidden on `@resource(dispose)` structs in safe code.
- **In-place mutation helpers** (`std.mem` / prelude): `prev := replace(&mut slot, move next_val)` and `swap(&mut a, &mut b)`.
- **Borrow storage**: Shared borrows (`&T`, `&str`, `&[]T`) may be stored in struct fields and enum payloads. `&mut T` may appear in enum payloads (`Option<&mut T>`) but **not** in struct fields (`E3001`).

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
- Destructuring or partial moves of `@resource(dispose)` structs are forbidden outside `unsafe` in the defining module (`E4004`).
- Drop-check ensures any borrowed field stored inside a `@resource(dispose)` value stays alive through `dispose`.
- Cleanup (`dispose` and `defer`) runs on normal returns and `?`, **not** on runtime traps/panics (abort-only).

## Lexical scratch regions (`region`)

```dunder
region scratch(4096) {              // capacity in bytes (default 64 KiB if omitted: `region scratch { ... }`)
    mut nodes: []Node = scratch.alloc(32)
    nodes[0].weight = 12
    return nodes[0].weight          // copying a scalar/value out is OK; the slice itself cannot escape (E4005)
}
```

- Fast bump-allocated temporary storage freed in O(1) when the `region` block exits.
- Region slices cannot escape the lexical scope or be stored in raw pointers (`E4005`).

## Allocation-free verification & inlining (`@no_alloc`, `@inline`)

- **`@no_alloc`** (on `fn` or `impl`): statically rejects any heap allocation inside the function (`E5005`) — including `f"..."`, `string +`, `.str()`, `.push()`, `.reserve()`, non-empty `[]T` literals, non-`Copy` `.clone()`, `Map`/`Set` growth, escaping closures, and calling non-`@no_alloc` functions.
  - Inside `@no_alloc`, use `[T; N]`, pre-reserved buffers with `.try_push()`, `&str`, `&[]T`, and `.as_bytes()`.
- **`@inline`**, **`@inline(always)`**, **`@inline(never)`**: inlining hints for hot paths or cold error paths.

## Data-Oriented Design (DOD) idioms for Dunder 2.0

- Prefer **compact POD structs/enums** (`Copy`) in contiguous `[]T` arrays — Dunder unboxes POD values inline in `[]T`, `[T; N]`, `Map`, and `Set`.
- Use **index handles (`i32`) into flat arrays/arenas** instead of pointer graphs or cloned nested structs.
- Expose **borrowing views (`&str`, `&[]T`, `Option<&V> from self`)** and `pub opaque struct` boundaries so hot paths avoid cloning strings or collections.
- Pre-size growing buffers (`out.reserve(n)`, `StringBuilder::with_capacity(n)`, `Map.reserve(n)`) and reuse buffers with `.clear()`.
