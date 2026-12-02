# recoverbull

Pure-Dart RecoverBull v1 client for Bull Bitcoin Mobile: the encrypted backup container and the key-server protocol behind RecoverBull backup and recovery.

## Role

`package:recoverbull/recoverbull.dart` publishes the whole surface: `BullBackup` (the v1 container value, its limits and its JSON codec), `RecoverBull.createBackup` and `RecoverBull.restoreBackup` (AES-CBC/PKCS7 with HMAC), `KeyServer` (server info, backup key store and fetch, attempts snapshot, with Argon2 password-derived encryption keys behind it), and the returned result, exception and attempt-telemetry values.

Consumers are `features/recoverbull`, which owns the user-facing backup and recovery workflows, and `packages/secrets`, which owns the key material the backups protect. Both import `package:recoverbull/recoverbull.dart`; nothing here depends on either of them, and the package has no Flutter dependency.

## v1 only

Backups use format version `1`, and backups without a version field remain accepted as legacy version 1. This package implements no v2 format, no passkey or WebAuthn flow, and no other newer RecoverBull protocol; adding one is a separate change, not an extension of this code.

Input limits are enforced at the boundary: backup JSON is capped at 2 MiB, plaintext at what fits that container after padding, identifiers are 32 bytes, salts 16 bytes, and encrypted containers at 1 MiB with a 16-byte nonce, block-aligned ciphertext and a 32-byte HMAC. Key-server addresses must use HTTPS, or HTTP for a `.onion` host or loopback (`localhost`, `127.0.0.1`, `::1`) for Tor or local testing; URL credentials, queries and fragments are rejected.

## Tests

The five imported test files are the hermetic set: the key-server and telemetry tests bind a local in-process HTTP server, and the container and encryption tests are pure computation. They need no network. The upstream `integration_test/` suite, which targets a live key server, was not imported and does not run here.

```sh
cd packages/recoverbull
fvm dart test
```

## Provenance

Imported into this workspace on 2026-11-29 from [SatoshiPortal/recoverbull-client-dart](https://github.com/SatoshiPortal/recoverbull-client-dart) at commit `293b0d709f6c7775180f775c6a5fe99a39f175ce`. The imported sources retain the upstream behavior. Test keys, passwords, and backup plaintext are generated in memory instead of using fixed fixtures. Other deliberate, mechanical changes were applied: the workspace's pinned `fvm dart format` (layout and trailing commas only; after stripping whitespace and commas the sources remain token-identical to upstream), the `package:flutter_test/flutter_test.dart` → `package:test/test.dart` substitution so the suite runs on the Dart VM, and one null-aware map-entry rewrite in `key_server.dart` that the inherited repository lint policy requires — `{if (etag != null) 'If-None-Match': etag}` becomes `{'If-None-Match': ?etag}`, which omits the header in exactly the same case. No behaviour changed.

The upstream `LICENSE` file at that commit is the unfilled placeholder `TODO: Add your license here.` and therefore states no grant. The absorbed internal package carries the Satoshi Portal MIT license in [LICENSE](LICENSE), as the maintainer directed for this repository: it covers this internal copy, and it does not relicense the upstream project, whose authors keep their own terms.
