# Dunder Concurrency (`task scope`, `std.thread`, `std.sync`) & FFI Reference (2.9.1)

## Structured concurrency (`task scope`)

Prefer `task scope` for structured fork-join parallelism. Every spawned task is guaranteed to finish before the scope exits (in strict LIFO order, before outer `defer`/`dispose`):

```dunder
capability network

struct Job { url: string, id: i32 }
struct Workspace { scratch: []u8 }

fn init_ws() -> Workspace { Workspace { scratch: [] } }

fn worker(job: Job, ws: &mut Workspace, prefix: &string) -> i64 {
    ws.scratch.clear()
    i64(job.id + prefix.len)
}

fn run_batch(jobs: []Job, prefix: string) -> i64 {
    task scope pool(4, init_ws, shared prefix) with (network) arena 4 * 1024 * 1024 {
        mut handles: []Task<i64> = []
        for j in move jobs {
            handles.push(pool.spawn(worker, move j))
        }
        mut sum: i64 = 0
        for h in move handles {
            sum += h.join() // .join() consumes Task<i64>
        }
        sum
    }
}
```

- **Scope forms**: `task scope name` (default 4 workers), `name(N)`, `name(N, init_ws)`, `name(shared x)`, `name(shared &x)`, `name(N, init_ws, shared x)`. Optional `with (filesystem, network, process, stdio)` delegates a subset of the module's capabilities; optional `arena <bytes>` sets per-worker arena size.
- **Zero-copy `shared` contract**: passing `shared &x` (explicit reference) or passing a `Sync` `@resource` / `@resource(dispose)` handle (or struct/rvalue containing one, such as `Arc<T>`, `Published<T>`, `RwLock<T>`, `FrozenArena<A>`) borrows the value zero-copy directly across the scope without cloning or triggering `dispose()`, locking `x` in MIR2 borrowck (`E4003` on move or mutation inside the scope) until `TaskScopeJoin` (including early `return`/`break`/`continue`). Plain non-resource by-value `shared x` keeps isolated snapshot semantics.
- **Worker constraints**:
  - Must be a named safe function (no closures across task boundaries; generic specialization like `work<string>` is allowed).
  - Takes at most **one** `Sendable` input argument (group multiple fields into a struct/tuple), plus optional `ws: &mut Workspace` and `shared_arg: &SharedType`.
  - Unit-returning workers may be spawned without storing a handle.
  - `pool.wait_any(&handles) -> i32` returns the index of the first completed task (or `-1`).
- **`Task<R>`**: 8-byte move-only handle (non-`Clone`, non-`Sendable`); `.join()` consumes `move self`.
- **`Sendable` & `Sync`**:
  - Derived structurally for transparent structs/enums/tuples/arrays.
  - Non-`@resource` `opaque struct`: safe `impl Sendable for T {}` / `impl Sync for T {}` allowed (verified by compiler).
  - `@resource`, raw pointers, or interior mutability: requires `capability unsafe` and `unsafe impl Sendable for T {}` / `unsafe impl Sync for T {}`.
- `task scope` uses persistent worker thread pools across native targets (`arm64-macos`, `arm64-linux`, `x86_64-linux`, `x86_64-windows`, `arm64-ios`, `arm64-android`; not Wasm or `--runtime-profile`).

## Safe OS threads (`std.thread`)

When you need independent thread lifetimes outside a lexical `task scope`, use safe `std.thread` (no `capability unsafe` required):

- `thread.spawn<T: Sendable, R: Sendable>(entry: fn(move T) -> R, move arg: T) -> Result<JoinHandle<R>, i32>` (and `spawn_with_stack(stack_bytes, entry, move arg)`)
- `thread.spawn_detached<T: Sendable>(entry: fn(move T), move arg: T) -> Result<(), i32>` (and `spawn_detached_with_stack`)
- Structured scoped threads (auto-joined on scope exit):
  - `thread.scope(fn(s: &mut Scope) -> R)`
  - `thread.scope_ref(&shared, fn(s: &mut RefScope<T>) -> R)` (`T: Sync + Storable`, borrows `&T` across threads)
  - `thread.scope_bytes(&data, fn(s: &mut BytesScope) -> R)` (borrows `&[]u8` / `spawn_range` / `run_range`)
  - `thread.scope_slice<T: Sync + Storable, R>(&data, fn(s: &mut SliceScope<T>) -> R)` (borrows `&[]T` / `spawn_range` / `run_range` / `spawn` / `run`)
  - `thread.scope_mut_slice<T: Sendable + Storable, R>(&mut data, fn(s: &mut MutSliceScope<T>) -> R)` (disjoint `&mut [T]` ranges via `spawn_range` / `run_range`; returns `.Err(16)` on overlap, `.Err(22)` on OOB)
  - All scoped `spawn*` methods return `@resource(dispose) ScopedJoinHandle<R>`.
- Data-parallel fork-join helpers: `thread.par_for(start, end, workers, fn(i32, i32))`, `thread.par_for_shared(&shared, start, end, workers, fn(&C, i32, i32))`, `thread.par_for_slice(&data, &shared, workers, fn(&[]T, &C, i32))`, `thread.par_for_slice_mut(&mut data, &shared, workers, fn(&mut [T], &C, i32))` (all return `Result<(), i32>`).
- `JoinHandle<R>`: `.join(move self) -> Result<R, i32>`, `.detach(move self) -> Result<(), i32>`
- Utilities: `thread.yield_now()`, `thread.sleep_ms(ms)`, `thread.sleep_us(us)`, `thread.current_id() -> u64`, `thread.available_parallelism() -> usize`
- Low-level raw threads (`capability unsafe`): `thread.spawn_raw` / `spawn_raw_with_stack` (`entry: extern "C" fn(*mut ffi.c_void) -> *mut ffi.c_void`, `arg: *mut ffi.c_void`) returning `ThreadHandle` (`.join() -> Result<*mut ffi.c_void, i32>`, `.detach()`).

## Concurrency priority ladder (DOD)

Choose the lightest primitive that fits the lifetime and sharing pattern:

1. **`task scope`** (`shared &x` / `shared handle` + per-worker `Workspace`) — structured fork-join parallelism with zero refcounting or locks.
2. **`thread.scope_ref` / `scope_bytes` / `scope_slice` / `scope_mut_slice` / `par_for*`** — scoped threads and parallel slice loops borrowing `&T`, `&[]T`, or disjoint `&mut [T]` directly from the stack with zero cloning.
3. **`channel<T>` / `Published<T>` / inline `Atomic*Cell` + `CachePadded<T>`** — lock-free message passing, snapshot publication, and cache-line-padded atomic counters/flags.
4. **`Arc<T>`** — *only* for coarse-grained immutable shared state that genuinely outlives any lexical scope.

**Do NOT write `Arc<Mutex<T>>` or wrap any refcounted `std.sync` handle in `Arc<...>` (`W1009`)**: unlike Rust, every refcounted `std.sync` handle (`Mutex`, `RwLock`, `Barrier`, `WaitGroup`, `AtomicI64`, `AtomicU32`, `AtomicBool`, `Sender`, `Receiver`, `Published`, `Condvar`, `Semaphore`, `CancelToken`, `Once`, `OnceU64`, `OncePtr`, `OnceCell`, `Arc`) is already heap-allocated and internally reference-counted. Share handles directly via `.clone_handle()` (or `.clone_sender()` / `.clone_receiver()` on channels). Inline value atomics (`Atomic*Cell`) and `CachePadded<T>` are NOT refcounted handles and may be embedded directly in structs, `[]T`, or `Arc<T>` without triggering `W1009`.

## `std.sync` primitives (futex + `SyncSlab`, 0-FD channels)

```dunder
import std.sync as sync

// Mutex<T> owns its protected value (T: Sendable + Storable)
m := sync.Mutex<i64>::new(0)
{
    mut g := m.lock()        // RAII MutexGuard<i64> (@resource(dispose))
    cur: i64 = g.get()
    r := g.get_mut()         // &mut i64; for structs, `g.get_mut().field = val` works directly
    r = cur + 1
} // unlocked automatically on scope exit (or call g.unlock())
```

- **`Arc<T: Sendable + Sync + Storable>`**: lock-free atomic-refcounted immutable shared ownership (`Arc<T>::new(move v)`, `.clone_handle()`, `.as_ref() -> &T from self`, `.get()`, `.strong_count()`, `.ptr_eq(&other)`, `.get_mut() -> Option<&mut T> from self`, `.try_unwrap(move self) -> Result<T, Self>`). Shares the same backing header as `Published<T>` for zero-copy snapshot interop.
- **`Published<T: Sendable + Sync + Storable>`**: lock-free snapshot publication backed by 16 64-byte-padded reader stripes and unified `Arc<T>` payloads (`Published<T>::new(move v)`, `Published<T>::from_arc(move snap)`, `.clone_handle()`, `.publish(move next)`, `.publish_arc(move snap)`, `.load() -> Arc<T>`, `.read() -> ReadGuard<T>`, `ReadGuard::get() -> &T from self`).
- **`Mutex<T>` / `MutexGuard<T>`**: `Mutex<T>::new(move v)`, `.clone_handle()`, `.lock() -> MutexGuard<T> from self`, `.try_lock() -> Option<MutexGuard<T>> from self`; guard methods `.get() -> &T`, `.get_mut() -> &mut T`, `.unlock(move self)`.
- **`RwLock<T: Sendable + Sync + Storable>` / `RwLockReadGuard<T>` / `RwLockWriteGuard<T>`**: writer-preferring reader-writer lock (futex on POSIX, `SRWLOCK` on Windows): `RwLock<T>::new(move v)`, `.clone_handle()`, `.read() -> RwLockReadGuard<T> from self`, `.try_read()`, `.write() -> RwLockWriteGuard<T> from self`, `.try_write()`; RAII guards expose `.get()` (and `.get_mut()` on write guard) plus `.unlock(move self)`.
- **`Condvar`** (non-generic struct with generic wait methods): `Condvar::new()`, `.clone_handle()`, `.wait<T>(&mut guard)`, `.wait_timeout_ms<T>(&mut guard, ms) -> bool`, `.notify_one()`, `.notify_all()`.
- **`Barrier` / `BarrierWaitResult`**: reusable generation-safe thread barrier (`Barrier::new(parties)`, `.clone_handle()`, `.parties() -> i32`, `.wait() -> BarrierWaitResult` with `.is_leader() -> bool`).
- **`WaitGroup`**: dynamic task completion counter (`WaitGroup::new()`, `.clone_handle()`, `.add(delta)`, `.done()`, `.count() -> i32`, `.wait()`, `.wait_timeout(timeout_ms) -> bool`).
- **Channels (`channel<T: Sendable>(cap) -> (Sender<T>, Receiver<T>)`)**:
  - `Sender`: `.clone_sender()`, `.send(move v)`, `.try_send(move v)`, `.send_timeout`, `.send_cancel`, `.close()`, `.attach_waker`.
  - `Receiver`: `.clone_receiver()`, `.recv() -> Option<T>`, `.try_recv() -> TryRecv<T>`, `.recv_timeout`, `.recv_cancel`, `.attach_waker`.
  - `select2` / `select2_cancel`, `select_ready` / `select_ready_cancel`.
- **`Semaphore` / `CancelToken`**: `Semaphore::new(n)` (`.acquire()`, `.try_acquire()`, `.acquire_permit()`, `.release()`), `CancelToken::new()` (`.child()`, `.cancel()`, `.is_cancelled()`, `.on_shutdown_signals()`, `.wait()`, `.wait_timeout(ms)`).
- **Refcounted handle atomics**: `AtomicI64`, `AtomicU32`, `AtomicBool` (`.new`, `.clone_handle`, `.load`, `.store`, `.swap`, `.compare_exchange -> (bool, T)`, `.fetch_add`, `.fetch_sub`).
- **Inline zero-heap value atomics & padding**:
  - `MemOrder` (`.Relaxed`, `.Acquire`, `.Release`, `.AcqRel`, `.SeqCst`) and `sync.fence(order: MemOrder)`.
  - `@resource` (non-`Copy`, zero-drop, zero-heap) `AtomicU32Cell` (4B), `AtomicBoolCell` (4B), `AtomicI64Cell` (8B), `AtomicU64Cell` (8B): `new`, `load(order)`, `store(val, order)`, `swap(val, order)`, `compare_exchange(exp, des, success, failure) -> (bool, T)`, `fetch_and`, `fetch_or`, `fetch_xor`, `into_inner` (plus `fetch_add`, `fetch_sub`, `get_mut` on integer cells).
  - `@repr(align(64)) CachePadded<T>`: 64-byte cache-line-aligned wrapper preventing false sharing across threads (`CachePadded::new(move v)`, `.get() -> &T from self`, `.get_mut() -> &mut T from self`, `.into_inner(move self) -> T`).
- **One-time init**: `Once`, `OnceU64`, `OncePtr` (`*mut ffi.c_void`), `OnceCell<T>`, plus `.bss`-compatible `StaticOnce`, `StaticOnceU64`, `StaticOncePtr` (`*mut ffi.c_void`, valid in module-level `static`).

## Foreign Function Interface (FFI) & `unsafe`

Requires `capability unsafe` at line 1 of the module. Use typed FFI syntax (do NOT use deprecated untyped `ptr`, `ptr(...)`, `addr(...)`, `load_*`/`store_*` (`W1010`), removed `ffi.from_ptr*`, or invalid `ptr<T>`, `sizeof`, `cstr()`, `@c_layout`, or `@extern`):

```dunder
capability unsafe
import std.ffi as ffi

extern type VkDevice_T                      // unsized opaque C type; only behind *const/*mut

@repr(C)
struct Header {
    tag: u8,
    len: u32,
    data: *const u8,
}

@repr(C)
union Value {
    f: [f32; 4],
    i: [i32; 4],
}

@repr(i32)
enum CStatus {                              // OPEN C enum: match requires `_` arm
    Ok = 0,
    Err = -1,
}

@link("c")                                  // or @link(macos = "...", linux = "...", windows = "..."), @link(framework = "Metal")
extern "C" {                                // ABI: "C" or "system" (Win64 on Windows, C elsewhere)
    fn strlen(s: *const ffi.c_char) -> usize
    @link_name("snprintf")
    fn c_snprintf(buf: *mut ffi.c_char, cap: usize, fmt: *const ffi.c_char, ...) -> ffi.c_int
    static mut environ: *mut *mut ffi.c_char
}

extern "C" fn on_event(ctx: *mut ffi.c_void, code: i32) { ... } // Option<extern "C" fn(...)> is null-optimized

fn demo() {
    unsafe {
        h := Header { tag: 1, ..ffi.zeroed() }
        p: *const Header = addr_of(&h)
        _ := p.read()
        view := bytes_view(&h, p.cast<u8>(), size_of(Header)) // owner-bound &[]u8
        _ := strlen(c"dunder".as_ptr())
    }
}
```

- **Typed raw pointers**: `*const T`, `*mut T` (note `*mut T` does not implicitly coerce to `*const T`; call `.cast_const()`).
  - Safe methods: `.is_null()`, `.addr()`, `.cast<U>()`, `.cast_const()`, `.cast_mut()`.
  - Unsafe dereference & zero-copy fields: inside `unsafe`, `*p`, `(*p).field`, `p.field`, `p.field = v`, `(*p).field = v`, `p.x += 1`, and `addr_of_mut(p.field)` access/mutate fields directly at offset without copying the enclosing struct (writes through `*const T` are rejected `E4002`; non-`Copy` field overwrites run drop; call methods via `(*p).method()` so raw-ptr methods never collide).
  - Unsafe methods: `.add(n)`, `.sub(n)`, `.offset(n)`, `.byte_add(n)`, `.read()`, `.write(v)`, `.read_unaligned()`, `.write_unaligned(v)`, `.as_ref(&owner)`, `.as_mut(&mut owner)`.
- **Layout & memory helpers**: `size_of(T)`, `align_of(T)`, `offset_of(T, field)`, `needs_drop(T) -> bool` (all valid in `const` and generics), `addr_of(&x)`, `addr_of(&mut x)` / `addr_of_mut(x)`, `bytes_view(&owner, p, len) -> &[]u8`, `slice_view(&owner, p, len) -> &[]T`, `slice_view_mut(&mut owner, p, len) -> &mut [T]`, `ffi.zeroed<T>()`, `ffi.null<T>()`, `ffi.null_mut<T>()`, `ffi.from_addr<T>(usize)`, `ffi.from_addr_mut<T>(usize)`, `ffi.copy_bytes(dst, src, count)` (overlap-safe), `ffi.zero_bytes(dst, count)`. (`ffi.from_ptr`/`ffi.from_ptr_mut` were removed; use typed pointers directly or `.cast_const<T>()`/`.cast_mut<T>()` on legacy `ptr`.)
- **Function pointers & `ffi_fn`**: `extern "C" fn` supports `.addr() -> usize` and `.as_ptr() -> *const ffi.c_void`; `Option<extern "C" fn(...)>` is null-optimized and supports `= .None` in `static mut`. Convert a dynamic symbol pointer (`*mut ffi.c_void`, `*const T`, or `usize`) to a typed function inside `unsafe` with `ffi_fn<FnType>(sym)` (or via an explicitly typed binding `f: FnType = ffi_fn(sym)`); calling a raw pointer directly is rejected (`E3001`).
- **C strings & UTF-8 pointers**: `c"literal"` (`&ffi.CStr`, `.as_ptr() -> *const ffi.c_char`, `.len()`), `w"literal"` (`&ffi.WStr`, `.as_ptr() -> *const u16`), owned `ffi.CString` (`.as_ptr() -> *const ffi.c_char`) / `ffi.WString` (`.as_ptr() -> *const u16`) accepting `&str`, `ffi.c_strlen(*const ffi.c_char)` / `ffi.from_cstr*(*const ffi.c_char)` / `ffi.c_wstrlen(*const u16)` / `ffi.from_wstr*(*const u16)`, `ffi.cstr_to_string(p)`. For length-delimited C APIs, `string.as_ptr()` and `&str.as_ptr()` return `*const u8` (not NUL-terminated).
- **Layout attributes**: `@repr(align(N))` (power-of-two `N`, including on generic structs), `@repr(C)`, `@repr(C, packed)`, `@repr(C, packed(N))`, `@repr(C, align(N))`, `@repr(<int>)` for open C enums (`from_raw`/`try_from_raw`/`to_raw`).
- **`extern` block attributes**: `@link(...)` (`weak = true`, `delay = true`), member attrs `pub`, `@link_name("sym")`, `@weak`, `@delay`, `@thread_safe`, `@requires(...)`. Functions inside `extern` blocks are implicitly unsafe (omit `unsafe` before `fn`); call them inside `unsafe { ... }`.
- **Dynamic loading**: `std.dl` (`@resource(dispose) Library::open`, `.raw_handle() -> *mut ffi.c_void`, `.symbol -> Result<*mut ffi.c_void, string>`, `load_required_symbols`, `load_optional_symbols`, `ProcResolver`/`ProcChain` with `*mut ffi.c_void` handles/contexts and `*const ffi.c_char` names).
- **Exporting & linking native libraries**: mark C-ABI entry points with `@export("sym_name") extern "C" fn ...` (or `extern "system"`, requires `capability unsafe`) and build with `dunder build --staticlib` (`.a`/`.lib`, emitting dead-strippable Mach-O `MH_SUBSECTIONS_VIA_SYMBOLS` and ELF per-function `.text.<sym>` sections), `dunder build --dylib` (`.dylib`/`.so`/`.dll`), `--kind <bin|staticlib|dylib>`, or `kind = "staticlib" | "dylib"` in `dunder.toml`. Internal helpers remain local/hidden so multiple Dunder static libraries link cleanly into one host binary. Consume local shared libraries cross-platform with bare `@link("mylib")` plus `-L <dir>` / `--lib-dir <dir>`, `--link <path>`, or `[native] lib_dirs = [...]` in `dunder.toml` (supports runtime `delay = true` thunks on Windows): Dunder verifies target architecture and exported symbols at compile time (`E5003` with `"did you mean"` suggestions on both `build` and `check`), injects the matching RPATH automatically (`@executable_path`, `@loader_path`, `@executable_path/../Frameworks`, `$ORIGIN`), and stages the library beside the output binary (or inside `Contents/Frameworks/` for `--app`; opt out with `--no-stage` or `stage = false`).
- **Dependency policy**: external dependencies with reachable `@link` items on the active target require explicit `native_libs = ["..."]` in the consumer's `dunder.toml` (`E5003`).
