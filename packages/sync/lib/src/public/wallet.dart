part of 'sync.dart';

/// A live publication of wallet revisions. Unlike [Observed], it does not replay a current value.
extension type const SyncChanges._(Stream<WalletRevision> stream) {
  @internal
  const SyncChanges.fromStream(Stream<WalletRevision> stream) : this._(stream);
}

/// `sync.recovery.pending` and `sync.recovery.complete()`.
extension type const SyncRecovery._(Sync _sync) {
  /// True while quarantined metadata awaits adoption: existing native stores
  /// only, and no Bitcoin spend is admitted.
  Observed<bool> get pending => _sync._recoveryPending;

  /// Invalidates every retained spend observation, then lifts the barrier.
  /// Call once every catalog wallet has an outcome.
  @useResult
  Result<void, SyncFailure> complete() => _sync._completeRecovery();
}

/// `sync.coins`: the freezes, without a wallet.
extension type const SyncCoins._(Sync _sync) {
  /// Every freeze with its attribution, for BIP329 export.
  @useResult
  Future<Result<List<FrozenOutpoint>, SyncFailure>> attributions() =>
      _sync._withScopedServices((m) => m.snapshots.freezes.read());

  /// Freezes [outpoint] for every wallet, attributed to [origin] as given:
  /// empty for an import without a known wallet. Wallets use
  /// `wallet.coins.freeze`.
  @useResult
  Future<Result<PolicyRevision, SyncFailure>> freeze(
    Outpoint outpoint, {
    required String origin,
  }) => _sync._withScopedServices(
    (m) =>
        m.snapshots.freezes.freeze([FrozenOutpoint(outpoint, origin: origin)]),
  );

  /// Removes every attribution of [outpoint].
  @useResult
  Future<Result<PolicyRevision, SyncFailure>> unfreeze(Outpoint outpoint) =>
      _sync._withScopedServices(
        (m) => m.snapshots.freezes.unfreeze([outpoint]),
      );
}

/// A wallet of one key and lifecycle. Holds no native object.
///
/// Read [snapshot] or listen to [snapshots] for passive wallet information.
/// Call [load] explicitly to populate a cold snapshot from local stores.
/// Commands are awaited and return a [Result].
final class Wallet {
  final SnapshotStore _snapshots;
  final WalletSpender _spender;
  final WalletKey key;
  final WalletRevision revision;

  Wallet._(this._snapshots, this._spender, this.key, this.revision);

  /// Native transactions: build, bump, consolidate, then broadcast once
  /// signed.
  WalletTxGroup get tx => WalletTxGroup._(this);

  /// The current local publication, or null when none is available. No I/O.
  WalletSnapshot? get snapshot =>
      _snapshots.published(key, internalWalletRevisionLifecycle(revision));

  /// Replays [snapshot], then emits replacements and withdrawals. Listening
  /// does not load the wallet, read freezes, or synchronize.
  Stream<WalletSnapshot?> get snapshots =>
      _snapshots.snapshots(key, internalWalletRevisionLifecycle(revision));

  /// Freeze and unfreeze coins.
  WalletCoinsGroup get coins => WalletCoinsGroup._(this);

  WalletAddressGroup get addresses => WalletAddressGroup._(this);

  /// Loads every value at the latest committed revision, from local stores
  /// only (no network; see sync for that), and returns the revision
  /// published. If a writer is busy, an older publication can be retained.
  /// The coin partition is absent if freeze policy is not known.
  @useResult
  Future<Result<WalletRevision, SyncFailure>> load() => _load();

  Future<Result<WalletRevision, SyncFailure>> _load([
    WalletCatalogueStamp? catalogue,
  ]) async {
    final loaded = await _snapshots.load(
      key,
      internalWalletRevisionLifecycle(revision),
      catalogue: catalogue,
    );
    final freezes = _snapshots.freezes;
    if (freezes.snapshot == null) {
      await freezes.read();
      await _snapshots.settlePublication(key);
    }
    return loaded;
  }

  /// Refuses a handle a delete or a re-import has ended.
  Future<Result<void, SyncFailure>> _current() async =>
      switch (await _snapshots.revision(key)) {
        Ok(:final value) when value.sameLifecycle(revision) => const Ok(null),
        Ok() => const Err(SyncNotFoundFailure()),
        Err(:final failure) => Err(failure),
      };
}

/// Internal store access on [Wallet], never exported by a consumer library.
@internal
extension WalletInternalAccess on Wallet {
  SnapshotStore get snapshotStore => _snapshots;
}

/// `wallet.coins`: freeze commands. Read the partition from [Wallet.snapshot].
extension type const WalletCoinsGroup._(Wallet _wallet) {
  /// Freezes [outpoint] for every wallet, attributed to this one. Returns
  /// once committed; the coins are then republished.
  @useResult
  Future<Result<PolicyRevision, SyncFailure>> freeze(Outpoint outpoint) async {
    if (await _wallet._current() case Err(:final failure)) return Err(failure);
    return _wallet._snapshots.freezes.freeze([
      FrozenOutpoint(outpoint, origin: _wallet.key.id),
    ]);
  }

  /// Removes every attribution of [outpoint], whichever wallet or import
  /// froze it. Returns once committed.
  @useResult
  Future<Result<PolicyRevision, SyncFailure>> unfreeze(
    Outpoint outpoint,
  ) async {
    if (await _wallet._current() case Err(:final failure)) return Err(failure);
    return _wallet._snapshots.freezes.unfreeze([outpoint]);
  }
}

/// `wallet.tx`: commands of the single writer. Signing stays with the
/// caller, through `secrets` or a hardware signer, between build and
/// broadcast; no lock is held meanwhile.
///
/// ⚠️ Bitcoin persists accepted broadcasts into the local native wallet store
/// and records short-lived eviction protection; Liquid has no local broadcast
/// persistence (`durable: false`), and only freezes are checked at broadcast.
extension type const WalletTxGroup._(Wallet _wallet) {
  /// Builds once on a native wallet opened for this command, after health
  /// admission approves the spend, and persists the change it reveals before
  /// handing the transaction out. Refuses an input that is frozen or
  /// reserved by another session ([SyncProtectedInputsFailure]).
  @useResult
  Future<Result<UnsignedSpend, SyncFailure>> build(SpendRequest request) =>
      _wallet._spender.build(_wallet.key, _wallet.revision, request);

  /// Builds unfinalised native-segwit funding and durably reserves its
  /// effective inputs before releasing the spend admission. Requires a
  /// non-null owner and a configured [FundingReservationPort]. [context]
  /// contains at most 4096 UTF-8 bytes of public recovery metadata.
  @useResult
  Future<Result<UnsignedSpend, SyncFailure>> prepareFunding(
    BitcoinSpendRequest request, {
    required String context,
  }) => _wallet._spender.prepareFunding(
    _wallet.key,
    _wallet.revision,
    request,
    context: context,
  );

  /// A BIP125 replacement, built only on an original whose own inputs'
  /// signatures verify. An input the builder adds faces every protection.
  @useResult
  Future<Result<UnsignedSpend, SyncFailure>> bump(BumpFeeRequest request) =>
      _wallet._spender.bump(_wallet.key, _wallet.revision, request);

  /// Liquid consolidation batches, each checked; empty when the wallet holds
  /// no more coins than the threshold.
  @useResult
  Future<Result<List<UnsignedSpend>, SyncFailure>> consolidate(
    ConsolidationRequest request,
  ) => _wallet._spender.consolidate(_wallet.key, _wallet.revision, request);

  /// Broadcasts [spend] after checking its lifecycle and its inputs again,
  /// reservations included, under the writer lock. For Bitcoin, a receipt with
  /// `durable: false` marks the wallet `needsSync` (or blocks in-memory) until
  /// a sync reconciles. A chain failure may leave the transaction relayed.
  @useResult
  Future<Result<SpendReceipt, SyncFailure>> broadcast(SignedSpend spend) =>
      _wallet._spender.broadcast(spend);

  /// A [SignedSpend] for a transaction signed in an earlier run, such as a
  /// Payjoin proposal or a saved payment, for this handle's lifecycle.
  SignedSpend signed(
    SignedTransaction transaction, {
    SpendOwner? owner,
    String? replacing,
  }) => signedForRevision(
    revision: _wallet.revision,
    transaction: transaction,
    owner: owner,
    replacing: replacing,
  );

  /// Checks whether this wallet can currently admit a Bitcoin spend under the
  /// writer lock.
  @useResult
  Future<Result<void, SyncFailure>> check() =>
      _wallet._spender.check(_wallet.key, _wallet.revision);

  /// Whether the wallet's own inputs of its stored [txid] carry valid
  /// signatures: a replacement is only built on a valid one.
  @useResult
  Future<Result<SignatureCheck, SyncFailure>> originalSignatures(String txid) =>
      _wallet._spender.originalSignatures(_wallet.key, _wallet.revision, txid);

  /// [psbt] with this wallet's derivations on what it owns, for a signer
  /// that learns its paths from the PSBT. Signs nothing.
  @useResult
  Future<Result<String, SyncFailure>> annotate(String psbt) =>
      _wallet._spender.annotate(_wallet.key, _wallet.revision, psbt);

  /// Policy-asset amount paid to this exact Liquid destination.
  @useResult
  Future<Result<BigInt, SyncFailure>> liquidAmountToAddress(
    String pset,
    String address,
  ) => _wallet._spender.liquidAmountToAddress(
    _wallet.key,
    _wallet.revision,
    pset,
    address,
  );

  /// What a Liquid [pset] does to this wallet's L-BTC, unblinded.
  @useResult
  Future<Result<LiquidPsetEffect, SyncFailure>> liquidEffect(String pset) =>
      _wallet._spender.liquidEffect(_wallet.key, _wallet.revision, pset);
}

/// `wallet.addresses`.
extension type const WalletAddressGroup._(Wallet _wallet) {
  /// Explicitly derives an address locally without issuing it or syncing.
  @useResult
  Future<Result<DerivedAddress, SyncFailure>> derive(
    int index, {
    Keychain keychain = Keychain.external,
  }) => _wallet._snapshots.deriveAddress(
    _wallet.key,
    internalWalletRevisionLifecycle(_wallet.revision),
    keychain,
    index,
  );
}

/// Package tests build handles over a fake snapshot source; not exported.
@visibleForTesting
Wallet walletOver(
  SnapshotStore snapshots,
  WalletRevision revision, {
  WalletSpender? spender,
}) =>
    Wallet._(snapshots, spender ?? const _NoSpender(), revision.key, revision);
