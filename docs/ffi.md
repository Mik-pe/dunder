# Foreign Function Interface (FFI), System Linking, and Raw Memory

This document is the authoritative specification for Dunder's FFI language
surface, ABI contract, safety and capability model, manifest-driven linking
policy in `dunder.toml`, and built-in binary emitters (Mach-O, ELF64, PE32+,
and WebAssembly).

Dunder owns the entire toolchain from `.ddr` to executable binary without an
external C compiler, assembler, linker, platform SDK, `.tbd` stubs, or `.lib`
import libraries. System and graphics APIs such as Metal, Cocoa/AppKit,
CoreGraphics, QuartzCore, Vulkan, Wayland, X11, DirectX 12, DXGI, Win32, and
COM are dynamically linked at the operating system ABI boundary and emitted
directly by the compiler's built-in image writers — including offline
cross-compilation.

```dunder
capability unsafe
import std.ffi as ffi

@link("c")
extern "C" {
    fn strlen(text: *const ffi.c_char) -> usize
}

fn main() {
    unsafe {
        len := strlen(c"dunder".as_ptr())
        assert(len == 6)
    }
}
```

---

## 1. Language surface and type system

### 1.1 Primitive FFI types and `std.ffi`

The following primitive scalar types may cross an FFI boundary and be stored in
`@repr(C)` types:

| Dunder type | Size / ABI | Notes |
| --- | --- | --- |
| `i8`, `u8` | 1 byte | Signed and unsigned integer, respectively |
| `i16`, `u16` | 2 bytes | Two's complement and unsigned, respectively |
| `i32`, `u32` | 4 bytes | Fixed width |
| `i64`, `u64` | 8 bytes | Fixed width |
| `isize`, `usize` | Target pointer width | 8 bytes on 64-bit native targets (`arm64-macos`/`ios`/`linux`/`android`, `x86_64-linux`/`windows`), 4 bytes on 32-bit targets (`wasm32`, `wasm32-wasi`, `xtensa-esp32`) |
| `f32`, `f64` | 4 and 8 bytes, respectively | IEEE 754 binary32 / binary64 |
| `bool` | 1 byte | Corresponds to C `_Bool` (`0` = `false`, `1` = `true`); outgoing values are always `0` or `1`, incoming non-zero bytes are interpreted as `true` |

The `std.ffi` module exports platform-adapted C type aliases and opaque `void`
types that follow the target platform's C ABI:

| Alias in `std.ffi` | `arm64-macos` / `ios` / `ios-simulator` | `arm64-linux` / `arm64-android` | `x86_64-linux` | `x86_64-windows` | `wasm32` / `wasi` / `xtensa-esp32` |
| --- | --- | --- | --- | --- | --- |
| `c_char` | `i8` | `u8` | `i8` | `i8` | `i8` |
| `c_schar` / `c_uchar` | `i8` / `u8` | `i8` / `u8` | `i8` / `u8` | `i8` / `u8` | `i8` / `u8` |
| `c_short` / `c_ushort` | `i16` / `u16` | `i16` / `u16` | `i16` / `u16` | `i16` / `u16` | `i16` / `u16` |
| `c_int` / `c_uint` | `i32` / `u32` | `i32` / `u32` | `i32` / `u32` | `i32` / `u32` | `i32` / `u32` |
| `c_long` / `c_ulong` | `i64` / `u64` | `i64` / `u64` | `i64` / `u64` | `i32` / `u32` | `i32` / `u32` |
| `c_longlong` / `c_ulonglong` | `i64` / `u64` | `i64` / `u64` | `i64` / `u64` | `i64` / `u64` | `i64` / `u64` |
| `c_size_t` / `c_ssize_t` | `usize` / `isize` | `usize` / `isize` | `usize` / `isize` | `usize` / `isize` | `usize` / `isize` |
| `c_void` | `extern type` | `extern type` | `extern type` | `extern type` | `extern type` |

Note the difference between **LP64** (macOS, iOS, Linux, and Android, where
`c_long` is 64 bits), **LLP64** (Windows, where `c_long` is 32 bits), and
**ILP32** (`wasm32`, `wasm32-wasi`, and `xtensa-esp32`, where both pointers and
`c_long` are 32 bits), as well as that `c_char` is unsigned on ARM64 Linux and
Android. Always use the `std.ffi` aliases when a
C signature specifies `long` or `char`, and explicit widths (`u32`, `i64`, etc.)
when the C API specifies `uint32_t`, `DWORD`, `HRESULT`, etc.

### 1.2 Typed raw pointers (`*const T` and `*mut T`)

Dunder uses two distinct typed raw pointer types:

- `*const T` — read-only raw pointer to a value of type `T`.
- `*mut T` — writable raw pointer to a value of type `T`.

Raw pointers are `Copy`, have the target's pointer width
(`size_of(*const T) == size_of(usize)`), and allow null. For generic `void*`
pointers, use `*const ffi.c_void` and `*mut ffi.c_void`, respectively.

Creation and conversion:

- `&place` is converted to `*const T` via `addr_of(&place)` (requires an `unsafe` context).
- `&mut place` is converted to `*mut T` via `addr_of(&mut place)` (requires an `unsafe` context).
- Null pointers are created safely with `ffi.null<T>() -> *const T` and
  `ffi.null_mut<T>() -> *mut T`.
- Address conversion: `p.addr() -> usize` (safe), `ffi.from_addr<T>(a: usize) -> *const T`,
  and `ffi.from_addr_mut<T>(a: usize) -> *mut T` (requires `unsafe`). Note:
  `ffi.from_ptr<T>` and `ffi.from_ptr_mut<T>` have been removed; use typed
  pointers directly (or `.cast_const<T>()`/`.cast_mut<T>()` on legacy `ptr`).

Methods on `*const T` and `*mut T`:

| Method | Safety | Behavior |
| --- | --- | --- |
| `p.is_null() -> bool` | Safe | True exactly when the address is `0`. |
| `p.addr() -> usize` | Safe | Returns the pointer's bit pattern. |
| `p.cast<U>() -> *const U` / `*mut U` | Safe | Changes the element type while preserving const/mut qualification. |
| `p.cast_const() -> *const T` | Safe | Downgrades `*mut T` to `*const T`. |
| `p.cast_mut() -> *mut T` | Safe | Converts `*const T` to `*mut T` (writing still requires `unsafe`). |
| `p.add(n: usize) -> Self` | `unsafe` | Offsets the pointer forward by `n * size_of(T)` bytes within the same allocation. |
| `p.sub(n: usize) -> Self` | `unsafe` | Offsets the pointer backward by `n * size_of(T)` bytes within the same allocation. |
| `p.offset(n: isize) -> Self` | `unsafe` | Signed element offset by `n * size_of(T)` bytes. |
| `p.byte_add(n: usize)` / `.byte_sub(n: usize)` / `.byte_offset(n: isize)` | `unsafe` | Bytewise offset without scaling by `size_of(T)`. |
| `p.read() -> T` | `unsafe` | Reads an aligned value of type `T` (`T` must be `Copy` or an FFI value type). |
| `p.write(val: T)` (`*mut T`) | `unsafe` | Writes an aligned value of type `T`. |
| `p.read_unaligned() -> T` / `.write_unaligned(val: T)` | `unsafe` | Reads/writes an unaligned value (e.g., from packed network or file buffers). |
| `p.as_ref(&owner) -> Option<&T> from owner` | `unsafe` | Returns `.None` on null; otherwise binds a shared reference `&T` to the owner `&owner`. |
| `p.as_mut(&mut owner) -> Option<&mut T> from owner` (`*mut T`) | `unsafe` | Returns `.None` on null; otherwise binds an exclusive reference `&mut T` to `&mut owner`. |

For borrowed byte views over contiguous memory ranges, the owner-bound
primitive is provided:

- `unsafe bytes_view(&owner, base, len: usize) -> &[]u8 from owner`

At positive length, `base` must be non-null and the entire range
`[base, base + len)` must be valid and unmodified for the full lifetime of the
`&owner` borrow.

`==` and `!=` compare two pointers of the same type by address. An `addr_of(&buf)`
on a dynamic array `[]T` points to Dunder's array descriptor; for the element
buffer, pass `buf.as_ptr()` or `buf.as_mut_ptr()` (or `addr_of(&buf[0])` when
`buf.len > 0`). Similarly, `string.as_ptr()` and `&str.as_ptr()` return
`*const u8` pointing directly to the UTF-8 byte buffer (without NUL termination;
pass `.len` alongside it).

### 1.3 Opaque FFI types (`extern type`)

For nominally distinct, zero-cost handles, opaque foreign types are declared
with `extern type`:

```dunder
pub extern type VkInstance_T
pub extern type VkDevice_T
pub extern type HWND_T
pub extern type MTLDevice
```

Rules for `extern type`:

- An `extern type` has unknown size at compile time and may never appear as a
  value, a field in a struct/union, a return type by value, or an argument to
  `size_of`, `align_of`, `.add()`, `.sub()`, `.read()`, or `.write()`.
- It is used exclusively behind raw pointers (`*const T`, `*mut T`), for example
  `type VkDevice = *mut VkDevice_T`.
- Two different `extern type` declarations are nominally distinct types: `*mut VkDevice_T`
  can never accidentally be passed where `*mut VkInstance_T` is expected.
- For safe, owned handles, the pointer is wrapped in a `@resource(dispose) pub opaque struct`.

### 1.4 Layout attributes: `@repr(C)`, `struct`, `union`, and open C enums

#### `@repr(C)` on `struct`

`@repr(C)` places fields in declaration order according to the target's C ABI
with natural field alignment and rounds the total size up to the largest field
alignment:

```dunder
@repr(C)
struct Header {
    tag: u8,
    length: u32,
    data: *const u8,
}
```

Modifiers that can be combined with `C`:

- `@repr(C, packed)` — sets field alignment to 1 byte (no padding between fields
  or at the end).
- `@repr(C, packed(N))` — caps each field's alignment at most `N` (`N` is a
  power of two: `1, 2, 4, 8, 16, ...`).
- `@repr(C, align(N))` — raises the type's minimum alignment to at least `N`
  (`N` is a power of two) and rounds the total size to a multiple of `N` (used,
  for example, for 16-byte-aligned SIMD, Metal, and DirectX types).
- `packed` and `align` should not be combined in the same attribute (the
  modifiers apply to `@repr(C)` structs, not unions; the combination is not yet
  checked by the compiler).
- On a `packed` type, the compiler rejects taking a direct reference (`&s.field`,
  `&mut s.field`) to a field whose alignment may be lower than the field type's
  natural alignment; instead, the field is read or written by value (copy) or via
  `addr_of(&s)` + `read_unaligned()`/`write_unaligned()`.

Allowed field types in `@repr(C)` structs and unions:

- Primitive FFI types (`i8..i64`, `u8..u64`, `isize`, `usize`, `f32`, `f64`, `bool`).
- Typed raw pointers (`*const T`, `*mut T`).
- External function pointers (`extern "<abi>" fn(...) -> ...`) as well as
  nullable `Option<extern "<abi>" fn(...) -> ...>`.
- Open C enums marked `@repr(<int>)`.
- Nested `@repr(C)` structs and `@repr(C)` unions.
- Fixed arrays `[T; N]` of the above types (elements are laid out densely
  `size_of(T)` bytes apart, exactly like `T field[N]` in C).

Managed Dunder types (`string`, `[]T`, `Map`, `Set`, capturing closures, closed
Dunder enums, and `@resource` types) are forbidden in `@repr(C)` types.
`size_of(T) -> usize`, `align_of(T) -> usize`, and `offset_of(T, field) -> usize`
are evaluated at compile time for the selected target.

#### Stack allocation and partial zero-initialization

`@repr(C)` structs and unions are value types stored **directly on the stack**
(without forced heap allocation on literal construction, `zeroed()`, or return
from external calls). For performance reasons, large structs should still be
passed by pointer to C APIs that accept pointers.

- `ffi.zeroed<T>() -> T` (or context-typed `zeroed()`, requires `unsafe`)
  constructs a value on the stack with all `size_of(T)` bytes — including all
  padding — set to `0`.
- Partial zero-initialization is allowed on `@repr(C)` structs in an `unsafe`
  context:
  ```dunder
  unsafe {
      info := VkInstanceCreateInfo {
          sType: .InstanceCreateInfo,
          pApplicationInfo: addr_of(&app_info),
          ..zeroed()
      }
  }
  ```
  All omitted fields as well as all hidden padding between and after fields are
  deterministically zeroed, eliminating the need to manually list dozens of
  zero fields in Vulkan, Win32, and DirectX descriptors.

#### `@repr(C)` on `union`

A `union` stores all of its fields overlapping at byte offset `0`. Its
alignment is the maximum alignment among its fields, and its size is the
maximum field size rounded up to that alignment.

```dunder
@repr(C)
union VkClearColorValue {
    float32: [f32; 4],
    int32: [i32; 4],
    uint32: [u32; 4],
}
```

Rules for `union`:

- All `union` declarations have C layout even without an explicit `@repr(C)`
  (write `@repr(C)` for clarity; `packed` and `align(N)` apply only to structs).
- Only FFI-compatible value types may be fields (no owned/resource-bearing
  types).
- Construction with one field (`VkClearColorValue { float32: [0.0, 0.0, 0.0, 1.0] }`)
  zeroes any remaining bytes beyond the chosen field so that no uninitialized
  padding bytes leak across FFI.
- Assignment to a field (`u.uint32 = [1, 2, 3, 4]`) does not require `unsafe`,
  but **every read or borrow of a union field requires `unsafe`**.

#### Open C ABI enums (`@repr(<int>)`)

A fieldless `enum` can be annotated with an explicit integer type for direct
C ABI representation:

`@repr(u8)`, `@repr(i8)`, `@repr(u16)`, `@repr(i16)`, `@repr(u32)`,
`@repr(i32)`, `@repr(u64)`, `@repr(i64)`, `@repr(usize)`, `@repr(isize)`.

```dunder
@repr(i32)
pub enum VkResult {
    Success = 0,
    NotReady = 1,
    Timeout = 2,
    SuboptimalKhr = 1000001003,
    ErrorOutOfHostMemory = -1,
    ErrorOutOfDateKhr = -1000001004,
}
```

Contract for `@repr(<int>)` enums:

- Size, alignment, and calling convention are identical to the specified integer
  type. The type is allowed directly in `extern` signatures and in `@repr(C)`
  structs and unions.
- **Open semantics without runtime trap**: unlike closed Dunder enums (which
  trap with status 108 for unknown values), a `@repr(<int>)` enum can carry
  **any bit pattern** of its underlying integer type. A new return code or flag
  from a graphics driver or future OS version therefore never causes a crash at
  the FFI boundary.
- Built-in methods on every `@repr(Int)` enum `E`:
  - `E::from_raw(raw: Int) -> E` — infallible construction from any `Int` value.
  - `E::try_from_raw(raw: Int) -> Option<E>` — returns `.Some(e)` only if `raw`
    matches a named variant, otherwise `.None`.
  - `e.to_raw() -> Int` — returns the underlying raw integer value.
- Because the type is open, every `match` on a `@repr(<int>)` enum requires a
  trailing wildcard arm (`_ => ...`).

### 1.5 C strings and UTF-16 strings (`CStr`/`CString`, `WStr`/`WString`)

For zero-cost string passing to POSIX, C, ObjC, and Win32 APIs, the language
and `std.ffi` provide four complementary types:

- **`c"..."` -> `&ffi.CStr`**: static, NUL-terminated UTF-8 string in read-only
  data space. Embedded NUL (`\0`) is rejected at compile time.
  - `.as_ptr() -> *const ffi.c_char`
  - `.as_bytes() -> &[]u8` (without trailing NUL)
  - `.as_bytes_with_nul() -> &[]u8` (including trailing NUL)
  - `.len() -> usize` (number of bytes before NUL) and `.is_empty() -> bool`
- **`w"..."` -> `&ffi.WStr`**: static, NUL-terminated UTF-16LE string (compiled
  as constant `[u16; N]`). Embedded NUL is rejected at compile time. Eliminates
  dynamic UTF-8 -> UTF-16 conversion for constant Win32 names such as window
  classes and DLL paths.
  - `.as_ptr() -> *const u16`
  - `.as_units() -> &[]u16` (without trailing NUL)
  - `.as_units_with_nul() -> &[]u16` (including trailing NUL)
  - `.len() -> usize` (number of UTF-16 code units before NUL) and `.is_empty() -> bool`
- **`ffi.CString`**: owned, heap-allocated, NUL-terminated UTF-8 string.
  - `CString::new(value: &str) -> Result<CString, NulError>` and
    `CString::from_bytes(data: &[]u8) -> Result<CString, NulError>` (rejects embedded NUL).
  - `.as_ptr() -> *const ffi.c_char` (alias `.as_c_ptr() -> *const ffi.c_char`),
    `.as_bytes() -> &[]u8`, `.as_bytes_with_nul() -> &[]u8`,
    `.len() -> i32`, `.is_empty() -> bool`, `.to_string() -> Result<string, sys.IoError>`.
- **`ffi.WString`**: owned, NUL-terminated UTF-16LE string for dynamic Win32 `*W`
  calls.
  - `WString::new(value: &str) -> Result<WString, NulError>` and
    `WString::from_units(data: &[]u16) -> Result<WString, NulError>` (rejects embedded NUL).
  - `.as_ptr() -> *const u16` (alias `.as_w_ptr() -> *const u16`), `.as_units_with_nul() -> &[]u16`, `.len() -> i32`,
    `.is_empty() -> bool`, `.to_string() -> Option<string>`.
- **Reading from foreign string pointers and OS error codes** (all null-safe):
  - `unsafe ffi.c_strlen(p: *const ffi.c_char) -> usize` / `unsafe ffi.c_strnlen(p: *const ffi.c_char, limit: usize) -> usize`
  - `unsafe ffi.from_cstr(p: *const ffi.c_char) -> Option<string>` (alias `from_cstr_ptr`; validates UTF-8)
  - `unsafe ffi.from_cstr_bounded(p: *const ffi.c_char, max_bytes: usize) -> Option<string>` (alias `from_cstr_ptr_bounded`)
  - `unsafe ffi.from_cstr_lossy(p: *const ffi.c_char) -> Option<string>` (alias `from_cstr_ptr_lossy`)
  - `unsafe ffi.c_wstrlen(p: *const u16) -> usize` / `unsafe ffi.from_wstr(p: *const u16) -> Option<string>` (alias `from_wstr_ptr`) /
    `unsafe ffi.from_wstr_lossy(p: *const u16) -> Option<string>` (alias `from_wstr_ptr_lossy`; decodes UTF-16LE)
  - `unsafe ffi.errno() -> i32`, `unsafe ffi.set_errno(value: i32)`,
    `unsafe ffi.last_os_error() -> i32`

### 1.6 Nullable function pointers (NPO)

A foreign function pointer type `extern "<abi>" fn(Params) -> Result` is
guaranteed **non-null**. Dunder function pointers `fn(...)` and
`extern "<abi>" fn(...)` are distinct types and cannot be mixed implicitly.

`Option<extern "<abi>" fn(Params) -> Result>` benefits from **null-pointer
optimization (NPO)**:

- It has the exact same size, alignment, and calling convention as a raw
  function pointer (`size_of(usize)`).
- `.None` is represented by address `0` (null); `.Some(f)` is represented by the
  function address directly with no tag byte.
- The type may be used directly as a field in `@repr(C)` structs and unions as
  well as a parameter and return type in `extern` functions (e.g., optional
  callbacks in `VkAllocationCallbacks`, `wl_registry_listener`, and `WNDCLASSEXW`).

---

## 2. External declarations, calling conventions, global symbols, and callbacks

### 2.1 Grouped `extern "<abi>"` blocks and `@link(...)`

Foreign functions and data symbols are declared in grouped `extern` blocks bound
to a **logical library key** via `@link(...)`:

```dunder
capability unsafe
import std.ffi as ffi

@link("c")
extern "C" {
    fn malloc(size: usize) -> *mut ffi.c_void
    fn free(p: *mut ffi.c_void)

    @link_name("snprintf")
    fn c_snprintf(buf: *mut ffi.c_char, cap: usize, fmt: *const ffi.c_char, ...) -> ffi.c_int
}
```

#### Supported calling conventions (`<abi>`)

| Convention | Meaning and target ABI |
| --- | --- |
| `"C"` | Target's standard C ABI: AAPCS64 on `arm64-macos`/`arm64-ios`/`arm64-ios-simulator`/`arm64-linux`/`arm64-android` (including Apple-specific stack packing and variadics-on-stack on Darwin), full System V AMD64 classification (`INTEGER`/`SSE`/`MEMORY` for 1–16 bytes and stack copy/`sret` for >16 bytes) on `x86_64-linux`, Win64 on `x86_64-windows`, Wasm import ABI on `wasm32`/`wasm32-wasi`, and Xtensa Call0 ABI on `xtensa-esp32`. |
| `"system"` | Operating system API convention: Win64 on `x86_64-windows`, `"C"` on other targets. Recommended for Win32 and cross-platform system calls. |
| `"win64"`, `"sysv64"`, `"msvc-com"` | Accepted syntactically by the parser, but currently lowered to the target's standard C ABI (explicit per-call ABI override classification and MSVC C++ COM's hidden `sret` pointer in `RDX` for `<= 8`-byte structs are not yet implemented in `x86_isel.ddr`). |

#### The `@link(...)` attribute

`@link(...)` is attached to an `extern "<abi>" { ... }` block:

- `@link("<key>")` — specifies a logical library key (e.g., `"c"`, `"objc"`,
  `"metal"`, `"vulkan"`, `"wayland-client"`, `"d3d12"`, `"user32"`). On
  `wasm32`/`wasm32-wasi`, the string specifies the Wasm import module name (e.g.,
  `"wasi_snapshot_preview1"`).
- `@link(macos = "<lib>", linux = "<lib>", windows = "<lib>")` — specifies
  platform-specific library keys or canonical library names directly in the
  same block (e.g., `@link(macos = "/usr/lib/libsqlite3.dylib", linux = "libsqlite3.so.0")`).
  `darwin` covers macOS and iOS, `ios` covers device and simulator, and `android`
  selects the Bionic target.
- `@link(framework = "<Name>")` corresponds to the library key `framework:<Name>`.
  Dunder uses the versioned system path on macOS and
  `/System/Library/Frameworks/<Name>.framework/<Name>` on iOS.
- Optional named parameters in `@link(...)`:
  - `weak = true` — weak library and symbol binding (`LC_LOAD_WEAK_DYLIB` +
    `BIND_SYMBOL_FLAGS_WEAK_IMPORT` on Mach-O, `STB_WEAK` on ELF64). Used for
    optional newer OS frameworks (e.g., `MetalFX`) or optional symbols.
  - `delay = true` — delayed DLL loading on Windows via the PE32+ Delay-Load
    Import Directory (DataDir 13) so that the absence of, for example,
    `d3d12.dll` or `d3dcompiler_47.dll` does not prevent process startup.

#### Member attributes, variadics, and external data symbols (`static`)

Inside an `extern "<abi>" { ... }` block, each declaration can have:

- `pub` — exports the symbol from the module.
- `@link_name("<symbol>")` — binds the Dunder name to a different binary export
  name (e.g., multiple typed aliases for `objc_msgSend` or `curl_easy_setopt`).
- `@weak` — marks an individual symbol as weak even inside a normal block.
- `@delay` — marks an individual symbol for delay-loading on Windows.
- `@thread_safe` — marks that the function may be called from isolated `task` workers.
- `@requires(filesystem | network | process | stdio)` — attaches capability
  requirements to external functions just like regular Dunder functions.

*(Note: `elf.ddr` and `pe.ddr` support symbol versioning and PE ordinal import in
the `SymbolSpec` layer, but `@link_ordinal(N)` and `@link_version("<ver>")` are
not yet wired from source attributes in `hir_lower.ddr`.)*

**Functions in `extern` blocks** are always unsafe to call (calling them
requires an `unsafe` context). The `unsafe` keyword is therefore not written
before `fn` inside the block.

**Variadic functions** are written with `...` last in the parameter list after
at least one fixed parameter:

```dunder
@link("curl")
extern "C" {
    fn curl_easy_setopt(easy: *mut CURL, option: ffi.c_int, ...) -> ffi.c_int
}
```

When calling a variadic function, standard C promotion rules apply: arguments
after the last fixed parameter must be C-promoted scalars (`i32`, `u32`, `i64`,
`u64`, `isize`, `usize`, `*const T`, `*mut T`, `f64`, `extern fn`, or
`Option<extern fn>`). Smaller integers (`i8`, `u8`, `i16`, `u16`, `bool`) and
`f32` must be explicitly converted by the caller to `i32`/`u32` and `f64`,
respectively (the compiler emits a diagnostic if an unpromoted value is passed
variadically). Variadic aggregates are not supported.

**External data symbols (`static` / `static mut`)** import global constants or
variables exported by shared libraries (e.g., Wayland's `wl_*_interface`
tables, Cocoa's `NSDefaultRunLoopMode`/`NSApp`, and POSIX `environ`):

```dunder
@link("wayland-client")
extern "C" {
    static wl_compositor_interface: wl_interface
    static wl_shm_interface: wl_interface
}

@link("c")
extern "C" {
    static mut environ: *mut *mut ffi.c_char
}
```

An `extern static` is emitted as `STT_OBJECT` on ELF64, a data pointer in
`__DATA_CONST`/GOT on Mach-O, and a data slot in the IAT on PE32+. Reading,
writing (`static mut`), and taking the address (`addr_of(&wl_compositor_interface)`)
all require an `unsafe` context.

**Reachability-based pruning**: `target_is("...")` in `if`/`else if` branches is
evaluated at compile time before import registration. Unreachable `extern`
declarations do not generate `LC_LOAD_DYLIB`, `DT_NEEDED`, or IAT entries. A
Linux program with no reachable `extern` symbols thus continues to compile into
a completely static, libc-free ELF binary with direct system calls.

### 2.2 Callbacks (`extern "<abi>" fn`) and thread-safe runtime

A top-level function can be declared directly with a foreign calling convention
and passed as a typed function pointer to C, Objective-C, Win32, Wayland,
Vulkan, or COM:

```dunder
capability unsafe

extern "C" fn on_registry_global(
    data: *mut ffi.c_void,
    registry: *mut wl_registry,
    name: u32,
    iface: *const ffi.c_char,
    version: u32,
) {
    // ...
}
```

Guarantees and semantics for `extern "<abi>" fn` callbacks:

1. **Full C ABI in both directions**: parameters and return values may be
   arbitrary FFI types, including `@repr(C)` structs and unions by value,
   `@repr(<int>)` enums, raw pointers, and `Option<extern fn>`.
2. **Register preservation**: the callback prologue saves and restores all
   callee-saved registers according to the target ABI (including `x19..x28` and
   `d8..d15` on ARM64, and `XMM6..XMM15` on Win64).
3. **Thread-isolated arena context for concurrency, reentrancy, and foreign threads**:
   - In `arm64_isel.ddr` and `x86_isel.ddr`, an `extern "<abi>" fn` callback saves
     the thread's arena registers in the prologue (`X19`–`X21` on ARM64 and `R15`
     on SysV x86-64), zeroes them so that any allocations inside the callback use
     an isolated/fresh arena without colliding with the caller, and restores the
     registers in the epilogue (never through a shared global slot).
   - Multiple `task scope` workers can concurrently call `@thread_safe`-marked
     `extern` functions while the program also uses `extern "<abi>" fn`
     callbacks without corrupting the workers' per-thread arenas.
   - Reentrant callbacks (e.g., `DispatchMessageW` -> `WndProc` -> Win32 call ->
     another `WndProc`, or nested AppKit delegates) work to arbitrary depth
     because each activation saves and restores its own arena registers on the
     stack.
   - **Foreign OS threads** (e.g., Metal completion handlers, audio callbacks, or
     driver threads) work directly without OS TLS requirements or status 111:
     when the arena registers are zeroed on entry, a lightweight `ThreadArena` is
     created on demand for the callback activation.
4. **Trap boundary (Abort-on-trap)**: Dunder traps (`panic`, `assert`, overflow,
   invalid index) must never unwind the stack through foreign C/ObjC/COM/OS
   code. A trap reaching the boundary of an `extern "<abi>" fn` writes a
   diagnostic to stderr and terminates the process immediately and
   deterministically.
5. **Capabilities**: if an `extern "<abi>" fn` uses `@requires(...)`, the
   capability is checked at the site where the function value is taken, just like
   for regular function values.

### 2.3 Resource-safe dynamic loading (`std.dl`)

For libraries that are optional at runtime, selected dynamically (e.g., Wayland
vs. X11 in the same Linux binary), or load functions through a driver loader
(e.g., Vulkan `vkGetInstanceProcAddr`/`vkGetDeviceProcAddr` or
`eglGetProcAddress`), `std.dl` provides a resource-safe interface:

```dunder
capability unsafe
import std.dl as dl
import std.ffi as ffi

unsafe fn open_vulkan() -> Result<(dl.Library, dl.ProcResolver), string> {
    lib := dl.Library::open_first(&["libvulkan.so.1", "libvulkan.so"], .Now)?
    resolver := dl.ProcResolver::from_library_context_proc_addr(
        &lib,
        "vkGetInstanceProcAddr",
        ffi.null_mut<ffi.c_void>(),
    )?
    .Ok((lib, resolver))
}
```

Contract in `std.dl`:

- `pub enum LoadMode { Default, Lazy, Now }` — replaces raw POSIX integers (`1`,
  `2`), with `mode_flags(mode: LoadMode) -> i32`.
- `@resource(dispose) pub opaque struct Library` (and `unsafe impl Sendable for Library`):
  - `unsafe Library::open(path: string) -> Result<Library, string>`
  - `unsafe Library::open_with(path: string, mode: LoadMode) -> Result<Library, string>`
  - `unsafe Library::open_lazy(path: string) -> Result<Library, string>`
  - `unsafe Library::open_first(candidates: &[]string, mode: LoadMode) -> Result<Library, string>` (alias `open_any`)
  - `unsafe Library::current() -> Result<Library, string>` (alias `current_process`)
  - `lib.is_open() -> bool`, `lib.raw_handle() -> *mut ffi.c_void`, `unsafe lib.close() -> bool`, `unsafe lib.leak() -> *mut ffi.c_void`
  - `unsafe lib.symbol(name: string) -> Result<*mut ffi.c_void, string>` / `unsafe lib.try_symbol(name: string) -> Option<*mut ffi.c_void>`
  - `unsafe lib.load_required_symbols(names: &[]string) -> Result<[]*mut ffi.c_void, string>` (alias `load_symbols`) — loads an entire group of required symbols and reports all missing names in a single aggregated error.
  - `unsafe lib.load_optional_symbols(names: &[]string) -> []Option<*mut ffi.c_void>` — returns `.Some(...)`/`.None` per symbol.
  - `unsafe lib.resolver() -> ProcResolver` — creates a `ProcResolver` bound to the library.
  - `dispose` releases the handle (`dlclose` / `FreeLibrary`). The caller is
    responsible for keeping `Library` alive for as long as any resolved function
    pointer may be called.
- **Unified lookup and chains (`ProcResolver` and `ProcChain`)**:
  - `unsafe ProcResolver::from_library(&lib)` / `unsafe from_raw_library(handle: *mut ffi.c_void)`
  - `unsafe ProcResolver::from_proc_addr(get_proc: extern "C" fn(*const ffi.c_char) -> *mut ffi.c_void)` / `unsafe from_proc_addr_ptr(raw_fn: *mut ffi.c_void)` / `unsafe from_library_proc_addr(&lib, loader_symbol)` — for 1-argument lookups (e.g., `eglGetProcAddress`, `glXGetProcAddress`).
  - `unsafe ProcResolver::from_context_proc_addr(context: *mut ffi.c_void, get_proc: extern "C" fn(*mut ffi.c_void, *const ffi.c_char) -> *mut ffi.c_void)` / `unsafe from_context_proc_addr_ptr(context: *mut ffi.c_void, raw_fn: *mut ffi.c_void)` / `unsafe from_library_context_proc_addr(&lib, loader_symbol, context: *mut ffi.c_void)` as well as `unsafe resolver.derive_context(loader_symbol, context: *mut ffi.c_void)` — for 2-argument context lookups (e.g., `vkGetInstanceProcAddr` -> `vkGetDeviceProcAddr`).
  - `ProcChain` (`new`, `from_resolvers`, `push`, `len`, `is_empty`, as well as `unsafe` `try_resolve -> Option<*mut ffi.c_void>`, `resolve -> Result<*mut ffi.c_void, string>`, `load_required_symbols -> Result<[]*mut ffi.c_void, string>`, `load_optional_symbols -> []Option<*mut ffi.c_void>`) — ordered fallback chain of resolvers (e.g., device -> instance -> library).
  - Module functions: `unsafe dl.load_required_symbols`, `unsafe dl.load_optional_symbols`, `unsafe dl.load_proc_symbols`, `unsafe dl.load_optional_proc_symbols`, plus the low-level typed functions `dl.open(path: *const ffi.c_char, flags: i32) -> *mut ffi.c_void`, `open_with_mode`/`open_default`/`open_lazy`/`open_now`/`open_self` (returning `*mut ffi.c_void`), `symbol(library: *mut ffi.c_void, name: *const ffi.c_char) -> *mut ffi.c_void`, `symbol_named(library: *mut ffi.c_void, name: string) -> *mut ffi.c_void`, and `close(library: *mut ffi.c_void) -> i32`.

---

## 3. Safety and capability model

### 3.1 Strictly module-scoped `capability unsafe`

A module header declares which privileges may be used directly in the file, for
example `capability filesystem, unsafe`.

- `capability unsafe` is checked **strictly per module**. If module A imports
  module B (e.g., `std.alloc` or an FFI binding) that declares
  `capability unsafe`, module A **never** inherits `unsafe` privileges.
- Without `capability unsafe` in the module's own header, `extern` blocks,
  `extern "<abi>" fn` definitions, `unsafe fn`, `unsafe { ... }`,
  `@thread_safe`, destructuring of `@resource(dispose)`, and
  `unsafe impl Sendable` and `unsafe impl Sync` (for `@resource`, raw pointers,
  or interior mutability) are rejected. Verified safe `impl Sendable`/`impl Sync`
  for non-`@resource` `opaque struct` types does not require `capability unsafe`.
- Safe code may call public, safe wrapper functions exposed by an `unsafe`
  module, provided that the wrapper upholds the contracts for lifetime,
  alignment, non-nullness, and aliasing.

### 3.2 Unified `unsafe` and `@requires` checking

- Calls to `extern` functions, calls through `extern fn` values, dereferencing
  or pointer arithmetic on `*const T`/`*mut T`, reading `union` fields,
  reading/writing/taking the address of `extern static`, and
  `as_ref`/`as_mut`/`bytes_view` belong to the unsafe language boundary (an
  `unsafe` context is currently required for `extern` calls, `union` reads,
  `extern static`, `addr_of`, `bytes_view`, `as_ref`, and `as_mut`; pointer
  arithmetic and `.read`/`.write` should also be kept inside `unsafe`).
- Capability requirements (`@requires(filesystem | network | process | stdio)`)
  are checked uniformly at direct calls, when taking the function value from an
  `extern` declaration (`f := my_extern`), and when a function is used as an
  `extern "<abi>" fn` callback.

### 3.3 Native library allowlist (`native_libs`)

For third-party dependencies in `dunder.toml`, `capabilities = ["unsafe"]` alone
is not enough to link arbitrary native libraries. Each dependency must also have
the logical library keys it links approved in `native_libs`:

```toml
[dependencies]
vk = { path = "../vk", capabilities = ["unsafe"], native_libs = ["vulkan", "wayland-client"] }
```

Rules:

- The default value of `native_libs` on a dependency is `[]` (no native
  libraries allowed).
- `native_libs = ["*"]` explicitly grants unrestricted native linking to the
  dependency.
- The root package and the built-in standard library (`std`/`sys`) are
  unrestricted.
- For transitive dependencies, the intersection along the dependency chain
  applies: a key must be approved (explicitly or via `"*"`) at every step from
  the root project down to the linking package.
- If a dependency contains a reachable `@link("<key>")` declaration that is not
  in its granted `native_libs`, the build stops with an error message pointing
  out the dependency and the disallowed library key.

### Object memory and private stack slots

- Raw memory access must refer to a live source object or an externally
  provided region and stay within the object's valid range. A round-trip
  through `usize` grants no new access right to other local objects.
- Compiler spill slots, unexposed locals, and FP/LR linkage are private
  implementation storage that foreign code must not read or write. An explicit
  `addr_of(&place)` exposes only the specified object during its lifetime and
  borrowing rule.
- Recursion and callbacks create separate activations. Ordinary external calls
  return once or terminate the process; stack switching, `longjmp`, and
  `returns-twice` are not part of an ordinary `extern` contract.

## File access through delegated handles

For higher OS privileges, `capability unsafe` is complemented by
`capability filesystem`, `network`, `process`, and `stdio` as well as delegated
handles (`fs.ReadFile`, `fs.WriteFile`, `fs.ReadDir`, `process.Executable`). A
module with `capability filesystem` selects paths using `grant(path)` and can
then hand the opaque handle over to unprivileged modules that call its methods
without themselves possessing `capability filesystem`. The handles store a path
that the operating system resolves on each operation (including symbolic links
and relative paths) and can be opened into streaming `@resource(dispose)` handles
(`FileReader`, `FileWriter`, `File`).

---

## 4. Manifest policy (`dunder.toml`), library registry, and binary emitters

### 4.1 Schema in `dunder.toml` and CLI flags

The following sections and keys control native linking and application packaging
in `dunder.toml`:

```toml
name = "studio"
version = "0.1.0"
root = "src/main.ddr"

[dependencies]
gfx = { path = "../gfx", capabilities = ["unsafe"], native_libs = ["metal", "objc", "vulkan", "d3d12", "dxgi"] }

[native]
lib_dirs = ["libs"]
rpath = ["$ORIGIN/../lib"]
stage = true

[native.libs.vulkan]
weak = false
stage = true

[target.arm64-macos.native]
rpath = ["@executable_path/../Frameworks"]

[target.arm64-macos.native.libs.vulkan]
path = "@rpath/libMoltenVK.dylib"

[target.x86_64-linux.native]
libc = "glibc"

[target.x86_64-linux.native.libs.curl]
soname = "libcurl.so.4"

[target.x86_64-windows.native.libs.d3d12]
dll = "d3d12.dll"
delay = true

[app]
subsystem = "gui"
dpi_aware = true
utf8 = true
icon = "assets/studio.ico"
bundle_id = "org.example.studio"
entitlements = "macos/entitlements.plist"
frameworks = ["vendor/MoltenVK.framework"]
```

Summary of schema fields:

| Section / Key | Type / Values | Description |
| --- | --- | --- |
| `[dependencies.<name>].native_libs` | `[]string` (default `[]`) | Allowed logical library keys or `["*"]`. |
| `[native].rpath` / `[target.<t>.native].rpath` | `[]string` | Paths for `LC_RPATH` (Mach-O) or `DT_RUNPATH` (ELF64). |
| `[native].lib_dirs` / `[target.<t>.native].lib_dirs` | `[]string` | Local shared-library search directories (relative to `dunder.toml` unless absolute), merged root → family → exact target. |
| `[native].stage` / `[target.<t>.native].stage` | `bool` (default `true`) | Controls whether resolved local shared libraries are automatically copied next to the output binary (or into `Frameworks/` for `--app`) with auto-RPATH. |
| `[native].libc` / `[target.<t>.native].libc` | `"glibc"` \| `"musl"` \| `"bionic"` | Linux selects dynamic linker and libc SONAME (default `"glibc"`). `"bionic"` is Android's default and may be specified in Android's target section. |
| `[native.libs.<key>]` / `[target.<t>.native.libs.<key>]` | Table | Overrides the key `<key>` with fields `path`, `framework`, `soname`, `dll` (strings) as well as `weak`, `delay`, `stage` (booleans). Per-library `stage` overrides `[native].stage` unless `--no-stage` is passed. |
| `[app].subsystem` | `"console"` \| `"gui"` | Windows PE32+ subsystem (`CUI = 3` default, `GUI = 2`). |
| `[app].dpi_aware` | `bool` | Embeds `PerMonitorV2` DPI awareness in the Windows `.rsrc` manifest. |
| `[app].utf8` | `bool` | Embeds `<activeCodePage>UTF-8</activeCodePage>` in the Windows `.rsrc` manifest. |
| `[app].icon` | `string` | Relative path to `.ico` file (accepted in `dunder.toml`/build receipt; embedding in Windows `.rsrc` not yet wired up). |
| `[app].bundle_id` | `string` | Custom `CFBundleIdentifier` for `.app` on macOS and iOS. |
| `[app].entitlements` | `string` | Relative path to XML entitlements sealed into Mach-O `CodeDirectory`. |
| `[app].frameworks` | `[]string` | Local `.framework`/`.dylib` bundles copied into `Contents/Frameworks/` on macOS or `Frameworks/` on iOS. |

**Resolution priority order for a logical key**:
1. `[target.<exact-target>.native.libs.<key>]` (e.g., `x86_64-linux`, `arm64-macos`)
2. `[target.<family>.native.libs.<key>]` (e.g., `macos`, `ios`, `darwin`, `android`, `linux`, `windows`)
3. `[native.libs.<key>]`
4. The compiler's built-in library registry (Section 4.2)

**CLI flags** (override the respective manifest value for the build):

- `--subsystem console|gui` — selects the Windows PE32+ subsystem.
- `--rpath <path>` — adds an `LC_RPATH`/`DT_RUNPATH` entry (repeatable).
- `--libc gnu|musl` — selects the Linux libc ABI and `PT_INTERP`.
- `-L <dir>` / `--lib-dir <dir>` — adds a local shared-library search directory (repeatable; also accepts `-L=<dir>`, `-L<dir>`, `--lib-dir=<dir>`).
- `--link <path>` — explicitly links, verifies, and stages a local shared library (`.dylib`, `.so`, or `.dll`; repeatable).
- `--no-stage` — verifies local shared libraries at compile time without copying them next to the output or adding automatic RPATH entries.

All `[native]`, `[app]`, `native_libs`, and CLI linking settings — plus the
contents of resolved and staged local libraries — are included in the build
receipt (`build_receipt`) so that a changed link choice or rebuilt library
always invalidates a previously cached build.

#### Local shared-library verification, auto-RPATH, and staging

For pure Dunder programs and standard OS libraries, local library inspection is
skipped with zero disk I/O. When `-L` / `--lib-dir`, `--link`, `[native].lib_dirs`,
or a local file path in `@link(...)` / `[native.libs.<key>]` is present, the
compiler resolves each reachable external library in priority order:

1. Explicit `--link <path>` (matched by filename, SONAME/install name, or normalized stem such as `libfoo.dylib` / `libfoo.so.1` / `foo.dll` → `foo`).
2. `[native.libs.<key>]` override pointing to an existing local file (relative to `dunder.toml`).
3. Direct local path in `@link("./libfoo.dylib")` / `@link("libs/foo.dll")`.
4. Search directories (`-L` / `--lib-dir`, followed by `[native].lib_dirs`).

Each resolved library is inspected directly in-process without external tools
(Mach-O thin 64-bit and Universal/Fat export trie + symtab fallback; ELF64
program-header-only `DT_GNU_HASH` / `DT_HASH`, working on stripped `.so` files;
PE32+ `AddressOfNames` binary search):

- **Compile-time target & export checks (`E5003`)**: Architecture/format
  mismatches (e.g., an `x86_64` Linux `.so` linked into an `arm64-linux` build,
  or a Mach-O `.dylib` linked into an `x86_64-windows` build) and missing
  non-weak symbols are rejected during both `dunder build` and `dunder check`
  with `"did you mean ...?"` suggestions (Mach-O umbrella re-exports and `@weak`
  imports are respected).
- **Automatic staging & RPATH**: Unless `--no-stage`, `stage = false`, or
  `--staticlib` is active, resolved local libraries are atomically staged next
  to the output binary — or into `Contents/Frameworks/` (macOS) / `Frameworks/`
  (iOS) before code signing for `--app` bundles — and the matching RPATH
  (`@executable_path`, `@loader_path` for dylibs, `@executable_path/../Frameworks`
  or `@executable_path/Frameworks` for `--app`, and `$ORIGIN` on Linux/Android)
  is automatically added without duplicates. Unchanged byte-identical staged
  libraries are skipped in place on rebuilds without rewriting.

### 4.2 Built-in logical library registry

The compiler includes a built-in resolution table for known OS and graphics
libraries. Source code therefore does not need to hardcode platform-specific
filenames or `/System/Library/Frameworks/...` paths.

| Logical key | `arm64-macos` / `ios` | `arm64-linux` / `x86_64-linux` (`glibc`) | `arm64-linux` / `x86_64-linux` (`musl`) | `arm64-android` (`bionic`) | `x86_64-windows` |
| --- | --- | --- | --- | --- | --- |
| `c` | `/usr/lib/libSystem.B.dylib` | `libc.so.6` | `libc.musl-<arch>.so.1` | `libc.so` | `ucrtbase.dll` |
| `dl` | `/usr/lib/libSystem.B.dylib` | `libdl.so.2` | `libc.musl-<arch>.so.1` | `libdl.so` | `kernel32.dll` |
| `m` | `/usr/lib/libSystem.B.dylib` | `libm.so.6` | `libc.musl-<arch>.so.1` | `libm.so` | `ucrtbase.dll` |
| `pthread` | `/usr/lib/libSystem.B.dylib` | `libpthread.so.0` | `libc.musl-<arch>.so.1` | `libc.so` | `kernel32.dll` |
| `objc` | `/usr/lib/libobjc.A.dylib` | — | — | — | — |
| `metal` | `Metal.framework` | — | — | — | — |
| `appkit` | `AppKit.framework` | — | — | — | — |
| `cocoa` | `Cocoa.framework` | — | — | — | — |
| `uikit` | `UIKit.framework` | — | — | — | — |
| `foundation` | `Foundation.framework` | — | — | — | — |
| `quartzcore` | `QuartzCore.framework` | — | — | — | — |
| `coregraphics` | `CoreGraphics.framework` | — | — | — | — |
| `corevideo` | `CoreVideo.framework` | — | — | — | — |
| `vulkan` | `@rpath/libvulkan.1.dylib` | `libvulkan.so.1` | `libvulkan.so.1` | `libvulkan.so` | `vulkan-1.dll` |
| `wayland-client` | — | `libwayland-client.so.0` | `libwayland-client.so.0` | — | — |
| `x11` | — | `libX11.so.6` | `libX11.so.6` | — | — |
| `xcb` | — | `libxcb.so.1` | `libxcb.so.1` | — | — |
| `xkbcommon` | — | `libxkbcommon.so.0` | `libxkbcommon.so.0` | — | — |
| `android`, `log`, `EGL`, `GLESv2`, `GLESv3`, `jnigraphics`, `mediandk`, `aaudio` | — | — | — | `lib<key>.so` | — |
| `kernel32` | — | — | — | — | `kernel32.dll` |
| `user32` | — | — | — | — | `user32.dll` |
| `gdi32` | — | — | — | — | `gdi32.dll` |
| `ole32` | — | — | — | — | `ole32.dll` |
| `ws2_32` | — | — | — | — | `ws2_32.dll` |
| `d3d12` | — | — | — | — | `d3d12.dll` |
| `dxgi` | — | — | — | — | `dxgi.dll` |
| `d3dcompiler` | — | — | — | — | `d3dcompiler_47.dll` |
| `advapi32` | — | — | — | — | `advapi32.dll` |
| `shell32` | — | — | — | — | `shell32.dll` |
| `ucrt` | `/usr/lib/libSystem.B.dylib` | `libc.so.6` | `libc.musl-<arch>.so.1` | `libc.so` | `ucrtbase.dll` |

In addition to the table above, Darwin targets support the framework form
`@link(framework = "<Name>")` (internal key `framework:<Name>`), which
automatically resolves to
`/System/Library/Frameworks/<Name>.framework/Versions/<ver>/<Name>` on macOS
(`C` for `Foundation`/`AppKit`, `B` for `Message`/`System`, otherwise `A`) and
`/System/Library/Frameworks/<Name>.framework/<Name>` on iOS and iOS Simulator.
On Linux, `<arch>` is replaced by `aarch64` and `x86_64`, respectively. On
Windows, `"c"` resolves to `ucrtbase.dll` (matching `"ucrt"` and `"m"`), the
explicit legacy key `"msvcrt"` remains recognized as `msvcrt.dll`, and unknown
keys without a dot are normalized to lowercase with the `.dll` extension. For
MoltenVK on macOS, the `vulkan` key is overridden as needed via
`[target.arm64-macos.native.libs.vulkan]`.

### 4.3 Guarantees of the built-in binary emitters

#### Mach-O (`arm64-macos`, `arm64-ios`, `arm64-ios-simulator`)

- **Dyld Shared Cache**: System libraries and frameworks are resolved directly
  from the Darwin dyld shared cache via their canonical install names in
  `LC_LOAD_DYLIB`, without `.tbd` files or an installed Xcode SDK.
- **Binding and segments**: Imported function and data pointers are bound using
  `LC_DYLD_CHAINED_FIXUPS` in the read-only `__DATA_CONST` segment (compatible
  with modern dyld requirements and `codesign --verify --strict`).
- **Load commands**: Emits `LC_LOAD_DYLIB`, `LC_LOAD_WEAK_DYLIB` (with
  `BIND_SYMBOL_FLAGS_WEAK_IMPORT` for weak symbols), `LC_RPATH`, and
  `LC_BUILD_VERSION`.
- **Dynamic `text_off`**: The start offset for `__text` is computed dynamically
  and page-aligned to `16,384` bytes regardless of the number of load commands
  (no 16 KiB upper limit); the DWARF base address and `adrp` relocations follow
  the same `text_off`.
- **Signing and `.app` bundles**: The built-in ad hoc signer supports
  entitlements in `CodeDirectory` (`CSSLOT_ENTITLEMENTS`) when
  `[app].entitlements` is specified. The `.app` bundler supports embedded
  frameworks and staged local dylibs in `Contents/Frameworks/` (macOS) or
  `Frameworks/` (iOS), including relative symlinks such as
  `Versions/Current -> A` (and rejects dangling or escaping symlinks).

#### ELF64 (`arm64-linux`, `x86_64-linux`, `arm64-android`)

- **Static default for pure Dunder**: Programs without reachable `extern`
  symbols are emitted as 100% static, libc-free ELF binaries with direct system
  calls.
- **Dynamic ELF binaries**: Emits `ET_EXEC` (fixed base address) by default on
  Linux with `PT_GNU_RELRO` and `DT_BIND_NOW` so that the GOT table is made
  read-only immediately after startup binding (`elf.ddr` also includes an opt-in
  `pie` mode for `ET_DYN` that is not yet enabled for Linux executables in
  `driver.ddr`; `arm64-android` executables emit `ET_DYN` PIE with
  `PT_INTERP = /system/bin/linker64`).
- **Tables and symbols**: Emits `DT_NEEDED` (always versioned SONAMEs on Linux,
  never `-dev` symlinks), `DT_RUNPATH`, `DT_GNU_HASH` and SysV `DT_HASH`,
  `STT_FUNC` for functions, general `STT_OBJECT` entries for `extern static`
  data symbols, and `STB_WEAK` for weak symbols.
- **Symbol versioning**: `elf.ddr` supports `DT_VERSYM`, `DT_VERNEED`, and
  `DT_VERNEEDNUM` in its low-level interface (`SymbolSpec.version_name`), though
  it is not yet wired to attributes in `.ddr` source code.
- **Selectable libc ABI (`glibc` / `musl` / `bionic`)**: Sets the appropriate
  `PT_INTERP` (`/lib/ld-linux-aarch64.so.1` or `/lib64/ld-linux-x86-64.so.2` for
  glibc; `/lib/ld-musl-aarch64.so.1` or `/lib/ld-musl-x86_64.so.1` for musl;
  `/system/bin/linker64` for Android Bionic) along with the corresponding default
  SONAMEs.

#### PE32+ (`x86_64-windows`)

- **Dynamic headers**: `SizeOfHeaders` is computed from the actual number of
  sections (no 512-byte limit).
- **Subsystem**: Supports both `IMAGE_SUBSYSTEM_WINDOWS_CUI` (`3`, default) and
  `IMAGE_SUBSYSTEM_WINDOWS_GUI` (`2`, via `[app] subsystem = "gui"` or
  `--subsystem gui`) without an unwanted console window for graphics programs.
- **Resources (`.rsrc`, DataDir 2)**: When `[app].dpi_aware` or `[app].utf8` is
  enabled, a Win32 XML application manifest is embedded (`PerMonitorV2`, `UTF-8`
  activeCodePage, Windows 10/11 `supportedOS` GUID). (`pe.ddr` also supports
  `.pdata`/`.xdata` and `.reloc`/ASLR at the API level, though `driver.ddr` does
  not enable `aslr` or `unwind` for executables yet; `__chkstk` and `.ico`
  embedding are not yet emitted.)
- **Import tables**: Writes the IAT directly into read-only `.rdata`, supports
  the Delay-Load Import Directory (DataDir 13) for `delay = true` libraries, and
  uses `ucrtbase.dll` as the default UCRT. (Ordinal import is supported in
  `pe.ddr` but not yet from source attributes.)

#### Exporting C-ABI static and dynamic libraries

All native targets support exporting C-ABI libraries via `dunder build --staticlib`,
`dunder build --dylib`, `dunder build --kind <bin|staticlib|dylib>`, or
top-level `kind = "staticlib" | "dylib"` in `dunder.toml`:

```dunder
capability unsafe

fn helper(x: i64) -> i64 { x * 2 }

@export("mylib_compute")
extern "C" fn mylib_compute(x: i64) -> i64 {
    helper(x) + 1
}
```

- **Exported symbols & hygiene**: Only `@export("...") extern "C"` (or
  `extern "system"`) functions are exported with external linkage (`N_EXT` in
  Mach-O, `STB_GLOBAL` in ELF, `IMAGE_SYM_CLASS_EXTERNAL` in COFF, and dynamic
  export tables in `.dylib`/`.so`/`.dll`). Supported parameter/return types
  include scalars, pointers, `@repr(C)` structs/unions, `@repr(<int>)` open
  enums, `extern "C" fn`, and `Option<extern "C" fn>`. All internal functions
  and runtime helpers remain local/hidden, allowing multiple Dunder static
  libraries to be linked into one host binary without symbol collisions.
- **Linking against shared libraries from Dunder**: A bare library name such as
  `@link("mylib")` resolves automatically to `@rpath/libmylib.dylib` on
  macOS/iOS, `libmylib.so` on Linux/Android, and `mylib.dll` on Windows
  (matching `dunder build --dylib` output). Pass `-L <dir>`, `--link <path>`, or
  configure `[native] lib_dirs = [...]` in `dunder.toml` to verify architecture
  and exports at compile time, inject the platform RPATH automatically, and
  stage the shared library beside the output (or into `Frameworks/` for `--app`)
  with zero manual `--rpath` flags or copying. On Windows,
  `@link("mylib.dll", delay = true)` emits position-independent delay-load
  thunks (`LoadLibraryA` + `GetProcAddress`) that resolve lazily on first call
  in both `.exe` and rebased `.dll` images.
- **Mach-O (`arm64-macos`, `arm64-ios`, `arm64-ios-simulator`)**:
  `--staticlib` emits an 8-byte-aligned BSD `ar` archive (`__.SYMDEF SORTED`)
  wrapping an `MH_OBJECT` `.o` marked `MH_SUBSECTIONS_VIA_SYMBOLS` so Apple's
  linker can dead-strip unused functions (`-dead_strip`). `--dylib` emits an
  ad hoc-signed `MH_DYLIB` with `LC_ID_DYLIB` (`@rpath/<basename>`),
  `LC_DYLD_EXPORTS_TRIE`, `LC_DYLD_CHAINED_FIXUPS`, deterministic `LC_UUID`,
  and `LC_CODE_SIGNATURE`.
- **ELF64 (`arm64-linux`, `x86_64-linux`, `arm64-android`)**:
  `--staticlib` emits a SysV `ar` archive wrapping an `ET_REL` `.o` with
  per-function `.text.<sym>` sections (enabling `--gc-sections` dead-stripping)
  and `.note.GNU-stack`. `--dylib` emits a position-independent `ET_DYN` shared
  object with `DT_SONAME`, `PT_GNU_RELRO`, `.dynsym`, and `DT_GNU_HASH`.
- **PE32+ (`x86_64-windows`)**:
  `--staticlib` emits a COFF `.lib` archive wrapping an x86-64 COFF `.obj`.
  `--dylib` emits a PE32+ `.dll` (`IMAGE_FILE_DLL`) with a sorted Export
  Directory (`DataDirectory[0]`), 64-bit base relocations (`.reloc`,
  `DataDirectory[5]`), and a default `DllMain` returning `TRUE`.
- **Allocator isolation**: Library builds route Dunder heap allocations through
  the host allocator (`calloc`/`free` on POSIX/Darwin, `GetProcessHeap` +
  `HeapAlloc`/`HeapFree` on Windows) so calls from C, C++, or Rust do not leak
  per-call thread-arena slabs.

#### WebAssembly (`wasm32`, `wasm32-wasi`)

- Reachable `extern` blocks become typed Wasm function imports under the
  specified import module (`@link("wasi_snapshot_preview1")`, `@link("env")`,
  etc.).
- `@repr(C)` structs and unions use 32-bit pointers and are passed via pointers
  in linear memory.
- `extern "C" fn` callbacks are placed in the exported
  `__indirect_function_table` table so the host can call them via `call_indirect`.

---

## 5. Examples for real-world OS and graphics APIs

### 5.1 Metal and Objective-C (macOS)

```dunder
capability unsafe
import std.ffi as ffi

extern type MTLDevice
extern type ObjcClass
extern type ObjcSel
extern type NSString

@repr(C)
struct MTLClearColor {
    red: f64,
    green: f64,
    blue: f64,
    alpha: f64,
}

@link("metal")
extern "C" {
    fn MTLCreateSystemDefaultDevice() -> *mut MTLDevice
}

@link("foundation")
extern "C" {
    static NSDefaultRunLoopMode: *const NSString
}

@link("objc")
extern "C" {
    fn objc_getClass(name: *const ffi.c_char) -> *mut ObjcClass
    fn sel_registerName(name: *const ffi.c_char) -> *mut ObjcSel

    @link_name("objc_msgSend")
    fn msg_send_ptr(obj: *mut ffi.c_void, sel: *mut ObjcSel) -> *mut ffi.c_void

    @link_name("objc_msgSend")
    fn msg_send_set_clear_color(
        pass: *mut ffi.c_void,
        sel: *mut ObjcSel,
        color: MTLClearColor,
    )
}
```

`MTLClearColor` (four `f64`s, HFA) is passed directly in `d0..d3` according to
the Apple ARM64 ABI without manual pointer rewriting, and
`NSDefaultRunLoopMode` is imported directly as a data symbol from
`Foundation.framework` in the dyld shared cache.

### 5.2 Vulkan (Linux, Windows, and macOS)

```dunder
capability unsafe
import std.dl as dl
import std.ffi as ffi

extern type VkInstance_T

@repr(i32)
enum VkResult {
    Success = 0,
    NotReady = 1,
    ErrorOutOfHostMemory = -1,
}

@repr(C)
union VkClearValue {
    color: [f32; 4],
    depth_stencil: VkClearDepthStencilValue,
}

@repr(C)
struct VkClearDepthStencilValue {
    depth: f32,
    stencil: u32,
}

@repr(C)
struct VkAllocationCallbacks {
    pUserData: *mut ffi.c_void,
    pfnAllocation: Option<extern "system" fn(*mut ffi.c_void, usize, usize, u32) -> *mut ffi.c_void>,
    pfnReallocation: Option<extern "system" fn(*mut ffi.c_void, *mut ffi.c_void, usize, usize, u32) -> *mut ffi.c_void>,
    pfnFree: Option<extern "system" fn(*mut ffi.c_void, *mut ffi.c_void)>,
    pfnInternalAllocation: Option<extern "system" fn(*mut ffi.c_void, usize, u32, u32)>,
    pfnInternalFree: Option<extern "system" fn(*mut ffi.c_void, usize, u32, u32)>,
}

@repr(C)
struct VkInstanceFns {
    vkDestroyInstance: extern "system" fn(*mut VkInstance_T, *const VkAllocationCallbacks),
    vkEnumeratePhysicalDevices: extern "system" fn(*mut VkInstance_T, *mut u32, *mut *mut ffi.c_void) -> VkResult,
}
```

### 5.3 DirectX 12 and COM (Windows)

```dunder
capability unsafe
import std.ffi as ffi

extern type ID3D12DescriptorHeap

@repr(C)
struct GUID {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [u8; 8],
}

@repr(C)
struct D3D12_CPU_DESCRIPTOR_HANDLE {
    ptr_val: usize,
}

@repr(C)
struct ID3D12DescriptorHeapVtbl {
    QueryInterface: extern "system" fn(*mut ID3D12DescriptorHeap, *const GUID, *mut *mut ffi.c_void) -> i32,
    AddRef: extern "system" fn(*mut ID3D12DescriptorHeap) -> u32,
    Release: extern "system" fn(*mut ID3D12DescriptorHeap) -> u32,
    // ... intermediate COM methods ...
    GetCPUDescriptorHandleForHeapStart: extern "msvc-com" fn(*mut ID3D12DescriptorHeap) -> D3D12_CPU_DESCRIPTOR_HANDLE,
}

@link("d3d12", delay = true)
extern "system" {
    fn D3D12CreateDevice(
        adapter: *mut ffi.c_void,
        min_feature_level: u32,
        riid: *const GUID,
        out_device: *mut *mut ffi.c_void,
    ) -> i32
}
```

`delay = true` delays loading of `d3d12.dll`. *(Note: `"msvc-com"` is accepted
in syntax, but is currently lowered as the regular Win64 C ABI — COM
methods returning structs `<= 8` bytes therefore currently need to be called
with an explicit hidden return pointer in the parameters.)*

### 5.4 Win32 window and callback (Windows)

```dunder
capability unsafe
import std.ffi as ffi

extern type HWND_T
extern type HINSTANCE_T

@repr(C)
struct WNDCLASSEXW {
    cbSize: u32,
    style: u32,
    lpfnWndProc: Option<extern "system" fn(*mut HWND_T, u32, usize, isize) -> isize>,
    cbClsExtra: i32,
    cbWndExtra: i32,
    hInstance: *mut HINSTANCE_T,
    hIcon: *mut ffi.c_void,
    hCursor: *mut ffi.c_void,
    hbrBackground: *mut ffi.c_void,
    lpszMenuName: *const u16,
    lpszClassName: *const u16,
    hIconSm: *mut ffi.c_void,
}

@link("user32")
extern "system" {
    fn RegisterClassExW(wc: *const WNDCLASSEXW) -> u16
    fn DefWindowProcW(hwnd: *mut HWND_T, msg: u32, wparam: usize, lparam: isize) -> isize
}

extern "system" fn wnd_proc(hwnd: *mut HWND_T, msg: u32, wparam: usize, lparam: isize) -> isize {
    unsafe { DefWindowProcW(hwnd, msg, wparam, lparam) }
}

unsafe fn register_window(inst: *mut HINSTANCE_T) -> u16 {
    wc := WNDCLASSEXW {
        cbSize: u32(size_of(WNDCLASSEXW)),
        lpfnWndProc: .Some(wnd_proc),
        hInstance: inst,
        lpszClassName: w"DunderWindow".as_ptr(),
        ..zeroed()
    }
    RegisterClassExW(addr_of(&wc))
}
```

### 5.5 Wayland client (Linux)

```dunder
capability unsafe
import std.ffi as ffi

extern type wl_display
extern type wl_registry
extern type wl_interface

@repr(C)
union wl_argument {
    i: i32,
    u: u32,
    f: i32,
    s: *const ffi.c_char,
    o: *mut ffi.c_void,
    n: u32,
    a: *mut ffi.c_void,
    h: i32,
}

@repr(C)
struct wl_registry_listener {
    global: Option<extern "C" fn(*mut ffi.c_void, *mut wl_registry, u32, *const ffi.c_char, u32)>,
    global_remove: Option<extern "C" fn(*mut ffi.c_void, *mut wl_registry, u32)>,
}

@link("wayland-client")
extern "C" {
    static wl_compositor_interface: wl_interface
    static wl_shm_interface: wl_interface

    fn wl_display_connect(name: *const ffi.c_char) -> *mut wl_display
    fn wl_display_dispatch(display: *mut wl_display) -> ffi.c_int
    fn wl_display_disconnect(display: *mut wl_display)
}
```

---

## 6. Low-level raw pointer primitives

The legacy untyped primitives `ptr`, `ptr(...)`, `addr(&x)`, `load_*`, and
`store_*` are deprecated (`W1010`) and no longer used in the standard library
(`ffi.from_ptr`/`ffi.from_ptr_mut` have been removed; legacy `ptr` values can
still be converted with `.cast_const<T>()`/`.cast_mut<T>()`). New and existing
FFI code should use typed pointers (`*const T`, `*mut T`),
`addr_of(&x)`/`addr_of_mut(x)`, `.read()`/`.write()`/`.read_unaligned()`/`.write_unaligned()`,
`extern "<abi>" fn`, and `ffi_fn` (which directly accepts `*const T`, `*mut T`,
or `usize`).
