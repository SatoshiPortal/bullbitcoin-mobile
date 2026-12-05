# sync

The single writer of the native BDK and LWK wallet stores: revisions, a cross-isolate lock, a hydrating reader, Electrum sync and the Bitcoin spend gate. The application depends on this package; it never imports `bb_mobile`.

## Public surface

`storage.dart` also exposes `SyncWalletValuesDatasource` for the remaining legacy wallet reader. It reads the existing Sync handles and preserves their snapshot failures; it does not open or write native stores.

`sync.dart` is the entry point. `Sync.foreground` returns `Sync`, which owns the stores and the published values of this isolate; `Sync.background` returns `BackgroundSync`, which only refreshes an existing wallet, reads the revision it last saw and closes. `sync.wallet(key)` returns a `Wallet`: a key and the generation it was obtained for, never a native object. A handle obtained before a delete or a re-import never follows it; its values then read unavailable with `SyncNotFoundFailure`.

Reads are `Observed<T>` values. `now` returns the last value published in this isolate, synchronously, with no IO, native call or mapping. `stream` replays the current value at listen time, then emits changes. Each access provides a single-subscription stream; subscribing does not load the wallet. For wallet projections, a newer revision with identical data and status is not a change; staleness and generation changes always are. Every value carries its status (`notLoaded`, `ready`, `stale`, `unavailable`, `closed`), its revision and, when relevant, a `SyncFailure`: an unavailable wallet never reads as a zero balance or an empty list.

```dart
final wallet = switch (await sync.wallet(key)) {
  Ok(:final value) => value,
  Err(:final failure) => throw StateError(failure.logCode),
};
switch (await wallet.load()) { // local stores only, no network
  case Ok():
    break;
  case Err(:final failure):
    throw StateError(failure.logCode);
}
final snapshot = wallet.snapshot;
final balances = snapshot?.balances;
final coins = snapshot?.coins; // null while the freeze policy is unknown
wallet.snapshots.listen(render);
```

`wallet.snapshot` returns the current immutable local publication. `wallet.snapshots` replays it at subscription time, then emits replacements and withdrawals. Neither reads a store, requests freezes, nor starts a load. A null snapshot means no admitted publication, not an empty wallet. The snapshot contains balances, history, the address book and raw UTXOs in native order. Bitcoin ownership includes revealed and lookahead scripts and spent outputs. Liquid ownership queries return null, and its UTXOs cover L-BTC.

Use the snapshot's address book first. An index outside it needs the explicit local `wallet.addresses.derive(index)` query; this does not issue an address, publish data or synchronize, and refuses results from a retired handle.

Each wallet has one local publication drain, shared by explicit loads, Labels changes and invalidations. It hydrates under brief native read admission, maps without the lease, then takes a nonblocking read lease to recheck readiness, the revision and the captured freeze policy before installing one immutable snapshot. If an explicit first load returns busy, the publication request stays bound to its wallet generation and catalogue grant, even without observers. A lease release or writer refresh resumes publication, not the original call; no polling is involved. A policy-only update reuses the native facts without reopening or remapping the wallet; a newer revision needs its own native admission. Several legacy `now` reads without an `await` between them share the same publication. Writer release, worker outcomes and revision notifications carry no mapped data: they ask the drain to reconstruct from current local stores. A request received during reconstruction remains pending for the next pass.

`sync.changes.stream` and `WalletNativeRuntime.changes.stream` publish live revision events without replay. These events are distinct from the projected values on a wallet.

Neither `now` nor listening to `stream` loads a cold wallet snapshot. Explicitly await `load()` (or `WalletNativeRuntime.loadWallet`) before expecting published data. Listening to a coin stream can request the freeze policy only. Check `WalletValue.status`, `data`, `failure` and, when comparing snapshots, `revision`. Stale data is suitable for display and correctable provisional selection; `coins.spendable` provides candidates, never admission. Use `coins.all` for totals and when showing freeze flags.

Address lists read the published address book, history and all coins after loading. The pure `addressUsage(transactions: ..., coins: ...)` combines the supplied history and coin balances, counts each transaction once per paying address, and uses confidential addresses on Liquid. The app adds labels.

⚠️ A protocol decision never reads `now`. For such decisions, `package:sync/write.dart` exports `committedOwnership(wallet)`, `committedCoins(wallet)` and `committedSpendable(wallet)`. Each attests the latest active, admitted local revision for that handle, without retrying Busy. Local attestation does not prove network freshness: a failed sync can leave an exact local revision. Ownership includes derived scripts (revealed plus lookahead) and all owned outpoints, including spent ones; it is unsupported for Liquid. Committed coins combine native locks from the snapshot with a separate, non-atomic Labels read. Committed spendable coins are unfrozen candidates, not spend admission or a reservation.

## Native runtime

`package:sync/write.dart` publishes `WalletNativeRuntime.open` for composition. It owns provisioning, recovery and native lifecycle operations on `WalletKey`, returning `Result` values. The catalog remains external through `WalletCatalogPort`; its owner supplies the deletion callback, invoked only after native deletion succeeds. A failed global provisioning pass does not prevent a known wallet from attempting its own read or receive operation.

Startup provisions, adopts and repairs local stores without contacting Electrum. A rebuilt Liquid store remains unavailable to readers until a successful foreground synchronization clears its persisted repair barrier. Home and foreground resume still drive network catch-up through `ForegroundWalletSynchronization`.

`refreshLocalState(key)` and `refreshAllLocalStates()` re-read local revision metadata and request a local publication check for wallets already being observed or loaded. They do not wait for the snapshot to be republished and do not synchronize with the network. `BackgroundSync.refresh(key)` still performs network synchronization.

Every `WalletCatalogPort` read must complete, with either a value or a failure. Catalog reads must never call `Sync.close()` because closing waits for in-flight reads to finish.

`package:sync/inventory.dart` adapts the Secrets inventory to this port. A foreground catalog captures its live grant before each read and discards the result if that grant expires; `captureForeground` binds a read-only port to one explicit grant for callers that must retain that identity across several reads. A background catalog reads only the persisted background grants and does not follow foreground view changes or locking.

For catalogue-bound local values, open a `Wallet` with `WalletNativeRuntime.wallet(key)`, subscribe to `wallet.snapshots` before the first load, then call `loadWalletFromCatalogue(wallet, stamp)` with the catalogue stamp already captured by the caller. Opening the handle reads only its active generation; the load maps the snapshot from local stores without synchronization. A snapshot is display data, never an exact-read or spend proof. The caller owns environment and catalogue invalidation and must stop serving an expired handle. Ordinary consumers can instead call `wallet.load()` when they do not need a bound catalogue grant.

A pending writer, Busy read or local rebuild failure does not remove the previous snapshot. Pending writes can mark its projections `stale`; only an admitted candidate can replace it. An ordinary load may return the existing snapshot during a sync at its exact stamp; it is never a successful committed read. A tombstone, replacement wallet generation, revoked grant or owner close invalidates the publication. `now` does not read SQLite, so an external write is not visible until the foreground rereads metadata, for example on worker return or resume.

## Transactions

`transactions.dart` publishes wallet-independent Bitcoin and Liquid transaction values used by signed-transaction review. These provide review projections, while the history types in `sync.dart` describe a wallet’s view of its activity. Import the library for the view you need; neither exposes native handles.

`wallet.tx` holds the native spends, as commands of the single writer: `build(SpendRequest)` (a `BitcoinSpendRequest` or a `LiquidSpendRequest`), `bump(BumpFeeRequest)` and `consolidate(ConsolidationRequest)` return an `UnsignedSpend` (or a list of them) carrying the wallet's revision and generation, the encoded PSBT or PSET and its effective inputs. Each command runs one order: guard and generation admission, writer lock, durable intent, a native wallet opened fresh from its store, freezes and reservations read, one build, a check of the effective inputs, outputs, network and owner, persistence of the native changes, a refused build included, native close, release, hand-out. No native wallet outlives its command, so abandoned previews and bumps reveal no new change index; a persistence failure never hands a transaction out. Failures are `SyncSpendFailure`s (`SyncSpendBlockedFailure`, `SyncProtectedInputsFailure`, `SyncInsufficientFundsFailure`, …), `SyncBusyFailure` or `SyncStorageFailure`.

`wallet.tx.prepareFunding(BitcoinSpendRequest, context:)` is the protocol-neutral funding path. It requires a `SpendOwner` and the optional `fundingReservations:` port configured on `Sync.foreground`; absence is a typed refusal. The source must use BIP84 native-segwit receive and change, and the actual PSBT must remain unsigned and unfinalised with P2WPKH witness prevouts. Selected-only requests are checked against the effective inputs. The one BitcoinSpendGate admission already owns the WriterLock: preparation reuses that lease and holds the freeze guard through native build/persist, revision completion and durable reservation, then checks the combined reservations again before handing out the PSBT. No timeout releases a pending reservation call; close waits for it. An interrupted native intent or unavailable gate refuses preparation until host sync/recovery has restored readiness.

`FundingReservationPort` belongs to the host protocol. It atomically stores the operation, owner, generation, exact PSBT/txid/context and effective input ownership; idempotence applies to an identical owner, transaction and context, and conflicts are refused. This does not promise that repeated `prepareFunding` requests rebuild identical bytes. After an uncertain outcome, recovery reads the exact PSBT from the host journal instead of building a replacement. Its read authority is combined inside sync with the ordinary reservation provider for every build and broadcast. Neither callback may reenter Sync, a wallet facade or the freeze queue. The host journals requested funding before calling; any failure may follow an uncertain reservation commit and requires reconciliation before releasing an obligation. Native and reservation persistence are separate commits: a reservation refusal may leave harmless durable change-index advancement, but never returns prepared funding. A late cross-protocol hold refuses hand-out while preserving both obligations. Signing and later guarded broadcast retain the same owner and generation, after all source-wallet locks have been released. Context is public recovery metadata bounded to 4096 UTF-8 bytes; key material must never be passed.

Signing stays with the caller, through `secrets` or a hardware signer, with no lock held. `wallet.tx.broadcast(SignedSpend)` checks the generation again, reads the freezes and reservations again in the freeze queue, refuses a protected input, then sends through the owner's `WalletConnectionPort`. Bitcoin keeps the guard from admission to the receipt; `SpendReceipt.durable` says whether the guard recorded it, and a non-durable receipt keeps refusing spends in this process. Build a `SignedSpend` with `unsigned.signed(...)`, or with `wallet.tx.signed(...)` for a transaction signed in an earlier run (a Payjoin proposal, a saved payment), which takes the handle's generation. `readiness` publishes the guard's last verdict without IO: the first demand schedules it, and it is asked again, outside `now`, after every revision of the wallet committed or read in this isolate, so a sync that observes a pending spend makes it `ready` without a `check()`. It is never a permission: build and broadcast check again. `check()` asks the guard now. `originalSignatures(txid)`, `annotate(psbt)` and `liquidEffect(pset)` are the read-only commands builders and Payjoin need.

⚠️ Exclusions only narrow what sync may spend. A Bitcoin builder's `unspendable` carries only the transient protections, other sessions' reservations and the request's own exclusions, and never persists them; user freezes are native locks the builder honours for its optional inputs, so a manually selected input or an input a fee bump must keep is not covered by them. Liquid has no lock and excludes its freezes in the build. The effective inputs of every build, bump and consolidation batch are checked against them; a `SpendOwner` may spend the inputs its own session reserved for this wallet, and a bump only its original's. A freeze is never exempted. Liquid has no spend guard: its receipts say `guarded: false`, and only freezes are checked at its broadcast.

⚠️ Consolidation batches drain to successive unused addresses with no durable reservation: two rounds before a sync can reuse an address, and a partial broadcast of more batches than the gap limit is not proven recoverable.

## Background

`Sync.background` opens existing stores only and throws while the foreground has not created them or quarantined metadata awaits adoption. `BackgroundSync` exposes three operations. `refresh(key)` synchronizes an existing store with discovery and the initial scan fixed to false; `collectIncoming` stays so the background job can announce incoming payments. `revision(key).now` returns the revision state this isolate last read, without IO: `notLoaded` until a first demand has read it, `stale` after a failed sync, `closed` once closed; every refresh republishes it. It has no wallet handle, address, freeze or spend: those stay in the foreground.

## Coin freezes

Sync reads and changes user freezes; the app keeps them in the Labels store, as BIP329 output records with `spendable: false`, and serves them through the mandatory `FreezeStorePort` given to `Sync.foreground`. Sync keeps no freeze store or copy of its own and is the freezes' only writer, from the foreground; the background never reads it. `wallet.coins.all` includes every coin with its `frozen` flag, `.spendable` includes only unfrozen candidates, and `.frozen` includes only frozen coins. They share one partition for a snapshot's data and freeze policy revision, with the same lists reused across status-only changes. The three `now` reads are coherent when read synchronously; independent streams are not atomic. To consume a coherent partition through a stream, derive it from one `all` event. Subscribing to a legacy coin stream requests freezes from Labels if unknown, but does not load the wallet snapshot. Subscribing to `snapshots` never requests freezes. Unknown freezes or failed post-commit readback never publish empty or unfrozen defaults.

The shared partition is `snapshot.coins`: `all` concatenates `spendable` and `frozen`, preserving native order within each group. The same publication backs the legacy coin views. Native facts remain available when the partition is null. An ordinary Labels read failure keeps the last known policy; a failed readback after a committed Labels change withdraws the partition until another successful read. `balances.spendableSat` retains its native meaning; unfrozen coins are not spend admission or reservations.

`wallet.coins.freeze(outpoint)` and `unfreeze(outpoint)` commit through the port and return a `PolicyRevision` counted by this isolate; a handle ended by a delete or a re-import is refused. A freeze applies to the outpoint in every wallet that holds it: its origin names the wallet that froze it and attributes it for BIP329 export, and an unfreeze removes every attribution. `sync.coins` does the same without a wallet, for BIP329 imports and exports: `freeze(outpoint, origin:)` keeps the origin as given, empty included, and `attributions()` returns every attribution.

`WalletNativeRuntime.labelFrozenOutpoints()` reads only Labels and returns the frozen outpoints across all origins, without reading native wallet locks or acquiring a native wallet lease. This preflight read is not spend admission.

⚠️ A store that cannot answer is an `Err`, never an empty list. Spend construction checks its effective inputs against `FreezeAuthority.forbiddenInputs()`, or `guard()`, which reads the freezes and runs the check in the queue every freeze and unfreeze goes through, so none commits meanwhile: sync is the table's only writer, from the foreground, so that queue suffices. A failed read never runs the check.

⚠️ A freeze is stored twice. The Labels fact (`spendable: false`) is the durable copy: it travels with the metadata backup and the BIP329 export. The enforcement is BDK's own persisted outpoint lock (`lockOutpoint`, kept in the wallet store's `bdk_wallet_locked_outpoints` table), which excludes the outpoint from the optional inputs of every build and fee bump. **`lockOutpoint` is reserved for user freezes**: only `BdkWalletStoreDatasource` calls it and `make native-write-check` rejects every other caller. Nothing transient (a reservation, a Payjoin candidate, a request's exclusions) is ever locked, even for one build, because a command persists what it staged, a refused build included.

The lock order is one everywhere: the wallet writer lease(s), then the `FreezeAuthority` queue, then a short Labels transaction. A freeze or an unfreeze takes the leases before entering the queue, in the order of the wallets' physical lock paths, and never takes one inside it; a required lease that stays busy is an `Err(SyncBusyFailure)` with nothing written. `freeze` requires the leases of the wallets named by the origins and takes the other Bitcoin wallets' leases only when free, since the reconcile locks what they miss before their next build. `unfreeze` requires every active Bitcoin wallet's lease, because a lock cannot be found without opening its store. A freeze commits and verifies the label, then locks and persists in each held store that owns the output; if a lock cannot be written the label stays and the retry is idempotent. An unfreeze unlocks and persists in every held store first, then clears the labels of every attribution; if it fails, or stops in between, the label stays and the next reconcile locks the coin again.

`FreezeAuthority.syncNativeFreezeLocks` is that reconcile, a union that never unlocks: it locks every frozen outpoint the store owns (spent outputs included, for a replacement's original inputs), and writes back, attributed to the wallet, the label of a lock that has no freeze at all. It runs under the wallet's lease before every Bitcoin build, bump, funding build and Payjoin input reservation, and when the foreground creates, opens or recreates a Bitcoin store, which also restores the locks after a rebuild, a restore or a reinstall. A freeze it cannot read refuses the spend. Headless workers never read the labels. Known limit: a wallet outside the catalog the app currently authorizes keeps its own locks until it is next opened and reconciled, and an unfreeze made without it does not lift them.

Raw Bitcoin relay has no source wallet to attest. It checks the union of fresh Labels and native locks from the authorized Bitcoin stores on its network, without filtering by the receiver's candidate coins. If a required read or lease fails, it does not relay. It closes the native stores and releases their leases before contacting the network, while the freeze queue stays held until the relay result.

Library functions open no wallet and create no store:

- Codecs. `decodeBitcoinTransaction` and `decodeBitcoinPsbt` are synchronous for Payjoin's stream transforms and throw a `FormatException` on refusal; `canonicalBitcoinPsbt`, `finalizeBitcoinPsbts` (combine a signer's trimmed reply with the PSBT it was given, then finalize), `parseBitcoinAddress`, `bitcoinScriptAddress`, `bitcoinAddressScript`, `decodeLiquidTransaction`, `decodeLiquidPset`, `liquidAddressNetwork` and `validateAddress` return a `SyncChainFailure` or another `SyncFailure`. Input is bounded before it reaches a native parser, and a Liquid amount the transaction keeps confidential stays `null`, never zero.
- PSBT evidence. `inspectBitcoinPsbt` returns immutable ordered prevouts, values/scripts, fee, outputs, partial ECDSA/taproot signature flags and exact final fields. Missing or contradictory UTXOs refuse; nonwitness parents must match the input txid/vout. `finalTransaction` is present only when every input has a final field (empty included), and is structural extraction, never proof of script validity or chain UTXO authenticity. A partial-signed PSBT can have no final transaction: unsigned-funding consumers must reject signature flags and any final field explicitly. Hosts verifying another raw transaction must compare every consensus byte, witnesses included, with `finalTransaction.bytes`; txid equality alone does not bind witness data. Existing parser/transaction size limits and checked native final extraction apply. No wallet is opened.
- Chain access. `broadcastBitcoinTransaction` and `broadcastLiquidTransaction` go through the servers the owner's `WalletConnectionPort` selects; `broadcastBitcoinTransactionTo`, `bitcoinTransactionKnown`, `probeBitcoinServer` and `estimateBitcoinFees` take the one `WalletConnection` a caller running its own fallback hands them. Native errors and the servers' replies are reduced here to rejected, already in chain, connection or unknown outcome, never kept as text. Across servers a single cause is reported only when every server agreed: a retry after an uncertain attempt is never read as a rejection, and nothing is retried once the servers are exhausted. These functions do not admit a spend: a wallet's spend goes through `wallet.tx.broadcast`.
- Wallet-free reads. `bitcoinPsbtFee`, `liquidPsetFees`, `bitcoinPublicDescriptor` (an account key's descriptor with its origin) and `isLiquidStatusConflict`; `prescanBitcoinWallet` full-scans a wallet not yet imported in an in-memory wallet, in an isolate of its own.

`Sync.foreground` requires an `InputReservationPort`. Payjoin owns its input reservations and serves each with its session, wallet, network and state; sync reads them to check the inputs of a spend. A failed read is an `Err`, never an empty list.

The runtime's foreground store getter is internal to Sync. Ark uses `withBitcoinRevisionAdmission` for a durable callback under the normal spend lease: it gets only the admitted revision, and the lease closes before the call returns. It must not reenter Sync, sign, use the network or detach work. `readReservedOutpointsForDisplay` snapshots combined reservations; a null value means unknown, not empty. Terminal runtime close refuses both operations and waits for those already admitted. Neither is mounted in the foreground revision proof.

Still transitional: `write.dart` builds the writer, the spend gate and the Electrum engine. Other consumers still obtain `Sync` for wallet and freeze capabilities. The background job opens `ExistingStores` and an `ElectrumSync` through it, not `BackgroundSync`. No native handle is lent: outside this package, only `secrets` uses BDK and LWK. `diagnostics.dart` publishes the identifier-free lease diagnostic context. `testing.dart` builds real `Wallet`s for consumers' tests.

<!-- sync-api:start -->

Generated from `lib/sync.dart`; update with `make sync-api-docs`.

Each asynchronous `Future<Result<T, SyncFailure>>` is shown as `T`. Other returns are unchanged. `name:` denotes a required named argument; brackets denote optional arguments and show explicit defaults. Constructors, static members other than the entry points marked `static`, Object methods and internal members are omitted. Synchronous capability groups are expanded; data and widget values remain leaves.

```text
Sync
|-- static foreground(documentsDirectory:, catalog:, reservedAddresses:, freezes:, inputReservations:, [fundingReservations:], connections:) -> Sync
|-- static background(documentsDirectory:, catalog:, connections:) -> BackgroundSync
|-- wallet(key) -> Wallet
|-- changes -> SyncChanges
|-- recovery
|   |-- pending -> Observed<bool>
|   `-- complete() -> Result<void, SyncFailure>
|-- coins
|   |-- attributions() -> List<FrozenOutpoint>
|   |-- freeze(outpoint, origin:) -> PolicyRevision
|   `-- unfreeze(outpoint) -> PolicyRevision
`-- close() -> Future<void>
```

```text
Wallet
|-- key -> WalletKey
|-- generation -> int
|-- tx
|   |-- build(request) -> UnsignedSpend
|   |-- prepareFunding(request, context:) -> UnsignedSpend
|   |-- bump(request) -> UnsignedSpend
|   |-- consolidate(request) -> List<UnsignedSpend>
|   |-- broadcast(spend) -> SpendReceipt
|   |-- signed(transaction, [owner:], [replacing:]) -> SignedSpend
|   |-- readiness -> Observed<WalletValue<BitcoinSpendStatus>>
|   |-- check([replacing:]) -> BitcoinSpendStatus
|   |-- originalSignatures(txid) -> SignatureCheck
|   |-- annotate(psbt) -> String
|   |-- liquidAmountToAddress(pset, address) -> BigInt
|   `-- liquidEffect(pset) -> LiquidPsetEffect
|-- balances -> Observed<WalletValue<Balances>>
|-- snapshot
|   |-- balances -> Balances
|   |-- history -> ChainTransactionList
|   |-- addresses -> AddressBook
|   |-- utxos -> List<NativeUtxo>
|   |-- coins -> CoinPartition?
|   |-- ownsScript(script) -> bool?
|   `-- ownsOutpoint(outpoint) -> bool?
|-- snapshots -> Stream<WalletSnapshot?>
|-- coins
|   |-- all -> Observed<WalletValue<CoinList>>
|   |-- spendable -> Observed<WalletValue<CoinList>>
|   |-- frozen -> Observed<WalletValue<CoinList>>
|   |-- freeze(outpoint) -> PolicyRevision
|   `-- unfreeze(outpoint) -> PolicyRevision
|-- history -> Observed<WalletValue<ChainTransactionList>>
|-- addresses
|   |-- derive(index, [keychain: Keychain.external]) -> DerivedAddress
|   |-- book -> Observed<WalletValue<AddressBook>>
|   |-- at(index, [keychain: Keychain.external]) -> Observed<WalletValue<DerivedAddress>>
|   `-- owns
|       |-- script(script) -> Observed<WalletValue<Ownership>>
|       `-- outpoint(outpoint) -> Observed<WalletValue<Ownership>>
`-- load() -> WalletRevision
```

```text
BackgroundSync
|-- refresh(key, [collectIncoming: false]) -> SyncCompletion
|-- revision(key) -> BackgroundRevision
`-- close() -> Future<void>
```

<!-- sync-api:end -->

These trees are generated from the exports of `lib/sync.dart`; `make sync-api-docs-check` detects stale trees in `make checks`.

## Layout

```
lib/src/domain/            values, failures, repositories/, ports/ (no SDK)
lib/src/data/              paths, store identity, txid parsing, Bitcoin decoder, diagnostics, revision reader
lib/src/data/codec/        wallet-free PSBT, address and Liquid codecs
lib/src/data/chain/        Electrum broadcasts, lookups, probes and fee estimates; broadcast reply classification
lib/src/data/datasources/  SQLite revision store and spend gate, shared by read and write
lib/src/data/freeze_authority.dart  freezes through the app's port: reads, commands, forbidden inputs, guard
lib/src/data/write/        every native store mutation: writer session, lock, spend gate
lib/src/data/write/native_freeze_leases.dart  the leases and native locks of a freeze change
lib/src/data/write/spend/  native spends: one fresh wallet per command, input checks, broadcast
lib/src/data/write/datasources/  BDK wallet store, LWK wallet store, BDK Electrum client, parents cache
lib/src/data/write/sync/   Electrum engine and its Bitcoin and Liquid passes
lib/src/data/read/         reader: hydration under admission, snapshot mapping, never a mutation
lib/src/data/wallet_projections.dart  published snapshots, Observed values, exact queries
lib/src/public/            Sync, Wallet, BackgroundSync and their groups
```

Shared code never imports `data/write`, and `data/read` never does. `make native-write-check` enforces the boundary on symbols: native store mutations only under `lib/src/data/write/`, hydration only under `lib/src/data/read/`. It also enforces native import ownership: outside this package, only the files in `tool/native_import_allowlist.dart` may use BDK or LWK, and a listed file that stops must leave the list, so the list only shrinks.

## Stores

`<docs>/<hexId>_bdk_dart` and `<docs>/<hexId>` are the published native stores; their paths and content are unchanged (`nativeWalletStoragePath`, UTF-16 hex id). The package's own stores live in `<docs>/transaction_sync/`: `revisions.sqlite` (a `.recovery` marker while quarantined metadata awaits adoption), `spend_gate.sqlite` (a `.provisioned` marker so a lost gate is never recreated empty) and `locks/`, one lock per native store, named after its path, so two keys resolving to one store share one lock. Each SQLite store is created by one complete `CREATE` with `user_version`; an existing store at another version is refused, not migrated. Unreadable or foreign revision metadata is quarantined by `Sync.foreground`: only existing native stores are adopted, and no Bitcoin spend is admitted until `sync.recovery.complete()` has invalidated every retained obligation and removed the marker.

Bitcoin broadcast acceptance records the exact spent outpoints decoded from the transaction actually sent, for both raw transactions and PSBTs. The obligation and inputs share one SQLite write; a failed write retains an immutable copy for retry in the same process. A non-durable receipt does not promise survival of process death. The journal contains no PSBT, signatures or transaction bytes. An existing row only acquires inputs if its stored inputs are SQL NULL; replay does not overwrite known evidence, generation or observation state.

An accepted transaction missing from the canonical wallet is settled only by a canonical **confirmed** transaction spending one of its known outpoints. An unconfirmed replacement, including a tracked RBF broadcast by Bull, does not settle the absent original: ordinary wallet spends and a second fee bump remain blocked until confirmation (or positive observation of the original). Every later whole-wallet pass must prove the conflict again, so a reorganization restores the barrier. A targeted pass covers part of the wallet only: it adds the observations and settlements it proves, withdraws the observation of a tracked spend it leaves missing from the canonical wallet, and leaves the others as the last whole-wallet pass left them (a targeted pass that has no evidence to report withdraws them all, and one interrupted before it finished is resumed as any interrupted write, which starts every spend from nothing), since it cannot see an unconfirmed spend outside its targets and would otherwise block the wallet until the next whole-wallet pass. Legacy rows and current txid-only Payjoin handoffs may have unknown inputs; they remain blocked when the original is absent. A positive observation of the original can recover those inputs. Server omission, elapsed time and recovery never mean cancellation.

## Writer

`WriterSession` (`data/write/writer_session.dart`) holds the one safety sequence: lock, generation and descriptor hash, resume of an interrupted intent, durable intent, native mutation, spend evidence, revision, release. The lock is held through actual native completion, never released by a timer, and no mutation is retried. The app enters through `NativeWalletWriterRepository`, which resolves descriptors from the catalog and checks address reservations; the sync worker enters with the descriptor it received, adopts an existing store in the foreground under the same lock acquisition as the sync that follows, and resumes interrupted intents there only. The lock is a SQLite `BEGIN IMMEDIATE` with `busy_timeout = 0`; writers retry for up to one second, readers never wait and serve a stale snapshot instead.

## Electrum sync

`ElectrumSync.execute` opens existing stores only, in a compute worker. For an admitted wallet it prepares requests under the writer lease, closes the native store for network fetch, then reopens it under a short commit lease. If the writer rejects a stale basis or detached update, the worker can refetch once; it never retries an uncertain persist. Foreground adoption of an existing unregistered store keeps its separate, synchronous path. Only connection establishment, before a store is opened, may fall back to another server.

Routine Bitcoin sync queries revealed scripts. A detached initial or discovery scan runs the full scan first. If the canonical graph is nonempty or could not be read, the worker applies FULL to a scratch graph loaded during preparation; its native SQLite persister is already closed. The worker builds REVEALED from that graph and disposes it before the second network request. Both requests use the same observation time. After applying both updates, the worker compares the canonical graph with the final whole-wallet response: the single routine revealed-script reply, or the discovery follow-up, never a full scan without one. A pass that applies only a full scan performs no absence check. A canonical unconfirmed transaction absent from that response's bodies is evicted, and the check repeats when an eviction exposes an older conflict, attempts each txid at most once, and never evicts a confirmed transaction. Updates are applied with their wallet events, and only the last update contributes: the response the pass settles against is the one whose rejection protects a candidate spending the rejected conflict's outpoint, because BDK keeps the spend it protected against an invalid conflict and the server's silence is that conflict's. A rejection seen only by an earlier scan protects nothing in the final response's absence check. Spend evidence, computed after the absence check, records a tracked spend when the canonical chain confirms it, or when the final response lists it unconfirmed and the native layer did not reject that txid: an anchor alone is never evidence, and neither is a listing whose served body was rejected. A transaction kept canonical by a stale anchor or by an ineffective eviction is therefore not reported observed; targeted and full-scan-only passes keep reading the staged deltas. The pinned BDK full scan covers already revealed scripts before counting the stop gap, so a canonically empty wallet needs only the full scan. The worker persists once under write admission and reports spend evidence only after persistence. The parents cache is best effort and is not the source of truth for wallet emptiness.

Independent engines can overlap network fetches. Commit admission rejects a changed wallet revision and refetches at most once; a no-op does not advance the revision, so it does not invalidate another engine's in-flight work. This is not a global ordering of server responses.

A routine request for the same wallet joins a routine pass already running, a queued discovery and any request the active pass cannot answer run after it, and anything other than an `Exception` thrown during a pass reaches every waiting caller. Incoming payment IDs are collected only with `collectIncoming`.

A targeted pass (`ElectrumSync.execute` with `targets`, `ForegroundWalletSynchronization.executeTargeted`) queries only the revealed wallet indices its targets pay or spend, applies and persists once, and skips the routine revealed-script and full-scan queries. Its completion reports conclusive answers only: a queried target with ambiguous evidence still stays unknown. A targeted pass never initializes or scans a wallet, so a wallet without an initial scan fails `SyncInitialScanRequiredFailure`, and a non-Bitcoin wallet rejects targets with `SyncUnsupportedNetworkFailure` instead of running a routine sync. Targeted requests merge into a targeted pass that has not started, a later one gets its own pass, and a routine refresh is never satisfied by a targeted pass.

⚠️ Liquid never goes through Tor: the pinned LWK has no SOCKS option, so the connection policy drops the proxy for Liquid and both the probe and the LWK sync connect directly.

## Native test suites

`native_test/lwk_worker_test.dart` is a separate native integration suite because rust_bindings' Rust shared library is not built by the BDK asset hook used by ordinary Flutter unit tests. Supply the host library built from the pinned SDK (its own locked Cargo build and pinned toolchain), then run on Linux:

```sh
LD_LIBRARY_PATH="$RUST_BINDINGS_LIB_DIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" fvm flutter test packages/sync/native_test/lwk_worker_test.dart
```

This test has no skip and uses only the published BIP39 vector plus loopback traffic. It verifies real LWK initialization in the worker, fallback before opening, and no retry after opening when a Bitcoin-only fixture rejects Liquid synchronization. It does not establish successful live Liquid synchronization or device lock safety. The compute worker calling BullSdk.init() has not been validated on a phone; that device gate remains open. Normal `make checks` covers `test/`; run this additional suite when changing the native Liquid path.

## Bitcoin regtest host test

The explicit native suite exercises offline writer creation, bcrt1 receive, Nigiri faucet funding, writer-owned discovery, native reader hydration, an explicit-fee signed broadcast, sync/history, fresh-reader reopening and headless sync. It uses the published BIP39 test vector and disposable native stores. Start a disposable Nigiri service separately; the test never starts or reconfigures it. From this package directory:

```sh
fvm flutter test --no-pub native_test/native_regtest_nigiri_test.dart
```

The defaults are the local development Electrum port 50000 and faucet port 3000. Override with `--dart-define=NIGIRI_ELECTRUM=...` and `--dart-define=NIGIRI_FAUCET=...`. Ordinary unit checks do not require this service. This native test does not validate app navigation, wallet import or mobile lifecycle behavior.

`validateAddress(address, network)` serves payment consumers. It validates against captured concrete network context (Liquid mainnet, testnet and regtest each accept only their own addresses), rejects signet, and limits Bitcoin regtest destinations to the distinct bcrt1 witness encoding. Bitcoin testnet Base58 remains accepted; address bytes cannot distinguish its provenance from regtest. This is destination authorization, not URI parsing or an Electrum genesis check. Liquid validation goes through LWK, so its cases are in the native suite: `LD_LIBRARY_PATH="$RUST_BINDINGS_LIB_DIR" fvm flutter test native_test/validate_liquid_address_test.dart`.

The Liquid codecs' refusals of hostile input through the real LWK parser are in `native_test/liquid_codec_test.dart`, run the same way; the unit suite covers their mapping with a fake binding.

Spend preparation consumers resolve a `WalletKey` and call the Result-returning `wallet.tx` capability directly. App repositories keep metadata, fee and presentation conversions; the former BDK/LWK forwarding datasources are removed. `bitcoinRecipientAmounts` owns PSBT recipient-script matching and remainder calculation in sync.

## Persisted wallet sync times

The storage library imports the historical sync time for each wallet id into Sync's encrypted metadata store. It preserves the original nullable value through the migration. The native revision and writer lease stores continue to coordinate wallet operations.

## Dependencies

- `secrets` supplies authorized wallet descriptors to the foreground inventory projection; Sync turns them into native catalog entries.
