# sys across native targets

`import sys` loads Dunder's bundled system library. The full OS implementation
supports ARM64/macOS, ARM64/iOS, ARM64/iOS Simulator (Darwin runtime),
ARM64/Linux, x86-64/Linux, ARM64/Android (Linux direct-syscall runtime), and
x86-64/Windows (Win32 runtime) with Dunder's own native backends. On bare-metal
`xtensa-esp32`, the low-level memory, pool, and 32-bit atomic primitives
(`memory_copy`, `memory_equal`, `memory_zero`, `pool_alloc_try`, `pool_free`,
`atomic_*_u32`, `atomic_fence`) are available without host OS syscalls. Source
files have the `.ddr` extension; imports are written without a suffix.

```dunder
capability filesystem
import sys

fn greeting(path: string) -> Result<string, sys.IoError> {
    sys.write(path, "Hello from Dunder 🌍")?
    sys.read(path)
}

fn main() -> i32 {
    match greeting("hello.txt") {
        .Ok(text) => { print(text); 0 },
        .Err(error) => { print(error.message()); 1 },
    }
}
```

The library is embedded in the compiler. A project needs no local `sys.ddr`,
installed standard library directory, or network access. The compiled program
needs neither the compiler nor the library's source files at runtime. The public
API and OS implementations (file I/O, networking, metadata, `pid`, `now_ms`,
`write_stderr`, and byte/UTF-8 helpers) are written in pure Dunder in
[stdlib/sys.ddr](../stdlib/sys.ddr) on top of `sys.linux_syscall` (Linux and
Android — keeping Linux binaries 100% static without libc), centralized
target-scoped POSIX bindings in [stdlib/sys/posix.ddr](../stdlib/sys/posix.ddr)
(Darwin), Win32 + unified `ucrtbase.dll` (`@link(windows = "c")`, zero
`msvcrt.dll`) helpers in `stdlib/sys/win*.ddr` (Windows), and WASI
`wasi_snapshot_preview1` (`wasm32-wasi`). Only the minimal startup and hardware
primitives (`__sys_{exit,alloc,arg_count,arg,envp,linux_syscall,decode_u8_range,
memory_*,atomic_*,pool_*,bytes_extend,copy_valid_utf8,icache_invalidate,
fp_*_control,fuzz_cov_*}`) live in the
[native ISel intrinsic emitters](../selfhost/backend/arm64_intrinsics.ddr).

## Functions and results

| Function | Return type | Behavior |
| --- | --- | --- |
| `sys.read(path)`, `sys.read_limit(path, max_bytes)` | `Result<string, IoError>` | Reads a UTF-8 file. The second form sets a byte limit. |
| `sys.read_bytes(path)`, `sys.read_bytes_limit(path, max_bytes)` | `Result<[]u8, IoError>` | Reads the file's bytes. The second form sets a byte limit. |
| `sys.write(path, text)`, `sys.write_bytes(path, &data)` | `Result<(), IoError>` | Creates the file or replaces its contents. |
| `sys.read_text(path)` | `sys.TextResult` | Reads a regular file and validates UTF-8. |
| `sys.write_text(path, text)` | `sys.Status` | Creates the file or replaces all of its contents. |
| `sys.write_stderr(text)` | `sys.Status` | Writes the text's exact UTF-8 bytes to stderr, without a newline. |
| `sys.eprint(text)` | `sys.Status` | Writes text to stderr followed by a newline. |
| `sys.append_text(path, text)` | `sys.Status` | Creates the file or appends text at the end. |
| `sys.metadata(path)` | `sys.Metadata` | Size and file/directory type; follows symbolic links. |
| `sys.mkdir(path)` | `sys.Status` | Creates a directory, one step at a time. |
| `sys.rename(from, to)` | `sys.Status` | Renames/moves according to OS rules. May replace an existing destination. |
| `sys.remove_file(path)` | `sys.Status` | Removes a file or the symbolic link itself. |
| `sys.remove_dir(path)` | `sys.Status` | Removes an empty directory. |
| `sys.pid()` | `i32` | The process ID. |
| `sys.error_message(error)` | `string` | Short message for common errors; otherwise `"OS error N"`. |
| `sys.file_kind(info)` | `sys.FileKind` | `Other`, `File`, `Directory`, or `Symlink` from a `Metadata`. Check `info.ok` first. |
| `sys.error_from_code(code)` | `sys.IoError` | Named error or `Other(code)` for an unknown code. |
| `sys.error_code(error)` | `i32` | Dunder's error code, including for `Other(code)`. |
| `sys.io_error_message(error)` | `string` | Error text for a typed `IoError`. |
| `sys.write_u8(path, &bytes)` | `sys.Status` | Writes `[]u8` as raw bytes to a file. |
| `sys.read_u8(path)` / `read_u8_limit(path, max)` | `sys.BytesResult` | Reads up to 1 GiB (`1,073,741,823` bytes) as `[]u8`. |
| `sys.read_text_limit(path, max_bytes)` | `sys.TextResult` | Reads a UTF-8 file with an explicit byte limit. |
| `sys.decode_u8(&bytes)` / `decode_u8_range(&bytes, start, length)` | `sys.TextResult` | Validates the byte range (`start` + `length: i64`) in `[]u8` and decodes valid UTF-8. |
| `sys.arg_count()` | `i32` | Number of program arguments, including the program name. |
| `sys.arg(index)` | `string` | Copies and UTF-8-validates an argument; `arg(0)` is the program name. |
| `sys.exit(code)` | `()` | Terminates the current process immediately with exit status `code` (`i32`). |
| `sys.same_file(first, second)` | `bool` | Compares device/inode, following links. False if stat or path check fails. |
| `sys.make_executable(path)` | `sys.Status` | Sets mode 0755; used for built executables. |
| `sys.now_ms()` | `i64` | Monotonic clock in milliseconds. |
| `sys.sleep_ms(ms)` | `()` | Pauses the current thread for at least `ms` milliseconds. |
| `unsafe sys.envp()` | `*const *const u8` | Current environment vector on Linux: libc's live `environ` when the program imports libc, otherwise the startup stack's `envp`. Null pointer on macOS and Windows. |
| `unsafe sys.linux_syscall(nr, a0..a5)` | `i64` | Raw Linux syscall via ARM64-canonical syscall number (`nr: i64, a0..a5: i64`; automatically translated on `x86_64-linux`). |
| `unsafe sys.memory_copy(destination: *mut u8, source: *const u8, count: usize)` | `()` | Copies `count` bytes between valid memory regions; overlap is allowed. |
| `unsafe sys.memory_equal(lhs: *const u8, rhs: *const u8, count: usize)` | `bool` | Compares `count` bytes in valid memory regions. |
| `unsafe sys.memory_zero(dst: *mut u8, count: usize)` | `()` | Zeroes `count` bytes securely with a compiler barrier. |
| `unsafe sys.atomic_*_i64(p: *mut i64, ...)` | `i64` / `()` | Hardware 64-bit atomics: `atomic_load_i64`, `atomic_cas_i64`, and `atomic_fetch_add_i64` (return `i64`), plus `atomic_store_i64` (returns `()`). |
| `unsafe sys.atomic_*_u32(p: *mut u32, ...)` | `u32` / `()` | Hardware 32-bit atomics: `atomic_load_u32`, `atomic_cas_u32`, and `atomic_fetch_add_u32` (return `u32`), plus `atomic_store_u32` (returns `()`). |
| `unsafe sys.atomic_fence()` | `()` | Full hardware memory barrier. |
| `unsafe sys.icache_invalidate(p: *mut u8, count: usize)` | `()` | Invalidates instruction cache for `[p, p + count)` (required for JIT code on ARM64; no-op on x86-64). |
| `unsafe sys.fp_get_*`, `fp_set_*` | `u64` / `bool` / `FpRounding` / `()` | Hardware floating-point control (ARM64 FPCR / x86-64 MXCSR): `fp_get_control`, `fp_set_control`, `fp_get_flush_to_zero`, `fp_set_flush_to_zero`, `fp_get_rounding`, and `fp_set_rounding` (`FpRounding`: `NearestEven`, `TowardPosInf`, `TowardNegInf`, `TowardZero`). |
| `sys.fuzz_cov_ptr()`, `fuzz_cov_len()`, `fuzz_cov_word(idx)`, `fuzz_cov_reset()` | `*const u8` / `i32` / `u64` / `()` | Inspects (including safe bounds-checked 8-byte word reads via `fuzz_cov_word`) and resets the 64 KiB edge-coverage bitmap when built with `--fuzz-cov` (returns a null `*const u8` / `0` / no-op otherwise); see [Fuzzing](fuzzing.md). |

All paths and text arguments have type `string`:

```dunder
pub enum FileKind { Other = 0, File = 1, Directory = 2, Symlink = 3 }
```

`IoError` includes `NotFound`, `PermissionDenied`, `InvalidUtf8`, and
`Other(i32)`. The last preserves errors that do not yet have their own name.
The full declaration is in [sys.ddr](../stdlib/sys.ddr).

```dunder
capability filesystem
import sys

fn append_line(path: string, line: string) -> Result<(), sys.IoError> {
    sys.append_text(path, line + "\n").into_result()
}
```

When migrating from `sys.read_text(path)` to `sys.read(path)?`, errors and
read limits carry over. The corresponding write is `sys.write(path, text)?`.
`Status`, `TextResult`, and `BytesResult` can also be converted with
`.into_result()`. UTF-8 decoding with `bytes.decode(&data)?` returns
`.InvalidUtf8` directly to the caller. The text and byte results transfer
their owned values. The following records are used at the system boundary.

```dunder
pub struct Status { ok: bool, error: i32 }
pub struct TextResult { ok: bool, value: string, error: i32 }
pub struct BytesResult { ok: bool, value: []u8, error: i32 }
pub struct Metadata {
    ok: bool,
    size: i64,
    is_file: bool,
    is_dir: bool,
    error: i32,
    is_symlink: bool,
    mode: u32,
    uid: u32,
    gid: u32,
    nlink: u64,
    dev: u64,
    ino: u64,
    mtime: i64,
}
```

`.ok` is true if and only if `.error` is zero. `Metadata` also has the methods
`.kind() -> FileKind` and `.permissions() -> u32`. On error, `TextResult.value`
is empty and metadata fields are zero/false. This distinguishes an empty file
that was read successfully from a failed call. `.size` counts bytes, not Unicode
code points. A normal I/O error is a result value; it does not abort the
process. The code itself chooses how to handle the error. For general typed
errors, `Result<T, E>` is available in the prelude together with the `?`
operator; see [typed errors with Result](enums.md#typed-errors-with-result).
Concrete enums and `match` also work; see [enum rules](enums.md).

`write_stderr` and `eprint` allow a CLI program to separate diagnostics from
machine-readable stdout. Both return `Status`; bind the result and check `.ok`
when the program needs to handle a write error. They use the process's existing
file descriptor 2, do not open or close it, and preserve embedded NUL bytes.
Short writes continue from the right byte, and interrupts are retried. A closed
handle yields error 9; a full non-blocking handle yields error 35. On a later
error, part of the text may already have been written. `eprint` uses the
ordinary string arena to append the newline.

`write_u8` (and `write_bytes` returning `Result`) follows the same file/write
rules as `write_text`, except UTF-8 is not required for the contents since
`[]u8` is written as raw bytes. `decode_u8`/`decode_u8_range` share the same
bounds checks, return 92 for invalid UTF-8, and leave `.value` empty on error.
Paths remain UTF-8 even for binary output.

Arguments are exposed as ordinary immutable Dunder strings. An invalid index
exits with status 103; an argument with invalid UTF-8 exits with 106. With
`dunder run`, program arguments are passed after `--`, for example
`dunder run main.ddr -- hello`.

## Byte buffers and raw memory

`std.bytes.equal(&lhs, &rhs)` compares packed byte buffers and borrowed
subviews directly in existing storage. Both arguments can be slices of other
views, for example `bytes.equal(&data[1..4], &part[..3])`.
`equal_ranges(&lhs, lstart, lend, &rhs, rstart, rend)` compares half-open
intervals and returns `false` for invalid bounds or differing lengths. Empty,
valid intervals are equal. These functions require no `unsafe` capability.
`extend`, `extend_range`, and `append_utf8` reserve capacity once and copy bytes
in bulk; `extend_range` aborts on invalid intervals.

`unsafe sys.memory_copy(destination: *mut u8, source: *const u8, count: usize)`,
`unsafe sys.memory_equal(lhs: *const u8, rhs: *const u8, count: usize)`, and
`unsafe sys.memory_zero(dst: *mut u8, count: usize)` take typed raw pointers and
a byte count of type `usize`. The caller is responsible for readable source
memory and, for copying or zeroing, writable destination memory for the duration
of the call. Overlapping copies work in both directions. Zero bytes reads or
writes no memory and therefore allows null pointers; the comparison then returns
`true`. The comparison makes no constant-time guarantee. These helpers are also
available as `std.bytes.copy_memory`, `std.bytes.equal_memory`, and
`std.bytes.zero_memory`. All are supported by all native targets and WebAssembly
without a C library import.

For general-purpose allocation, `unsafe sys.pool_alloc_try(size: usize) -> *mut u8`
and `unsafe sys.pool_free(p: *mut u8)` are also provided. Unlike automatic array and
string growth, `pool_alloc_try` never traps: on ARM64 and x86-64/Linux it
allocates via `mmap`/`munmap` and returns null on `size <= 0`, size overflow,
or OS out-of-memory; on x86-64/Windows `pool_alloc_try` currently always returns
null (`pool_free` is a no-op); and in WebAssembly `0` bytes is rounded up to `8`
bytes (non-null) up to roughly `2 GiB` (`2,147,483,632` bytes) before the
`memory.grow` limit returns null.
[General-purpose allocation](standard.md#general-purpose-allocation).

## Paths and files

Relative paths are resolved from the program's working directory, not the
source file's directory. Absolute paths also work. Paths must be valid UTF-8;
filenames with other byte sequences cannot be expressed in this initial API
version. Embedded NUL is rejected before the OS call in pure Dunder
(`encode_c_path` returns error `22` uniformly across POSIX targets) so a path is
never silently truncated. Paths under 4096 UTF-8 bytes are NUL-terminated on
the stack with zero heap allocation, and longer paths fall back to a heap buffer
and delegate `ENAMETOOLONG` (`63`) and component validation to the kernel.

`read_text`, `write_text`, and `append_text` operate on regular files.
Directories, devices, and FIFOs are not used as text streams. Opening is
non-blocking, the file type is checked, and the file handle is closed on both
success and error. Raw file descriptors are supported at a low level through the
`unsafe` functions `fd_read`, `fd_write`, `fd_close`, `fd_poll`, `fd_poll_ptr`,
and `fd_set_nonblocking`, which underlie owned stream handles such as
`Stdin`/`Stdout`/`Stderr` in `std.io`, `FileReader`/`FileWriter`/`File` in
`std.fs`, and `ChildStdin`/`ChildStdout`/`ChildStderr` in `std.process`; see
[Streams and standard input](standard.md#streams-and-standard-input). Text
contents may contain NUL. The byte sequence must be valid UTF-8 when reading.

`write_text` truncates an existing regular file before writing. It is not an
atomic publication; a subsequent write error may leave partial data.
`append_text` uses the OS append mode. Write loops handle short writes and
interrupts, but the whole string is not a transaction with respect to other
processes. New files request mode 0644 and new directories 0755, masked by the
process's umask. Existing files preserve their permissions.

Reading/writing and metadata follow symbolic links. `remove_file` removes the
link itself. Removal is not recursive. `rename` can fail across filesystem
boundaries and follows the target platform's rules for existing destinations.

## Limits and errors

`read_text`, `read_u8`, and `read_u8_limit`/`read_bytes_limit` allow at most
**1 GiB per file** (`1,073,741,823` bytes, so internal buffer + NUL fits within
1 GiB), based on the file's size after opening. A larger file returns error 27.
A file that shrinks may produce a shorter successful result. If it grows beyond
the measured size while being read, the read retries (up to four times) and
eventually returns error 35 instead of silent truncation. Reading is not an
atomic snapshot with respect to concurrent writers.

Read strings use the same reusable heap as other strings and arrays.
[Allocation and ownership](memory.md).

`.error` uses Dunder's original Darwin-compatible error codes. On Linux, the
most common `errno` values are translated to the same codes in the `sys` runtime
(and in the higher-level modules `std.fs`, `std.net`, and `std.process`, other
unknown Linux errors are represented as `10000 + errno` so they become
`Other(code)` instead of colliding with another Darwin error; the `sys`
runtime's low-level helpers pass remaining Linux `errno` values through
unchanged). Common values:

| Error | Meaning |
| --- | --- |
| 2 | File or directory not found. |
| 4 | Interrupted (`Interrupted`, EINTR). |
| 12 | Memory/string arena exhausted. |
| 13 | Permission denied. |
| 17 | Already exists. |
| 21 | A directory was used as a text file. |
| 22 | Invalid argument, including NUL in path. |
| 27 | File is too large. |
| 28 | Out of space (`NoSpace`, ENOSPC). |
| 35 | Temporarily unavailable (`WouldBlock`); can also mean growth while reading. |
| 45 | File type not supported for text I/O. |
| 63 | Path is too long. |
| 66 | Directory is not empty. |
| 92 | File contents are not valid UTF-8. |
| 93 | Unexpected end of file (`UnexpectedEof`). |
| 94 | Write wrote zero bytes (`WriteZero`). |

`IoError::would_block()` constructs the corresponding error and
`.is_would_block()` tests whether the error means the call would have blocked.
The OS may produce other error codes; `error_message` is a small Dunder table,
not the entire localized system error catalog.

## Imports and verification

The exact import name `sys` selects the bundled library and can be aliased with
`import sys as os`. Multiple imports load it once and share the same type
identity, including via `import std.sys as os`. For a local file of your own
with the same name, use for example `import .sys as local`. Regular modules are
still resolved relative to the importing file. The private `__sys_*` intrinsics
are only accessible inside the bundled library.

```sh
dunder test tests/net_loopback.ddr
```

The test suite `tests/net_loopback.ddr` exercises the clock (`sys.now_ms`),
bounded byte reads (`ReadFile.read_bytes_limit`, `fs.ReadDir` +
`.resolve_read`), file flow, error codes, and non-blocking TCP sockets.
[File handle tests](../tests/suites/test_files.ddr).

The implementation's syscall numbers and stat layout are verified against
[Apple's XNU syscalls](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/syscalls.master)
and [stat definitions](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/stat.h),
as well as prior macOS runs. Linux uses direct syscalls and each architecture's
stat layout; `sys.linux_syscall` takes Linux ARM64-canonical syscall numbers
(which are remapped to x86-64 in the x86 backend and return `-38` for unknown
numbers on Linux and `-78` on macOS). On Linux, `sys.envp` tracks libc's
current `environ` when the program already imports libc such as `c` or
`libc.so.6`. Consequently `std.process.env`, `spawn`, `replace`, and PATH lookup
also observe changes made via `setenv`, `unsetenv`, and `clearenv`. A null
pointer means an empty environment; previously removed variables are not
restored from the startup stack. Programs that use syscalls exclusively use the
startup stack's preserved `envp` and keep their static ELF format. `sys.envp`
still returns null on macOS and Windows, where `std.process` uses the platform
environment API. See [target platform verification](targets.md). Syscalls are a
platform detail adapted per target. Binary reading is available as
`sys.read_u8`/`read_u8_limit`/`read_u8_into`, and directory utilities, link-free
opening, metadata (`lstat`/`fstat`), `sync_dir`, atomic private files
(`temp_file`, `write_private_atomic`), and permission changes
(`chmod`/`set_permissions`) are in [`std.fs`](standard.md#modules).

### File permissions on Windows

The Win32 port uses UTF-16 for paths and binary file descriptors. A regular
file created with the default `OpenOptions` (`mode` 0644) receives the
directory's inherited Windows ACL. If `create` or `create_new` is combined with
any other `mode`, `IoError.Unsupported` is returned before creation. This
includes `temp_file`, `write_private_atomic`, and `write_private_text_atomic`,
which request 0600.

`fs.chmod`, file handle `set_permissions`, and `fs.sync_dir` also return
`Unsupported` on Windows. `sys.make_executable` checks that the path exists.
Windows uses the file format when launching a PE binary. Regular source files
and Windows executables can be read and written with `sys.read_text`,
`sys.write_u8`, and the corresponding file handles.

A private Windows contract requires a protected DACL at creation time granting
the creating user's SID read and write access. Before enabling that contract, a
second standard account must test both the open temporary file and the
published file in a directory where that account otherwise has access.
[File security and access rights](https://learn.microsoft.com/en-us/windows/win32/fileio/file-security-and-access-rights)

Dunder's Windows replacement uses `MoveFileExW` with `MOVEFILE_REPLACE_EXISTING`
and `MOVEFILE_WRITE_THROUGH`. Microsoft explicitly documents flushing for
replacements performed via copy followed by delete. `REPLACEFILE_WRITE_THROUGH`
lacks support in `ReplaceFileW`. Dunder therefore makes no guarantee for now
that the directory entry survives power loss.
[MoveFileExW](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-movefileexw) · [ReplaceFileW](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-replacefilew)

An Apple bundle requires the output filesystem to be able to store POSIX modes
0755 for the executable and 0644 for resources. Build the bundle on a host and
filesystem capable of setting those permissions. The Windows port reports an
error when publication requests private staging or POSIX permissions.

## Capability overview

Modules in Dunder declare used privileges with `capability ...` at the top of
the source file, and public functions can additionally be marked
`@requires(...)`: a calling module must then also declare that capability. The
`sys` module itself declares `capability unsafe, filesystem, stdio`, and its
functions are annotated accordingly. Thus the file, text, and clock functions in
`sys` require capabilities: file I/O requires `filesystem`, stderr requires
`stdio`, whereas clock, arguments, and process ID require no capability. Raw
file descriptors (`sys.fd_*` and `io.fd_*_chunk`) and `unsafe` socket calls
taking raw file descriptors (`sys.net_read`, `sys.net_write`, `sys.net_poll`,
`sys.net_set_nonblocking`, `sys.net_set_nodelay`, `sys.net_shutdown_write`,
`sys.net_close`) require `capability unsafe`, while all network calls
(`sys.net_*`) require `capability network`. Higher-level standard modules guard
broader OS operations with explicit capabilities (`@requires(...)`) so
dependency libraries cannot silently acquire privileges.

| Module / API | Required capability | Example operations |
| --- | --- | --- |
| `sys` (file I/O) | `capability filesystem` | `sys.read`, `sys.read_text`, `sys.write_text`, `sys.append_text`, `sys.metadata`, `sys.mkdir`, `sys.rename`, `sys.remove_file`, `sys.remove_dir`, `sys.same_file`, `sys.read_u8`, `sys.write_u8`, `sys.make_executable` |
| `sys` (stderr, clock, arguments, exit) | `capability stdio` for `write_stderr`/`eprint`; none for clock/arguments/exit | `sys.write_stderr`, `sys.eprint`, `sys.now_ms`, `sys.sleep_ms`, `sys.pid`, `sys.arg`, `sys.arg_count`, `sys.exit` |
| `sys` & `std.io` (raw FDs, raw memory, atomics, FP control & syscalls) | `capability unsafe` | `sys.fd_read`/`fd_write`/`fd_close`/`fd_poll`/`fd_poll_ptr`/`fd_set_nonblocking`, `io.fd_read_chunk`/`fd_write_chunk`, `sys.envp`, `sys.linux_syscall`, `sys.memory_copy`, `sys.memory_equal`, `sys.memory_zero`, `sys.pool_alloc_try`, `sys.pool_free`, `sys.atomic_*_i64`, `sys.atomic_*_u32`, `sys.atomic_fence`, `sys.icache_invalidate`, `sys.fp_get_*`/`fp_set_*` |
| `sys` (low-level sockets) | `capability network` (plus `capability unsafe` for `net_read`/`net_write`/`net_poll`/`net_set_nonblocking`/`net_set_nodelay`/`net_shutdown_write`/`net_close`) | `sys.net_listen`, `sys.net_accept`, `sys.net_connect`, `sys.net_read`, `sys.net_peek`, `sys.net_write`, `sys.net_poll`, `sys.net_set_nonblocking`, `sys.net_set_nodelay`, `sys.net_local_port`, `sys.net_shutdown_write`, `sys.net_close` |
| `std.fs` | `capability filesystem` | `fs.list_dir`, `fs.mkdir_all`, `fs.remove_all`, `fs.temp_dir`, `fs.temp_dir_in`, `fs.copy_file`, `fs.cwd`, `fs.realpath`, `fs.symlink`, `fs.read_link`, `fs.hard_link`, `fs.is_symlink`, and creating handles `ReadFile::grant`, `WriteFile::grant`, `ReadDir::grant`, `FileWriter::create`, `File::create`, and `File::open` |
| `std.io` (standard streams) | `capability stdio` | `io.stdin()`, `io.stdout()`, `io.stderr()`, `io.read_stdin`, `io.read_stdin_bytes`, `io.read_stdin_limit` |
| `std.net` | `capability network` | `TcpListener::listen`/`listen_addr`, `TcpStream::connect*`, `UdpSocket::bind`, `net.resolve` |
| `std.process` | `capability process` | `Command::spawn`/`exec`, `Executable::grant`, `process.run`, `process.replace`, `process.env`, `process.current_exe`, `process.signal_pid` |
| `std.dl`, `std.alloc.RawAllocator`, FFI | `capability unsafe` | `dl.open`/`dl.symbol` (`Library::open`/`symbol`), `RawAllocator::alloc`/`dealloc`, `extern`, `addr_of`/`addr_of_mut`, `*const T`/`*mut T`, `bytes_view` |

Note that `sys.read_text` and `sys.write_text` now also require
`capability filesystem` in the caller (`@requires(filesystem)` in `sys.ddr`):
file access is no longer free simply because it occurs as a one-shot open/close
call. `std.fs` additionally exposes directory traversal, recursive deletion,
and delegatable file/directory handles (`ReadFile`, `WriteFile`, `ReadDir`). To
choose a path with `grant`, the module needs `capability filesystem`. Another
module can then receive the handle and call its read or write methods directly.
These return `Result<T, sys.IoError>`. For example, replace `input.read().value`
with `input.read()?` and `output.write(text).ok` with `output.write(text).is_ok()`
or `output.write(text)?`.
[File handles and their path semantics](ffi.md#file-access-through-delegated-handles)
