# Backup Metadata

`backup_metadata` owns metadata backup grouping, the encrypted local journal, retention, the metadata payload codec and restore presentation. Its screens and catalogues live in this member; `features/backups` hosts the sections and the entry, and `lib/` only composes the localization delegate.

The feature is **off by default** and the setting is persistent: it is the selection (a destination, an account and wallets) the user confirmed, kept in the member's encrypted journal, per view. Until then nothing is read from a destination, created there or sent. The app always composes the member; the settings entry and its route are always present, and their status line reads the journal (off, or on with the last durable backup). It runs in the foreground only, with an unlocked inventory.

One debounce and one run serve every trigger: a committed change to labels, to the wallet catalogue, to the BIP85 registry or to the Silent Payments setup schedules the same coalesced run, and a resume (unlock) or an explicit request runs at once. `BackupMetadataFeature.open` receives those four change streams (`labels` through its port, the wallet catalogue, `Bip85Derivations.changes` and `SilentMetadata.setupChanges`); the locator supplies them and calls `trigger.onResumed()` after unlock. There is no Merkle tree, no delta and no background task, because the inventory projection checks each seed's presence through `Secrets.fetch`, which a background run must never do. The BIP85 signal leaves out the metadata backup's own `backup_data` reservation, so archiving never schedules itself, and it never fires for a rolled-back transaction.

Dependencies: `backup_storage` for account-bound byte sessions (Drive, Folder and iCloud), `secrets` for the foreground projection and the restore capabilities below, `labels` for transactional capture and restore with freeze checks against the exact wallet, plus `primitives` and `bull_ui`.

## What a file contains

Each file carries the Bitcoin and Liquid metadata of one seed on one environment. Watch-only accounts are excluded. For Bitcoin accounts the decrypted document follows BIP139. Each account carries its public descriptor pair and its own BIP329 records, including multiple notes on one transaction. Liquid records and the BIP85 registry live under `proprietary.bull`. An eligible Silent Payments account contributes its public receive address, its derivation path and, when it recorded one, its birthday height. Restoring it requires the same seed and network. An external BIP139 reader first needs the decrypted, unpadded JSON. Bull can also read the earlier plaintext format. The [file format](FORMAT.md) specifies the framing and encryption.

Secrets reads the effective seed internally to derive the file key. The plaintext schema accepts only the public account and metadata fields listed above. Free text typed by the user (labels, wallet names, aliases, references) is a separate matter: it is filtered on a best-effort basis (see Secret-shaped text), so a phrase hidden in a note is caught only in the forms listed there. The decoder accepts nothing it did not write: version, item types, sizes, descriptors and scope are validated again on every read.

## Who can read a file

Opening a file requires the effective seed of its wallet. Recovery from words requires the original wordlist and any BIP39 passphrase. A raw seed also works. Public descriptors and xpubs alone cannot authenticate or decrypt a file.

## Restore

Restore is reachable from the first screen of the journey, on a phone that never turned the feature on: it reads a destination (the discovery never persists a choice) and writes only what the user previews and applies. Secrets uses the existing wallet seed to open each file. Restore only writes the metadata selected in the preview. The user imports the wallet first (the original seed through `WalletProvisioning`), then discovers and previews the backup for that wallet.

- Wallet metadata is attached only to the public wallet of the active view whose network and two descriptors equal the backup's (checksums ignored), and only where that wallet has no label or birthday yet. A wallet identifier is never a match. Signer, device and default flag are never imported. Two visible wallets sharing the same external/internal descriptor pair are ambiguous: the group is neither offered nor applied.
- Labels are merged additively with a preview and per-conflict choices; freezes are checked against the exact wallet.
- The BIP85 registry is merged under the allocator's writer lock, per parent, all or nothing: every path must be canonical and consistent with its application, a conflict refuses the whole archive, gaps and revocations are kept, and a child can only become more restricted. The next index can only rise. A restore does **not** lift any recovery block.
- A file belongs to a group only when its authenticating seed, environment and complete set of external/internal descriptor pairs match. The wallet identifiers a file carries are rewritten to this phone's identifiers by matching the public descriptors, so a freeze or a label follows the wallet that was re-imported under another id.
- Discovery, preview and apply are bound to the session they started in and refuse any other one, including the same view reopened after a lock. Secrets and Labels are applied in turn; both are idempotent, a failure of one is reported as a partial result, and applying again completes what is missing.

## Session and revocation

`BackupSessionRef` carries the durable view identifier and whether the authority still holds the exact session generation it was issued in. A lock ends it for good; reopening the same view is a new generation. Every effect asks `isCurrent` synchronously, immediately before it starts: the journal write and the upload after encryption, each deletion, the delivery of a discovery, of a preview and of its emission by the cubit, and each owner's write. Secrets writes also run in guarded transactions and roll back if the session ends before their commit. A write an owner has already admitted (a Labels transaction in progress) completes in that owner's own transaction.

## Seed authorization

Secrets authenticates each file against candidate parents held by the live view. Restore requires the authenticating parent, environment and unambiguous external/internal descriptor pairs to match. Two views holding the same seed can read the same file. Journal state and deletion authority are scoped to each view. The provider can observe file count, size bucket and timing, and can replay an older authenticated file.

## Account changes

The account behind the destination is recorded when the user confirms it. If the grant later resolves to another account, nothing is sent and the status asks the user to reconnect, which goes through the same confirmation again.

## Recovery blocks (D94, D101)

This base has no recovery block on a BIP85 parent. The registry merge therefore lifts nothing and authorizes no child: it only adds records and makes existing ones more restricted, so the next index can only rise. When the block lands, a parent that is blocked must stay blocked after a restore of an older archive; that requires the block to be a separate state the merge does not touch, and a test on the day it exists.

## Secret-shaped text

Free-text fields (label records, wallet names, BIP85 aliases) are checked before anything is prepared, and again on everything read back, by a pure detector: a run of at least twelve consecutive words that all belong to one of the ten BIP39 word lists (Unicode segmentation, NFKD, any case, ideographic space included), a whole segment of 12, 15, 18, 21 or 24 contiguous Chinese characters that forms a checksum-valid BIP39 phrase in either Chinese list, an extended private key or a WIF key. Best effort: a phrase that is split, abbreviated or mixed with other words in ordinary text can escape it, and a Chinese phrase glued to other characters without punctuation is not detected. Ordinary Chinese text can also happen to have a valid BIP39 checksum and be excluded; the checksum reduces false positives but cannot eliminate them. A record whose reference matches is left out whole, a freeze included. A label record whose text matches is left out (a frozen coin keeps its freeze and loses its text); a wallet name or an alias is blanked, because dropping the entry would drop an account from the descriptor set or a child from the registry, whose index could then be allocated again. The status and the restore result show how many were left out, in English and French, never what they said. The writer refuses content that was not checked.

## Journal

One private encrypted database (SQLCipher raw key held by `secrets` under the module key `backup_metadata`) keeps the journal, the configured destination and each group's installation-stable id, partitioned by view: each view has its own selection, lineage and ids. Remote deletion only follows a journaled object id of the view's own lineage, so a lost or unreadable journal deletes nothing and a file name found at the destination is never trusted. Folder generations are recorded with a byte fingerprint, so a same-ID generation without a valid receipt never skips a write or prunes the last readable copy. If the key is unavailable the store refuses to open; it never falls back to an unencrypted file.

## Retention

BULL keeps the three latest verified generations of each group, but only among the generations this installation's own journal records for the view. A generation written by another installation (another phone on the same account, or this phone before a reinstall or a `pm clear`, including before a 2-in-1 vault recovery) is never pruned by this installation, so a destination can hold more than three copies of the same wallet. This is deliberate: an installation cannot tell an old copy of its own from the live copies of another device that shares the account, and deleting the latter would silently drop that device's backups.

## Destinations

The app wires Google Drive (`appDataFolder`) everywhere and, on Android, a custom location: the system folder picker (Storage Access Framework) grants a persistable tree permission, and the journal keeps that grant with its write receipts in its `folder_grant` table, so later backups reuse the folder without a new pick.

Grants are scoped per view: one view's folder never changes or releases another's, and a tree permission is released only when no view and no pending pick still names it. A pick is pending until the user confirms it: declining the confirmation, or any failure after the pick, drops it and the folder that worked keeps working. The picker runs outside the journal guard, and the live session is revalidated inside it before the pick is staged. Editing the wallet selection of a destination that is already on and granted reuses the grant without the picker; the picker opens only on first setup, an explicit destination change, or a reconnection, which is offered only when the account changed, the authorization is missing or the permission was revoked.

A confirmation carries the identity of the pick it was made from, and the journal's staged intent records it. Confirming or declining acts on that pick only, and declining a confirmation that was replaced, or made in another view, changes nothing. A wallet-only confirmation reuses the grant and promotes nothing; reconciling drops any pending pick that no staged intent (or pick in flight) refers to. The journal selection is written before the previous grant is released: promotion keeps the old grant until reconciliation, which runs after each selection, at the start of each run or status read and before each staging, so an interruption at any point leaves the journal and a working grant in agreement. Reuse falls back to the picker only when the grant needs to be chosen again (authorization missing, permission revoked, account changed); a transient failure is shown and retried instead. The restore picker, like the setup one, runs outside the journal guard.

Failed runs are logged once per failure episode, with fixed types and reasons only, and the recovery once.

A change that lands while a foreground run is in progress triggers exactly one more run, whatever the source or the number of changes.

iCloud and the iOS folder need a container identifier and a device qualification that the app does not have yet; they are not offered.

## Known follow-ups

- Group names for a default or unnamed wallet come from the English catalog, because the journal's owner builds them outside the widget tree; they should become keys resolved at render time.
- Concurrent engines are only partly protected. A journal picking mark lets one engine choose a location while another reads the status, and refuses a second picker while the mark is current; the mark expires after five minutes. If two engines use this feature at once and a picker stays open past its mark, the late pick can replace a newer pending pick before its own staging fails, so the newer confirmation must be chosen again. Only the foreground engine uses this feature today; a per-attempt mark checked before the pending pick is replaced, for every destination, is needed before a second engine does.
- The wallets page does not show per-wallet label counts: the labels backup API has no cheap count.

## Qualification

Unit and round-trip tests run against an in-memory storage and the Secrets encryption implementation. Drive, iCloud and the folder picker have mocked-transport tests only. Before the encryption change, the Android folder destination was tried on a Galaxy S10e (Android 12): one pick, a verified first copy, reuse after a force-stop without a new pick, a new copy after a change with the previous one kept, a wallet edit without the picker, restore and turn-off. Reboot, revoked access, pruning of a third copy, Drive and iCloud are **not** qualified on a device.

A fresh wallet with no Bitcoin labels carries an empty BIP329 string.
