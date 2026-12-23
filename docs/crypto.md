# Pure-Dunder cryptography

`std.crypto` provides bounded OS random bytes, SHA-1, SHA-256, SHA-384,
SHA-512, BLAKE2b, HMAC-SHA256/SHA384/SHA512, HKDF-SHA256/SHA384 (combined and
split Extract/Expand), constant-time byte equality, hex decoding,
AES-128-GCM, AES-256-GCM, and SIMD-accelerated ChaCha20-Poly1305 authenticated
encryption, X25519 key agreement, Ed25519 signatures, Argon2id password hashing,
PEM decoding, and explicit DSE-safe secret zeroization (`zeroize`,
`zeroize_val`, `zeroize_16`/`32`/`48`/`64`, `SecretBytes`).

All deterministic algorithms live in the capability-free **`std.crypto.core`**
module with zero OS syscalls, zero `std.random`, and zero `dlopen`/OpenSSL/
`libargon2` dependencies. On Linux, binaries using `std.crypto` or
`std.crypto.core` remain fully static ELFs. `std.crypto.core` runs cleanly on
bare `wasm32` as well as `wasm32-wasi` and all native targets; functions that
generate fresh entropy (`random`, `x25519_keygen`, `ed25519_keygen`,
`argon2id_hash`, `argon2id_hash_with_params`, `SecretBytes::random`) live in
`std.crypto` and work on all native targets plus `wasm32-wasi`.

## Capability-free core vs OS facade

- **`std.crypto.core`** (and submodules `std.crypto.{mem, field25519, sha1, sha384, sha512, blake2b, hmac, hkdf, aes_gcm, chacha20, x25519, ed25519, argon2, pem}`): deterministic primitives only, zero `std.random` dependency.
- **`std.crypto`**: re-exports `std.crypto.core` and adds `random`, `x25519_keygen`, `ed25519_keygen`, `argon2id_hash`, `argon2id_hash_with_params`, and `@resource(dispose) SecretBytes`.

## Randomness and encoding

- `std.random.bytes(count)` returns `Result<[]u8, sys.IoError>` with at most
  1 MiB per call. `std.random.fill(&mut buffer)` fills existing storage and
  takes no additional capability in the calling module. The source is the
  operating system: `getrandom` on Linux, `arc4random_buf` on macOS,
  `BCryptGenRandom` on Windows, and `random_get` on WASI. Bare Wasm returns
  `.Unsupported` for nonempty requests.
- `crypto.random(count)` uses the same OS source and returns `Result<[]u8, string>`.
- `equal` / `ct_eq(&left, &right)` and fixed-size `ct_eq_16`/`32`/`48`/`64`
  compare bytes in constant time without data-dependent early exits.
- `decode_hex(value: &str)` returns `Result<[]u8, string>`.
- `parse_pem_blocks(input: &str)` and `parse_pem_certs(input: &str)` decode
  RFC 7468 PEM blocks and filter `CERTIFICATE` DER payloads.

## Digests, MACs, and KDFs

- `sha1` / `sha1_array` / `sha1_hex` (`std.crypto.sha1` with streaming `Hasher`
  and non-consuming `.snapshot()`) implements FIPS 180-4 / RFC 3174 SHA-1.
- `sha256` / `sha256_array` / `sha256_hex` (`std.sha256` with streaming
  `Hasher` and `.snapshot()`) implements FIPS 180-4 SHA-256.
- `sha384` / `sha384_array` / `sha384_hex` (`std.crypto.sha384` with streaming
  `Hasher` and `.snapshot()`, sharing compression with `std.crypto.sha512`)
  implements FIPS 180-4 SHA-384.
- `sha512` / `sha512_array` / `sha512_hex` (`std.crypto.sha512` with streaming
  `Hasher` and `.snapshot()`) implements FIPS 180-4 SHA-512.
- `blake2b(&data, out_len)` and `blake2b_keyed(&key, &data, out_len)` implement
  RFC 7693 BLAKE2b for output lengths 1..64 bytes (keys 0..64 bytes).
- `hmac_sha256` / `hmac_sha384` / `hmac_sha512` (and zero-alloc `*_array` plus
  streaming `std.crypto.hmac::{HmacSha256, HmacSha384, HmacSha512}`) implement
  RFC 2104.
- `hkdf_sha256` / `hkdf_sha384` implement RFC 5869, along with split
  `hkdf_sha{256,384}_{extract,expand,expand_into}` and zero-allocation fixed
  helpers (`hkdf_sha256_expand_{12,16,32}`, `hkdf_sha384_expand_{12,32,48}`).

## Password hashing (Argon2id)

- `argon2id_hash(password: &str)` implements RFC 9106 Argon2id v19 in pure
  Dunder and returns a PHC string (`m=19456,t=2,p=1`, random 16-byte salt,
  32-byte tag).
- `argon2id_hash_with_params(password: &str, m_cost, t_cost, lanes)` hashes
  with explicit bounded parameters (`m_cost` in `8 * lanes ..= 262144`,
  `t_cost` in `1..10`, `lanes` in `1..16`).
- `argon2id_verify(password: &str, phc: &str)` returns `bool` and is also
  available in capability-free `std.crypto.core`.

## Authenticated encryption (AEAD)

- `aes128_gcm_{seal,open}` and `aes256_gcm_{seal,open}` implement FIPS 197 +
  NIST SP 800-38D AES-128-GCM and AES-256-GCM with runtime-dispatched hardware
  acceleration (ARMv8-A AES/PMULL via Darwin guarantees or Linux `AT_HWCAP`;
  x86-64 AES-NI/PCLMULQDQ via `CPUID`) and a constant-time bitsliced AES +
  constant-time GHASH fallback (zero lookup tables). Zero-allocation
  variants `*_into` and `*_in_place` verify tags before modifying the caller's
  output buffer.
- `chacha20_poly1305_{seal,open,seal_into,open_into,seal_in_place,open_in_place}`
  implement RFC 8439 ChaCha20-Poly1305 using `std.simd.U32x4` / `U8x16`
  acceleration on native ARM64 NEON and x86-64 SSE targets (with scalar
  fallback on Wasm/Xtensa). `std.crypto.chacha20` also exposes
  `xor_in_place` and `poly1305_mac`.

## Elliptic curves (X25519 & Ed25519)

Shared 5×51-bit GF(2^255-19) field arithmetic lives in `std.crypto.field25519`.

- **X25519 (RFC 7748)**: `x25519_keygen()`, `x25519_public_key` /
  `x25519_public_key_array`, `x25519_diffie_hellman` /
  `x25519_diffie_hellman_array` (rejecting low-order points that produce an
  all-zero shared secret), and `x25519_scalarmult`.
- **Ed25519 (RFC 8032)**: `ed25519_keygen()`, `ed25519_public_key` /
  `ed25519_public_key_array`, `ed25519_sign` / `ed25519_sign_array`, and
  `ed25519_verify` / `ed25519_verify_array` with strict canonical point and
  scalar malleability rejection.

## Secret zeroization

`zeroize(&mut buf)`, `zeroize_and_clear(&mut buf)`,
`zeroize_val<T: Copy + Storable>(&mut val)`, and fixed-array
`zeroize_16`/`zeroize_32`/`zeroize_48`/`zeroize_64` wipe memory via
`sys.memory_zero`. `SecretBytes` is a `@resource(dispose)` buffer that
automatically zeroizes its contents when dropped.

## Verification

Run `/absolute/path/to/dunder run tests/suites/test_crypto.ddr -- /absolute/path/to/dunder`.
It builds native images (verifying Linux builds are fully static ELFs),
`wasm32-wasi`, and a bare `wasm32` `std.crypto.core` module, checking FIPS,
RFC, and NIST test vectors across all primitives.
