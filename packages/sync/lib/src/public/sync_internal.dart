part of 'sync.dart';

/// Internal helpers on [Sync] for `package:sync/setup.dart`,
/// `package:sync/protocol.dart`, and internal runtime coordination.
@internal
extension SyncInternalAccess on Sync {
  ElectrumSync get internalElectrum => _sync;

  Future<Result<void, SyncFailure>> internalInitialize() =>
      _result(_initialize);

  Future<Result<void, SyncFailure>> internalResumeProvisioning() =>
      _result(_resumeProvisioning);

  Future<Result<void, SyncFailure>> internalRefreshLocalState(
    WalletKey key, {
    bool catalogChanged = false,
  }) => _result(() => _refreshLocalState(key, catalogChanged: catalogChanged));

  Future<Result<void, SyncFailure>> internalRefreshAllLocalStates() =>
      _result(_refreshAllLocalStates);

  Future<Result<void, SyncFailure>> internalRepair(WalletKey key) =>
      _result(() => _repair(key));

  Future<Result<WalletRevisionState, SyncFailure>> internalReadRevision(
    WalletKey key,
  ) => _readRevision(key);

  Stream<WalletRevisionState> get internalRevisionStates =>
      _revisionStates.stream;

  Future<Result<WalletRevision, SyncFailure>> internalLoadWalletFromCatalogue(
    Wallet wallet,
    WalletCatalogueStamp catalogue,
  ) async {
    if (_closing != null || _revisionLifetime != null) {
      return const Err(SyncClosedFailure());
    }
    final _MountedSync mounted;
    try {
      await _admitLoad(wallet.key);
      mounted = await _services;
    } on WalletSnapshotException catch (error) {
      return Err(error.failure);
    } on Exception {
      return const Err(SyncStorageFailure());
    }
    return identical(wallet._snapshots, mounted.snapshots)
        ? wallet._load(catalogue)
        : Future.value(const Err(SyncClosedFailure()));
  }

  Future<Result<void, SyncFailure>> internalWithRevisionAdmission(
    WalletKey key,
    Future<void> Function(RevisionAdmission) use,
  ) => _withScopedServices(
    (mounted) => mounted.stores.spend.withRevisionAdmission(key, use),
  );

  Future<Result<void, SyncFailure>> internalCheckBitcoinSelection(
    WalletKey key,
    Set<Outpoint> selected,
  ) {
    final selection = Set<Outpoint>.unmodifiable(selected);
    return _withScopedServices(
      (mounted) => mounted.stores.spend.checkBitcoinSelection(key, selection),
    );
  }

  Future<Result<bool, SyncFailure>> internalVerifyBitcoinPayinOutputs(
    WalletKey key, {
    required Uint8List recipientScript,
    required int amountSat,
    required List<({Uint8List scriptPubkey, int valueSat})> outputs,
  }) {
    final target = Uint8List.fromList(recipientScript);
    final entries = List<({Uint8List scriptPubkey, int valueSat})>.unmodifiable(
      [
        for (final output in outputs)
          (
            scriptPubkey: Uint8List.fromList(output.scriptPubkey),
            valueSat: output.valueSat,
          ),
      ],
    );
    return _withScopedServices(
      (mounted) => mounted.stores.spend.verifyBitcoinPayinOutputs(
        key,
        recipientScript: target,
        amountSat: amountSat,
        outputs: entries,
      ),
    );
  }

  Future<
    Result<
      ({
        WalletRevision revision,
        bool ownsInputs,
        Map<String, bool> scriptOwnership,
      }),
      SyncFailure
    >
  >
  internalCheckPsbtFunding(
    WalletKey key,
    String psbt, {
    WalletRevision? expectedLifecycle,
  }) => _withScopedServices(
    (mounted) => mounted.stores.spend.checkPsbtFunding(
      key,
      psbt,
      expectedLifecycle: expectedLifecycle,
    ),
  );

  Future<
    Result<({WalletRevision revision, OwnershipIndex ownership}), SyncFailure>
  >
  internalCapturePayjoinOwnership(WalletKey key) => _withScopedServices(
    (mounted) => mounted.stores.spend.capturePayjoinOwnership(key),
  );

  Future<Result<String, SyncFailure>> internalAnnotatePayjoin(
    WalletKey key,
    String psbt, {
    required WalletRevision expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  }) => _withScopedServices(
    (mounted) => mounted.stores.spend.annotatePayjoin(
      key,
      psbt,
      expectedLifecycle: expectedLifecycle,
      catalogueIsCurrent: catalogueIsCurrent,
    ),
  );

  Future<Result<bool, SyncFailure>> internalProtectObservedSpend(
    WalletKey key,
    String txid,
  ) => _result(() => _protectObservedSpend(key, txid));

  Future<Result<void, SyncFailure>> internalReservePayjoinInputs(
    WalletKey key, {
    required Set<Outpoint> inputs,
    required String sessionId,
    required Future<void> Function() persist,
    WalletRevision? expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  }) {
    final reserved = Set<Outpoint>.unmodifiable(inputs);
    return _withScopedServices((mounted) async {
      if (catalogueIsCurrent?.call() == false) {
        return const Err(SyncClosedFailure());
      }
      if (expectedLifecycle != null && expectedLifecycle.key != key) {
        return const Err(SyncNotFoundFailure());
      }
      if (_unavailable[key] case final failure?) {
        return Err(failure);
      }
      return mounted.stores.spend.reservePayjoinInputs(
        key,
        reserved,
        sessionId,
        persist,
        expectedLifecycle: expectedLifecycle,
        catalogueIsCurrent: catalogueIsCurrent,
      );
    });
  }

  bool internalUsesFundingReservations(FundingReservationPort authority) =>
      identical(_fundingReservations, authority);
}

final class _MountedSync {
  final ForegroundStores stores;
  final SnapshotStore snapshots;
  final StreamSubscription<WalletRevisionState> changes;

  _MountedSync(this.stores, this.snapshots, this.changes);

  NativeWalletWriterRepository get writer => stores.writer;

  Future<void> close() async {
    try {
      await changes.cancel();
    } finally {
      try {
        await snapshots.close();
      } finally {
        await stores.close();
      }
    }
  }
}

final class _ClosedCatalog implements WalletCatalogPort {
  const _ClosedCatalog();

  @override
  Future<Result<List<PublicWalletDescriptor>, SyncFailure>> list() async =>
      const Err(SyncClosedFailure());

  @override
  Future<Result<PublicWalletDescriptor, SyncFailure>> find(
    WalletKey key,
  ) async => const Err(SyncClosedFailure());
}

Future<Result<void, SyncFailure>> _noCatalogDeletion(WalletKey _) async =>
    const Ok(null);

@internal
Sync internalOpenSync({
  required WalletCatalogPort catalog,
  required ReservedAddressPort reserved,
  required InputReservationPort inputReservations,
  FundingReservationPort? fundingReservations,
  Future<Result<void, SyncFailure>> Function(WalletKey)? deleteCatalogEntry,
  required ElectrumSync electrum,
  required Future<String> Function() documentsDirectory,
  required FreezeStorePort freezes,
  required WalletConnectionPort connections,
  void Function(WalletKey key)? onBroadcastAccepted,
  void Function(ForegroundStores)? onStoresOpened,
}) => Sync._(
  catalog: catalog,
  reserved: reserved,
  inputReservations: inputReservations,
  fundingReservations: fundingReservations,
  deleteCatalogEntry: deleteCatalogEntry ?? _noCatalogDeletion,
  sync: electrum,
  documentsDirectory: documentsDirectory,
  freezes: freezes,
  connections: connections,
  onBroadcastAccepted: onBroadcastAccepted,
  onStoresOpened: onStoresOpened,
);

@internal
Sync internalOpenForegroundSyncForTesting({
  required String documentsDirectory,
  required WalletCatalogPort catalog,
  required ReservedAddressPort reservedAddresses,
  required FreezeStorePort freezes,
  required InputReservationPort inputReservations,
  FundingReservationPort? fundingReservations,
  required WalletConnectionPort connections,
  Future<Result<void, SyncFailure>> Function(WalletKey)? deleteCatalogEntry,
  ElectrumSync? electrum,
  void Function(WalletKey key)? onBroadcastAccepted,
}) {
  late final Sync sync;
  final mounted = _mountStores(
    directory: documentsDirectory,
    catalog: catalog,
    reservedAddresses: reservedAddresses,
    freezes: freezes,
    inputReservations: inputReservations,
    fundingReservations: fundingReservations,
    connections: connections,
    onBroadcastAccepted: onBroadcastAccepted,
    onChange: (state) => sync._publishStoreChange(state),
  );
  final engine =
      electrum ??
      ElectrumSync(
        connections: connections,
        documentsDirectory: () async => documentsDirectory,
        readRevision: (key) => sync.internalReadRevision(key),
      );
  sync = Sync._(
    catalog: catalog,
    reserved: reservedAddresses,
    inputReservations: inputReservations,
    fundingReservations: fundingReservations,
    deleteCatalogEntry: deleteCatalogEntry ?? _noCatalogDeletion,
    sync: engine,
    documentsDirectory: () async => documentsDirectory,
    freezes: freezes,
    connections: connections,
    onBroadcastAccepted: onBroadcastAccepted,
    onStoresOpened: null,
    autoInitialize: false,
    mounted: mounted,
  );
  return sync;
}

@internal
({Sync sync, LifecycleHandle owner}) internalForegroundRevisionProof({
  required RuntimeAdmission admission,
  required SecretsWalletCatalog catalog,
  required ReservedAddressPort reserved,
  required InputReservationPort inputReservations,
  required ElectrumSync electrum,
  required Future<String> Function() documentsDirectory,
  required FreezeStorePort freezes,
  required WalletConnectionPort connections,
  void Function(ForegroundStores)? onStoresOpened,
  Future<void> Function()? afterRevisionRead,
  Future<Result<void, SyncFailure>> Function()? afterStoresClosed,
}) {
  final session = catalog.foregroundSession;
  if (session == null) throw ArgumentError('Expected a foreground catalog');
  final sync = Sync._(
    catalog: const _ClosedCatalog(),
    reserved: reserved,
    inputReservations: inputReservations,
    fundingReservations: null,
    deleteCatalogEntry: (_) async => const Err(SyncClosedFailure()),
    sync: electrum,
    documentsDirectory: documentsDirectory,
    freezes: freezes,
    connections: connections,
    onBroadcastAccepted: null,
    onStoresOpened: null,
  );
  final owner = admission.track(() async {
    if (await sync.close() case Err()) {
      throw const LifecycleException('native_runtime_close_unconfirmed');
    }
  });
  sync._afterRevisionRead = afterRevisionRead;
  late final ForegroundLifetime<_RevisionMount> lifetime;
  lifetime = ForegroundLifetime(
    session,
    open: (grant) async {
      final bound = catalog.captureForeground(grant);
      if (bound == null) return const Err(SyncClosedFailure());
      final directory = await sync._documentsDirectory();
      if (!lifetime.isCurrent(grant)) return const Err(SyncClosedFailure());
      final mounted = _mountStores(
        directory: directory,
        catalog: bound,
        reservedAddresses: sync._reserved,
        freezes: sync._freezes,
        inputReservations: sync._inputReservations,
        fundingReservations: sync._fundingReservations,
        connections: sync._connections,
        onBroadcastAccepted: sync._onBroadcastAccepted,
        onChange: sync._publishStoreChange,
      );
      try {
        onStoresOpened?.call(mounted.stores);
      } catch (_) {
        await mounted.close();
        rethrow;
      }
      return Ok((mounted: mounted, catalog: bound));
    },
    close: (mount) async {
      await mount.mounted.close();
      return afterStoresClosed == null ? const Ok(null) : afterStoresClosed();
    },
  );
  sync._revisionLifetime = lifetime;
  return (sync: sync, owner: owner);
}

/// Store access inside Sync, never exported by a consumer library.
@internal
extension SyncForegroundStores on Sync {
  ForegroundStores get stores =>
      _mounted?.stores ??
      (throw StateError('Sync stores are not mounted synchronously'));

  Future<SnapshotStore> get snapshotStoreAsync async =>
      (await _services).snapshots;

  /// Repairs [key]'s published snapshot after a worker outcome, once the final
  /// metadata has been read. Never throws.
  Future<void> requestFrameRefresh(WalletKey key) async =>
      (await _services).snapshots.requestFrameRefresh(key);
}
