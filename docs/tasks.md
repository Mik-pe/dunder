# Isolated tasks

`task scope`, `.spawn`, and `.join()` run across OS worker threads served by a
persistent elastic worker pool (`__dunder_rt_task_spawn` / `__dunder_rt_task_wait`,
caching up to 64 detached workers with recycled `ThreadArena`s, emitted only when
a binary spawns tasks): `pthread` on ARM64/macOS (`libc`, 8 MiB stack),
ARM64/Linux, and x86-64/Linux (`libpthread`), and `CreateThread` +
`SRWLOCK`/`CONDITION_VARIABLE` on x86-64/Windows (native Windows runtime
verification of the Win64 codegen is tracked in [Next steps](next-steps.md)).
Reachable task operations on the Wasm targets (`wasm32`, `wasm32-wasi`) are
rejected before code emission, and `--runtime-profile` rejects any compiled
function body that contains `task scope`.

```dunder
fn sum(values: []i64) -> i64 {
    mut total: i64 = 0
    for value in &values { total = total + value }
    total
}

fn main() {
    task scope jobs {
        first: Task<i64> = jobs.spawn(sum, [1, 2, 3])
        second := jobs.spawn(sum, [10, 20])
        print(first.join())
        print(second.join())
    }
}
```

The program prints `6` and `30`. If the capacity is omitted in
`task scope jobs { ... }` (or `task scope jobs(shared cfg) { ... }`), the default
value `4` is used; with an explicit parameter, a positive `i32` value is given as
`task scope jobs(N)` (values below `1` trigger trap `112`). The capacity sizes
the scope's workspace slots (`clamp(N, 1, 16)`), while each `.spawn(...)`
allocates its own `TaskNode` and dispatches work to a pooled worker thread that
is later awaited by `.join()` or when the scope closes (`TaskScopeJoin`). A standalone expression
statement call `jobs.spawn(worker, arg)` (or `jobs.spawn(worker)`) where
`worker` returns `()` runs without a result handle and is awaited at
`TaskScopeJoin`. `jobs.wait_any(&tasks)` takes a `[]Task<T>` (or a borrow of it)
and returns the index of the first completed job, or `-1` for an empty list.

### Capability-gated I/O scopes and configurable arena size

Pure computation scopes (`task scope jobs`) forbid I/O and unsafe calls. A scope
can instead explicitly grant subsets of the module's own capabilities
(`filesystem`, `network`, `process`, `stdio`) and an optional per-worker arena
size with:

```dunder
capability network, filesystem

fn worker() -> i32 { 42 }

fn main() {
    task scope workers(4) with (network, filesystem) arena 8 * 1024 * 1024 {
        task := workers.spawn(worker)
        print(task.join())
    }
}
```

Audited bindings in `std.net`, `std.fs`, `std.crypto`, `std.time`, `std.sync`,
and the `sqlite` package are marked `@thread_safe` so they may be called from
workers with the corresponding granted capability, whereas arbitrary C FFI is
still rejected without `unsafe`. `arena <size>` is checked by the frontend and
currently acts as an advisory clause (each worker thread allocates its own
`ThreadArena` on demand instead). For in-memory coordination across threads,
[`std.sync`](standard.md#modules) provides bounded channels via
`channel<T>(capacity)` (`Sender<T>`/`Receiver<T>` and `select2`/`select2_cancel`),
`Mutex<T>` / `@resource(dispose) MutexGuard<T>`, writer-preferring `RwLock<T>` /
`RwLockReadGuard<T>` / `RwLockWriteGuard<T>`, `Condvar`, reusable `Barrier`,
`WaitGroup`, `Arc<T>` (lock-free atomic-refcounted immutable shared ownership),
updatable frozen snapshots (`Published<T>` sharing `Arc<T>`'s backing header
with 16-stripe padded reader counts, `from_arc`/`publish_arc`/`load`, and
`ReadGuard<T>`), `Semaphore`, `CancelToken`
(integrated with [`std.signal`](standard.md#modules)), refcounted handle atomics
(`AtomicI64`, `AtomicU32`, `AtomicBool`), inline zero-heap value atomics
(`AtomicU32Cell`, `AtomicI64Cell`, `AtomicU64Cell`, `AtomicBoolCell` with
`MemOrder` and `sync.fence`), 64-byte `CachePadded<T>`, and one-time
initialization (`Once`, `OnceU64`, `OncePtr`, `OnceCell<T>`, plus zero-allocation
`StaticOnce`, `StaticOnceU64`, and `StaticOncePtr`). For standalone OS threads
(e.g., custom worker pools, long-lived background threads, or FFI callbacks),
[`std.thread`](standard.md#modules) provides safe `spawn` / `spawn_with_stack`
(returning `Result<JoinHandle<R>, i32>`), `spawn_detached` /
`spawn_detached_with_stack`, structured scoped threads (`scope`,
`scope_ref`, `scope_bytes`, `scope_slice`, `scope_mut_slice`,
`ScopedJoinHandle<R>`), and data-parallel helpers (`par_for`,
`par_for_shared`, `par_for_slice`, `par_for_slice_mut`), alongside low-level
`spawn_raw`,
`@resource(dispose) ThreadHandle` (`join`/`detach`), `yield_now`, `sleep_ms`,
`sleep_us`, `current_id`, and `available_parallelism`.

Result values are retained until the scope ends or are taken over once by
`.join()`.

## Owners and result handles

The scope owns the jobs' dispatch groups, worker arenas, and pending results.
It always waits for all active jobs and unmaps worker arenas in strict **LIFO
unwinding order** — **before** outer `defer` blocks and outer
`@resource(dispose)` methods run or parent-owned values are dropped. This applies
to normal block exit, `return`, `?`, `break`, and `continue`. A result that is
never requested does not need to be copied back from the worker.

`Task<R>` is a typed, 8-byte movable handle (`move_only`, not `Clone`). It
requires no heap allocation of its own, can be stored in arrays (`[]Task<R>`)
and `Option<Task<R>>`, and can be moved into functions taking `move Task<R>`,
while `for t in move tasks` moves elements out one at a time. `task.join()`
consumes the handle under Dunder's ordinary ownership and move rules: a second
`.join()`, attempting to call `.join()` through `&Task<R>`, `tasks[i].join()`
without `.remove(i)`, or `task.clone()` is stopped at compile time. The result
value is moved to the caller and outlives the scope just like other owned
values.

If a `Task<R>` handle is returned out of an already-closed `task scope`,
`.join()` checks the closed flag in the scope header (`[scope_hdr + 72]`) and
exits cleanly with status `112` instead of reading freed memory. The scope name
is a lexical capability that may only be used with `.spawn(...)` and
`.wait_any(...)`; it cannot be copied, borrowed, or escape its block.

Ordinary worker parameters read borrowed snapshots. `move` parameters take over
their job-owned input. `.spawn` and shared task data are explicit isolation
boundaries: the runtime may need to copy data between separate worker arenas.
These isolation copies are distinct from ordinary function calls, which borrow.

## Reusable workspace

```dunder
struct Workspace { values: []i32 }
fn initialize() -> Workspace { Workspace { values: [] } }

fn work(n: i32, ws: &mut Workspace) -> i32 {
    ws.values.clear()
    for i in 0..n { ws.values.push(i) }
    ws.values.len
}

fn main() {
    task scope jobs(2, initialize) {
        a := jobs.spawn(work, 20)
        b := jobs.spawn(work, 30)
        print(a.join() + b.join())
    }
}
```

The second argument to the scope is a named safe function with no parameters
that returns an owned record. The runtime calls it once per created worker
arena. When a job in the same scope receives a free arena, it also gains
exclusive access to its workspace through its second parameter. Field values and
array capacity persist when the next job begins. Which arena a job receives
depends on capacity and collection order. Computations that must produce the
same answer across different worker counts need to reset their local analysis
state before the job.

The workspace is created and stays in the worker arena. The compiler checks the
initializer's transitive effects and all stored types, even in opaque records.
Numbers, local strings, enums (including payload enums such as `Result`),
allowed arrays, record fields, and `@resource(dispose)` fields owned per worker
(for example, a dedicated `sqlite.Database` connection) are supported — the
latter have their `dispose()` run on the owner thread when the scope closes. By
contrast, addresses, local borrows, callbacks, and task handles are rejected.
Separate scopes own separate workspaces.

## Shared readable input

`task scope jobs(limit, shared world)` (or `task scope jobs(shared world)` with
default capacity `4`) makes `world` readable as `world: &World` across every
worker in the scope. The value must satisfy **`Sendable + Sync`** (for example,
a transparent record, an `opaque struct` with verified `impl Sendable`/`impl Sync`,
or a `Sync` `@resource` handle such as `sync.Arc<T>`, `sync.Published<T>`,
`sync.RwLock<T>`, or `alloc.FrozenArena<A>`). The same **`T: Sendable + Sync`**
requirement applies to `std.sync.Published<T>` so that non-thread-safe resources
such as `fs.File`, `TcpStream`, or `sqlite.Database` can never be shared via
concurrent `&T` borrows. For a scope with a workspace, write
`task scope jobs(limit, initialize, shared world)` and the parameters become
`(input: Job, workspace: &mut Workspace, world: &World)`.

`shared` supports two modes depending on the argument:

- **Zero-copy borrowck-pinned reference (`shared &world`, or any `@resource` /
  `@resource(dispose)` `Sync` value/rvalue/struct containing one)**: `mir_build`
  passes a direct `&World` reference (`SHARED_DIRECT_REF`) without cloning or
  invoking `dispose()` (pinning rvalues in an outer lexical wrapper dropped
  after `TaskScopeJoin`). MIR2 borrow checking keeps the shared binding locked
  until `TaskScopeJoin` across normal exits and early `return`/`break`/`continue`,
  rejecting moves or mutations of the shared place inside the scope (`E4003`).
- **Isolated snapshot (plain non-resource by-value `shared world`)**: preserves
  backwards-compatible snapshot semantics — the parent may modify its original
  value after opening while native code generation deep-clones an isolated
  snapshot at `TaskScopeEnter` and frees it at `TaskScopeJoin` once all workers
  have finished.

On native targets, string and owned `Fn` `ClosureEnv` reference counts
(`rc > 0`) are updated atomically (`ldxr`/`stxr` and `ldaxr`/`stlxr` on ARM64,
`lock xadd` on x86-64) with a sound non-atomic `rc == 1` drop fast path (plain
TSO load on x86-64, `ldar` acquire load on ARM64) when releasing a uniquely
owned value; the runtime also uses the following sentinel states:

| RC value (`[ptr - 8]`) | Meaning | `retain` | `release` |
| --- | --- | --- | --- |
| `rc > 0` | Active reference count (atomic on native targets; `rc == 1` fast-path drop) | `rc += 1` | `rc -= 1`, free at `0` |
| `rc == 0` | Static/immortal literal | no-op | no-op |
| `rc == -1` | Freed-object trap (UAF/double-free protection) | trap (`110`) | trap (`110`) |

**`Sync` and isolation precondition:** `string`, `[]T`, `Map`, and `Set` are
`Sync` because immutable borrows cannot mutate them concurrently and string RC
updates are atomic. When the scope closes, all jobs are awaited before the
borrow lock ends or the snapshot is freed.

## What a worker may use

Spawning requires a named safe Dunder function (including specialized generic
functions such as `jobs.spawn(work<string>, arg)`). Beyond any
`workspace: &mut Workspace` and `world: &World` from the scope, a worker — and
therefore `.spawn` — takes **at most one** safe (`Sendable`) value argument (an
ordinary read parameter `T` or an owning `move T`). When a task needs multiple
inputs, they are grouped in a `Sendable` struct (or a `Sendable` tuple):

```dunder
struct JobInput {
    id: i32,
    label: string,
}

fn process_job(input: JobInput) -> string {
    f"{input.id}:{input.label}"
}

fn example() {
    task scope jobs {
        job := jobs.spawn(process_job, JobInput { id: 1, label: "dunder" })
        print(job.join())
    }
}
```

Input and return types must satisfy the built-in compiler-proven trait
[`Sendable`](syntax.md#traits-and-impl-trait-for-type) (ownership transfer
between threads), while shared references across thread boundaries
(`Published<T>` and `task scope (shared ...)`) additionally require
[`Sync`](syntax.md#traits-and-impl-trait-for-type):

- Primitive numbers, `bool`, `rune`, `()`, `string`, and payloadless enums are both `Sendable` and `Sync`.
- Payload enums (including `Result<T, E>`), owned/fixed arrays (`[]T`, `[T; N]`), transparent structs, and tuples inherit `Sendable` and `Sync` structurally from their parts.
- **Verified safe `impl Sendable / Sync for Type {}`**: allowed in safe modules (without `capability unsafe`) for non-`@resource` `opaque struct` types (e.g., `Map<K, V>`, `Set<K>`, `MethodIndex`, `toml.Tree`, `alloc.Pool<T>`, `alloc.SecondaryMap<T, U>`, `deque.Deque<T>`, `deque.RingBuf<T>`, `intern.StringInterner`) and generic wrappers (`Reverse<T>`, `alloc.Capped<A>`, `sync.CachePadded<T>`); the compiler structurally checks every private field and rejects `@resource` and raw pointers (`*const T`, `*mut T`, and deprecated `ptr`).
- **`unsafe impl Sendable / Sync for Type {}`** (requires `capability unsafe`): required for unchecked overrides (`@resource`, raw pointers, or interior mutability). Movable handle resources such as `TcpStream`, `TcpListener`, `UdpSocket`, `fs.File`, `sqlite.Database`, and `thread.ThreadHandle` have `unsafe impl Sendable` with strict `move` transfer (the sender's ownership slot is zeroed) but are **not** `Sync`, whereas thread-safe handles and immutable views such as `sync.Sender<T>`, `sync.Receiver<T>`, `sync.Arc<T>`, `sync.Mutex<T>`, `sync.RwLock<T>`, `sync.Condvar`, `sync.Barrier`, `sync.WaitGroup`, `sync.Published<T>`, `sync.Semaphore`, `sync.CancelToken`, `sync.AtomicI64`, `sync.AtomicU32`, `sync.AtomicBool`, inline `sync.Atomic{U32,I64,U64,Bool}Cell`, `sync.Once`, `sync.OnceU64`, `sync.OncePtr`, `sync.OnceCell<T>`, `sync.StaticOnce`, `sync.StaticOnceU64`, `sync.StaticOncePtr`, `alloc.FrozenArena<A>`, `fs.Mmap`, and `net.Waker` declare both `unsafe impl Sendable` and `unsafe impl Sync`.

Borrows, raw pointers (`*const T`, `*mut T`, and deprecated `ptr`), function values/closures, scratch views,
`Task<R>`, and unclassified `@resource` or `opaque struct` types are neither
`Sendable` nor `Sync` and are statically rejected. Strings, payload enums, and
compound arrays go through dedicated isolated deep cloning so each thread gets
completely separate allocations with its own reference counting in its arena
without shared non-atomic counters. Cross-thread primitives in `std.sync`
(`AtomicI64`, `AtomicU32`, `AtomicBool`, `Arc<T>`, `Mutex<T>`, `RwLock<T>`,
`Condvar`, `Barrier`, `WaitGroup`, `Semaphore`, `CancelToken`, `channel<T>`
with `Sender`/`Receiver`, `Published<T>`, and `Once`/`OnceU64`/`OncePtr`/`OnceCell<T>`)
allocate their shared state off thread-local arenas via a lock-free `SyncSlab`
allocator backed by 64 KiB page-allocated blocks (ABA-safe free lists across
7 size classes up to 4 KiB, falling back to direct OS page mappings for larger
buffers such as channel rings and `std.net.Waker` state) and sleep/wake using
OS futexes (`__ulock_wait`/`__ulock_wake` on Darwin, `SYS_futex` on
Linux/Android, and `SRWLOCK`/`WaitOnAddress` on Windows) — never from a
thread-local memory pool. `StaticOnce`, `StaticOnceU64`, `StaticOncePtr`,
inline `Atomic*Cell` types, and `CachePadded<T>` store their state inline
without heap allocation.

The worker may use local borrows, strings, scratch, and allocation in its own
runtime as well as the capabilities explicitly granted via the scope's
`with (...)` clause. Otherwise, the transitive effect analysis rejects unsafe,
FFI, mutable global storage, callbacks, ungranted I/O/argv, unknown indirect
calls, and nested task scheduling. Calls inside helper functions and
semantically checked dead code are also included. A function signature alone does
not prove that a worker is permitted.

At `.spawn`, the type-approved input is cloned (or, for movable
`Sendable` `@resource`, moved via `move`) into the job node and dispatched to
the persistent worker pool (`__dunder_rt_task_spawn`, backed by `pthread` on
ARM64/macOS, ARM64/Linux, and x86-64/Linux, and `CreateThread` +
`SRWLOCK`/`CONDITION_VARIABLE` on x86-64/Windows). Newly spawned workers start
with empty arena registers (`X19..X21 = 0` on ARM64, `R15 = 0` on x86-64),
acquire or recycle a thread-local `ThreadArena`, and keep their warm arena
across subsequent tasks. Scalars, FP/SIMD registers (`q0..q7` on ARM64,
`xmm0..xmm7` on SysV x86-64), and overflow stack arguments are forwarded via
the job node. When the job finishes, `__dunder_rt_task_wait` wakes the joiner,
the requested result is transferred to the caller, and `.join()` takes
ownership. `arena <size>` is currently an advisory clause without a fixed
pre-allocated 16 MiB reservation or 64-arena pool.

## Errors and compilation

Invalid capacity (`< 1`), closed or invalid scope at `.join()`, and errors from
`pthread_create` or `pthread_join` exit the process with status 112. A failed join does not prove that the worker
has exited; the error path must therefore neither read nor free its storage.
Ordinary runtime traps and `panic()` inside a worker follow Dunder's
abort-only contract (process exit without stack unwinding or
`defer`/`dispose`); recoverable errors are returned via `Result<T, E>` and
cooperative cancellation uses `std.sync.CancelToken` and `std.signal`.

Type checking records direct effects, calls, and spawn sites during the normal
body walk. Both `build` and `check` certify the graph once unreachable bodies
have also been checked. A build binds the task runtime's symbols after
certification succeeds, prior to emission.

### Task runtime memory layout

[`arm64_isel.ddr`](../selfhost/backend/arm64_isel.ddr) and
[`x86_isel.ddr`](../selfhost/backend/x86_isel.ddr) emit these runtime records
for each `task scope`, worker, and job:

| Record | Size | Fields at byte offset |
| --- | ---: | --- |
| `ScopeHdr` | 96 | 0 `task_head`, 8 `cap`, 16 `shared_val`, 24 `has_shared`, 32 `ws_slots`, 40 `ws_count`, 48 `next_ticket`, 56 `cur_ticket`, 64 `ws_drop_fn`, 72 `closed`, 80 `shared_owned_ptr`, 88 `shared_drop_fn` |
| `PoolWorker` | 192 | 0 `next_idle`, 8 `task_node`, 16 `sleeping`, 24 `tid`/`HANDLE`, 32–95 `mu`, 96–159 `cond` |
| `TaskNode` (ARM64) | 368 | 0 `rc` (`u32`), 4 `closed` (`u32`), 8 `joined`, 16 `fn`, 24–87 `arg0`–`arg7`, 88 `res_lo`, 96 `res_hi`, 104 `sret_buf`, 112 `next`, 120 `cleanup_ptr`, 128 `scope_hdr`, 136 `ws_arg_idx`, 144 `my_ticket`, 152 `res_drop_fn`, 192 `done`, 208–223 `res_q0`, 224–351 `q0`–`q7`, 352 `stk_args_ptr`, 360 `stk_args_bytes` |
| `TaskNode` (x86-64) | 256 | 0 `rc` (`u32`), 4 `closed` (`u32`), 8–192 common header/GP/XMM0–3/done slots, 200 `stack_args_ptr`, 208 `stack_args_bytes`, 216 `cleanup_ptr`, 224–255 SysV `xmm4`–`xmm7` |

## The compiler as a task consumer

The compiler leverages the language's own `task scope` primitives on all three
native hosts (ARM64/macOS, ARM64/Linux, and x86-64/Linux). Without `--jobs`, the
worker budget is chosen from the host's available CPU capacity via
[`budget.ddr`](../selfhost/driver/budget.ddr); `--jobs N` or `--jobs=N` selects
an explicit cap of 1–256. Host compiler jobs run on threads even when
cross-compiling to other targets or Wasm, whereas `--jobs 1`, `-g`/`--debug`,
and `--profile-compiler` run single-threaded without worker threads.

1. **Parallel module lexing ([`lex_modules.ddr`](../selfhost/tasks/lex_modules.ddr)):**
   Lexes discovered modules in parallel and preserves diagnostic ordering.
2. **Parallel parsing ([`driver.ddr`](../selfhost/driver/driver.ddr)):**
   Parses modules in parallel into lossless ASTs.
3. **Parallel HIR lowering ([`hir_lower.ddr`](../selfhost/hir/hir_lower.ddr)):**
   Lowers function bodies to typed HIR in parallel over the shared declaration image.
4. **Parallel MIR2 checking ([`mir_check.ddr`](../selfhost/mir2/mir_check.ddr)):**
   Runs `mir_build`, definite initialization, `mir_borrowck`, `mir_escape`, and drop elaboration in parallel per function.
5. **Parallel SSA lowering and optimization ([`ssa_lower.ddr`](../selfhost/ssa/ssa_lower.ddr), [`ssa_opt.ddr`](../selfhost/ssa/ssa_opt.ddr), [`ssa_driver.ddr`](../selfhost/backend/ssa_driver.ddr)):**
   Lowers and optimizes reachable SSA functions in parallel (including fused lower+fold+Mem2Reg) and reuses cached per-function fragments via `ssa_fragments.ddr` when `--incremental` is passed on eligible native builds.
6. **Parallel native code generation ([`arm64_isel.ddr`](../selfhost/backend/arm64_isel.ddr), [`x86_isel.ddr`](../selfhost/backend/x86_isel.ddr)):**
   Generates target machine code in parallel per function before linking objects in deterministic order.
7. **Parallel Mach-O page hashing ([`sign_macho.ddr`](../selfhost/tasks/sign_macho.ddr)):**
   Hashes code pages in larger Mach-O images in parallel within the same `--jobs` budget and writes digests in strict page order for both standalone binaries and `.app` bundles.

The precisely identified, uniquely owned record temporary of a full expression
can be transferred without an extra deep copy within the same runtime. Isolation
copies on spawn/join are still needed between worker arenas.

[Task program benchmarks](../benchmarks/tasks/README.md) · [Benchmark overview](../benchmarks/README.md)
