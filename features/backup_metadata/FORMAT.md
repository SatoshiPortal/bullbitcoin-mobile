# Bull metadata backup v1

A `.bullmeta` file contains wallet metadata for one effective seed on one environment. All lengths below count bytes. The reader accepts files of at most 4 MiB.

## Envelope

The outer document is UTF-8 JSON. Writers emit exactly the following property order, without whitespace, BOM or trailing newline. Readers require byte-for-byte equality with the canonical encoding after decoding the Base64. This excludes duplicate keys, alternative escapes and ambiguous version encodings.

```json
{"version":1,"path":"1608'/1'/42'","ciphertext":"<standard padded Base64>"}
```

The last component is a fresh uniformly random integer from 0 through 2147483647 inclusive, written in decimal without leading zeros. The full BIP85 child path is `m/83696968'/1608'/1'/i'`. Use the BIP32 root of the effective seed, including the original BIP39 passphrase when applicable. Derive the standard BIP85 child entropy and take its first 32 bytes as HKDF input key material. HKDF-SHA256 with empty salt, ASCII info `bull/metadata-backup/v1/file/aes-256-gcm/key` and output length 32 yields the AES-256-GCM key.

Decode `ciphertext` as a fresh independent 12-byte random nonce, ciphertext bytes, then a 16-byte GCM authentication tag. Associated data is the four-byte big-endian length of the ASCII label `bull/metadata-backup/v1/file/aes-256-gcm/aad`, the label bytes, and the exact ASCII path from the envelope. Verify the tag before interpreting plaintext. The random path can repeat across files. Each seal draws its own nonce even when a path repeats.

RecoverBull vaults use the sibling branch `1608'/0'`. The metadata format uses separate HKDF and AAD labels, authenticates the path, and carries no backup ID. A reader can reproduce the key offline. The [known-answer tests](../../packages/secrets/test/metadata_backup_crypto_test.dart) pin the root test vector, entropy, HKDF key, AAD, nonce and sealed bytes.

## Plaintext

Read a four-byte unsigned big-endian JSON length, that many bytes of UTF-8 JSON, then zero bytes up to the smallest power-of-two bucket that holds the length and JSON together. Buckets start at 256 bytes and end at 2 MiB. Reject inconsistent lengths, nonzero padding and noncanonical bucket sizes. The journal digest is SHA-256 of the unpadded JSON bytes.

The root has two required fields. `bip329` is a string of newline-terminated BIP329 JSON records, empty when the wallet has no Bitcoin labels. Its UTF-8 limit is 1 MiB. `bull` is the vendor object with `v: 2`, `kind: "seed"`, and arrays named `wallets`, `attribution`, `liquid` and `derivations`. Its serialized limit is 512 KiB. Each wallet contains its external/internal public descriptors, environment, script, local identifier, watch-only flag and optional label and birthday. Attribution associates Bitcoin records with wallet identifiers. Liquid records carry their own attribution. Derivations contain only path, application, status and optional alias. Readers validate the [closed record schemas](lib/src/data/seed_backup_metadata_codec.dart) and match public descriptor pairs to local wallets before applying records.
