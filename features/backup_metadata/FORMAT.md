# Bull metadata backup v1

A `.bullmeta` file contains wallet metadata for one effective seed on one environment. All lengths below count bytes. The reader accepts files of at most 4 MiB.

## Envelope

The outer document is UTF-8 JSON. Writers emit exactly the following property order, without whitespace, BOM or trailing newline. Readers require byte-for-byte equality with the canonical encoding after decoding the Base64. This excludes duplicate keys, alternative escapes and ambiguous version encodings.

```json
{"version":1,"path":"1608'/1'/42'","ciphertext":"<standard padded Base64>"}
```

The last component is a fresh uniformly random integer from 0 through 2147483647 inclusive, written in decimal without leading zeros. The full BIP85 child path is `m/83696968'/1608'/1'/i'`. Use the BIP32 root of the effective seed, including the original BIP39 passphrase when applicable. Derive the standard BIP85 child entropy and take its first 32 bytes as HKDF input key material. HKDF-SHA256 with empty salt, ASCII info `bull/metadata-backup/v1/file/aes-256-gcm/key` and output length 32 yields the AES-256-GCM key.

Decode `ciphertext` as a fresh independent 12-byte random nonce, ciphertext bytes, then a 16-byte GCM authentication tag. Associated data is the four-byte big-endian length of the ASCII label `bull/metadata-backup/v1/file/aes-256-gcm/aad`, the label bytes, and the exact ASCII path from the envelope. Verify the tag before interpreting plaintext. The allocator rejects paths already recorded for that seed, including paths restored from another device. Independently used devices can still draw the same index before exchanging their registries. Each seal draws its own nonce even when a path repeats.

The encrypted registry names a metadata file reservation `backup_data` and a RecoverBull vault reservation `backup_money`. RecoverBull vaults use the sibling branch `1608'/0'`. The metadata format uses separate HKDF and AAD labels, authenticates the path, and carries no backup ID. A reader can reproduce the key offline. The [known-answer tests](../../packages/secrets/test/metadata_backup_crypto_test.dart) pin the root test vector, entropy, HKDF key, AAD, nonce and sealed bytes.

## Plaintext

Read a four-byte unsigned big-endian JSON length, that many bytes of UTF-8 JSON, then zero bytes up to the smallest power-of-two bucket that holds the length and JSON together. Buckets start at 256 bytes and end at 2 MiB. Reject inconsistent lengths, nonzero padding and noncanonical bucket sizes. The journal hashes the unpadded JSON for change detection, omitting active, unaliased `backup_data` records from the digest. The encrypted payload retains all reservations. This prevents two groups sharing a seed from triggering uploads in response to each other’s new file paths.

For groups with Bitcoin accounts, the root is a BIP139 object with `version: "BIP139-1"`, `network` (`bitcoin`, `testnet3`, `signet` or `regtest`), `accounts` and `proprietary.bull`. Each account uses `type: "multi_bip380"`, an ordered `descriptor` array containing its external and internal public descriptors, optional `name` and an array of BIP329 `labels`. The account's `proprietary.bull` carries its local `id`, `script` and `birthday`. Attributed Bitcoin records must name an exported account. Duplicate labels remain separate. Records without a known account are kept in the optional root `proprietary.bull.unattributed` array, never assigned to an account.

Root `proprietary.bull` has `v: 3`, `kind: "seed"`, and arrays `liquid` and `derivations`. Liquid records carry their own attribution and never appear as Bitcoin labels. The inventory exposes only local Liquid identifiers, not a recoverable identity for rebinding across installations: the reader rejects an attributed Liquid record if its identifier is absent locally or collides with an archived Bitcoin identifier. Derivations contain only path, application, status and optional alias. Readers validate the [closed record schemas](lib/src/data/seed_backup_metadata_codec.dart) and match public Bitcoin descriptor pairs to local wallets before applying records.

When present, Silent Payments recovery information uses `v: 5` and the closed root `proprietary.bull.silent` object. Like a Bitcoin account, it says where the keys sit under the seed and when the wallet was born: `address` is the public receive address, `origin` is the seed fingerprint and the account's derivation path written like a descriptor's key origin (`[d34db33f/352h/0h/0h]`), and the optional `birthday_height` is the lowest block height a scan of the wallet was asked to start from. It is a block height where an account's `birthday` is a time, and is absent when the wallet recorded none. The address is public; neither private scan nor spending keys belong in the document, and it is not represented as a Bitcoin descriptor. A reader must derive the address from the authorized seed and network and compare it before restoring an account, and must refuse an `origin` other than the one it derives the account at. Bull verifies the address against the default wallet of the active network before restoring. Recovery of a fresh account starts with no scan cursor and scans nothing by itself. The archived birthday only pre-selects where the owner's first scan starts; every earlier height down to the local protocol floor stays selectable, so an archived height cannot skip historical payments unless the owner chooses it. An account that already exists takes the archived birthday when it is lower than its own. A revoked account is preserved. The reader also accepts the earlier `v: 4` record, which held `address` and a non-negative `scan_floor`; the floor was a protocol constant and is not used. The writer no longer produces it. Readers of v3 cannot read v4 or v5, and readers of v4 cannot read v5; documents without Silent Payments continue to use v3.

The reader also accepts the original v1 plaintext, whose root contains `bip329` as newline-terminated JSON records and `bull` as the vendor object. Its attribution entries identify records by type and reference. If a previously supported group has no Bitcoin account, the writer retains this Bull plaintext instead of emitting an invalid BIP139 object with no accounts. The envelope version remains 1 in both cases.

### Decrypted example

This mainnet example abbreviates public descriptors and a transaction ID for readability. Two notes refer to the same transaction. The outer envelope shown above names index 42, and the encrypted registry includes that reservation.

```json
{
  "version": "BIP139-1",
  "network": "bitcoin",
  "accounts": [{
    "type": "multi_bip380",
    "descriptor": ["wpkh(<account-xpub>/0/*)", "wpkh(<account-xpub>/1/*)"],
    "name": "Daily spending",
    "labels": [
      {"type": "tx", "ref": "<txid>", "label": "Rent"},
      {"type": "tx", "ref": "<txid>", "label": "December"}
    ],
    "proprietary": {"bull": {"id": "daily", "script": "bip84", "birthday": null}}
  }],
  "proprietary": {
    "bull": {
      "v": 3,
      "kind": "seed",
      "liquid": [],
      "derivations": [
        {"path": "39'/0'/12'/0'", "application": "bip39", "status": "active", "alias": "Travel"},
        {"path": "1608'/0'/17'", "application": "backup_money", "status": "active", "alias": null},
        {"path": "1608'/1'/42'", "application": "backup_data", "status": "active", "alias": null}
      ]
    }
  }
}
```

The BIP139 signer field `bip85_derivation_path` identifies how that particular signer was derived. Bull keeps allocated children and file-key reservations in its own registry because their allocation alone does not establish a signer relationship. See the [BIP139 field registry](https://github.com/bitcoin/bips/blob/master/bip-0139/field-registry.md).
