# Dunder Standard Library, Prelude & `sys` Reference (2.8.4)

## Prelude (available everywhere without `import`)

### Core enums & collections
- **`Ordering`**: `.Less`, `.Equal`, `.Greater` (`Eq`, `Ord`, `Hash`, `Display`, `Default`).
- **`ReserveStatus`**: `.Ok`, `.InvalidCapacity`, `.OutOfMemory` (from `arr.try_reserve(cap)`).
- **`Option<T>`** (`.Some(v)`, `.None`):
  - `.is_some()`, `.is_none()`, `.unwrap()`, `.expect(msg)`, `.unwrap_or(fallback)`, `.unwrap_or_else(&mut FnMut() -> T)`, `.unwrap_or_default()`
  - `.map(&mut FnMut(move T) -> U)`, `.and_then(&mut FnMut(move T) -> Option<U>)`, `.ok_or(err)`, `.ok_or_else(&mut FnMut() -> E)`
- **`Result<T, E>`** (`.Ok(v)`, `.Err(e)` — omit parens `.Ok`/`.Err` when payload is `()`):
  - `.is_ok()`, `.is_err()`, `.ok() -> Option<T>`, `.err() -> Option<E>`, `.unwrap()`, `.unwrap_err()`, `.expect(msg)`, `.unwrap_or(fallback)`, `.unwrap_or_else(&mut FnMut(move E) -> T)`, `.unwrap_or_default()`
  - `.map(...)`, `.map_err(...)`, `.and_then(...)`
- **`Map<K, V>`** (`K: Hash + Storable`, `V: Storable`, SwissTable; also `std.map.Map`):
  - `Map<K, V>::new()`, `.len()`, `.is_empty()`, `.reserve(n)`, `.clear()`
  - Borrowed lookups: `.contains(k)`, `.has(k)`, `.contains_ref(&k)`, `.index_of(k) -> i32`, `.find_index(k) -> Option<i32>`, `.get_ref(k) -> Option<&V> from self`, `.get_mut_ref(&k) -> Option<&mut V> from self`, `.at(k) -> &V`, `.at_mut(k)` / `.get_mut(k) -> &mut V`, `.with_value(k, &mut FnMut(&V))`, `.update(k, &mut FnMut(&mut V))`
  - Cloning lookups: `.get(k) -> Option<V>`, `.get_or(k, move fallback) -> V`, `.get_or_default(k)`, `.keys() -> []K`, `.values() -> []V`
  - Iteration: `for (k, v) in &m` or `0..m.len()` with `.key_at(i)`, `.value_at(i)`, `.value_at_mut(i)`
  - Mutation: `.put(move k, move v)`, `.put_new(move k, move v) -> bool`, `.entry_or_insert(move k, move v) -> &mut V`, `.entry_or_insert_with(move k, &mut FnMut() -> V)`, `.entry_modify_or_insert(...)`, `.entry_or_default(move k)`
  - Removal & filtering: `.remove(k) -> bool`, `.remove_ref(&k)`, `.take(k) -> Option<V>`, `.take_at(i)`, `.take_key(k)`, `.take_key_at(i)`, `.retain(&mut FnMut(&K, &V) -> bool)`, `.retain_mut(&mut FnMut(&K, &mut V) -> bool)`
- **`Set<K>`** (`K: Hash + Storable`; also `std.set.Set`):
  - `Set<K>::new()`, `.len()`, `.is_empty()`, `.reserve(n)`, `.contains(k)`, `.insert(move k) -> bool`, `.remove(k) -> bool`, `.take(k)`, `.retain(&mut FnMut(&K) -> bool)`, `.clear()`, `.values() -> []K`, `for v in &set`

### Prelude & structural traits
- **Prelude traits**: `Eq` (`eq`, `ne`), `Ord: Eq` (`cmp`, `lt`, `le`, `gt`, `ge`), `Hash: Eq` (`hash() -> u64`), `Display` (`str() -> string`), `Default` (`default() -> Self`), `From<T>` (`from(move value: T) -> Self`, used automatically by `?`), `Iterator` (`next(&mut self) -> Option<Item>`).
- **Owned heap pointer**: `Box<T>` (`Box::new(move v)`, `b.as_ref()`, `b.as_mut()`, `Box::into_inner(move b)`, `Box::into_raw(move b) -> *mut T`, `unsafe Box::from_raw(p)`).
- **Compiler structural traits** (do not manually impl `Copy`/`Clone`): `Copy`, `Clone`, `Storable`, `Sendable`, `Sync`.
- **Serialization traits**: `std.json.{Encode, Decode}` and `std.wire.{Encode, Decode}`.

### Built-in methods
- **`string` & `&str`**: `.len` (`i32` bytes; NOT `.len()`), `s[i]` (`u8`), `s[a..b]` (owned `string`), `&s[a..b]` / `s.as_str()` (`&str`), `v.as_bytes()` (`&[]u8`), `s.as_ptr()` / `v.as_ptr()` (`*const u8`), `s.bytes()`, `s.runes()`, `v.clone()`/`v.str()`/`v.to_string()` -> `string`.
- **`[]T` & `[T; N]`**: `.len` (`i32`; NOT `.len()`), `a[i]`, `&a[a..b]` (`&[]T`), `.swap(i, j)`, `.clone()`, `.iter()`, `.enumerate()`. Dynamic `[]T` adds: `.cap()`, `.push(v)`, `.try_push(v)`, `.pop()`, `.remove(i)`, `.truncate(n)`, `.reserve(n)`, `.try_reserve(n)`, `.clear()`.
- **Floats (`f32`, `f64`)**: `.str()`, `.abs()`, `.min(other)`, `.max(other)`, `.clamp(lo, hi)`, `.sqrt()`, `.floor()`, `.ceil()`, `.trunc()`, `.round()`, `.round_ties_even()`, `.mul_add(a, b)`, `.is_nan()`, `.is_finite()`, `.is_infinite()`, `.is_sign_negative()`, `.to_bits()`, `f64.from_bits(...)`, `.to_u64_bits()`. Import `std.math` for `.sin()`, `.cos()`, `.tan()`.

## Standard library modules (`import std.<mod>`)

### Pure / capability-free modules
- **`std.array`**: `sum(&[]i64)`, `swap_remove`, `reverse`, `sort`, `sort_by(&mut a, &Fn(&T, &T) -> Ordering)`, `is_sorted`, `binary_search -> Result<i32, i32>`, `contains`, `index_of -> Option<i32>`, `equal`, `min_index`/`max_index`, `dedup`, `append`, `append_move`, `fill`, `resize`, `resize_with(&mut a, n, &mut FnMut() -> T)`, `repeat(move v, n)`, `join(&[]T, sep)`.
- **`std.bytes`**: `from_text`, `append_utf8(&mut out, string)`, `append_str(&mut out, &str)`, `extend`/`append_slice`/`extend_from_slice`, `copy_range`, `copy_within`, `fill`, `fill_range`, `truncate`, `pad`, `zeroed`, `equal`, `equals_text`, `equals_ascii_ci`, `decode`/`decode_range -> Result<string, sys.IoError>`, `find_byte`/`find_byte_from`/`find_crlf`/`find_double_crlf -> Option<i32>`, typed endian `read_u{16,32,64}_{le,be}` / `write_u{16,32,64}_{le,be}`, decimal/hex `append_i64`/`append_u64`/`append_hex_u64*`/`hex`. Types: `ByteQueue`, `StringBuilder` (`new`, `with_capacity`, `len`, `is_empty`, `clear`, `push_ascii`, `append_char`, `append_str`, `append_string`, `append_line`, `append_i64`, `append_u64`, `to_string`, `into_string`).
- **`std.bytes.utf8`**: `decode`, `decode_range`, `decode_prefix -> Prefix`, `validate_range`, `append_scalar`.
- **`std.text`**: `is_char_boundary`, `floor_char_boundary`, `ceil_char_boundary`, `slice_floor`, `starts_with`, `ends_with`, `find -> Option<i32>`, `contains`, `eq_ignore_ascii_case`, `starts_with_ignore_ascii_case`, `ends_with_ignore_ascii_case`, `contains_ignore_ascii_case`, `find_ignore_ascii_case`, `replace`, `lower`, `upper`, `lower_unicode` (Unicode 17), `pad_left`, `pad_right`, `split -> []string`, `trim`, `trim_start`, `trim_end`. Streaming on `&str`: `graphemes(&str)`, `lines(&str)` (`.advance()` / `.current() -> &str`).
- **`std.text.view`**: zero-alloc `&str` helpers: `is_char_boundary`, `floor_char_boundary`, `ceil_char_boundary`, `slice_floor`, `scalar_at`, `starts_with`, `ends_with`, `find`, `contains`, `trim_start`, `trim_end`, `trim`, `strip_prefix`, `strip_suffix`, `before`, `after`.
- **`std.parse`**: `FromStr` trait + `parse.value<T: FromStr + Storable>(string) -> Result<T, string>`; low-level `Integer::parse`/`hex`/`range`, `Unsigned::range`, `Float32::parse`, `Float64::parse`.
- **`std.path`**: lexical ops: `is_absolute`, `join`, `basename`, `dirname`, `stem`, `extension -> Option<string>`, `with_extension`, `normalize`.
- **`std.cmp` / `std.mem` / `std.hash`**: `cmp.{min, max, clamp, Reverse}`, `mem.{swap, replace, take, forget}`, `hash.{of, Hasher, combine, crc32, crc32_update, Crc32}` (`std.hash.crc32`).
- **`std.compress`**: pure-Dunder zero-`libc` compression (bare `wasm32` & static Linux ELF safe): `std.compress.flate` (`deflate`/`deflate_level`/`deflate_into`/`inflate`/`inflate_into`), `std.compress.zlib` (`adler32`, `zlib_compress*`, `zlib_decompress*`), and `std.compress.gzip` (multi-member `gzip_compress*`, `gzip_decompress*`), all with `max_bytes` decompression-bomb caps and `*_into` buffer reuse.
- **`std.sparse`**: pure-safe DOD containers: `SparseSet<T: Storable>` (`new`, `with_capacity`, `len`, `is_empty`, `capacity`, `reserve`, `clear`, `contains`, `insert -> Option<T>`, O(1) swap-remove `remove -> Option<T>`, `at`/`at_mut`, `get`/`get_mut`, contiguous `ids() -> &[]u32` / `values() -> &[]T`, `for_each`/`for_each_mut`, `Default`/`Sendable`/`Sync`) and `BitSet` (`new`, `with_capacity`, `len`, `is_empty`, `clear`, `set`, `clear_bit`, `test`, `toggle`, `count_ones`, `next_set(from) -> i32`, `union_with`, `intersect_with`, `difference_with`, `words`, `Default`/`Eq`/`Sendable`/`Sync`).
- **`std.math`**: `PI`, `min`/`max`/`clamp`, `sin`/`cos`/`tan`, `exp`, `log`, `pow`, `atan2`, `total_cmp_f64`/`total_cmp_f32`, trap-free `checked_{add,sub,mul,div,rem}_{i32,i64,u32,u64,usize}`.
- **`std.base64`**: `encode`, `encode_no_pad`, `encode_url`, `encode_url_no_pad`, `decode`, `decode_url`.
- **`std.json`** (all key/string inputs accept `&str` and coerce from `string`):
  - Typed: `@derive(Encode, Decode)`, `to_string<T>`, `to_bytes<T>`, `from_str<T>`, `from_bytes<T>`.
  - Streaming `Writer::new()`: `object`, `array`, `key`, `end`, `string`, `raw(&str)`, `integer`, `i32`, `unsigned`, `decimal`, `f32`, `boolean`, `null`, `finish() -> Result<string, JsonError>`, `finish_bytes()`, `into_bytes(move self)`.
  - Compact DOM `Doc`: `Doc::parse(text)` / `Doc::parse_utf8(move bytes) -> Result<Doc, JsonError>`, `kind`, `count`, `field(obj, key) -> i32`, `at(arr, idx) -> i32`, `children(node)`, `members(node)`, `as_{bool,i32,i64,u64,f32,f64,str}` / `get_{bool,i32,i64,u64,f32,f64,str,string} -> Option<T>`, `raw_span(node)`, `raw_json(node)`.
- **`std.toml`**: `toml.parse(input: string) -> ParseResult { ok, error, json }` (TOML 1.0 -> JSON string for `std.json`).
- **`std.wire`**: compact binary `Reader`, `put_*` (`put_str(&mut out, &str)`), `Encode`/`Decode`, `wire.encode<T>`/`wire.decode<T>`.
- **`std.sha256`**: streaming `Hasher` (`Hasher::new()`, `.update(&[]u8)`, `.update_str(&str)`, `.snapshot() -> [u8; 32]`, `.finish() -> [u8; 32]`, `.finish_hex() -> string`) plus one-shot `digest_bytes(&[]u8)`, `digest_text(&str)`, `digest_range(&[]u8, start, len)`, `hex_bytes`, `hex_text`.
- **`std.random`**: OS CSPRNG: `bytes(count) -> Result<[]u8, sys.IoError>` (max 1 MiB), `fill(&mut []u8)`.
- **`std.crypto` / `std.crypto.core`** (100% pure Dunder, zero `dlopen`/external libs, static Linux ELF & bare `wasm32`/`wasm32-wasi`): capability-free `std.crypto.core` provides `equal`/`ct_eq`/`ct_eq_{16,32,48,64}`, `decode_hex`, `sha1`/`sha256`/`sha384`/`sha512` (`*_array`, `*_hex`, streaming `Hasher::snapshot()`), `blake2b`/`blake2b_keyed`, `hmac_sha{256,384,512}` (`*_array`, streaming `std.crypto.hmac`), `hkdf_sha{256,384}` (split `*_extract`/`*_expand`/`*_expand_into`, fixed `*_expand_{12,16,32,48}`), `argon2id_verify`, `aes{128,256}_gcm_{seal,open,seal_into,open_into,seal_in_place,open_in_place}`, SIMD `chacha20_poly1305_{seal,open,seal_into,open_into,seal_in_place,open_in_place}`, `x25519_{public_key,diffie_hellman,scalarmult}` (`*_array`), `ed25519_{public_key,sign,verify}` (`*_array`), `parse_pem_blocks`/`parse_pem_certs`, `zeroize`, `zeroize_and_clear`, `zeroize_val`, `zeroize_{16,32,48,64}`; `std.crypto` adds `random`, `x25519_keygen`, `ed25519_keygen`, `argon2id_hash`, `argon2id_hash_with_params`, and `@resource(dispose) SecretBytes`.
- **`std.time`**: `monotonic_ns()`, `monotonic_ms()`, `MonotonicClock` (`.Deadline`, `.Raw`), `unix_now()`, `unix_now_secs()`, `unix_now_ms()`, `utc_from_unix`, `local_from_unix -> Option<DateTime>`, `local_utc_offset_secs(i64) -> Option<i32>`, `unix_from_utc`, `format_rfc3339`, `format_rfc3339_ms`, `format_http_date`.
- **`std.utf16`**: `append(&mut []u16, &str)`, `terminated(string) -> []u16`.
- **`std.simd`**: `@repr(C, align(16), simd)` register-resident 128-bit vectors (`V128`, `F32x4`, `F64x2`, `I32x4`, `U32x4`, `U16x8`, `U8x16`) allocated in ARM64 NEON `Q` registers (`q0..q7` ABI, `v0..v15`/`v19..v31` live) and x86-64 SSE, with `zero`, `splat`, `load_unaligned`/`store_unaligned`, `to_v128`/`from_v128`, `U32x4::{bit_and,bit_or,bit_xor,bit_not,shl,shr,rotate_left,rotate_right,to_u8x16,from_u8x16}`, arithmetic/FMA/swizzle, and `U8x16` search ops (`eq`, `gt`, `bit_and`/`bit_or`/`bit_xor`/`bit_not`, `any_nonzero`, `movemask`).
- **`std.sync` & `std.thread`**: see `dunder skill concurrency-ffi` (safe `thread.spawn` / `spawn_detached` / `JoinHandle<R>`, `Mutex<T>`, `Condvar`, channels, atomics, `Once`).

### Effectful & systems modules (require `capability ...`)
- **`std.io`** (`stdio` for `stdin/stdout/stderr`): traits `Read`, `Write`, `BufRead`, `Seek`; `@resource` `Stdin`/`Stdout`/`Stderr`; wrappers `BufReader<R>`, `@resource(dispose) BufWriter<W>` (auto-flushes on drop; `into_inner(move self)`), `Limited<R>`, `Cursor`, `Empty`, `Sink`; algos `write_all`, `write_str`, `read_exact`, `read_to_end`, `read_to_end_limit`, `read_to_string`, `copy`, `copy_limit`.
- **`std.fs`** (`filesystem` to open/grant; delegated handles work anywhere):
  - Delegated: `ReadFile::grant(move p)`, `WriteFile::grant(move p)`, `ReadDir::grant(move root)`.
  - Streaming `@resource(dispose)` (`io.Read`/`Write`/`Seek`, `Sendable`): `FileReader`, `FileWriter`, `File` (`OpenOptions`), `TempFile` (`temp_file`, `persist`, `keep`, `sync`), `FileLock` (`lock_exclusive`, `lock_shared`, `try_lock_exclusive`, `try_lock_shared`, `unlock`, `fd`, `is_locked`).
  - Helpers: `exists`, `is_dir`, `is_file`, `cwd`, `realpath`, `mkdir_all`, `temp_dir`, `temp_dir_in(&str, &str)`, `copy_file(&str, &str)`, `list_dir`, `remove_all`, `symlink`, `read_link(&str)`, `hard_link`, `is_symlink`, `metadata`, `lstat`, `chmod`, `sync_dir`, `write_private_atomic`, `write_private_text_atomic`.
- **`std.net`** (`network`): `IpAddr`, `SocketAddr`, `resolve(host, port)`, `@resource(dispose)` `TcpListener` (`listen`, `listen_addr`, `listen_reuse`, `accept`, `accept_addr`, `set_nonblocking`, `set_nodelay`, `set_reuse_addr`), `TcpStream` (`io.Read`/`Write`, `read_append`, `read_into`, `peek_append`, `write_range`, `write_vectored2`, `write_all`, `set_nodelay`), `UdpSocket` (including `bind_reuse`, `set_reuse_addr`, `set_reuse_port`, `set_broadcast`, `join_multicast_v4`, `leave_multicast_v4`, `set_multicast_loop_v4`, `set_multicast_if_v4`), `StreamSet` (`insert(move s)`, `read_into`, `write_vectored2`, `set_nonblocking`, `set_nodelay`), `Waker`, `opaque struct PollSet` (use `poll.revents(i)`, NOT `poll.revents[i]`), `Poller` (`kqueue`/`epoll`/`WSAPoll`: `add`, `add_read`, `modify`, `arm_write`, `disarm_write`, `remove`, `flush`, `wait`, `wait_max`, `waker`, `close`), `PollerWaker`, `PollEvent`, `EVENT_{READ,WRITE,EOF,ERR,WAKE}`, `POLLER_WAKE_TOKEN`. Full Windows Winsock2 support.
- **`std.process`** (`process`, except `host_os/arch/target/cpus`): `Command::new(move prog, move args)` (`.add_arg`, `.set_cwd`, `.set_env`, `.set_stdin`, `.set_timeout`, `.exec() -> Output`, `.spawn() -> Result<Child, IoError>`), `Executable::grant`, `@resource(dispose) Child` (`.pid`, `.take_stdin/stdout/stderr`, `.read_stdout_line(timeout_ms)`, `.wait`, `.try_wait`, `.kill`, `.detach(move self) -> i32`), `@resource(dispose) ChildSet` (`insert(move child)`), free `run`, `run_in`, `status`, `replace`, `current_exe`, `signal_pid(pid, sig)`, `env(&str)`, `env_or(&str, &str)`, `set_env(&str, &str)`, `unset_env(&str)`.
- **`std.signal`** (no cap; `unsafe` for `close_raw_watcher`): `Signal` (`.Int`, `.Pipe`, `.Term`), `@resource(dispose) SignalWatcher`, `ignore_sigpipe`, `install_shutdown_handler`, `shutdown_requested`.
- **`std.terminal`** (`stdio`; `columns(&str)` needs no cap; `unsafe` for raw handle fns): `columns(&str) -> Option<i32>`, `size()`, `window_size_of(&fs.FileReader)`, `@resource(dispose) RawMode` (`enter()`, `enter_on_file(&fs.FileReader)`, `restore()`).
- **`std.alloc` / `std.vm` / `std.dl` / `std.ffi`**: low-level allocator (`RawAllocator`, `Global`, `System`, `Capped`, `Tracking`, `Bump`, `OwnedBuf`, `Arena`/`FrozenArena`, plus SoA-backed generational `Pool<T>`/`Id<T>` with `values()`, `at`/`at_mut`, `get`/`get_mut`, `with_pair_mut`, `with_capacity`/`reserve`/`capacity`, `for_each`/`for_each_mut`), virtual memory, dynamic loading, and C FFI (`capability unsafe` for raw ops).

## `sys` vs `std.*`

Prefer `std.*` for streaming I/O, networking, processes, clocks, threads, and sync. Use `import sys` for:
- CLI args & process info: `sys.arg_count()`, `sys.arg(i)`, `sys.pid()`, `sys.exit(code)`, `sys.now_ms()`, `sys.sleep_ms(ms)`, plus `--fuzz-cov` hooks `sys.fuzz_cov_ptr() -> ptr`, `sys.fuzz_cov_len() -> i32`, `sys.fuzz_cov_word(i32) -> u64`, `sys.fuzz_cov_reset()`.
- Stderr (`capability stdio`): `sys.eprint(text)`, `sys.write_stderr(text)`.
- Quick one-shot regular-file I/O (`capability filesystem`): `sys.read(path)`, `sys.read_bytes(path)`, `sys.write(path, text)`, `sys.write_bytes(path, &bytes)` (returning `Result<..., sys.IoError>`), plus `read_text`, `write_text`, `metadata`, `mkdir`, `rename`, `remove_file`, `remove_dir`, `same_file`.
- Common error type: `sys.IoError` (`.NotFound`, `.PermissionDenied`, `.WouldBlock`, `.Interrupted`, `.NoSpace`, `.InvalidUtf8`, `.UnexpectedEof`, `.WriteZero`, `.Unsupported`, `.Other(i32)`).
- Note: raw FD/socket functions (`fd_read`/`fd_write`/`fd_close`/`fd_poll`, `net_set_nonblocking`/`net_set_nodelay`/`net_shutdown_write`, etc.) are `unsafe fn`.

## Key `&str` vs `string` conventions

- Call sites coerce `string` (and `&string`) to `&str` automatically; most borrowed-text APIs (`std.json`, `std.wire.put_str`, `std.text` predicates/searches, `std.text.view`, `std.bytes`, `std.sha256`, `std.fs` predicates/locks, `std.process` env, `std.ffi`) accept `&str` directly without cloning.
- Convert `string -> &str` explicitly with `s.as_str()` (O(1)) and `&str -> string` with `v.clone()` or `v.str()`.
