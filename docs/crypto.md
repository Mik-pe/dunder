# Pure-Dunder cryptography

`std.crypto` provides bounded OS random bytes, SHA-512, BLAKE2b, HMAC-SHA256,
HMAC-SHA512, HKDF-SHA256, constant-time byte equality, hex decoding,
AES-256-GCM and ChaCha20-Poly1305 authenticated encryption, Ed25519 signatures,
Argon2id password hashing, and explicit secret zeroization (`zeroize`,
`SecretBytes`).

Every cryptographic algorithm in `std.crypto` is implemented in **100% pure
Dunder** with zero `dlopen`, OpenSSL, or `libargon2` dependencies. On Linux,
binaries using `std.crypto` remain fully static ELFs (no `libc`, `libdl`,
`libcrypto`, or `libargon2`). All deterministic operations also work on
`wasm32` and `wasm32-wasi`; functions that generate fresh entropy
(`random`, `ed25519_keygen`, `argon2id_hash`, `argon2id_hash_with_params`) work
on all native targets plus `wasm32-wasi`.

## Randomness and encoding

- `std.random.bytes(count)` returns `Result<[]u8, sys.IoError>` with at most
  1 MiB per call. `std.random.fill(&mut buffer)` fills existing storage and
  takes no additional capability in the calling module. On error it may have
  filled a prefix; discard the contents on failure. The source is the operating
  system: `getrandom` on Linux, `arc4random_buf` on macOS, `BCryptGenRandom` on
  Windows, and `random_get` on WASI. Bare Wasm returns `.Unsupported` for
  nonempty requests.
- `crypto.random(count)` uses the same OS source and returns `Result<[]u8, string>`.
- `equal(&left, &right)` compares equal-length bytes in constant time without
  data-dependent early exits. Lengths remain observable.
- `decode_hex(value)` returns `Result<[]u8, string>`.

## Digests, MACs, and KDFs

- `sha512(&data)` returns 64 bytes (FIPS 180-4); `sha512_hex(&data)` returns
  lowercase hex. (`std.sha256` provides SHA-256.)
- `blake2b(&data, out_len)` and `blake2b_keyed(&key, &data, out_len)` implement
  RFC 7693 BLAKE2b for output lengths 1..64 bytes (keys 0..64 bytes).
- `hmac_sha256(&key, &data)` returns 32 bytes; `hmac_sha512(&key, &data)`
  returns 64 bytes (RFC 2104).
- `hkdf_sha256(&key, &salt, &info, length)` implements RFC 5869 and returns
  `Result<[]u8, string>` with at most 8,160 bytes. Empty salt uses the
  RFC-defined zero-key behavior.

## Password hashing (Argon2id)

- `argon2id_hash(password)` implements RFC 9106 Argon2id v19 in pure Dunder and
  returns `Result<string, string>` containing a PHC string with time cost 2,
  memory cost 19,456 KiB, 1 lane, a random 16-byte salt, and a 32-byte tag.
- `argon2id_hash_with_params(password, m_cost, t_cost, lanes)` hashes with
  explicit bounded parameters (`m_cost` in `8 * lanes ..= 262144`, `t_cost` in
  `1..10`, `lanes` in `1..16`).
- `argon2id_verify(password, phc)` returns `bool` (returning `false` on
  malformed PHC strings or out-of-bounds parameters). Password lengths are
  explicit, including embedded NUL bytes, and tag comparison is constant-time.

## Authenticated encryption (AEAD)

- `aes256_gcm_seal(&key, &nonce, &aad, &plaintext)` implements FIPS 197 +
  NIST SP 800-38D AES-256-GCM using a constant-time bitsliced AES core (zero
  lookup tables) and constant-time GHASH, returning `Result<Sealed, string>`
  (`Sealed { ciphertext: []u8, tag: []u8 }`). Key is 32 bytes, nonce 12 bytes,
  tag 16 bytes; plaintext/ciphertext is bounded to 16 MiB and AAD to 1 MiB.
  `aes256_gcm_open(&key, &nonce, &aad, &ciphertext, &tag)` verifies the tag
  before decrypting and returns `.Err(...)` on mismatch.
- `chacha20_poly1305_seal(&key, &nonce, &aad, &plaintext)` and
  `chacha20_poly1305_open(&key, &nonce, &aad, &ciphertext, &tag)` implement
  RFC 8439 ChaCha20-Poly1305 with the same 32-byte key, 12-byte nonce, 16-byte
  tag, and length limits. Callers own nonce uniqueness and key management.

## Digital signatures (Ed25519)

- `ed25519_keygen()` generates a 32-byte private key seed and matching 32-byte
  public key, returning `Result<Keypair, string>`
  (`Keypair { private_key: []u8, public_key: []u8 }`).
- `ed25519_public_key(&private_key)` derives the 32-byte public key from a
  32-byte seed (`Result<[]u8, string>`).
- `ed25519_sign(&private_key, &message)` produces a 64-byte RFC 8032 PureEdDSA
  signature for messages up to 16 MiB using constant-time 5×51-bit GF(2^255-19)
  arithmetic and fixed-window scalar multiplication.
- `ed25519_verify(&public_key, &message, &signature)` returns `bool` and
  strictly rejects non-canonical points (`y >= p`, `x == 0` with sign bit 1)
  and malleable scalars (`S >= L`).

## Secret zeroization

For handling sensitive key material and passwords safely, `crypto.zeroize(&mut buf)`
wipes a `[]u8` buffer in place with a compiler barrier against dead-store
elimination (and `crypto.zeroize_and_clear(&mut buf)` wipes then clears the vector).
`SecretBytes` is a `@resource(dispose)` buffer (`empty`, `from_bytes`, `from_slice`,
`from_text`, `random`, `.len()`, `.is_empty()`, `.as_bytes()`, `.as_mut_bytes()`,
`.equal(&other)` in constant time, `.clear()`) that automatically zeroizes its
bytes when dropped.

## Verification

Run `/absolute/path/to/dunder run tests/suites/test_crypto.ddr -- /absolute/path/to/dunder`.
It builds native images (verifying Linux builds are fully static ELFs) plus
`wasm32-wasi`, and verifies published FIPS 180-4 SHA-512, RFC 7693 BLAKE2b,
NIST AES-256-GCM, RFC 8439 ChaCha20-Poly1305, RFC 4231 HMAC, RFC 5869 HKDF,
RFC 9106 Argon2id, and RFC 8032 Ed25519 vectors, authentication failures,
signature malleability rejection, zero-length inputs, bounds, and OS random
generation. `zeroize` and `SecretBytes` are verified in
`tests/suites/test_service_foundations.ddr`. Additional native runtimes can be
selected with `--runner TARGET=COMMAND`.
