# Standard Library

The library is written in Dunder. [stdlib/modules.txt](../stdlib/modules.txt)
lists which modules ship with the compiler. Imports such as
`import std.map as map` load embedded source code without installed `.ddr` files
or suffixes in the import. Only explicit dependencies are read. Shared imports
and aliases share the same type identity. A local file is selected with an explicit
relative path, for example `import .std.map as local`.

## Choosing an API level

| When you need to | Start with |
| --- | --- |
| Own values and express absence or errors | The language's arrays, strings, and borrows, along with the prelude's `Option<T>`, `Result<T, E>`, and traits. These are available without an import. |
| Process data in memory | `std.text`, `std.bytes`, `std.math`, and the collections. JSON and TOML are also included. The compiler uses both formats for projects and tools. |
| Store dense entity/component data, queues, or interned strings (DOD) | `[]T`, `std.alloc.Pool<T>` / `Id<T>` / `SecondaryMap<T, U>`, `std.sparse.SparseSet<T>` / `BitSet`, `std.deque.{Deque, RingBuf}`, `std.intern.{StringInterner, Sym}`, `Arena`/`FrozenArena`, lexical `region` scratch buffers, and `std.simd`. |
| Read or write a stream | `std.io.Read`, `Write`, and `BufRead`. The same function can accept a file, stdin, or a `Cursor` in a test. `std.fs`, `std.net`, and `std.process` open resources with their respective capabilities. |
| Work with file descriptors, system status codes, or FFI | `sys`, `std.ffi`, and `std.dl`. These provide C types, string helpers, and the primitives used by the typed standard modules. |
| Add third-party libraries (databases, HTTP, compression, CLI, etc.) | Declare external source packages under `[dependencies]` in `dunder.toml`. Packages declare their own capabilities and native library allowlists and are versioned via the manifest and lockfile. |

For JSON with a known schema, `json.from_str<T>(text)?` returns a typed value.
For dynamic content, `json.Doc::parse(text)?` and
`json.Doc::parse_utf8(move bytes)?` return a document or a `JsonError` with
a byte offset. A lookup call such as `doc.get_str(...)` returns `Option<string>`.
For numeric text, `parse.value<i64>(text)?` can likewise propagate the error to the caller.

[Project dependencies](dependencies.md) · [Cryptography](crypto.md) · [FFI](ffi.md) · [TOML](toml.md)

```dunder
import std.map as map
import std.set as set
import std.array as array

fn main() {
    mut counts := map.Map<string, i64>::new()
    counts.put("dunder", 42)
    print(counts.get_or("dunder", 0))

    mut names := set.Set<string>::new()
    added := names.insert("é 🌍")
    assert(added)
    assert(names.contains("é 🌍"))

    mut values: []i64 = [3, 1, 2]
    values.push(4)
    array.sort<i64>(&mut values)
    print(array.sum(&values))
}
```

## Streaming text and terminals

`std.bytes.utf8.decode_prefix(&bytes)` returns `Prefix.Scalar(rune, byte_count)`,
`Incomplete`, or `Invalid`. Keep an incomplete prefix until the next
read. Empty input produces `Incomplete`. After a scalar, the rest of the
buffer may contain more characters.

`std.text.lower_unicode(text)` follows Unicode's language-independent lowercase rules.
For example, `İ` becomes two scalars (U+0069 U+0307), and `ΟΣ` becomes `ος`.
Regenerate the table with `dunder run tools/lowercase_data.ddr -- DIR stdlib/text/lowercase_data.ddr`.
The directory must contain `UnicodeData.txt`, `SpecialCasing.txt`, and `DerivedCoreProperties.txt` from Unicode 17.0.0.
[Unicode 17, Section 3.13](https://www.unicode.org/versions/Unicode17.0.0/core-spec/chapter-3/#G33992) · [Database](https://www.unicode.org/Public/17.0.0/ucd/) · [License](../tests/fixtures/unicode-17/LICENSE.txt)

`std.text.graphemes(text)` borrows a UTF-8 string. Each element has
`start()` and `end()` as byte offsets and `as_str()` for the borrowed text.
The iterator follows the extended grapheme cluster rules in Unicode 17.0.0.
The table can be regenerated with `dunder run tools/grapheme_data.ddr -- DIR stdlib/text/grapheme_data.ddr`.
The directory must contain that version's `GraphemeBreakProperty.txt`, `DerivedCoreProperties.txt`, and `emoji-data.txt`.
[Unicode Standard Annex 29](https://www.unicode.org/reports/tr29/tr29-47.html)

```dunder
import std.text
fn show(value: &str) {
    for part in text.graphemes(value) { print(part.as_str()) }
}
```

With `std.text.lines(value)`, the reader can stop after the first line. Call
`advance()` to read the next line and `current()` for its borrowed UTF-8 view.
LF and CRLF terminate lines. A lone CR in the last line belongs to the text.

`std.bytes.ByteQueue::new()` creates a reusable byte buffer. `append`
appends input, `pending()` borrows the unread portion, and `advance(n)`
returns `false` if the count lies outside that portion. `remove(start, count)`
removes bytes from the unread portion and returns `false` for invalid ranges. A UTF-8 reader can
retain an incomplete sequence until the next `append`.

`std.utf16.append(&mut units, value)` preserves interior NUL characters and writes
surrogate pairs for characters above U+FFFF. `terminated(value)` returns a null-terminated
path and rejects interior NULs by returning an empty array.

`std.terminal.columns(value)` measures a borrowed text in terminal cells.
The width follows Unicode 18 with narrow ambiguous characters, presentation selectors,
and compound emojis. C0 and C1 controls, including line breaks, return
`.None`. Each call measures one contiguous span. Lam and alef take one
cell together and two when measured in separate spans.

`std.time.local_from_unix(secs)` uses the system's local time zone, including
daylight saving time for the given instant. It returns `.None` if the system or
`DateTime.year` does not support the date. Windows uses FILETIME from
1601-01-01 UTC and the system's time zone rules.

`std.time.MonotonicClock.Raw.now_ns()` provides a clock for short intervals.
`resolution_ns()` returns the resolution reported by the system, rounded up to whole
nanoseconds. Both methods return −1 on error. On macOS and Linux, the
raw clock uses `CLOCK_MONOTONIC_RAW`, which runs independently of frequency adjustments.
macOS includes system sleep; Linux omits it. Windows uses
the performance counter for both variants. `.Deadline.now_ns()` uses the same
clock as `monotonic_ns()` and existing deadlines.

With `capability stdio`, `std.terminal.size()` returns standard output's number of
columns and rows. `terminal.RawMode::enter()` changes standard input's
mode and retains its own handle. The resource's `restore()` restores the mode
and may be called multiple times. If the function returns early, the resource
attempts a restore at scope exit.

`terminal.window_size(handle)` reads cell and pixel dimensions on a selected terminal.
Zero on a pixel axis means the terminal has no information for that axis.
Windows reports the screen buffer's visible cell dimensions and zero for pixels.
`RawMode::enter_on(handle)` keeps its own copy of the handle for restoration.

`process.Command.spawn_with_handles(input, output, error_output)` takes three
`Option<usize>`. `.Some(handle)` selects an open POSIX file descriptor or
a Windows `HANDLE` for the child's stream. `.None` uses the setting in
`set_stdio`. The caller owns the original and keeps it open during the call.
After startup, the child holds its own reference.

## Growing arrays

`[]T` is a typed dynamic array; `[T; N]` remains a fixed-size array.
Elements can be primitive values, strings, pointers, function values,
structs, enums, and arrays. Annotated literals, including `[]`, infer their
element type from context.

| Operation | Behavior |
| --- | --- |
| `a.len`, `len(a)` | Number of initialized elements as `i32` (`.len` is a field, not a method). |
| `a.cap()` | Available capacity in elements. |
| `a[i]`, `a[i] = value` | Typed bounds-checked access; writing requires mutable storage. |
| `a.push(value)` | Appends an element. Capacity grows geometrically. |
| `a.pop()` | Removes and returns the last element. An empty array traps with status 103. |
| `a.remove(index)` | Moves out the element at an `i32` index and shifts subsequent elements one step left. An invalid index traps with status 103. |
| `array.swap_remove(&mut a, index)` | Moves out the element and fills the gap with the last element in O(1). Relative order may change. An invalid index traps with status 103. |
| `a.swap(i, j)` | Swaps two elements in place without cloning. Both indices are checked before the swap; an invalid index traps with status 103. |
| `a.reserve(capacity)` | Ensures at least this total capacity in elements while keeping the length unchanged. If the reservation is rejected, the program traps with status 109 on native targets and traps in Wasm. |
| `a.try_reserve(capacity)` | Same total capacity. Returns `ReserveStatus` and preserves length, capacity, and elements on error. |
| `a.clear()` | Resets the length to zero and keeps the buffer for reuse. |
| `for item in a` | Read-borrows the collection during the loop, without copying the array. |

Match the status from `try_reserve` with `.Ok`, `.InvalidCapacity`, or
`.OutOfMemory`. Negative counts and counts whose buffer exceeds the
target's block limit produce `.InvalidCapacity`. Pool exhaustion and a denied
Wasm memory growth return `.OutOfMemory`. The status is stored as a scalar enum.
It can therefore be read and matched even when the heap is full.
The type is in the prelude and as `std.array.ReserveStatus`.

`array.resize_with(&mut values, length, make)` calls the constructor once
per new element and accepts owned resources. When shrinking, excess elements are dropped.
`array.repeat(move value, count)` clones the first `count - 1` copies
and moves the last one. Zero returns an empty array.

A growing string array takes ownership of the element. `a.push(move text)`
moves an existing string owner. `a.push(text.clone())` keeps `text`
and gives the array its own reference to the same immutable text.
Fresh values such as `a.push(f"row {i}")`, a new field projection from a temporary
call (`a.push(make_pair().left)`), and loop bindings from `for x in move
batch` can be passed directly to `push` without an extra `move`.

Arrays have unique ownership. `next := values` moves the owner; `values` can
no longer be read before reinitialization. `copy := values.clone()` creates an
independent buffer. The rule also follows arrays inside structs and enums.
Normal parameters borrow for reading; `move` parameters take over ownership.
Moving preserves capacity. A clone gets its own capacity sized to its length.

`swap` works on dynamic and fixed-size arrays, including mutably borrowed
and inline-stored arrays. The index expressions are evaluated once from left to
right; after that, the array's current storage is used. Buffer, length, and
capacity are unchanged by the swap itself. String sorting uses this
to move handles without extra reference counting.

`remove` requires a stored dynamic array that can be mutated via `mut` or
`&mut`. The index is evaluated once. The removal uses the array's
current storage after the index expression, keeps the buffer and capacity,
and takes time proportional to the number of following elements.

## Reading and storing resources

The library's read operations borrow. Operations that retain input take over
ownership with a `move` parameter. A caller that needs two owners writes
`.clone()` at the call site; arrays then get an independent buffer and strings
share immutable text.

| Operation | Ownership |
| --- | --- |
| `Map.at`, `Map.get_or`, `Map.contains`, `Set.contains` | Borrows the key. |
| `table.put(move key, move value)`, `set.insert(move key)` | Takes over the key even on a duplicate. `put` also takes over the value. `put_new` inserts only if the key is absent. |
| `table.keys()`, `set.values()` | Returns a new array of cloned keys. |
| `Command::new(move program, move args)`, `add_arg`, `add_args`, `set_cwd`, `set_env`, `set_stdin` | Takes over stored strings and buffers. |
| `process.run(program, args)`, `Command::exec`, `Executable::exec` | Borrows during the synchronous execution. |
| `process.replace(program, &args)`, `process.replace_as(program, argv0, &args)` | Replaces the current process without a new PID. On failure, environment, working directory, and standard streams are untouched. `replace_as` explicitly selects `argv[0]` for multicall programs. |
| `json.Doc::parse_bytes(move input)` | The document takes over the byte buffer without copying. |
| `json.Doc::parse_bytes(input.clone())` | Explicitly requests a document with an independent snapshot. |
| `json.Doc::parse_text(text)` | Borrows the string and builds the document's UTF-8 buffer. |
| `streams.insert(move stream)` | Moves a stream into the set (`StreamSet::insert(&mut streams, move stream)`). |

`Command::spawn` and `Command::exec` reset the signal mask in the child process
before program startup on macOS and Linux. The child starts with the default action for
SIGINT, SIGTERM, and SIGPIPE, even when the parent catches or ignores them.
`replace` and `replace_as` replace the same process and preserve its signal mask
on macOS and Linux. On Windows, these calls return `sys.Status` with error code
`45` (`IoError.Unsupported` via `.into_result()`).
`Command::exec` and `Command::spawn` start a new Windows process.

`children.insert(move child)` transfers ownership of the child into the set and
returns the slot index, or `-1` if the set is full (dropping the moved child).
`children.try_insert(move child)` accepts the owner and returns
`Result<i32, Child>`: `.Ok(slot)` contains the slot in the set, while
`.Err(child)` returns the child process handle to the caller on failure. For
result types with an empty payload (`Result<T, ()>`), the variant is written
without parentheses (`.Ok` and `.Err`, respectively), and methods on `Result` are
always written with parentheses: `.is_ok()`, `.is_err()`, `.unwrap_or(...)`, and
`.unwrap_or_default()`.
`children.poll_io(timeout_ms)` waits for ready I/O and returns
`Result<i32, sys.IoError>` with the number of ready pipe descriptors from `poll`;
`children.wait_any(timeout_ms)` (`ChildSet::wait_any`) is an alias with the same return value
(number of ready file descriptors, not a single slot index).

Sockets, socket sets, child processes, and child process sets are
[`@resource` types](memory.md#unique-external-resources). They are moved and cannot
be cloned, not even through an enclosing struct or enum.
Sockets and socket sets close automatically when the owner is dropped.
Explicit `close` calls report the close status. Child processes
are managed with `wait`, `terminate`, and the library's other process operations.

## Scoped borrows

```dunder
fn append(values: &mut []i64, value: i64) {
    values.push(value)
}

fn first(values: []i64) -> i64 {
    values[0]
}
```

`append(&mut values, 42)` borrows mutable storage for the duration of the call;
`first(values)` borrows for reading; explicit `&values` also works. Reference parameters are dereferenced automatically
on reads, field access, and indexing. A read reference cannot be modified.
Immutable bindings cannot be borrowed with `&mut`.

Read borrows can also be named locally with `r := &value` and remain valid until the
last lexical read in the block. `&values[start..end]` produces a borrowed `&[]T` and
`&text[start..end]` (just like `text.as_str()`) produces a UTF-8-validated borrowed
string view, `&str`, without a new allocation (`v.as_bytes()` gives the corresponding `&[]u8`).
Local write borrows are written `r := &mut value`. An assignment through `r` mutates the owner.
Two independent struct fields can be write-borrowed at the same time. An element borrow
protects the whole array. Operations that could move the buffer must wait until the
borrow has ended.

A function can return a borrow from a parameter. A return type of `&mut T` requires
a mutable source. Specify `from name` when the source needs to be distinguished.
A local struct or enum can hold shared borrows from multiple owners. On return, the borrows must come from the parameter in the function's return contract.
`Option<&T>` represents such a borrow or an absent value.
A callback can grant temporary access to a value that might be missing.
For an owned copy, use `.clone()`, which on `&str` produces a `string`.
[Borrows and range views](memory.md#local-read-borrows-and-range-views)

## Modules

When migrating older code that uses `result.ok` and `result.value` on a
`Result<T, E>`, `result.is_ok()` returns a boolean. With `match`, you
access both the payload in `.Ok(value)` and the error in `.Err(error)`.
`result.ok()` returns an `Option<T>`. Older search code comparing an index to
`-1` can instead match `text.find(haystack, needle)` or
`bytes.find_byte(&data, start, end, byte)` against `.Some(index)` and `.None`.

| Import | Contents |
| --- | --- |
| Prelude (`runtime/prelude`) | Built-in traits `Ordering` (`Less`, `Equal`, `Greater`), `Eq`, `Ord`, `Hash`, `Display`, `Default`, `From<T>` (used automatically by `?`), `ReserveStatus`, `Box<T>`, generic `Map`/`Set`, `Option<T>` (`Some(T)`, `None` with `is_some`/`is_none`/`unwrap`/`expect`/`unwrap_or`/`unwrap_or_else`/`unwrap_or_default`/`map`/`and_then`/`ok_or`/`ok_or_else`/`?`), `Result<T, E>` (with `is_ok`/`is_err`/`unwrap`/`expect`/`unwrap_err`/`unwrap_or`/`unwrap_or_else`/`unwrap_or_default`/`map`/`map_err`/`and_then`/`ok`/`err`, `.Ok`/`.Err` without parentheses for `()`, and conditional `Eq`/`Ord`/`Hash`/`Display`), and implementations for primitives, `[]T`, and tuples. |
| `std.cmp` | Trait-generic ordering and bounds: `min<T>`, `max<T>`, `clamp<T>` (`T: Ord + Storable`), `Ordering`/`Eq`/`Ord` (re-exported), and the `Reverse<T>` wrapper type with conditional `Eq`, `Ord`, `Hash`, `Display`, `Default`, and `Sendable`. |
| `std.array` | `ints`, `strings`, `sum`, and generic algorithms (`reverse`, `sort`, `sort_by`, `is_sorted`, `binary_search`, `contains`, `index_of`, `equal`, `min_index`, `max_index`, `dedup`, `append`, `fill`, `resize`, `resize_with`, `repeat`, `join(&[]T, &str)`) built on `Ord`/`Eq`/`Clone`/`Display`. `sort` and `sort_by` use in-place introsort with heapsort fallback, O(n log n); strings are compared as UTF-8 bytes. |
| `std.map` | [`Map<K, V>`](#generic-collections) (`K: Hash + Storable`, `V: Storable`) using SwissTable-style `ctrl` tags with `get_ref`/`get_mut_ref`/`contains_ref`/`remove_ref`, `retain`, `entry_or_insert`/`entry_or_insert_with`/`entry_modify_or_insert`/`entry_or_default`, `Default`, conditional `Eq`, `Sendable`, and `Sync`. |
| `std.set` | [`Set<K>`](#generic-collections) (`K: Hash + Storable`) built on `Map<K, bool>` with `retain`, `Default`, conditional `Eq`, `Sendable`, and `Sync`. |
| `std.mem` | Safe ownership-preserving memory utilities without requiring `unsafe` at call sites: `swap<T: Storable>`, `replace<T: Storable>`, `take<T: Default + Storable>`, and `forget<T>`. |
| `std.hash` | `hash(&str)`, `mix`, `combine`, `of<T: Hash + Storable>`, `Hash`, `Hasher` (with `Default`, `.write_u64`, `.write_i64`, `.write_bytes`, `.write_str(&str)`, `.finish`), and IEEE 802.3 CRC-32 (`std.hash.crc32`: `crc32`, `crc32_update`, `Crc32`). |
| `std.text` | `starts_with`, `ends_with`, `find` (`Option<i32>`), `contains`, `eq_ignore_ascii_case`, `starts_with_ignore_ascii_case`, `ends_with_ignore_ascii_case`, `find_ignore_ascii_case`, `contains_ignore_ascii_case`, `is_char_boundary`, `floor_char_boundary`, `ceil_char_boundary`, `slice_floor`, `replace`, ASCII `lower`/`upper`, `lower_unicode`, `pad_left`/`pad_right`, `split`, `trim`/`trim_start`/`trim_end`, `graphemes`, `lines`. Padding repeats the pattern until the string reaches the desired number of Unicode scalars. An empty pattern defaults to spaces, and a longer input string keeps its length. |
| `std.text.view` | Zero-allocation `&str` view helpers: `is_char_boundary`, `floor_char_boundary`, `ceil_char_boundary`, `slice_floor`, `scalar_at`, `starts_with`, `ends_with`, `find` (`Option<i32>`), `contains`, `eq_ignore_ascii_case`, `starts_with_ignore_ascii_case`, `ends_with_ignore_ascii_case`, `contains_ignore_ascii_case`, `trim_start`, `trim_end`, `trim`, `strip_prefix`, `strip_suffix`, `before`, `after`. |
| `std.path` | Lexical paths without disk I/O or intermediate allocations. Normalization preserves drive roots such as `C:/` and network shares such as `//server/share`. Includes `@no_alloc` zero-copy views (`is_absolute`, `basename_view`, `dirname_view`, `stem_view`, `extension_view`, `has_extension`) alongside `join`, `basename`, `dirname`, `extension` (`Option<string>`), `stem`, `with_extension`, and `normalize`. |
| `std.time` | `monotonic_ns`, `monotonic_ms`, `MonotonicClock` (`Deadline`/`Raw`), wall clock (`unix_now`, `unix_now_secs`, `unix_now_ms`), `UnixTime`, `DateTime`, `local_from_unix`, `local_utc_offset_secs`, `@no_alloc` civil math (`utc_from_unix`, `unix_from_utc`, `is_leap_year`, `days_in_month`, `days_from_civil`, `civil_from_days`, `weekday_from_days`), `format_rfc3339`/`format_rfc3339_into`, `format_rfc3339_ms`, and `format_http_date`/`format_http_date_into`. |
| `std.signal` | Portable signal handling for services (`Signal`: `Int`, `Pipe`, `Term`; `ignore_sigpipe`/`restore_sigpipe`, `install_shutdown_handler`, `shutdown_fd`, `shutdown_requested`, `take_shutdown_signal`, `SignalWatcher`). |
| `std.sync` | Thread-safe coordination primitives backed by lock-free `SyncSlab` + OS futexes (and Windows `SRWLOCK`): bounded channels (`channel<T>`, `Sender<T>`, `Receiver<T>`, `TryRecv<T>`, `SendResult<T>`, `Select2<A, B>`, `select2`, `select2_cancel`, `select_ready`, `select_ready_cancel`), unified `Arc<T>` & sharded 16-stripe `Published<T>` (`from_arc`, `publish_arc`, `load -> Arc<T>`, `read -> ReadGuard<T>`), `Mutex<T>` / `@resource(dispose) MutexGuard<T>`, writer-preferring `RwLock<T>` / `RwLockReadGuard<T>` / `RwLockWriteGuard<T>`, `Condvar`, reusable `Barrier` / `BarrierWaitResult`, `WaitGroup`, `Semaphore`/`SemaphorePermit`, `CancelToken` (connected to `std.signal`), refcounted atomics (`AtomicI64`, `AtomicU32`, `AtomicBool`), inline zero-heap value atomics (`AtomicU32Cell`, `AtomicI64Cell`, `AtomicU64Cell`, `AtomicBoolCell` with `MemOrder` & `sync.fence`), `@repr(align(64)) CachePadded<T>`, and one-time initialization (`Once`, `OnceU64`, `OncePtr` for `*mut ffi.c_void`, `OnceCell<T>`, plus zero-allocation `StaticOnce`, `StaticOnceU64`, `StaticOncePtr`). |
| `std.thread` | OS thread creation and control: safe `spawn`/`spawn_with_stack` (returning `Result<JoinHandle<R>, i32>`), `spawn_detached`/`spawn_detached_with_stack`, structured scoped threads (`scope`, `scope_ref`, `scope_bytes`, `scope_slice`, `scope_mut_slice`, `Scope`, `RefScope<T>`, `BytesScope`, `SliceScope<T>`, `MutSliceScope<T>`, `ScopedJoinHandle<R>`), data-parallel loops (`par_for`, `par_for_shared`, `par_for_slice`, `par_for_slice_mut`), low-level `spawn_raw` (`extern "C" fn(*mut ffi.c_void) -> *mut ffi.c_void`, `*mut ffi.c_void`), `@resource(dispose) ThreadHandle` (`join -> Result<*mut ffi.c_void, i32>` / `detach`), `yield_now`, `sleep_ms`, `sleep_us`, `current_id`, `available_parallelism`. |
| `std.simd` | `@repr(C, align(16), simd)` register-resident 128-bit SIMD vector types (`V128`, `F32x4`, `F64x2`, `I32x4`, `U32x4`, `U16x8`, `U8x16`) allocated directly in ARM64 NEON `Q` registers (`q0..q7` ABI, `v0..v15`/`v19..v31`) and x86-64 SSE, with safe bounds-checked `from_slice`/`copy_to_slice` across all 7 vector types (plus `U32x4::{from_bytes_le, copy_to_bytes_le}` and `U16x8::{load_unaligned, store_unaligned}`), runtime CPU crypto feature detection (`cpu_caps`, `cpu_has_aes`, `cpu_has_clmul`, `cpu_has_sha256`, `CPU_CAP_*`), `unsafe` hardware AES (`U8x16::{aes_enc, aes_enc_last, arm_aese_mc, arm_aese}`) & carry-less multiply (`V128::clmul_{lo,hi,lh,hl}`), and scalar fallbacks on Wasm and Xtensa. |
| `std.deque` | Power-of-2 circular queues: growable `Deque<T: Storable>` (`push_front`/`push_back`/`pop_front`/`pop_back`/`front`/`back`/`get`/`at`/`for_each`) and fixed-capacity bounded `RingBuf<T: Storable>` (`try_push_front`/`try_push_back`/`push_overwrite`/`is_full`), with `Default`, `Eq`, `Sendable`, and `Sync`. |
| `std.intern` | Flat UTF-8 string interning: 4-byte `Sym` (`Copy`, `Eq`, `Ord`, `Hash`, `Display`, `Sendable`, `Sync`, `index`, `as_u32`, `from_u32`) and `StringInterner` (`new`, `with_capacity`, `intern`, `lookup`, `contains`, `get -> &str from self`, `try_get`, `get_bytes`, `sym_len`, `len`, `total_bytes`, `clear`). |
| `std.sparse` | Data-oriented sparse containers: 2-level 4096-entry paged `SparseSet<T: Storable>` (O(1) insert/replace/swap-remove with `page_count()`, contiguous `ids()`/`values()`, `at`/`at_mut`, `get`/`get_mut`, `with_pair_mut`, `retain`/`retain_mut`, `for_each`/`for_each_mut`, `reserve`, `clear`) and `BitSet` (packed `[]u64` words with `set`/`clear_bit`/`test`/`toggle`, `count_ones`, `ones() -> BitSetOnes` iterator, `next_set`/`prev_set`, `is_disjoint`/`is_subset`/`is_superset`, `union_with`/`intersect_with`/`difference_with`/`symmetric_difference*`, `Default`, `Eq`, `Sendable`, `Sync`). |
| `std.vm` | Virtual memory allocation (`alloc_rw`, `alloc_jit` returning `Result<*mut u8, i32>`), page protection (`Prot`, `protect`, `protect_rw`, `protect_rx`, `protect_rwx`), read-only file mapping (`map_file_ro -> Result<*const u8, i32>`, `advise`), and JIT W^X helpers (`free`, `jit_write_enable`, `icache_invalidate`, `page_size`) using typed `*mut u8` / `*const u8` pointers. |
| `std.base64` | RFC 4648 Base64 and URL-safe Base64 (`encode`, `encode_no_pad`, `encode_url`, `encode_url_no_pad`, `decode(&str)`, `decode_url(&str)`, `DecodeResult::into_result()`, `try_decode(&str)`, `try_decode_url(&str)`, `decode_bytes(&[]u8)`, `decode_url_bytes(&[]u8)`) with strict checks for padding and trailing bits. |
| `std.compress` | Pure-Dunder zero-`libc` compression (`std.compress.flate`, `std.compress.zlib`, `std.compress.gzip`): RFC 1951 DEFLATE (stored/fixed/dynamic Huffman, levels `0..=9`), RFC 1950 zlib with Adler-32, and RFC 1952 gzip (multi-member, optional headers/FHCRC), with `*_into` zero-alloc-reuse APIs and `max_bytes` decompression-bomb caps. |
| `std.bytes` | Pure-Dunder zero-`libc` packed byte buffers (`[]u8`), `StringBuilder`, `from_text`, `from_i32`, `to_i32`, `append_utf8`, `append_str`, `extend`, `@no_alloc` bulk `copy_range`/`copy_within`/`fill_range`/`fill`/`truncate`/`consume_prefix`, SIMD byte scanners (`find_byte`, `find_any2`, `find_any3`, `find_bytes`, `find_crlf`, `find_double_crlf`, `eq_ascii_ci`, `eq_ascii_ci_str`, `starts_with`, `ends_with`), `pad`, `zeroed`, `unsafe uninit`, typed raw-memory `copy_memory`/`equal_memory`/`zero_memory`, little-/big-endian encoding & `BeCursor` (`append_le`, `append_be`, `set_be`, `push_u*`, `read_u24_be`/`write_u24_be`, `u16_le`, `u16_be`, `i16_be`, `u32_le`, `u32_be`, `i32_le`, `i32_be`, `i64_le`, `i64_be`, `u64_le`, `u64_be`, `read_u{16,32,64}_{le,be}`, `write_u{16,32,64}_{le,be}`), `hex`, `hex_u8`, and checked UTF-8 decoding (`decode`, `decode_range`). |
| `std.bytes.utf8` | Streaming UTF-8 prefix decoding (`decode_prefix(&bytes) -> Prefix`). |
| `std.utf16` | UTF-16 encoding (`append`, `terminated`) for Win32 and FFI strings. |
| `std.url` | Pure-Dunder RFC 3986 URL parser (`Url::parse`, `parse`, IPv6/default ports/`host_header`/`request_target`/`query_param`/`query_pairs`), percent-encoding (`percent_encode`, `percent_encode_bytes*`, `percent_encode_path_segment`), and strict/lossy percent-decoding (`percent_decode`, `form_decode`, `percent_decode_lossy`, `percent_decode_bytes*`). |
| `std.terminal` | Terminal size (`size`, `window_size`), raw mode (`RawMode`), and Unicode cell width (`columns`). |
| `std.wire` | Binary serialization into the caller's `[]u8` (`u8`, `bool`, fixed little-endian numbers, `f32`/`f64`, LEB128 `uvarint`, ZigZag `varint`, length-prefixed `bytes` and `str`, `Reader::new`/`Default`, and the `Encode`/`Decode` traits and `wire.encode<T>`/`wire.decode<T>`). |
| `std.json` | `Writer` (`Default`, `.finish() -> Result<string, JsonError>`), `Encode` & `Decode` (`@derive(Encode, Decode)`), `json.encode<T>`/`json.field_value<T>`/`json.to_string<T>`/`json.to_bytes<T>` for writing and `json.decode<T>`/`json.decode_field<T>`/`json.from_bytes<T>`/`json.from_str<T>` for reading, as well as `Doc::parse`/`Doc::parse_utf8` (`Result<Doc, JsonError>`) and `Doc::parse_bytes`/`Doc::parse_text` with `Option<T>` fields (`get_str`, `get_i64`, `get_u64`, `get_f64`, `get_bool`), `.raw_span`, and `.raw_json`. |
| `std.sha256` | Streaming `Hasher` (`new`/`update`/`finish`) plus one-shot `digest_array(&[]u8) -> [u8; 32]`, `digest_range_array`, `digest_bytes(&[]u8)`, `digest_text(&str)`, `digest_range(&[]u8, start, len)`, `hex_bytes(&[]u8)`, and `hex_text(&str)`; `digest(&[]u8)` is an alias for `digest_bytes`. |
| `std.parse` | `FromStr` (`fn from_str(&str) -> Result<Self, string>`) and `parse.value<T: FromStr + Storable>(&str)` (implemented for `bool`, `string`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, `u64`, `usize`, `f32`, `f64`), `@no_alloc` ASCII integer parsers (`parse_{u64,i64,hex_u64}_{ascii,bytes,str}`), `parse_hex_{i64,u64}(&str) -> Result<..., string>`, plus `Integer::parse`/`Integer::hex`/`Integer::range`, `Unsigned::range`/`Unsigned::hex_range`, `Float32::parse`/`Float32::range`, and `Float64::parse`/`Float64::range` (all with `.into_result() -> Result<T, string>`). `Integer::parse`, `Float32::parse`, `Float64::parse`, and `FromStr` for signed integers and floats accept underscores between digits (unlike `hex`, `range`, unsigned `FromStr`, and `@no_alloc` ASCII parsers). |
| `std.math` | `PI`, `exp`, `log`, `pow`, `atan2`, `clamp`, `min`, `max`, `sin`, `cos`, `tan`, `Trigonometry`, `total_cmp_f64`/`total_cmp_f32`, trap-free `checked_*` integer arithmetic, `@no_alloc` widening/carry helpers (`carrying_add_{u32,u64}`, `borrowing_sub_{u32,u64}`, `widening_mul_{u32,u64}`, `carrying_mul_add_u64`), and `U128`/`I128` (backed by hardware `add_carry`, `sub_borrow`, and `mul_hi` intrinsics); see [Math](#math). |
| `std.io` | Stream traits (`Read`, `Write`, `BufRead: Read`, `Seek`), `SeekFrom`, `Line`, capability-gated `Stdin`/`Stdout`/`Stderr` (`capability stdio`), `read_stdin`/`read_stdin_bytes`/`read_stdin_limit`, low-level helpers `fd_read_chunk`/`fd_write_chunk`, and owned wrappers (`BufReader<R>`, `BufWriter<W>` with `FlushError<W>`, `Limited<R>`, `Cursor`, `Empty`, `Sink`) and generic algorithms (`copy`, `copy_limit`, `write_all`, `write_str`, `read_exact`, `read_to_end`, `read_to_end_limit`, `read_to_string`, `is_would_block`). |
| `std.alloc` | General-purpose allocation API: `AllocError`, `Layout`, `layout_of<T>`, `layout_array<T>`, `Block` (`from_raw_parts(*mut u8, usize)`, `address() -> *mut u8`), the `RawAllocator` trait (`unsafe fn alloc`/`dealloc`/`alloc_zeroed`/`realloc`), `Global`, `System` (POSIX `mmap` + Windows `VirtualAlloc`), `Capped<A>` (conditional `Sendable`/`Sync`), `Stats`, `Tracking<A>`, `Bump<A>` (`BumpMark`/`mark`/`rewind`), `@no_alloc @resource FixedBufAllocator` (`with_fixed_buf`), `OwnedBuf<A>` (`as_bytes`, `io.Write`), `Span`/`StrSpan`/`ArenaRef<T>`/`ArenaSlice<T>`, `Arena<A>`/`FrozenArena<A>: Sendable + Sync` (`try_freeze`/`freeze`/`thaw`/`thaw_arena`, `alloc_aligned`/`alloc_str`/`alloc_val`/`alloc_slice`, `read_into_arena`), SoA-backed generation-safe `Pool<T: Storable>`/`Id<T>` (`invalid`/`is_valid`, `ids`/`values`/`values_mut -> SliceMut<T>`, `at`/`at_mut`, `get`/`get_mut`, `with_pair_mut`, `retain`/`retain_mut`, `for_each`/`for_each_mut`), and `SecondaryMap<T, U>`. |
| `std.net` | Capability-gated TCP and UDP for IPv4/IPv6 (`TcpStream` implements `io.Read` and `io.Write`; `TcpListener`, `TcpStream`, and `UdpSocket` implement `Sendable`, with `UdpSocket::bind_reuse`, `set_reuse_addr`, `set_reuse_port`, and IPv4 multicast options `join_multicast_v4`/`leave_multicast_v4`/`set_multicast_loop_v4`/`set_multicast_if_v4`), `IpAddr`, `SocketAddr`, `PollSet`, `Waker` (`Sendable`, `raw_state() -> *mut ffi.c_void`), `StreamSet`, and `resolve`. |
| `sys` / `std.sys` | Native OS files (macOS, iOS, Linux, Android, Windows) accepting `&str` paths and text (`read`, `read_limit`, `read_bytes`, `read_bytes_limit`, `read_bytes_into`, `write`, `append`, `write_bytes`), arguments, `exit(code)`, byte output, UTF-8 decoding, clock, `sleep_ms`, process ID, `Metadata` (with `.into_result()`, `is_symlink`, `mode`, `uid`, `gid`, `nlink`, `dev`, `ino`, `mtime`), `IoError` (`Display`/`Eq`/`Hash`, including `Interrupted`, `NoSpace`, `UnexpectedEof`, `WriteZero`, `would_block`, `is_would_block`), `FileKind`, `Status`/`TextResult`/`BytesResult` (all with `.into_result()`), low-level FD (`fd_read`/`fd_write`/`fd_close`/`fd_poll`/`fd_poll_ptr`/`fd_set_nonblocking`), and typed raw-pointer `unsafe` primitives (`memory_copy`, `memory_equal`, `memory_zero`, `pool_alloc_try`, `pool_free`, `atomic_*_i64`, `atomic_*_u32`, `atomic_fence`, `icache_invalidate`, `fp_get_*`/`fp_set_*` (`FpRounding`), `envp() -> *const *const u8`, `fuzz_cov_ptr() -> *const u8`, and `linux_syscall`); see [sys](sys.md). |
| `std.random` | Random bytes from the operating system. `bytes(count)` creates a buffer and `fill(&mut buffer)` fills an existing one. Both return a `Result` with `sys.IoError`. |
| `std.crypto` | 100% pure-Dunder cryptography with zero `dlopen`/external dependencies for core primitives (static Linux ELF & Wasm/WASI): capability-free `std.crypto.core` (SHA-1/256/384/512 with streaming `snapshot()`, BLAKE2b, HMAC-SHA256/384/512, split & fixed-array HKDF-SHA256/384, constant-time equality, hardware-dispatched AES-128/256-GCM via ARMv8 AES/PMULL or x86-64 AES-NI/PCLMULQDQ with bitsliced fallback, SIMD ChaCha20-Poly1305 with `*_into`/`*_in_place`, X25519, Ed25519, PEM decoder, `argon2id_verify`, `zeroize`/`zeroize_val`/`zeroize_{16,32,48,64}`), OS-entropy `std.crypto` (`random`, `x25519_keygen`, `ed25519_keygen`, `argon2id_hash`, `argon2id_hash_with_params`, `SecretBytes`), and cross-platform system CA roots in `std.crypto.roots` (`load_system_roots`, `load_pem_file`, `load_pem_dir`). See [Cryptography](crypto.md). |
| `std.toml` | `toml.parse(&str) -> ParseResult { ok, error, json }` (`ParseResult::into_result()`) and `toml.try_parse(&str) -> Result<string, string>` (TOML 1.0 -> JSON string for `std.json`). |
| `std.ffi` | Base module for C/OS FFI (100% typed pointers; `from_ptr*` removed): C type aliases (`c_char`, `c_schar`, `c_uchar`, `c_short`, `c_ushort`, `c_int`, `c_uint`, `c_long`, `c_ulong`, `c_longlong`, `c_ulonglong`), `c_void`, `null<T>`/`null_mut<T>`, `from_addr<T>`/`from_addr_mut<T>`, `zeroed<T>`, `copy_bytes`/`zero_bytes`, `&CStr`/`CString` (`as_ptr() -> *const c_char`), `&WStr`/`WString` (`as_ptr() -> *const u16`), `NulError`, `from_cstr`/`from_cstr_bounded`/`from_cstr_lossy`, `from_wstr`/`from_wstr_lossy`, `errno`/`set_errno`/`last_os_error`; see [FFI](ffi.md). |
| `std.dl` | Resource-safe dynamic loading of system libraries (`Library`, `LoadMode`) and unified symbol and proc lookup (`ProcResolver`, `ProcChain`, `load_required_symbols`, `load_optional_symbols`) using typed `*mut ffi.c_void` handles/symbols and `*const ffi.c_char` names; see [FFI](ffi.md). |
| `std.fs` | Delegated read/write/directory handles with `impl` (`ReadFile::grant`/`.read`/`.open`, `WriteFile::grant`/`.write`/`.create`/`.open_append`, `ReadDir::grant`/`.resolve_read`/`.list`/`.read_dir`), streaming `@resource(dispose)` handles (`OpenOptions` with `set_nofollow`, `FileReader`, `FileWriter`, `File` with `io.Read`/`io.Write`/`io.Seek`, `Sendable`, `FileLock`, `TempFile`, `Mmap`/`MmapAdvice` with zero-copy `window`/`as_bytes`), rich directory entries (`DirEntry`, `FileKind`, `read_dir` via direct Linux `getdents64` / Darwin `d_type` / Windows `WIN32_FIND_DATA`), and filesystem helpers (`cwd`, `realpath`, `mkdir_all`, `temp_dir`, `temp_dir_in`, `temp_file`, `list_dir`, `remove_all`, `copy_file`, `symlink`, `read_link`, `hard_link`, `is_symlink`, `metadata`, `lstat`, `chmod`, `sync_dir`, `write_private_atomic`, `write_private_text_atomic`). See [filesystem capabilities](ffi.md). |
| `std.process` | Capability-gated process execution (`capability process`): `Command::new` / `.exec` / `.spawn` / `.add_arg`, `Output::succeeded` / `.stdout_text`, `Executable::grant` / `.exec` / `.run` / `.spawn`, `Child` (`.wait`, `.try_wait`, `.detach`, `.read_stdout`, `.write_stdin`, `.take_stdin`, `.take_stdout`, `.take_stderr`, `.terminate`, `.kill`), the stream handles `ChildStdin`/`ChildStdout`/`ChildStderr`, `ChildSet::new`, and module functions and environment/host queries (`env`, `current_exe`, `signal_pid`, `host_os`, `host_arch`, `host_target`, `host_cpus`). On Linux it runs via direct syscalls (`sys.linux_syscall`) and startup `envp` (`sys.envp`) completely without `libc` or `libdl` (static ELF). |

In `std.bytes`, `u16_le` and `u16_be` return an `i32` that holds the full
unsigned 16-bit value. The corresponding `u32` readers return `i64`.
Use `u32(bytes.u32_le(&data, offset))` for a typed 32-bit word
or `bytes.i32_le(&data, offset)` for a signed bit pattern.
`wire.Reader.read_u32_le` returns `u32` and advances the read position.

Map and set use SwissTable-style open addressing with 7-bit hash control tags
(`ctrl`), quadratic/triangular probing, tombstones, and dense parallel
`keys`/`values`/`hashes` arrays.
Growth and rehashing are Dunder code. Updating an existing map key
does not change the entry count. `Set.insert` returns true for a new value;
`remove` returns true when something was removed. The iteration order of
`Map.keys` and `Set.values` is unspecified. String keys are compared
as UTF-8 bytes, including empty strings and NUL, without Unicode normalization.

Use `Map<K, V>::new()` and `Set<K>::new()` (or `Default::default`)
and call methods directly on the value (`len`, `is_empty`, `put`, `put_new`,
`insert`, `contains`, `remove`, `take`, `values`). For lookups that may
be absent, `index_of` returns an index or `-1`.

`at` borrows the stored value. In `count := m.at(k); m.put(k, count + 1)`,
the integer argument is evaluated before the method updates the table. A later
read of the same borrow after the update causes a compile error.

`text.find` returns `Option<i32>` (`.Some(byte_index)` or `.None`).
`split` preserves empty parts;
an empty separator returns one part with the entire text. `trim` removes ASCII space,
tab, CR, and LF. `parse.integer`, `parse.hex`, `parse.i64_range`, `parse.u64_range`,
and `parse.hex_u64_range` return error 1 for syntax and 2 for overflow; both
`i64` and `u64` bounds are supported. `bytes` also has helpers for searching, bulk range edits, and string building
(`decode_range`, `find_byte`, `find_byte_from`, `find_crlf`, `find_double_crlf`,
`equals_text`, `equals_ascii_ci`, `append_str`, `extend_range`, `copy_range`,
`copy_within`, `fill_range`, `fill`, `truncate`, `consume_prefix`,
`append_decimal`, `append_i64`, `append_u64`, `append_hex_u64*`, and
`StringBuilder` with `new`/`with_capacity`, `append_str`/`append_string`/
`append_line`, `append_i64`/`append_i32`/`append_u64`/`append_u32`,
`append_hex_u64*`, `append_char`, `push_ascii`, `to_string`, and `into_string`).
`append_u64` appends the unsigned decimal representation to the end of the buffer.
`bytes.decode(&data)` and `bytes.decode_range(&data, start, end)` return
`Result<string, sys.IoError>` and can be used with `?`. An empty range
returns an empty string. An invalid byte range returns `.InvalidArgument`.
Invalid UTF-8 within a valid range returns `.InvalidUtf8`, even when a
boundary splits a multi-byte character. The end index is exclusive.

`std.net` provides capability-gated TCP and UDP for IPv4 and IPv6 on top of
`capability network` (including full Windows Winsock2 support) with the address types `IpAddr` (`parse`, `Eq`, `Hash`, `Display`,
`Sendable`, `Copy`) and `SocketAddr` (`parse`, `Eq`, `Hash`, `Display`, `Sendable`,
`Copy`), the resource handles `TcpListener` (`listen`, `listen_addr`, `listen_reuse`, `accept`,
`accept_addr`, `local_addr`, `local_port`, `set_nonblocking`, `set_nodelay`, `set_reuse_addr`, `close`), `TcpStream` (`connect`, `connect_addr`,
`connect_timeout`, `connect_host`, `local_addr`, `peer_addr`, `read_append`, `read_into`,
`peek_append`, `write_range`, `write_vectored2`, `write_all`, `shutdown_read`, `shutdown_write`,
`shutdown_both`, `set_read_timeout`, `set_write_timeout`, `set_nodelay`, `close`),
`UdpSocket` (`bind`, `bind_reuse`, `connect`, `local_addr`, `peer_addr`, `send_to`,
`send_to_range`, `send`, `recv_from_append`, `peek_from_append`, `recv_append`,
`set_read_timeout`, `set_write_timeout`, `set_reuse_addr`, `set_reuse_port`,
`join_multicast_v4`, `leave_multicast_v4`, `set_multicast_loop_v4`,
`set_multicast_if_v4`, `close`), as well as `PollSet` (`new`/`Default`, `WSAPoll` on Windows),
`Poller` (`new`, `waker`, `add`, `add_read`, `modify`, `arm_write`, `disarm_write`, `remove`,
`flush`, `wait`, `wait_max`, `close` backed by `kqueue` on macOS, direct-syscall `epoll` +
`eventfd2` on Linux/Android, and `WSAPoll` on Windows), `PollerWaker` (`Sendable + Sync`,
`clone_handle`, `wake`), `PollEvent` (`EVENT_READ`, `EVENT_WRITE`, `EVENT_EOF`, `EVENT_ERR`,
`EVENT_WAKE`, `POLLER_WAKE_TOKEN`), and `StreamSet` (`new`/`Default`, `read_into`,
`write_vectored2`, `set_nonblocking`, `set_nodelay`, `peek_append`, `shutdown_read`,
`shutdown_both`, `local_addr`, `peer_addr`, timeouts). `peek_append` and
`peek_from_append` leave the read bytes in the socket's queue. The TCP, UDP, and
`Poller` operations use direct syscalls on Linux and preserve static
ELF binaries; `net.resolve` and `TcpStream::connect_host` use `getaddrinfo`.

## Generic collections

`Map<K, V>` and `Set<T>` are generic structs written in Dunder.
The compiler specializes them with the same rules as [user-defined generic declarations](syntax.md#generic-declarations). They can also be written `map.Map<K, V>`
and `set.Set<T>` after importing the standard modules.

```dunder
fn main() {
    mut table := Map<string, []i32>::new()
    samples: []i32 = [21, 42]
    table.put("values", move samples)
    assert(table.at("values")[1] == 42)
    match table.take("values") {
        .Some(values) => { assert(values.len == 2) },
        .None => { assert(false) },
    }
}
```

The key type `K` requires `Hash + Storable` (which also includes the supertrait
`Eq`). Strings, integers, `bool`, `rune`, `[]T`, tuples `(A, B)`/`(A, B, C)`,
`Option<T>`, and `Result<T, E>` (with `Eq`/`Hash` elements) satisfy this directly;
floating-point numbers intentionally have no `Hash`/`Eq` implementation. Custom types implement `Eq` and
`Hash`:

```dunder
struct Key { id: i64 }

impl Eq for Key { fn eq(&self, other: &Self) -> bool { self.id == other.id } }
impl Hash for Key { fn hash(&self) -> u64 { self.id.hash() } }
```

Equal keys must have the same hash. Hash and equality must remain stable while
the key is stored. Keys and values follow the same storage rules as array elements.
The requirements are checked as soon as the collection type is used, even for an empty collection.
[Generic declarations](syntax.md#generic-declarations)

`put`, `put_new`, and `insert` take ownership of their owned arguments. On a duplicate,
`put` keeps the stored key and replaces the value, whereas `put_new` leaves the existing entry
untouched and returns `false`. `insert` returns `false` and drops the incoming
key. Rehashing only moves indices. `take` transfers the stored value or
set element in `.Some` and returns `.None` for a missing key. `remove` and `clear`
drop removed owners via the usual cleanup rules. A `.clone()` of the entire
collection requires cloneable keys and values.
`Set.take_at(index)` extracts an owned element by its index.

`Map.index_of(key)` returns the entry's index or `-1` (`find_index(key)`
returns `Option<i32>`). `key_at(index)`, `value_at(index)`, and
`value_at_mut(index)` borrow the entry. `Map.at(key)` borrows the value and
requires the key to exist. `Set.at(index)` borrows the element at the index.
`Map.with_value(key, f)` passes a read borrow of the value to the callback.
`Map.update(key, f)` passes a write borrow. Both perform one lookup and call
the callback once on a hit. On a missing key, the method returns `false` and
skips the callback. This also works when the value is a unique resource.
`Map.get_ref(key)` returns `Option<&V>` (`.Some(&value)` on a hit, `.None` on a
miss) and `Map.get_mut_ref(&key)` returns `Option<&mut V>`; `contains_ref(&key)`
and `remove_ref(&key)` likewise accept `&K` directly without copying or moving
the key. The returned borrows belong to the table and also work for unique
resources. For single-lookup insert-or-update patterns, `Map` provides
`entry_or_insert(move key, move value) -> &mut V`,
`entry_or_insert_with(move key, make) -> &mut V`,
`entry_modify_or_insert(move key, modify, move value) -> &mut V`, and
`entry_or_default(move key) -> &mut V` (when `V: Default`).
`Map.get(key)` returns an owned `Option<V>` and requires `V: Clone`.
`at_mut` and `get_mut` return a direct write borrow and require an existing key.
`Map.get_or(key, move fallback)` and `Map.get_or_default(key)` (for `V: Default + Clone`)
return a clone of the value or a fallback/default value for a missing key.
`Map.keys()`, `Map.values()`, and `Set.values()` clone stored entries into a new array.
Both `Map` and `Set` implement `Default`, `Eq` (when key/value are `Eq`), and
conditional `Sendable` and `Sync`.
Writing to the collection requires all borrows to have ended. Use the range
`0..len()` to read entries in current order. Removal may swap
the last remaining entry with the removed entry.

## Math

`math.exp(x)` computes e raised to the power x, `math.log(x)` computes the natural
logarithm, and `math.pow(x, y)` computes x raised to the power y. All three operate
on `f64` on native targets and in Wasm. `exp(-∞)` returns +0 and `exp(+∞)`
returns +∞. `log(±0)` returns −∞ and negative arguments return NaN. A finite
negative base requires an integer exponent. For odd integer exponents,
`pow` preserves the base's sign even at zero and infinity.
`pow(x, 0)`, `pow(1, y)`, and `pow(-1, ±∞)` return 1.

Verification compares against the host system's math library and allows
at most eight ULPs (steps between representable numbers) in the reference cases.
The tests cover subnormal values, neighbors around overflow and underflow, and
bases close to one with large exponents.

`import std.math as math` provides `min(a, b)`, `max(a, b)`, and
`clamp(value, low, high)` for `f64`. `min` chooses negative zero and `max`
positive zero when both signs occur. `clamp` preserves the sign of
a zero within the range. NaN in any argument returns NaN. `clamp`
also returns NaN if the lower bound is greater than the upper bound.

`math.sin(angle)`, `math.cos(angle)`, and `math.tan(angle)` take `f64`
in radians. They are available on native targets and in WebAssembly. `sin` and
`tan` preserve the sign of zero, while `cos(0.0)` returns `1.0`.
Infinite angles and NaN return NaN.

`math.PI` is π as `f64`. `math.atan2(y, x)` returns the angle in radians from the
positive x-axis in the interval [−π, π]. On the negative x-axis, the sign
of y chooses between +π and −π, even when y is zero. NaN in either coordinate returns NaN.

`math.total_cmp_f64(a, b)` and `math.total_cmp_f32(a, b)` provide IEEE 754 total
ordering as `Ordering` (`-NaN < -inf < ... < -0.0 < +0.0 < ... < +inf < +NaN`),
suitable for passing to `array.sort_by` when floats need a deterministic ordering.

For trap-free arithmetic on input data, `std.math` provides explicit
`checked_*` functions that return `Result<T, ()>` (`.Err` on overflow
or division/remainder by zero instead of a process trap):
`checked_add_*`, `checked_sub_*`, `checked_mul_*`, `checked_div_*`, and
`checked_rem_*` for the types `i32`, `i64`, `u32`, `u64`, and `usize`, as well as
`checked_neg_i32` and `checked_neg_i64`.

`x.abs()` returns the absolute value for all integer types (`i8`..`i64`, `isize`,
as well as unsigned types as the identity) as well as `f32`/`f64`. On native targets,
the minimum value of a signed integer triggers the same overflow trap (101) as `-x` (in Wasm
it wraps without trapping).

Large angles are reduced with binary fixed-point arithmetic using the
[Payne–Hanek method](https://perso.ens-lyon.fr/jean-michel.muller/RangeReductionIEEETC0305.pdf).

## Writing JSON

```dunder
import std.json as json

fn main() {
    mut writer := json.Writer::new()
    writer.object()
    writer.key("name")
    writer.string("Script")
    writer.key("samples")
    writer.array()
    writer.decimal(1.25)
    writer.integer(2)
    writer.end()
    writer.end()
    encoded := writer.finish().unwrap()
    print(encoded)
}
```

`Writer` (which also implements `Default`) manages punctuation for objects and
arrays and returns `Result<string, JsonError>` from `.finish()` and `Result<[]u8, JsonError>` from `.finish_bytes()`. Typed structs and values can also be serialized and decoded via the `json.Encode` and `json.Decode` traits (as well as `@derive(Encode, Decode)`), together with the helpers `json.encode<T>`, `json.decode<T>`, `json.field_value<T>`, and `json.to_string<T>`. Call `key` before
the value in an object and `end` for each opened container. `finish()`
requires a single complete root value and a valid sequence of calls.
`decimal`, `write_f64`, and `field_f64` reject NaN and infinity.
`Doc::as_*` and `Doc::get_*` return `Option<T>` (`None` for missing values,
wrong JSON type, or floats outside the finite binary64 range).
`Doc.raw_span(node)` returns the source text span as a `string`: for objects,
arrays, numbers, booleans, and `null`, the entire JSON token is returned, while string nodes return
the inner raw string contents without surrounding quotation marks (with any
escape sequences left unchanged). Use `Doc.raw_json(node)` when valid
JSON source text is needed for all node types, including quotation marks around strings.

`Doc.members(node)` yields pairs of decoded key and value node in source order.
Repeated keys are included. `Doc.children(node)` yields an array's value nodes
in order. Both iterators borrow the document and traverse its children once.

With `@derive(Decode(deny_duplicate_fields))` on a struct, a second occurrence
of a known field produces an error at the key's opening quotation mark. Keys are compared after
decoding escape sequences. Unknown fields are skipped. Plain `@derive(Decode)`
uses the last value for a repeated key.

`[T; N]` and `(A, B)` are encoded as JSON arrays. Decoding requires the exact number of
elements and checks each element's type. A custom encoder can call
`writer.fail(message)`. Both `finish()` and `finish_bytes()` report the first error.

## Bit operations

Integers have explicit `.bit_and`, `.bit_or`, `.bit_xor`, `.bit_not`, `.shl`,
`.shr`, and (for signed integers) `.ashr` (as well as `.min`, `.max`, `.clamp`,
`.rotate_left`, `.rotate_right`, `.swap_bytes`, `.reverse_bits`,
`.leading_zeros`, `.trailing_zeros`, `.count_ones`, and `.count_zeros`). The
shift count is converted to the receiver's integer type and masked directly by
hardware (no 103 trap); `.shr` is a logical (unsigned) right shift across all
targets (including WebAssembly), whereas `.ashr` performs an explicit arithmetic
(sign-extending) right shift on signed integers. `.wrapping_add`,
`.wrapping_sub`, `.wrapping_mul` (as well as `.mul_hi` for the upper half of
the widening product, and `.saturating_add`, `.saturating_sub`,
`.saturating_mul`) select wrapping, widening-high, and saturating semantics
explicitly; ordinary arithmetic retains its overflow checks. Byte encoding and
SHA-256 use these operations.

## Streams and standard input

For line-based formats with a size limit, use
`reader.read_line_limit(max_bytes)`. The limit applies to bytes read per line,
including any LF or CRLF. A final line may end at EOF.
On `.TooLarge`, the reader has consumed exactly the limit's number of bytes and the next
byte remains unread. A negative limit returns `.InvalidArgument`. For binary
records, `read_until_limit(delim, &mut out, max_bytes)` counts
newly appended bytes and retains the delimiter in the output.

`std.io` defines the generic stream traits `Read` (`fn read(&mut self, out: &mut []u8, max_bytes: i32) -> Result<i32, sys.IoError>`), `Write` (`write`, `flush`, plus default methods `write_full`, `write_str`, and `write_byte`), `BufRead: Read` (`fill`, `buffered(&self) -> &[]u8 from self`, `consume`, and default methods `read_until`, `read_line_into`, and `read_line -> Result<Line, sys.IoError>`), and `Seek` (`seek(&mut self, pos: SeekFrom) -> Result<i64, sys.IoError>`).

Access to standard streams is guarded by `capability stdio` (`@requires(stdio)`): `io.stdin()`, `io.stdout()`, and `io.stderr()` return owned `@resource` handles (`Stdin`, `Stdout`, `Stderr` with `.fd()` and `.is_tty()`), whereas `io.read_stdin()` and `io.read_stdin_bytes()` read standard input until EOF with a default limit of 256 MiB (`read_stdin_limit(max_bytes)` applies the caller's limit instead and returns `.Err(.TooLarge)` if exceeded). Streams are composed with owned value wrappers (`BufReader<R>`, `BufWriter<W>` with `FlushError<W>`, `Limited<R>`, `Cursor`, `Empty`, `Sink`) and generic functions (`copy`, `copy_limit`, `write_all`, `write_str`, `read_exact`, `read_to_end`, `read_to_end_limit`, `read_to_string`). The same traits are implemented by `fs.FileReader`, `fs.FileWriter`, and `fs.File` in `std.fs` (via `ReadFile::open`, `WriteFile::create`/`open_append`, and `File::open` with `OpenOptions`), by `net.TcpStream` in `std.net`, and by `ChildStdin`, `ChildStdout`, and `ChildStderr` from `Child::take_stdin`/`take_stdout`/`take_stderr` in `std.process`.

```dunder
capability stdio
import std.io as io

fn main() {
    mut br := io.BufReader<io.Stdin>::new(io.stdin())
    mut bw := io.BufWriter<io.Stdout>::new(io.stdout())
    while true {
        match br.read_line() {
            .Ok(.Data(line)) => { _ := bw.write_str(line + "\n") },
            .Ok(.Eof) => { break },
            .Err(_) => { break },
        }
    }
    _ := bw.flush()
}
```

## General-purpose allocation

`std.alloc` provides an explicit allocation layer on top of `Layout`, `layout_of<T>()`, `layout_array<T>(count)`, `Block` (`from_raw_parts(address: *mut u8, size: usize)`, `address() -> *mut u8`), `AllocError` (`InvalidLayout`, `OutOfMemory`, `LimitExceeded`, `Unsupported`), and the `RawAllocator` trait with the `unsafe fn` methods `alloc` and `dealloc`, plus the default methods `alloc_zeroed` and `realloc`. Built-in allocators include `Global` (on top of `sys.pool_alloc_try(usize) -> *mut u8` / `sys.pool_free(*mut u8)` without traps), `System` (OS pages via `mmap`/`munmap` on macOS and Linux, `VirtualAlloc`/`VirtualFree` on Windows, and `Global` as fallback in Wasm), `Capped<A>` (with conditional `Sendable` and `Sync`), `Tracking<A>` (which collects `Stats`), `Bump<A>` (`@resource(dispose)` bump allocator with LIFO reclamation, `BumpMark`/`mark()`/O(1) `rewind(mark)`, `.reset()`, `.release()`, and automatic `dispose(&mut self)`), and `@no_alloc @resource FixedBufAllocator` (stack/caller-buffer bump allocator with in-place `realloc`, `mark`/`rewind`/`reset`, `empty`, `unsafe from_raw_parts`, and safe scoped `with_fixed_buf(&mut buf, f)`).

For typed and borrow-checked memory, `std.alloc` provides:
- **`OwnedBuf<A>`**: `@resource(dispose)` growing byte buffer with `.as_bytes()`, `io.Write`, and `into_allocator`/`buf_into_allocator`.
- **`Arena<A>` and `FrozenArena<A>`**: `@resource(dispose)` chunked arenas with stable `Span` byte handles (`push_bytes`, `push_bytes_aligned`, `push_str`, `alloc_zeroed`, `alloc_aligned`, `read_into_arena`), 12-byte UTF-8 `StrSpan` handles (`alloc_str`, zero-copy `.str(span) -> &str from self`, UTF-8-validated `str_from_span`), and aligned typed `ArenaRef<T>` / `ArenaSlice<T>` (`T: Copy + Storable`: `alloc_val`, `alloc_slice`, `alloc_slice_fill`, `get`, `get_mut`, `slice`, `slice_get`, `slice_get_mut`). `Arena::try_freeze()` / `freeze()` / `freeze_arena()` transfers chunks into a uniquely owned `FrozenArena<A>` that implements `Sendable + Sync` (with an inline 1-chunk fast path and an `A`-allocated packed chunk table for multi-chunk freezes so cross-thread drops never touch `ThreadArena`) and can be reclaimed back with `FrozenArena::thaw()` / `thaw_arena()`.
- **`Pool<T: Storable>` / `Id<T>`**: opaque SoA-backed generational pool (`Default`, conditional `Sendable` and `Sync`). `Id<T>` provides `invalid()`, `is_valid()`, `is_invalid()`, `index()`, `generation()`, `Default`, `Ord`, and `Display`. `Pool<T>` stores live values in a contiguous `[]T` column alongside parallel `entry_ids: []Id<T>`, providing O(1) `insert`, `remove` (swap-remove), `contains`, `at`/`at_mut`, fallible `get`/`get_mut`, disjoint two-element mutation via `with_pair_mut(a, b, f)` (returning `false` if `a == b` or either handle is stale), zero-alloc `ids() -> &[]Id<T> from self`, `values() -> &[]T from self`, `values_mut() -> SliceMut<T> from self`, `retain`/`retain_mut`, `with_capacity`/`reserve`/`capacity`, `clear`, and `for_each`/`for_each_mut`.
- **`SecondaryMap<T, U>` (`where T: Storable, U: Storable`)**: dense-packed generation-checked secondary map keyed by `Id<T>` (`new`, `with_capacity`, `insert`, `get`, `get_mut`, `at`, `at_mut`, `remove`, `contains`, `clear`, `ids`, `values`, `values_mut`, `for_each`, `for_each_mut`, `retain`, `retain_mut`, `Default`, conditional `Sendable` and `Sync`).

## Data-oriented containers

Consistent with Dunder's data-oriented design (no vtables, no `dyn Trait`, no OOP inheritance hierarchies — favoring flat contiguous arrays, tagged `enum`s, explicit function values, and static generic dispatch), the standard library provides `std.sparse`, `std.deque`, and `std.intern` alongside `std.alloc.Pool<T>` and `SecondaryMap<T, U>`:

- **`std.sparse.SparseSet<T>` (`where T: Storable`)**: pairs contiguous `dense_ids: []u32` and `dense_vals: []T` columns with a 2-level 4096-entry paged sparse index (`page_dir` + flat `pages` pool, queryable via `page_count()`, so sparse high entity IDs avoid huge dense allocations). Supports `new`, `with_capacity(cap)`, `len`, `is_empty`, `capacity`, `page_count`, `reserve(additional)`, `clear` (O(`len`), touching only active sparse slots), `contains(id)`, `insert(id, move value) -> Option<T>` (replacing existing entries and returning the previous value), O(1) swap-remove `remove(id) -> Option<T>`, `at`/`at_mut`, `get`/`get_mut`, disjoint mutable pair access `with_pair_mut(a, b, f)`, `retain`/`retain_mut`, contiguous read views `ids() -> &[]u32 from self` and `values() -> &[]T from self`, and `for_each`/`for_each_mut`. Implements `Default`, conditional `Sendable`, and conditional `Sync`, and supports `@resource(dispose)` elements.
- **`std.sparse.BitSet`**: packs boolean flags in contiguous 64-bit words (`[]u64`). Supports `new`, `with_capacity(bits)`, `len` (logical bit span), `is_empty` (true when no bits are set), `clear`, `set(idx)`, `clear_bit(idx)`, `test(idx)`, `toggle(idx) -> bool`, hardware-accelerated `count_ones()`, `ones() -> BitSetOnes` iterator, word-skipping `next_set(from) -> i32` and `prev_set(from) -> i32` (`-1` when none remain), set predicates (`is_disjoint`, `is_subset`, `is_superset`), in-place and allocating set algebra (`union_with`, `intersect_with`, `difference_with`, `symmetric_difference_with`, `symmetric_difference`), and read-only `words() -> &[]u64 from self`. Implements `Default`, `Eq`, `Sendable`, and `Sync`.
- **`std.deque.Deque<T>` and `RingBuf<T>` (`where T: Storable`)**: power-of-2 circular queues with `Default`, conditional `Eq`, `Sendable`, and `Sync`. `Deque<T>` grows dynamically (`push_back`, `push_front`, `pop_front`, `pop_back`, `front`/`front_mut`, `back`/`back_mut`, `get`/`get_mut`, `at`/`at_mut`, `reserve`, `clear`, `for_each`/`for_each_mut`), while `RingBuf<T>` is fixed-capacity bounded (`is_full`, `try_push_back`, `try_push_front`, `push_overwrite -> Option<T>`).
- **`std.intern.StringInterner` and `Sym`**: flat UTF-8 string interner packing all strings in one contiguous byte buffer indexed by 4-byte `Sym` handles (`Copy`, `Eq`, `Ord`, `Hash`, `Display`, `Sendable`, `Sync`, `.index()`, `.as_u32()`, `Sym::from_u32`). `StringInterner` provides `new`, `with_capacity(est_syms, est_bytes)`, `intern(&str) -> Sym`, `lookup(&str) -> Option<Sym>`, `contains(&str)`, zero-copy `get(Sym) -> &str from self`, `try_get(Sym)`, `get_bytes(Sym)`, `sym_len(Sym)`, `len`, `is_empty`, `total_bytes`, and `clear`.

```dunder
import std.sparse as sparse

fn main() {
    mut positions := sparse.SparseSet<i32>::with_capacity(8)
    _ := positions.insert(u32(10), 100)
    _ := positions.insert(u32(42), 250)
    _ := positions.remove(u32(10))
    assert(positions.ids().len == 1 && positions.values()[0] == 250)

    mut active := sparse.BitSet::with_capacity(128)
    active.set(4)
    active.set(70)
    mut count := 0
    for _ in active.ones() {
        count += 1
    }
    assert(count == active.count_ones() && count == 2)
}
```

## Storage and verification

On native targets, arrays allocate memory from a [heap that grows on demand](memory.md#pool-and-costs).
The heap reuses freed blocks within the same size class.
Buffers have unique owners, and explicit clones are independent.
Growth frees the old buffer after the transfer.
Assignment, scope exit, and return free abandoned buffers, including in nested
structs and active enum payloads. `clear` frees the elements' string references
and keeps the buffer itself for the next use.
Pool exhaustion, failed mapping, or an oversized/negative array reservation traps with
status 109. For explicit, trap-free block allocation and arenas, use
[`std.alloc`](#general-purpose-allocation) instead.
Strings are reference-counted and share the heap with arrays.
The allocator reuses blocks per size class. Read [costs and limits](memory.md).

```sh
dunder test tests/suite.ddr
dunder run tests/suites/test_runtime_contracts.ddr -- "$(command -v dunder)"
dunder run tests/suites/test_io.ddr -- "$(command -v dunder)"
dunder run tests/suites/test_alloc.ddr -- "$(command -v dunder)"
```

The tests compare map, set, and sorting against expected values in an
[executable fixture](../tests/fixtures/runtime_contracts/map_set_sort.ddr). They
also test Unicode and NUL, different element widths, deep value copies,
callbacks, and aliasing errors.
SHA-256 is checked against reference vectors and used by the
[Dunder-written compiler's](../selfhost/README.md) Mach-O signing.

In `for item in &mut values`, `item` is an exclusive borrow of the current
array element. The loop can write through the borrow and use `break` or
`continue`. The array's storage remains locked until the end of the loop.

## Low-level system modules

- **`std.simd`**: `@repr(C, align(16), simd)` register-resident 128-bit vectors (`V128`, `F32x4`,
  `F64x2`, `I32x4`, `U32x4`, `U16x8`, `U8x16`) with arithmetic, FMA,
  square root, min/max, `round_to_f32()`, byte swaps, saturating byte operations,
  `swizzle`, safe bounds-checked `from_slice`/`copy_to_slice` across all 7 vector
  types, `load_unaligned`/`store_unaligned` (including `U16x8`), and `U8x16` search
  primitives (`eq`, `gt`, bitwise ops, `any_nonzero`, `movemask`) allocated in
  hardware NEON `Q` registers on ARM64, SSE on x86-64, and scalar fallback on
  Wasm and Xtensa.
- **`std.vm`**: virtual memory and JIT memory management with typed pointers (`Prot`,
  `alloc_rw`/`alloc_jit -> Result<*mut u8, i32>`, `map_file_ro -> Result<*const u8, i32>`,
  `protect`, `protect_rw`, `protect_rx`, `protect_rwx`, `free`, `advise`,
  `jit_write_enable`, `icache_invalidate`, `page_size`).
- **`std.thread`**: OS threads: safe `spawn`/`spawn_with_stack` (`JoinHandle<R>`)
  and `spawn_detached`/`spawn_detached_with_stack`, structured scoped threads
  (`scope`, `scope_ref`, `scope_bytes`, `scope_slice`, `scope_mut_slice`),
  data-parallel helpers (`par_for`, `par_for_shared`, `par_for_slice`,
  `par_for_slice_mut`), low-level `spawn_raw`
  (`extern "C" fn(*mut ffi.c_void) -> *mut ffi.c_void`, `*mut ffi.c_void`),
  `@resource(dispose) ThreadHandle` (`join -> Result<*mut ffi.c_void, i32>` / `detach`),
  `yield_now`, `sleep_ms`, `sleep_us`, `current_id`, `available_parallelism`.
- **`std.sync`**: unified `Arc<T>` & sharded 16-stripe `Published<T>`
  (`from_arc`/`publish_arc`/`load`/`read`), `Mutex<T>` / `MutexGuard<T>`,
  writer-preferring `RwLock<T>` / `RwLockReadGuard<T>` / `RwLockWriteGuard<T>`,
  `Condvar`, reusable `Barrier` / `BarrierWaitResult`, `WaitGroup`, `Semaphore`,
  `CancelToken`, channels, refcounted `AtomicI64`/`AtomicU32`/`AtomicBool`,
  inline zero-heap `AtomicU32Cell`/`AtomicI64Cell`/`AtomicU64Cell`/`AtomicBoolCell`
  with `MemOrder` & `sync.fence`, `@repr(align(64)) CachePadded<T>`, and one-time
  initialization (`Once`, `OnceU64`, `OncePtr` for `*mut ffi.c_void`,
  `OnceCell<T>`, `StaticOnce`, `StaticOnceU64`, `StaticOncePtr`).
- **`std.mem`**: safe ownership-preserving `swap`, `replace`, `take`, and
  `forget`.
- **`sys`**: `exit`, `fuzz_cov_ptr() -> *const u8`, `fuzz_cov_word`,
  `atomic_*_u32(*mut u32, ...)`, `atomic_fence`, `icache_invalidate(*mut u8, usize)`,
  and `fp_get_control`/`fp_set_control`/`fp_get_flush_to_zero`/`fp_set_flush_to_zero`/
  `fp_get_rounding`/`fp_set_rounding` (`FpRounding`).
