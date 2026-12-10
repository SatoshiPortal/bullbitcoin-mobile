import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart'
    show WalletCatalogueSignal, WalletCatalogueStamp;

import '../../../inventory.dart';
import '../../../sync.dart' hide Wallet;
import '../../../sync.dart' as sync show Wallet;
import '../../../write.dart';
import '../datasources/revision_store_datasource.dart' show writerSchemaVersion;
import '../input_reservations.dart';
import '../../public/sync.dart' show SyncForegroundStores;
import 'foreground_lifetime.dart';

typedef _RevisionMount = ({Sync sync, WalletCatalogPort catalog});

/// Coordinates provisioning and recovery of native stores. Catalog entries are
/// supplied through [WalletCatalogPort]; their deletion remains with the owner.
abstract interface class WalletNativeLifecycle {
  Future<Result<void, SyncFailure>> prepareCreate(WalletKey key);
  Future<Result<void, SyncFailure>> create(WalletKey key);
  Future<Result<void, SyncFailure>> delete(WalletKey key);
  Future<Result<void, SyncFailure>> catalogDeleted(WalletKey key);
  Future<Result<int?, SyncFailure>> issuedReceiveIndex(WalletKey key);
  Future<Result<({String address, int index}), SyncFailure>> receive(
    WalletKey key, {
    bool advance = false,
  });
}

final class WalletNativeRuntime implements WalletNativeLifecycle {
  final WalletCatalogPort _catalog;
  final ReservedAddressPort _reserved;
  final InputReservationPort _inputReservations;
  final FundingReservationPort? _fundingReservations;
  final Future<Result<void, SyncFailure>> Function(WalletKey)
  _deleteCatalogEntry;
  final Future<String> Function() _documentsDirectory;
  final _changes = StreamController<WalletRevisionState>.broadcast();
  final _unavailable = <WalletKey, SyncFailure>{};
  Future<_NativeServices>? _opening;
  Future<void>? _initialization;
  Type? _initializationFailure;
  final void Function(ForegroundStores)? _onStoresOpened;
  final FreezeStorePort _freezes;
  final WalletConnectionPort _connections;
  final ElectrumSync _sync;
  final void Function(WalletKey key)? _onBroadcastAccepted;
  late final StreamSubscription<WalletKey> _syncSettled;
  ForegroundLifetime<_RevisionMount>? _revisionLifetime;
  Future<void> Function()? _afterRevisionRead;
  final _scopedRequests = <Future<void>>{};
  Future<Result<void, SyncFailure>>? _closing;

  /// Opens the local runtime. [sync] remains a composition argument for
  /// compatibility; foreground synchronization drives it separately.
  WalletNativeRuntime.open({
    required this._catalog,
    required this._reserved,
    required this._inputReservations,
    this._fundingReservations,
    required this._deleteCatalogEntry,
    required this._sync,
    required this._documentsDirectory,
    required this._freezes,
    required this._connections,
    this._onBroadcastAccepted,
    @visibleForTesting this._onStoresOpened,
  }) {
    _syncSettled = _sync.settled.listen((key) {
      _opening?.then((services) {
        if (_closing == null) {
          services.stores.spend.clearUnpersistedBroadcast(key);
        }
      }, onError: (Object _) {});
    });
  }

  /// Opt-in proof of the first scoped slice, not an app composition path.
  /// The tracked owner can also serve as the eventual locator disposer.
  @visibleForTesting
  static ({WalletNativeRuntime runtime, LifecycleHandle owner})
  foregroundRevisionProof({
    required RuntimeAdmission admission,
    required SecretsWalletCatalog catalog,
    required ReservedAddressPort reserved,
    required InputReservationPort inputReservations,
    required ElectrumSync sync,
    required Future<String> Function() documentsDirectory,
    required FreezeStorePort freezes,
    required WalletConnectionPort connections,
    void Function(ForegroundStores)? onStoresOpened,
    Future<void> Function()? afterRevisionRead,
    Future<Result<void, SyncFailure>> Function()? afterStoresClosed,
  }) {
    final session = catalog.foregroundSession;
    if (session == null) throw ArgumentError('Expected a foreground catalog');
    final runtime = WalletNativeRuntime.open(
      catalog: const _ClosedCatalog(),
      reserved: reserved,
      inputReservations: inputReservations,
      deleteCatalogEntry: (_) async => const Err(SyncClosedFailure()),
      sync: sync,
      documentsDirectory: documentsDirectory,
      freezes: freezes,
      connections: connections,
    );
    final owner = admission.track(() async {
      if (await runtime.close() case Err()) {
        throw const LifecycleException('native_runtime_close_unconfirmed');
      }
    });
    runtime._afterRevisionRead = afterRevisionRead;
    late final ForegroundLifetime<_RevisionMount> lifetime;
    lifetime = ForegroundLifetime(
      session,
      open: (grant) async {
        final bound = catalog.captureForeground(grant);
        if (bound == null) return const Err(SyncClosedFailure());
        final directory = await runtime._documentsDirectory();
        if (!lifetime.isCurrent(grant)) return const Err(SyncClosedFailure());
        final mounted = runtime._openSync(directory, bound);
        try {
          onStoresOpened?.call(mounted.stores);
        } catch (_) {
          await mounted.close();
          rethrow;
        }
        return Ok((sync: mounted, catalog: bound));
      },
      close: (mounted) async {
        await mounted.sync.close();
        return afterStoresClosed == null ? const Ok(null) : afterStoresClosed();
      },
    );
    runtime._revisionLifetime = lifetime;
    return (runtime: runtime, owner: owner);
  }

  Future<Result<T, SyncFailure>> _result<T>(
    Future<T> Function() operation,
  ) async {
    try {
      return Ok(await operation());
    } on WalletSnapshotException catch (error) {
      return Err(error.failure);
    } on Exception {
      return const Err(SyncStorageFailure());
    }
  }

  Future<Result<void, SyncFailure>> initialize() => _result(_initialize);
  Future<Result<void, SyncFailure>> resumeProvisioning() =>
      _result(_resumeProvisioning);
  @override
  Future<Result<void, SyncFailure>> prepareCreate(WalletKey key) =>
      _result(() => _prepareCreate(key));
  @override
  Future<Result<void, SyncFailure>> create(WalletKey key) =>
      _result(() => _create(key));
  @override
  Future<Result<void, SyncFailure>> delete(WalletKey key) =>
      _result(() => _delete(key));
  @override
  Future<Result<({String address, int index}), SyncFailure>> receive(
    WalletKey key, {
    bool advance = false,
  }) => _result(() => _receive(key, advance: advance));
  @override
  Future<Result<int?, SyncFailure>> issuedReceiveIndex(WalletKey key) =>
      _result(() => _issuedReceiveIndex(key));
  Future<Result<sync.Wallet, SyncFailure>> wallet(WalletKey key) =>
      _result(() => _wallet(key));

  /// Checks whether [key] can currently admit a Bitcoin spend.
  @useResult
  Future<Result<void, SyncFailure>> checkSpendAdmission(WalletKey key) async {
    if (_closing != null || _revisionLifetime != null) {
      return const Err(SyncClosedFailure());
    }
    switch (await wallet(key)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        return value.tx.check();
    }
  }

  @internal
  Future<Sync> get syncForTesting async => (await _services).sync;

  Future<Result<bool, SyncFailure>> protectObservedSpend(
    WalletKey key,
    String txid,
  ) => _result(() => _protectObservedSpend(key, txid));

  /// Opens a wallet and explicitly loads its published values from local
  /// stores. Check their status before using the data.
  Future<Result<sync.Wallet, SyncFailure>> loadWallet(WalletKey key) {
    final signal = _walletCatalogue;
    final stamp = signal?.capture();
    if (signal != null && stamp == null) {
      return Future.value(const Err(SyncClosedFailure()));
    }
    return _result(() => _loadWallet(key, stamp));
  }

  /// Loads [wallet] at its latest committed revision under [catalogue], from
  /// local stores only. Opening is separate from loading: an observer can
  /// subscribe to the handle's values before the first snapshot is published.
  ///
  /// A handle opened earlier still goes through the admission of a fresh load:
  /// it never reads a key the last global pass recorded as unavailable.
  Future<Result<WalletRevision, SyncFailure>> loadWalletFromCatalogue(
    sync.Wallet wallet,
    WalletCatalogueStamp catalogue,
  ) async {
    final Sync owner;
    try {
      await _admitLoad(wallet.key);
      owner = (await _services).sync;
    } on WalletSnapshotException catch (error) {
      return Err(error.failure);
    } on Exception {
      return const Err(SyncStorageFailure());
    }
    return owner.loadFromCatalogue(wallet, catalogue);
  }

  WalletCatalogueSignal? get _walletCatalogue => switch (_catalog) {
    final SecretsWalletCatalog catalog => catalog.walletCatalogue,
    _ => null,
  };

  /// Re-reads local revision metadata and requests snapshot hydration when active.
  /// Does not synchronize with the network or wait for snapshot publication.
  Future<Result<void, SyncFailure>> refreshLocalState(
    WalletKey key, {
    bool catalogChanged = false,
  }) => _result(() => _refreshLocalState(key, catalogChanged: catalogChanged));
  @override
  Future<Result<void, SyncFailure>> catalogDeleted(WalletKey key) =>
      _result(() => _catalogDeleted(key));

  /// Refreshes local state for the catalog's wallets without network synchronization.
  Future<Result<void, SyncFailure>> refreshAllLocalStates() =>
      _result(_refreshAllLocalStates);

  Future<Result<void, SyncFailure>> repair(WalletKey key) =>
      _result(() => _repair(key));
  Future<Result<void, SyncFailure>> close() {
    if (_closing case final closing?) return closing;
    final closed = Completer<Result<void, SyncFailure>>();
    _closing = closed.future;
    closed.complete(switch (_revisionLifetime) {
      final lifetime? => _closeRevisionProof(lifetime),
      null => _result(_close),
    });
    return closed.future;
  }

  Future<Result<void, SyncFailure>> _closeRevisionProof(
    ForegroundLifetime<_RevisionMount> lifetime,
  ) async {
    late final Result<void, SyncFailure> closed;
    try {
      await _syncSettled.cancel();
    } finally {
      closed = await lifetime.stop();
      await _changes.close();
    }
    return closed;
  }

  /// Live revision events from the mounted Sync, without replay.
  SyncChanges get changes => SyncChanges.fromStream(_changes.stream);

  /// Runs the durable callback under the normal spend/writer health admission.
  /// Only the bounded [RevisionAdmission] handle is lent; the lease closes
  /// before this returns. The callback must not reenter Sync or close this
  /// runtime, sign, do network work, or detach work. Its exceptions propagate
  /// unchanged.
  @useResult
  Future<Result<void, SyncFailure>> withRevisionAdmission(
    WalletKey key,
    Future<void> Function(RevisionAdmission) use,
  ) => _withScopedServices(
    (services) => services.stores.spend.withRevisionAdmission(key, use),
  );

  /// Checks native unspentness, freezes, and reservations for [selected] under
  /// short [WriterLock].
  @useResult
  Future<Result<void, SyncFailure>> checkBitcoinSelection(
    WalletKey key,
    Set<Outpoint> selected,
  ) {
    final selection = Set<Outpoint>.unmodifiable(selected);
    return _withScopedServices(
      (services) => services.stores.spend.checkBitcoinSelection(key, selection),
    );
  }

  /// Verifies under short [WriterLock] that [outputs] pay [amountSat] to
  /// [recipientScript] and every non-recipient output script belongs to [key].
  @useResult
  Future<Result<bool, SyncFailure>> verifyBitcoinPayinOutputs(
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
      (services) => services.stores.spend.verifyBitcoinPayinOutputs(
        key,
        recipientScript: target,
        amountSat: amountSat,
        outputs: entries,
      ),
    );
  }

  /// Under short [WriterLock], verifies [expectedLifecycle] if given, checks
  /// that all [psbt] inputs belong to [key], and reports script ownership for
  /// every [psbt] output (keyed by lowercase hex scriptPubkey).
  @useResult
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
  checkPsbtFunding(
    WalletKey key,
    String psbt, {
    WalletRevision? expectedLifecycle,
  }) => _withScopedServices(
    (services) => services.stores.spend.checkPsbtFunding(
      key,
      psbt,
      expectedLifecycle: expectedLifecycle,
    ),
  );

  /// Loads the exact [OwnershipIndex] directly from BDK under short
  /// [WriterLock] and health admission.
  @useResult
  Future<
    Result<({WalletRevision revision, OwnershipIndex ownership}), SyncFailure>
  >
  capturePayjoinOwnership(WalletKey key) => _withScopedServices(
    (services) => services.stores.spend.capturePayjoinOwnership(key),
  );

  /// Verifies [expectedLifecycle] and [catalogueIsCurrent] under [WriterLock],
  /// then annotates [psbt] with this wallet's derivations.
  @useResult
  Future<Result<String, SyncFailure>> annotatePayjoin(
    WalletKey key,
    String psbt, {
    required WalletRevision expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  }) => _withScopedServices(
    (services) => services.stores.spend.annotatePayjoin(
      key,
      psbt,
      expectedLifecycle: expectedLifecycle,
      catalogueIsCurrent: catalogueIsCurrent,
    ),
  );

  /// Combined ordinary and funding reservations, without owner metadata.
  /// A typed reservation read failure means unknown, not an empty snapshot.
  @useResult
  Future<Result<Set<Outpoint>?, SyncFailure>>
  readReservedOutpointsForDisplay() => _withScopedServices((services) async {
    return switch (await services.stores.inputReservations.reservations()) {
      Ok(:final value) => Ok(Set.unmodifiable(value.map((r) => r.outpoint))),
      Err() => const Ok(null),
    };
  });

  /// Reads frozen outpoints from Labels only, across all origins, for spend preflight.
  /// Does not read native wallet locks or acquire a native wallet lease.
  /// A failed read is not evidence that any input is spendable.
  @useResult
  Future<Result<Set<Outpoint>, SyncFailure>> labelFrozenOutpoints() =>
      _withScopedServices(
        (services) => services.stores.freezes.forbiddenInputs(),
      );

  /// Lists every stored attribution for BIP329 export.
  @useResult
  Future<Result<List<FrozenOutpoint>, SyncFailure>> listAttributedFreezes() =>
      _withScopedServices((services) => services.stores.freezes.read());

  /// Freezes outputs using one wallet generation, checked on each write.
  @useResult
  Future<Result<void, SyncFailure>> freezeWalletOutpoints(
    WalletKey key,
    List<Outpoint> outpoints,
  ) {
    final inputs = List.of(outpoints);
    return _withScopedServices((services) async {
      final lookup = await services.sync.wallet(key);
      if (lookup case Err(:final failure)) return Err(failure);
      final wallet = _value(lookup);
      for (final input in inputs) {
        if (await wallet.coins.freeze(input) case Err(:final failure)) {
          return Err(failure);
        }
      }
      return const Ok(null);
    });
  }

  /// Applies already attributed rows in order; earlier commits survive failure.
  @useResult
  Future<Result<void, SyncFailure>> freezeAttributedOutpoints(
    List<FrozenOutpoint> rows,
  ) {
    final inputs = List.of(rows);
    return _withScopedServices((services) async {
      for (final row in inputs) {
        if (await services.stores.freezes.freeze([row]) case Err(
          :final failure,
        )) {
          return Err(failure);
        }
      }
      return const Ok(null);
    });
  }

  /// Removes every attribution of each outpoint, in order.
  @useResult
  Future<Result<void, SyncFailure>> unfreezeOutpoints(
    List<Outpoint> outpoints,
  ) {
    final inputs = List.of(outpoints);
    return _withScopedServices((services) async {
      for (final input in inputs) {
        if (await services.stores.freezes.unfreeze([input]) case Err(
          :final failure,
        )) {
          return Err(failure);
        }
      }
      return const Ok(null);
    });
  }

  Future<Result<T, SyncFailure>> _withScopedServices<T>(
    Future<Result<T, SyncFailure>> Function(_NativeServices) operation,
  ) async {
    if (_closing != null || _revisionLifetime != null) {
      return const Err(SyncClosedFailure());
    }
    final settled = Completer<void>();
    _scopedRequests.add(settled.future);
    try {
      // Map opening failures only, not errors from the operation or callback.
      return switch (await _result(() => _services)) {
        Ok(:final value) => await operation(value),
        Err(:final failure) => Err(failure),
      };
    } finally {
      _scopedRequests.remove(settled.future);
      settled.complete();
    }
  }

  /// Checks the current protocol reservations for selected ordinary inputs.
  /// An empty selection checks that the reservation authorities are readable.
  /// This is a preview check only; the writer rechecks at the point of use.
  @useResult
  Future<Result<void, SyncFailure>> checkUnreservedInputs(
    Set<Outpoint> selected,
  ) async {
    if (_revisionLifetime != null) return const Err(SyncClosedFailure());
    final inputs = Set.of(selected);
    final reservations = CombinedInputReservations(
      _inputReservations,
      _fundingReservations,
    );
    switch (await reservations.reservations()) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        final blocked = {
          for (final reservation in value)
            if (inputs.contains(reservation.outpoint)) reservation.outpoint,
        };
        return blocked.isEmpty
            ? const Ok(null)
            : Err(SyncProtectedInputsFailure(reserved: blocked));
    }
  }

  /// An imported transaction has no wallet generation. It still goes
  /// through the same global freeze queue and authorized connection policy.
  @useResult
  Future<Result<String, SyncFailure>> broadcastImportedBitcoin(
    List<int> bytes, {
    required BitcoinNetwork network,
  }) async {
    final DecodedBitcoinTransaction transaction;
    try {
      transaction = decodeBitcoinTransaction(bytes);
    } on FormatException {
      return const Err(SyncInvalidTransactionFailure());
    }
    return _withScopedServices(
      (services) => services.stores.guardRawBitcoinRelay(network, (frozen) {
        final blocked = transaction.inputs.where(frozen.contains).toSet();
        if (blocked.isNotEmpty) {
          return Future.value(Err(SyncProtectedInputsFailure(frozen: blocked)));
        }
        return broadcastBitcoinTransaction(
          transaction.bytes,
          network: network,
          connections: _connections,
        );
      }),
    );
  }

  /// Broadcasts a spend that already carries its original wallet generation.
  @useResult
  Future<Result<SpendReceipt, SyncFailure>> broadcastSigned(
    SignedSpend signed,
  ) async {
    switch (await wallet(signed.key)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        return value.tx.broadcast(signed);
    }
  }

  /// Serializes local Payjoin reservation writes with ordinary Bitcoin
  /// broadcasts and user freezes. [persist] must not call Sync or the relay.
  @useResult
  Future<Result<void, SyncFailure>> reservePayjoinInputs(
    WalletKey key, {
    required Set<Outpoint> inputs,
    required String sessionId,
    required Future<void> Function() persist,
    WalletRevision? expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  }) {
    final reserved = Set<Outpoint>.unmodifiable(inputs);
    return _withScopedServices((services) async {
      if (catalogueIsCurrent?.call() == false) {
        return const Err(SyncClosedFailure());
      }
      if (expectedLifecycle != null && expectedLifecycle.key != key) {
        return const Err(SyncNotFoundFailure());
      }
      if (_unavailable[key] case final failure?) {
        return Err(failure);
      }
      return services.stores.spend.reservePayjoinInputs(
        key,
        reserved,
        sessionId,
        persist,
        expectedLifecycle: expectedLifecycle,
        catalogueIsCurrent: catalogueIsCurrent,
      );
    });
  }

  /// Privileged wallet composition must bind the exact same durable authority.
  bool usesFundingReservations(FundingReservationPort authority) =>
      identical(_fundingReservations, authority);

  Future<Result<WalletRevisionState, SyncFailure>> readRevision(
    WalletKey key,
  ) async {
    try {
      if (_revisionLifetime case final lifetime?) {
        final grant = lifetime.capture();
        if (grant == null) return const Err(SyncClosedFailure());
        return await lifetime.run(grant, (mounted) async {
          if (await mounted.catalog.find(key) case Err(:final failure)) {
            return Err(failure);
          }
          if (!lifetime.isCurrent(grant)) return const Err(SyncClosedFailure());
          final state = await mounted.sync.stores.revisions.read(key);
          await _afterRevisionRead?.call();
          return state;
        });
      }
      return await (await _services).stores.revisions.read(key);
    } on Exception {
      return const Err(SyncStorageFailure());
    }
  }

  Future<_NativeServices> get _services {
    if (_revisionLifetime != null) {
      throw const WalletSnapshotException(SyncClosedFailure());
    }
    return _opening ??= _open().catchError((Object error, StackTrace trace) {
      _opening = null;
      Error.throwWithStackTrace(error, trace);
    });
  }

  Sync _openSync(String directory, WalletCatalogPort catalog) =>
      Sync.foreground(
        documentsDirectory: directory,
        catalog: catalog,
        reservedAddresses: _reserved,
        freezes: _freezes,
        inputReservations: _inputReservations,
        fundingReservations: _fundingReservations,
        connections: _connections,
      );

  Future<_NativeServices> _open() async {
    final sync = _openSync(await _documentsDirectory(), _catalog);
    sync.stores.spend.onBroadcastAccepted = _onBroadcastAccepted;
    StreamSubscription<WalletRevisionState>? subscription;
    try {
      subscription = sync.changes.stream.listen(_changes.add);
      // Inject a failure after acquiring resources to verify cleanup in tests.
      _onStoresOpened?.call(sync.stores);
      return _NativeServices(sync, subscription);
    } catch (_) {
      try {
        await subscription?.cancel();
      } finally {
        await sync.close();
      }
      rethrow;
    }
  }

  Future<void> _initialize() => _initialization ??= _initializeSafely();

  Future<void> _initializeSafely() async {
    try {
      await _provision();
      _initializationFailure = null;
    } catch (error) {
      _initialization = null;
      if (_initializationFailure != error.runtimeType) {
        _initializationFailure = error.runtimeType;
        log.warning(
          'Native wallet initialization unavailable category=${error is WalletSnapshotException ? error.failure.logCode : 'storage'}',
        );
      }
      rethrow;
    }
  }

  /// Readers remain usable when a global catalog pass fails, provided their
  /// own catalog entry and native revision are available.
  Future<void> _initializeBestEffort() async {
    try {
      await _initialize();
    } on Exception {
      // The individual read or write still performs its own admission checks.
    }
  }

  /// Explicit provisioning retry; ordinary readers never trigger this pass.
  Future<void> _resumeProvisioning() async {
    try {
      await _initialize();
    } on Exception {
      // Explicit retry still retries a failed first opening.
    }
    _initialization = null;
    await _initialize();
  }

  Future<void> _provision() async {
    final services = await _services;
    final descriptors = _value(await _catalog.list());
    final catalogKeys = descriptors.map((descriptor) => descriptor.key).toSet();
    _unavailable.removeWhere((key, _) => !catalogKeys.contains(key));
    for (final descriptor in descriptors) {
      try {
        final state = await _state(services, descriptor.key);
        if (state?.lifecycle == WalletLifecycle.deleted) {
          // A crash after the tombstone but before catalog removal must not resurrect.
          final result = await services.writer.delete(descriptor.key);
          if (result is Ok) {
            _value(await _deleteCatalogEntry(descriptor.key));
          } else if (result case Err(:final failure)) {
            _unavailable[descriptor.key] = failure;
          }
          continue;
        }
        // A catalog-only row is resumable provisioning. Existing stores are always
        // adopted with load; only the writer may rebuild a known missing store.
        final path = nativeWalletStoragePath(
          services.stores.documentsDirectory,
          descriptor.key,
        );
        final existing =
            FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;
        var result = await services.writer.create(
          descriptor.key,
          existingOnly: services.stores.recoveredMetadata || existing,
        );
        if (result case Err(failure: SyncBusyFailure())
            when state?.initializedSchema == writerSchemaVersion) {
          // Provisioning did not inspect this existing store. Let a
          // foreground handle watch it while the reader still independently
          // checks admission. Release may settle without a new revision.
          if (_unavailable[descriptor.key] is SyncBusyFailure) {
            _unavailable.remove(descriptor.key);
          }
          continue;
        }
        if (result case Err(failure: SyncNeedsRepairFailure())) {
          result = await services.writer.repair(descriptor.key);
          // The writer publishes its local outcome. Even after a successful
          // rebuild, persisted readiness refuses reads until a foreground
          // sync clears needsSync.
        }
        if (result case Err(:final failure)) {
          _unavailable[descriptor.key] = failure;
        } else {
          _unavailable.remove(descriptor.key);
        }
      } catch (error) {
        _unavailable[descriptor.key] = error is WalletSnapshotException
            ? error.failure
            : const SyncStorageFailure();
        log.warning(
          'Native wallet unavailable network=${descriptor.key.network} category=${error is WalletSnapshotException ? error.failure.logCode : 'storage'}',
        );
      }
    }
    if (services.stores.recoveredMetadata) {
      // Every catalog entry has an outcome. completeRecovery durably invalidates
      // all retained spend observations before removing the global barrier,
      // including obligations whose native store could not be adopted.
      services.stores.completeRecovery();
    }
    log.fine(
      'Native wallet initialization finished count=${descriptors.length} unavailable=${_unavailable.length}',
    );
  }

  Future<WalletRevisionState?> _state(
    _NativeServices services,
    WalletKey key,
  ) async => switch (await services.stores.revisions.read(key)) {
    Ok(:final value) => value,
    Err(failure: SyncNotFoundFailure()) => null,
    Err(:final failure) => throw WalletSnapshotException(failure),
  };

  Future<void> _prepareCreate(WalletKey key) async {
    final services = await _services;
    final state = await _state(services, key);
    if (state != null && state.lifecycle == WalletLifecycle.deleted) {
      _value(await services.writer.prepareReimport(key));
    }
  }

  Future<void> _create(WalletKey key) async {
    final services = await _services;
    _value(await services.writer.create(key));
    _unavailable.remove(key);
  }

  Future<void> _delete(WalletKey key) async {
    final services = await _services;
    _value(await services.writer.delete(key));
    _unavailable.remove(key);
  }

  Future<({String address, int index})> _receive(
    WalletKey key, {
    bool advance = false,
  }) async {
    await _initializeBestEffort();

    final services = await _services;
    final issued = _value(await services.writer.receive(key, advance: advance));
    return (address: issued.address, index: issued.index);
  }

  Future<int?> _issuedReceiveIndex(WalletKey key) async {
    final state = await _state(await _services, key);
    if (state?.lifecycle == WalletLifecycle.deleted) {
      throw const WalletSnapshotException(SyncNotFoundFailure());
    }
    return state?.issuedReceiveIndex;
  }

  /// Returns a handle for an exact network and generation.
  Future<sync.Wallet> _wallet(WalletKey key) async {
    await _initializeBestEffort();
    // A stale native generation is insufficient: the current catalog must
    // still contain this exact identity and network.
    _value(await _catalog.find(key));
    final failure = _unavailable[key];
    if (failure != null) throw WalletSnapshotException(failure);
    return _value(await (await _services).sync.wallet(key));
  }

  /// Broadcasts [transaction] for [key] through `wallet.tx`, which
  /// checks its generation and inputs again under the writer lock. [built]
  /// carries the generation it was built at; without it, the current one is
  /// used. A wallet of another [network] than the one expected is refused
  /// before any admission or server.
  Future<Result<SpendReceipt, SyncFailure>> broadcast(
    WalletKey key,
    SignedTransaction transaction, {
    required Network network,
    UnsignedSpend? built,
    SpendOwner? owner,
    String? replacing,
  }) async {
    final sync.Wallet handle;
    try {
      handle = await _wallet(key);
    } on WalletSnapshotException catch (error) {
      return Err(error.failure);
    } on Exception {
      return const Err(SyncStorageFailure());
    }
    if (built != null && built.key != handle.key) {
      return const Err(SyncNotFoundFailure());
    }
    // Never admitted nor sent on a network the caller did not expect.
    if (handle.key.network != network) {
      return const Err(SyncSpendBlockedFailure());
    }
    return handle.tx.broadcast(
      built?.signed(transaction) ??
          handle.tx.signed(transaction, owner: owner, replacing: replacing),
    );
  }

  /// Called before a Payjoin terminal transition releases owned-input guards.
  Future<bool> _protectObservedSpend(WalletKey key, String txid) async {
    try {
      if (key.network is! BitcoinNetwork) return false;
      final services = await _services;
      return await services.stores.spend.hasTransaction(key, txid);
    } on Exception {
      return false;
    }
  }

  /// The admission every load applies before reading a wallet: attempt the
  /// global pass without blocking a known wallet on it, then refuse a key that
  /// pass recorded as unavailable. Throws [WalletSnapshotException].
  Future<void> _admitLoad(WalletKey key) async {
    await _initializeBestEffort();
    final failure = _unavailable[key];
    if (failure != null) throw WalletSnapshotException(failure);
  }

  /// A wallet whose values are loaded at its latest committed revision, from
  /// local stores only. Throws [WalletSnapshotException] with the failure.
  Future<sync.Wallet> _loadWallet(
    WalletKey key,
    WalletCatalogueStamp? catalogue,
  ) async {
    await _admitLoad(key);
    final owner = (await _services).sync;
    final wallet = _value(await owner.wallet(key));
    _value(
      await (catalogue == null
          ? wallet.load()
          : owner.loadFromCatalogue(wallet, catalogue)),
    );
    return wallet;
  }

  /// Called after every worker outcome, including interrupted/failed writes.
  Future<void> _refreshLocalState(
    WalletKey key, {
    bool catalogChanged = false,
  }) async {
    final services = await _services;
    final state = await services.stores.revisions.read(key);
    // The worker has released the lease. Always invalidate the local
    // publication, including when this metadata read is busy or when a
    // same-stamp outcome produces no revision notification.
    unawaited(services.sync.requestFrameRefresh(key));
    if (state case Err(:final failure) when failure is! SyncNotFoundFailure) {
      throw WalletSnapshotException(failure);
    }
    if (state case Ok(:final value) when catalogChanged) {
      _changes.add(value);
    }
    if (state case Ok(value: final value)
        when value.lifecycle == WalletLifecycle.active) {
      _unavailable.remove(key);
    }
  }

  Future<void> _catalogDeleted(WalletKey key) async {
    await _refreshLocalState(key, catalogChanged: true);
  }

  Future<void> _refreshAllLocalStates() async {
    final descriptors = _value(await _catalog.list());
    for (final descriptor in descriptors) {
      await _refreshLocalState(descriptor.key);
    }
  }

  Future<void> _repair(WalletKey key) async {
    final services = await _services;
    _value(await services.writer.repair(key));
  }

  Future<void> _close() async {
    try {
      await _syncSettled.cancel();
    } finally {
      await Future.wait(_scopedRequests);
      final opening = _opening;
      if (opening != null) {
        final services = await opening;
        try {
          await services.subscription.cancel();
        } finally {
          await services.sync.close();
        }
      }
      await _changes.close();
    }
  }

  static T _value<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw WalletSnapshotException(failure),
  };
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

final class _NativeServices {
  final Sync sync;
  final StreamSubscription<WalletRevisionState> subscription;
  _NativeServices(this.sync, this.subscription);

  ForegroundStores get stores => sync.stores;

  WalletWriterRepository get writer => stores.writer;
}
