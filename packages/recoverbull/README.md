# recoverbull

Pure-Dart RecoverBull client for Bull Bitcoin Mobile: the encrypted backup containers, the passkey key derivation, and the key-server protocol behind RecoverBull backup and recovery.

## Role

`package:recoverbull/recoverbull.dart` publishes the whole surface:

- `BackupContainer`, the sealed read-only view over either format version, with `BackupContainer.fromJson` / `fromMap` dispatching on the root `version` field.
- `BullBackup`, the version 1 container: password/PIN backups with a 16-byte Argon2 salt.
- `PasskeyBackup`, the version 2 container: passkey metadata and no password salt.
- `RecoverBull.createBackup` / `restoreBackup` for version 1, and `RecoverBull.createPasskeyBackup` / `restoreBackup` for version 2 (AES-256-GCM).
- `PasskeyDerivation`, the deterministic PRF salt and HKDF-SHA256 key derivation.
- `KeyServer`, the server info, backup key store/fetch/trash and attempts snapshot client.
- The returned result, exception, canonical credential/RP-ID helpers, and attempt-telemetry values.

Consumers are `features/recoverbull`, which owns the user-facing backup and recovery workflows, and `packages/secrets`, which owns the key material the backups protect. Both import `package:recoverbull/recoverbull.dart`; nothing here depends on either of them, and the package has no Flutter dependency. The package has no WebAuthn dependency: the platform passkey ceremony belongs to the consumer.

## Formats

Version 1 remains password/PIN based: a concrete `BullBackup` with a non-null 16-byte `salt`, Argon2 key derivation, and the existing JSON codec. Its behavior and accepted inputs are unchanged; backups without a `version` field remain accepted as legacy version 1, while an obsolete version 1 backup carrying `passkey` metadata is rejected rather than silently downgraded.

Version 2 is an explicit `PasskeyBackup` with exactly the root fields `version: 2`, `created_at`, `id`, `ciphertext`, `path` and `passkey: {rp_id, credential_id}`:

- `created_at` is an integer count of milliseconds since the Unix epoch, matching the v1 writer and wallet mapper. Negative or non-integer values are rejected.
- `id` is exactly 32 raw bytes, written as lowercase hex.
- `ciphertext` is a sealed AES-256-GCM envelope, standard Base64 of `nonce || ciphertext || tag`, 29..1,048,576 bytes: see [Version 2 envelopes](#version-2-envelopes).
- `path` is an optional string.
- `passkey` must contain exactly `rp_id` and `credential_id`, both required, correctly typed and canonical. Unknown, missing, null or additionally nested fields (including a nested `version`) are rejected.
- A root `salt` or `prf_salt` key is rejected even when null: the v2 derivation takes neither.
- Unknown root fields are tolerated for forward compatibility.

The credential ID is canonical unpadded base64url over 1..1023 raw bytes; padding, the standard base64 alphabet and non-zero trailing bits are rejected by re-encoding and comparing. The relying-party ID is an ASCII DNS hostname, at most 253 characters, with 1..63 character labels; ASCII uppercase is folded to lowercase and nothing else is normalized. Schemes, ports, paths, userinfo, whitespace, underscores, non-ASCII text and IP literals are rejected.

`RecoverBull.createPasskeyBackup` requires the caller to provide the 32-byte backup ID before passkey registration, so the same ID reaches the PRF salt, the platform `userHandle`, the sealed file and the key-server row. `RecoverBull.restoreBackup` accepts either container, and each one is opened only by its own construction: version 1 is AES-CBC/PKCS7 with an HMAC under the vault key, version 2 is AES-256-GCM under a key derived from the vault key and the raw ID. There is no algorithm negotiation or fallback, so a container of one version cannot be opened as the other, and a failed open returns no plaintext.

## Version 2 envelopes

Version 2 seals both of its envelopes with AES-256-GCM (NIST SP 800-38D) through the PointyCastle implementation the package already depends on. `version: 2` fixes the suite.

- Serialized form: `nonce[12] || ciphertext || tag[16]`, with the full 16-byte tag, no padding and no block alignment.
- Nonce: fresh `Random.secure()` bytes for every seal. A retry may resend the same sealed envelope; re-encrypting always draws a new nonce, never one derived from an ID, a timestamp or a resettable counter.
- File key: `HKDF-SHA256(IKM = vault key, salt = raw 32-byte backup id, info = ASCII "bull/recoverbull/v2/vault-file/aes-256-gcm/key", L = 32)`, RFC 5869 extract then expand. The raw vault key never encrypts the file: this isolates version 2 from version 1 and from other backups sealed with the same deterministic BIP85 vault key.
- Server key: the existing 32-byte `encryptionKey` from `PasskeyDerivation.deriveKeys`, used directly. The `authenticationKey` never encrypts or MACs an envelope.
- File AAD: `uint32be(46) || ASCII "bull/recoverbull/v2/vault-file/aes-256-gcm/aad" || raw backup id` (prefix `0000002e`).
- Server AAD: `uint32be(51) || ASCII "bull/recoverbull/v2/server-envelope/aes-256-gcm/aad" || raw backup id` (prefix `00000033`).
- AAD carries no NUL terminator, version field or ID-length field: the labels fix the version and suite, and the backup ID is always 32 bytes.
- Sizes: file envelope 29..1,048,576 bytes, file plaintext 1..1,048,548 bytes, server envelope exactly 60 bytes (80 standard Base64 characters) wrapping exactly the 32-byte vault key.
- `created_at` and `path` stay unauthenticated, non-security metadata, as in version 1.

No new salt is persisted: the exported vault key plus the file's raw backup ID are enough to rebuild the file key, the AAD and the plaintext offline. Pinned known-answer vectors in `test/envelope_v2_test.dart` fix the derived file key, both AAD encodings and both sealed envelopes; they were independently recomputed with Python `hashlib`, `hmac` and `cryptography`, and matched in Dart PointyCastle.

AES-256-GCM is the current OWASP-style first choice of authenticated mode for a new storage design, and its 256-bit key keeps a symmetric Grover margin. That does not make the product post-quantum: passkeys/WebAuthn, provider synchronization, transport and the whole system are outside this construction, and post-quantum key establishment or signatures would be a separate end-to-end migration. GCM also does not protect against a compromised root key, replay or trashing of a valid server envelope, a malicious or unavailable provider, or a compromised device.

## Passkey derivation

The PRF salt is deterministic from the backup ID:

```text
SHA256(UTF8("bull/recoverbull/prf/v2") || 0x00 || raw 32-byte backup_id)
```

The platform must return exactly 32 bytes from `prf.eval.first`; shorter or longer results are rejected, never truncated. The authentication and encryption keys are then HKDF-SHA256 outputs over the PRF result:

- Extract salt: exact ASCII `bull/recoverbull/hkdf/v2`.
- IKM: the exact 32-byte PRF output.
- One RFC 5869 extract, then a fresh expansion per label.
- Info: `lengthPrefixed(label_utf8) || uint32be(2) || lengthPrefixed(rp_utf8) || lengthPrefixed(raw credential_id) || lengthPrefixed(raw backup_id)`, where every length prefix is an unsigned 32-bit big-endian byte count.
- Authentication label: `bull/recoverbull/authentication/v2`.
- Encryption label: `bull/recoverbull/encryption/v2`.

The binding deliberately excludes the timestamp, path and ciphertext, so a backup can be re-encrypted or re-pathed without changing server credentials. `PasskeyDerivation.deriveKeys` returns a named record of caller-owned, mutable 32-byte keys that the caller can zeroize once the request is done. A pinned vector in `test/passkey_derivation_test.dart` fixes the PRF salt and both keys; it was independently recomputed with Python `hashlib`/`hmac`.

## Key server

The five version 1 methods (`storeBackupKey`, `fetchBackupKey`, `fetchBackupKeyWithStatus`, `trashBackupKey`, `trashBackupKeyWithStatus`) keep their signatures, endpoints, bodies, status codes and attempt-status parsing. They remain password/Argon2 wrappers, including their historical acceptance of non-32-byte decrypted backup keys.

Three pre-derived methods serve version 2:

- `storeBackupKeyWithKeys`
- `fetchBackupKeyWithStatusWithKeys`
- `trashBackupKeyWithStatusWithKeys`

They accept a `BackupKeys` record and reject any non-32-byte authentication or encryption key before opening an HTTP request, and version 2 store also rejects a backup ID that is not 32 raw bytes. Version 2 store requires a 32-byte vault key and wraps it with AES-256-GCM under the encryption key and the server AAD, producing exactly 60 bytes with a fresh random nonce. A successful version 2 fetch or trash must return exactly that 60-byte envelope and authenticate it to exactly the 32-byte vault key; any other length, a tampered envelope or a wrong backup ID fails without returning a vault key. Endpoints, request bodies, response statuses, attempt-status parsing, Tor transport and rate limiting are otherwise identical to version 1.

## Limits

Input limits are enforced at the boundary: backup JSON is capped at 2 MiB, identifiers are 32 bytes, version 1 salts 16 bytes, and every encrypted container at 1 MiB. Version 1 keeps its 16-byte nonce, block-aligned AES-CBC/PKCS7 ciphertext, 32-byte HMAC and the plaintext bound that leaves room for a whole padding block. Version 2 envelopes are 29..1,048,576 bytes, add only a 12-byte nonce and a 16-byte tag, and allow 1..1,048,548 plaintext bytes with no alignment; their server envelope is exactly 60 bytes. Key-server addresses must use HTTPS, or HTTP for a `.onion` host or loopback (`localhost`, `127.0.0.1`, `::1`) for Tor or local testing; URL credentials, queries and fragments are rejected.

## Tests

The test files are hermetic: the key-server tests bind a local in-process HTTP server, and the container, encryption, telemetry and derivation tests are pure computation. They need no network. The upstream `integration_test/` suite, which targets a live key server, was not imported and does not run here.

```sh
cd packages/recoverbull
fvm dart test
```

## Provenance

Imported into this workspace on 2026-11-29 from [SatoshiPortal/recoverbull-client-dart](https://github.com/SatoshiPortal/recoverbull-client-dart) at commit `293b0d709f6c7775180f775c6a5fe99a39f175ce`. Three deliberate, mechanical changes were applied to the imported sources: the workspace's pinned `fvm dart format` (layout and trailing commas only; after stripping whitespace and commas the sources remain token-identical to upstream), the `package:flutter_test/flutter_test.dart` → `package:test/test.dart` substitution so the suite runs on the Dart VM, and one null-aware map-entry rewrite in `key_server.dart` that the inherited repository lint policy requires — `{if (etag != null) 'If-None-Match': etag}` becomes `{'If-None-Match': ?etag}`, which omits the header in exactly the same case. No behaviour changed. The version 2 format, derivation and pre-derived key-server methods were added in this repository afterwards.

The upstream `LICENSE` file at that commit is the unfilled placeholder `TODO: Add your license here.` and therefore states no grant. The absorbed internal package carries the Satoshi Portal MIT license in [LICENSE](LICENSE), as the maintainer directed for this repository: it covers this internal copy, and it does not relicense the upstream project, whose authors keep their own terms.
