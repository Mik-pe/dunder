---
name: dunder
description: Write, review, and debug Dunder (.ddr) programs. Use for Dunder syntax, ownership and borrowing, standard library and packages, concurrency, FFI, compiler diagnostics, and local tests.
---

# Dunder

Dunder is a statically typed, compiled systems and application language with the `.ddr` file extension. Check the installed compiler version with `dunder --version` (this guide targets **2.9.0**) and inspect nearby `.ddr` files and `dunder.toml` to match local project conventions and capabilities.

## Agent workflow

1. **Check fast with structured output**: `dunder check --agent` (or `dunder check --agent --diagnostics-only` / `dunder check path/to/file.ddr --tests --agent`) emits NDJSON diagnostics with `code`, `path`, `start`, `end`, `message`, `note`, and `help` (`<stdlib/*>` bindings are omitted by default; pass `--include-stdlib` to include them).
2. **Look up unfamiliar error codes**: run `dunder explain <CODE>` (e.g. `dunder explain E4003`) or `dunder explain --list`.
3. **Run targeted tests**: `dunder test` (uses `test_root` in `dunder.toml`), `dunder test --all [dir]` (discovers `@test` files recursively), `dunder test path/to/file.ddr`, `dunder test -f <pattern>`, or `dunder test --workspace` / `-p <pkg>` inside a `[workspace]`. In offline/locked checkouts, add `--offline --locked`.
4. **Format before finishing**: `dunder fmt` (or `dunder fmt --check` / `dunder fmt --workspace`).
5. **Verify IR & profile when optimizing**: `dunder build --verify-ssa` runs pre/post-opt SSA verification; `--profile-compiler` emits single-line `dunder-compiler-profile-v1` JSON phase & top-20 per-function timings on stderr; `--time-passes` prints lock-free per-pass SSA optimizer timings and stragglers on stderr; `--runtime-profile` instruments runtime allocation profiling.
6. **Read & sync built-in references**: run `dunder skill <topic>` (or `dunder --skill <topic>`), `dunder skill --list`, `dunder skill --all`, `dunder skill --check [dir]`, or `dunder skill --write [dir]`.

## Core guidelines (preventing the most common mistakes)

- **Bindings & functions**: Declare locals with `name := value` or `name: Type = value`, and add `mut` when reassignment or `&mut` is needed. There is no `let`, `var`, `func`, `def`, or `loop` (use `while true { ... }`).
- **Types**: Use `i32` (default int), `i64`, `u8`, `u64`, `usize`, `f64` (default float), `bool`, `string`, `&str`, `rune`, `[]T` (dynamic array), `[T; N]` (fixed stack array; supports `const` generic lengths), `&[]T` / `&mut [T]` (fat slices), `Box<T>` (owned heap pointer for recursive types), `Option<T>`, `Result<T, E>`, `Map<K, V>`, `Set<K>`. Do not write `int`, `String`, `Vec<T>`, or `boolean`.
- **Data-oriented design (no vtables / no `dyn Trait`)**: Dunder intentionally omits runtime trait objects (`dyn Trait`), hidden vtables, and OOP inheritance. Model data with contiguous arrays (`[]T`, `[T; N]` with `const` generics, SoA `std.alloc.Pool<T>` / `Id<T>` / `SecondaryMap<T, U>`, `std.sparse.SparseSet<T>` / `BitSet`, `std.deque.{Deque, RingBuf}`, `std.intern.{StringInterner, Sym}`), tagged `enum`s (with `.discriminant() -> i32`), flat struct composition (`using base: Header`), stack-scoped borrowing structs (`&T`/`&mut T`/`&Fn`/`&mut FnMut` fields), static generics (`const N: usize`, `needs_drop(T)`, generic `@repr(align(N))`), and explicit `fn(...)` values.
- **Literals**: `"text"` and `'text'` are BOTH `string`. Use backticks `` `å` `` for `rune`, `b'A'` for `u8`, `r#"..."#` for raw strings, `"""..."""` for dedented multiline strings, and `f"hello {name}"` for interpolation (escape braces as `{{` / `}}`).
- **Explicit conversions & checked math**: Numeric types never convert implicitly — cast explicitly with `i64(x)`, `f64(n)`, `u8(v)`. Arithmetic is overflow-checked (traps with exit `101`); widen before overflow or use `.wrapping_add` / `.saturating_add`. Bitwise operations are methods (`.bit_and`, `.bit_or`, `.bit_xor`, `.bit_not`, `.shl`, `.shr`), not infix `|`/`&`/`<<`.
- **Ownership & parameters**: Plain parameters (`fn f(s: string)`, `fn f(xs: []i32)`) **borrow for reading** without moving the caller's value. Taking ownership requires `move` in **both** the parameter and call site (`fn keep(move xs: []i32)` / `keep(move items)`), except for fresh temporaries/literals. Struct literals support `move` field shorthand (`Holder { move items, count }`). Use `&mut` for exclusive borrows (existing `&mut` bindings auto-reborrow on calls) and `.clone()` for explicit copies.
- **Arrays, strings, and slices**:
  - Built-ins (`string`, `&str`, `[]T`, `[T; N]`, `&[]T`, `&mut [T]`) have an `i32` `.len` field (or `len(x)`) — calling `.len()` on built-ins is rejected (`E2003`). Library/opaque types (`Map`, `Set`, `StringBuilder`, `CStr`, `WStr`) use `.len()`.
  - Slicing an array requires `&` or `&mut`: `&arr[a..b]` yields `&[]T` (`Copy`), `&mut arr[a..b]` yields `&mut [T]` (exclusive, non-`Copy`, with `.split_at_mut(mid) -> (&mut [T], &mut [T])`); bare `arr[a..b]` is rejected. For `string`, `s[a..b]` allocates a new `string` while `&s[a..b]` and `s.as_str()` yield a zero-copy `&str` (use `text.is_char_boundary` / `floor_char_boundary` / `slice_floor` to avoid UTF-8 mid-char traps `106`, and `s.as_ptr()` for `*const u8`).
  - For a `&[]T` parameter, bind an array literal with an explicit type (`items: []i32 = [1, 2]`) and pass `&items`, or pass `&[1, 2]` directly; `&mut []T` and `&mut [T; N]` coerce to `&mut [T]` and `&mut [T]` coerces to `&[]T`.
  - Do not `for` directly over `string`/`&str`; iterate `s.bytes()`, `s.runes()`, `text.lines(s.as_str())`, or `text.graphemes(s.as_str())`.
- **Enums, pattern binding, associated functions & `?`**: Enum variants use a dot (`.Some(v)`, `.None`, `.Ok(v)`, `.Err(e)`, or bare `.Ok`/`.Err` when payload is `()`), and `e.discriminant() -> i32` reads the tag without moving payloads. Pattern matching supports integer ranges (`0..10`, `0..=9`), nested `&T`/`&mut T` payloads (e.g. `.Some(.Text(v))` on `Option<&Val>`), and `if .Some(v) := opt { ... }` / `while .Some(item) := next() { ... }`. Associated functions use `::` (`Map<string, i32>::new()`, `Box::new(v)`). A function's final expression without `;` is its return value. `?` propagates `Option` or `Result`, automatically converting error types when `impl From<InnerErr> for OuterErr` exists (otherwise use `.map_err(...)`).
- **Closures**: Non-capturing function values have type `fn(A) -> B`. Capturing closures **require an explicit capture list**: `fn[base](x: i32) -> i32 { x + base }` (`Fn`), `fn[mut acc](x: i32) { acc += x }` (`FnMut`), `move fn[h]() { ... }` (`FnOnce`). Parameter and return types are inferred from call contexts and combinators when unambiguous.
- **Capabilities, `@cfg` & modules**: `capability filesystem, network, process, stdio, unsafe` must appear at the very top of any file using those effects (capabilities are never inherited through imports; dependency `capabilities`/`native_libs` grants are checked per reachable symbol on the active target). Imports omit `.ddr` and quotes (`import .sibling`, `import ..shared.{A, b as c}`, `pub import .sub.Foo`, `import std.fs as fs`). Use `@cfg(os = "linux")`, `@cfg(target = "wasm32")`, `@cfg(test)`, `@cfg(not(...))`, `any(...)`, `all(...)` on declarations, imports, fields, and variants.
- **RAII `@resource(dispose)`**: `fs.File*`, `fs.FileLock`, `io.BufWriter`, `net.Tcp*`, `process.Child` (use `.detach()` to transfer to OS), `process.ChildSet`, `sync.MutexGuard`, `sync.RwLockReadGuard`, `sync.RwLockWriteGuard`, `dl.Library`, and `crypto.SecretBytes` are `@resource(dispose)` (non-`Clone`, auto-disposed on scope exit). Call explicit `.close()`/`.flush()`/`.unlock()`/`.clear()` when you need to handle cleanup errors.

## Idiomatic Dunder example

```dunder
import std.text.view as tv

@derive(Eq)
pub enum ParseError {
    Empty,
}

@derive(Eq)
pub struct Entry {
    label: string,
    index: i64,
}

impl Entry {
    pub fn format(&self) -> string {
        f"{self.index}. {self.label}"
    }
}

pub fn make_entry(raw_label: &str, index: i32) -> Result<Entry, ParseError> {
    cleaned := tv.trim(raw_label)
    if cleaned.len == 0 { return .Err(.Empty) }
    next_index := i64(index) + 1
    .Ok(Entry { label: cleaned.clone(), index: next_index })
}

fn first_positive(values: &[]i32) -> Option<i32> {
    for value in values {
        if value > 0 { return .Some(value) }
    }
    .None
}

@test {
    ("  item  ", 2147483647) -> .Ok(Entry { label: "item", index: 2147483648 })
    ("   ", 0) -> .Err(.Empty)
}
fn make_entry_cases(raw_label: &str, index: i32) -> Result<Entry, ParseError> {
    make_entry(raw_label, index)
}

@test fn labels_and_values() {
    entry := make_entry("  hello  ", 0).unwrap()
    assert(entry.format() == "1. hello")

    values: []i32 = [-2, 5, 3]
    assert(first_positive(&values).unwrap() == 5)
    assert(first_positive(&[-2, 0]).is_none())
}
```

## Built-in reference guides

Run `dunder skill <topic>` (or `dunder --skill <topic>`) to read any reference guide offline directly from the compiler binary, or open the corresponding file under `references/`:

| Topic | Command | Covers |
| --- | --- | --- |
| `syntax` | `dunder skill syntax` | Declarations, primitives, strings, traits, `@derive`, generics, closures, control flow, modules, `@test` |
| `ownership` | `dunder skill ownership` | Copy/move, borrows, auto-reborrowing, disjoint fields, returned borrows (`from`), `@resource`, `region`, `@no_alloc`, DOD |
| `stdlib` | `dunder skill stdlib` | Prelude (`Option`, `Result`, `Map`, `Set`), `std.*` modules, `sys`, `&str` vs `string` conventions |
| `concurrency-ffi` | `dunder skill concurrency-ffi` | `task scope`, `std.thread`, `std.sync`, `Sendable`/`Sync`, `unsafe`, `*const`/`*mut`, `@repr(C)`, `@link`, `@export`, `extern "C"`, `--dylib`/`--staticlib`, `-L`/`--link` |
| `packages-tooling` | `dunder skill packages-tooling` | `dunder.toml`, dependencies, workspaces, CLI flags, error & trap codes |

Use `dunder skill --list` to list topics and aliases, `dunder skill --all` to print the entire skill and all references together, `dunder skill --check [dir]` to verify a local skill directory matches the compiler, or `dunder skill --write [dir]` to write or sync `SKILL.md` and `references/` to disk (defaults to `.agents/skills/dunder`). `dunder --skill ...` is accepted as an alias for `dunder skill ...`.

## Upstream documentation (v2.9.0)

[Syntax](https://github.com/Mik-pe/dunder/blob/v2.9.0/docs/syntax.md) · [Ownership](https://github.com/Mik-pe/dunder/blob/v2.9.0/docs/memory.md) · [Standard library](https://github.com/Mik-pe/dunder/blob/v2.9.0/docs/standard.md) · [Tasks](https://github.com/Mik-pe/dunder/blob/v2.9.0/docs/tasks.md) · [FFI](https://github.com/Mik-pe/dunder/blob/v2.9.0/docs/ffi.md) · [Dependencies](https://github.com/Mik-pe/dunder/blob/v2.9.0/docs/dependencies.md) · [Diagnostics](https://github.com/Mik-pe/dunder/blob/v2.9.0/docs/diagnostics.md)
