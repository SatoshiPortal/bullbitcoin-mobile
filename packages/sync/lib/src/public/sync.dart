import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bull_logger/bull_logger.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart'
    show WalletCatalogueSignal, WalletCatalogueStamp;

import '../data/datasources/revision_store_datasource.dart'
    show writerSchemaVersion;
import '../data/input_reservations.dart';
import '../data/native_store_paths.dart';
import '../data/read/native_snapshot_source.dart';
import '../data/read/wallet_snapshot_reader.dart' show WalletSnapshotException;
import '../data/runtime/foreground_lifetime.dart';
import '../data/secrets_wallet_catalog.dart';
import '../data/snapshot_store.dart';
import '../data/write/spend/spend_writer.dart';
import '../data/write/sync/electrum_sync.dart';
import '../data/write/writer_stores.dart' as stores_;
import '../data/write/writer_stores.dart' show ForegroundStores;
import '../domain/coin_freezes.dart';
import '../domain/observed.dart';
import '../domain/ports/freeze_store_port.dart';
import '../domain/ports/funding_reservation_port.dart';
import '../domain/ports/input_reservation_port.dart';
import '../domain/ports/reserved_address_port.dart';
import '../domain/ports/wallet_catalog_port.dart';
import '../domain/ports/wallet_connection_port.dart';
import '../domain/public_wallet_descriptor.dart';
import '../domain/repositories/wallet_writer_repository.dart';
import '../domain/spend.dart';
import '../domain/sync_failure.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import '../domain/wallet_snapshot.dart';
import '../domain/wallet_values.dart';
import '../data/chain/electrum_chain.dart' show broadcastBitcoinTransaction;
import '../data/bitcoin_transaction_decoder.dart'
    show DecodedBitcoinTransaction, decodeBitcoinTransaction;

typedef _RevisionMount = ({_MountedSync mounted, WalletCatalogPort catalog});

/// Coordinates provisioning and recovery of native stores. Catalog entries are
/// supplied through [WalletCatalogPort]; their deletion remains with the owner.
abstract interface class WalletLifecycleCapability {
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

/// The foreground owner of native wallet state in this isolate.
///
/// [Sync.wallet] hands out [Wallet] handles: a key and a captured revision,
/// never a native object. Values are read through `snapshot`/`snapshots`;
/// nothing is loaded until [Wallet.load] or a revision change asks for it.
final class Sync implements WalletLifecycleCapability {
  final WalletCatalogPort _catalog;
  final ReservedAddressPort _reserved;
  final InputReservationPort _inputReservations;
  final FundingReservationPort? _fundingReservations;
  final Future<Result<void, SyncFailure>> Function(WalletKey)
  _deleteCatalogEntry;
  final Future<String> Function() _documentsDirectory;
  final FreezeStorePort _freezes;
  final WalletConnectionPort _connections;
  final ElectrumSync _sync;
  final void Function(WalletKey key)? _onBroadcastAccepted;
  final void Function(ForegroundStores)? _onStoresOpened;
  final bool _autoInitialize;

  final _changes = StreamController<WalletRevision>.broadcast();
  final _revisionStates = StreamController<WalletRevisionState>.broadcast();
  final _unavailable = <WalletKey, SyncFailure>{};
  final _scopedRequests = <Future<void>>{};
  final _Cell<bool> _recoveryPending;

  Future<_MountedSync>? _opening;
  _MountedSync? _mounted;
  Future<void>? _initialization;
  Type? _initializationFailure;
  late final StreamSubscription<WalletKey> _syncSettled;
  ForegroundLifetime<_RevisionMount>? _revisionLifetime;
  Future<void> Function()? _afterRevisionRead;
  Future<Result<void, SyncFailure>>? _closing;

  Sync._({
    required this._catalog,
    required this._reserved,
    required this._inputReservations,
    required this._fundingReservations,
    required this._deleteCatalogEntry,
    required this._sync,
    required this._documentsDirectory,
    required this._freezes,
    required this._connections,
    required this._onBroadcastAccepted,
    required this._onStoresOpened,
    this._autoInitialize = true,
    _MountedSync? mounted,
  }) : _mounted = mounted,
       _opening = mounted == null ? null : Future.value(mounted),
       _recoveryPending = _Cell(mounted?.stores.recoveredMetadata ?? false) {
    _syncSettled = _sync.settled.listen((key) {
      _opening?.then((mounted) {
        if (_closing == null) {
          mounted.stores.spend.clearUnpersistedBroadcast(key);
        }
      }, onError: (Object _) {});
    });
  }

  /// A handle on [key]'s active lifecycle, from revision metadata only.
  /// A handle obtained before a delete or re-import never follows it.
  @useResult
  Future<Result<Wallet, SyncFailure>> wallet(WalletKey key) =>
      _result(() => _wallet(key));

  /// Opens a wallet and explicitly loads its published values from local
  /// stores. Check their status before using the data.
  @useResult
  Future<Result<Wallet, SyncFailure>> loadWallet(WalletKey key) {
    if (_closing != null || _revisionLifetime != null) {
      return Future.value(const Err(SyncClosedFailure()));
    }
    final signal = _walletCatalogue;
    final stamp = signal?.capture();
    if (signal != null && stamp == null) {
      return Future.value(const Err(SyncClosedFailure()));
    }
    return _result(() => _loadWallet(key, stamp));
  }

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
  Future<Result<void, SyncFailure>> catalogDeleted(WalletKey key) =>
      _result(() => _catalogDeleted(key));

  @override
  Future<Result<int?, SyncFailure>> issuedReceiveIndex(WalletKey key) =>
      _result(() => _issuedReceiveIndex(key));

  @override
  Future<Result<({String address, int index}), SyncFailure>> receive(
    WalletKey key, {
    bool advance = false,
  }) => _result(() => _receive(key, advance: advance));

  /// Broadcasts [transaction] for [key] through `wallet.tx`, which
  /// checks its generation and inputs again under the writer lock. [built]
  /// carries the generation it was built at; without it, the current one is
  /// used. A wallet of another [network] than the one expected is refused
  /// before any admission or server.
  @useResult
  Future<Result<SpendReceipt, SyncFailure>> broadcast(
    WalletKey key,
    SignedTransaction transaction, {
    required Network network,
    UnsignedSpend? built,
    SpendOwner? owner,
    String? replacing,
  }) async {
    if (_closing != null || _revisionLifetime != null) {
      return const Err(SyncClosedFailure());
    }
    final Wallet handle;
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

  /// Broadcasts a spend that already carries its original wallet generation.
  @useResult
  Future<Result<SpendReceipt, SyncFailure>> broadcastSigned(
    SignedSpend signed,
  ) async {
    if (_closing != null || _revisionLifetime != null) {
      return const Err(SyncClosedFailure());
    }
    switch (await wallet(signed.key)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        return value.tx.broadcast(signed);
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
      (mounted) => mounted.stores.guardRawBitcoinRelay(network, (frozen) {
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

  /// Checks the current protocol reservations for selected ordinary inputs.
  /// An empty selection checks that the reservation authorities are readable.
  /// This is a preview check only; the writer rechecks at the point of use.
  @useResult
  Future<Result<void, SyncFailure>> checkUnreservedInputs(
    Set<Outpoint> selected,
  ) async {
    if (_closing != null || _revisionLifetime != null) {
      return const Err(SyncClosedFailure());
    }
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

  /// Combined ordinary and funding reservations, without owner metadata.
  /// A typed reservation read failure means unknown, not an empty snapshot.
  @useResult
  Future<Result<Set<Outpoint>?, SyncFailure>>
  readReservedOutpointsForDisplay() => _withScopedServices((mounted) async {
    return switch (await mounted.stores.inputReservations.reservations()) {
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
        (mounted) => mounted.stores.freezes.forbiddenInputs(),
      );

  /// Lists every stored attribution for BIP329 export.
  @useResult
  Future<Result<List<FrozenOutpoint>, SyncFailure>> listAttributedFreezes() =>
      _withScopedServices((mounted) => mounted.stores.freezes.read());

  /// Freezes outputs using one wallet generation, checked on each write.
  @useResult
  Future<Result<void, SyncFailure>> freezeWalletOutpoints(
    WalletKey key,
    List<Outpoint> outpoints,
  ) {
    final inputs = List.of(outpoints);
    return _withScopedServices((mounted) async {
      final lookup = await _walletFromMounted(mounted, key);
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
    return _withScopedServices((mounted) async {
      for (final row in inputs) {
        if (await mounted.stores.freezes.freeze([row]) case Err(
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
    return _withScopedServices((mounted) async {
      for (final input in inputs) {
        if (await mounted.stores.freezes.unfreeze([input]) case Err(
          :final failure,
        )) {
          return Err(failure);
        }
      }
      return const Ok(null);
    });
  }

  /// Distinct non-pending revisions, without replay. Re-read on resume:
  /// commits made by another isolate surface only when read here.
  /// Writer admission changes at the same stamp are not emitted.
  SyncChanges get changes => SyncChanges._(_changes.stream);

  /// Adoption after quarantined revision metadata.
  SyncRecovery get recovery => SyncRecovery._(this);

  /// Freezes by outpoint, for every wallet, including those of no known
  /// wallet (BIP329). [Wallet.coins] changes the same store.
  SyncCoins get coins => SyncCoins._(this);

  /// Publishes `closed` to every observer, then ends their streams.
  Future<Result<void, SyncFailure>> close() {
    if (_closing case final closing?) return closing;
    final closed = Completer<Result<void, SyncFailure>>();
    _closing = closed.future;
    closed.complete(switch (_revisionLifetime) {
      final lifetime? => _closeRevisionProof(lifetime),
      null => _resultClose(),
    });
    return closed.future;
  }

  // ---------------------------------------------------------------------------
  // Private implementation
  // ---------------------------------------------------------------------------

  WalletCatalogueSignal? get _walletCatalogue => switch (_catalog) {
    final SecretsWalletCatalog catalog => catalog.walletCatalogue,
    _ => null,
  };

  Future<Result<T, SyncFailure>> _result<T>(
    Future<T> Function() operation,
  ) async {
    if (_closing != null || _revisionLifetime != null) {
      return const Err(SyncClosedFailure());
    }
    try {
      return Ok(await operation());
    } on WalletSnapshotException catch (error) {
      return Err(error.failure);
    } on Exception {
      return const Err(SyncStorageFailure());
    }
  }

  Future<Result<void, SyncFailure>> _resultClose() async {
    try {
      await _close();
      return const Ok(null);
    } on WalletSnapshotException catch (error) {
      return Err(error.failure);
    } on Exception {
      return const Err(SyncStorageFailure());
    }
  }

  Future<Result<T, SyncFailure>> _withScopedServices<T>(
    Future<Result<T, SyncFailure>> Function(_MountedSync) operation,
  ) async {
    if (_closing != null || _revisionLifetime != null) {
      return const Err(SyncClosedFailure());
    }
    final settled = Completer<void>();
    _scopedRequests.add(settled.future);
    try {
      // Map opening failures only, not errors from the operation or callback.
      final _MountedSync mounted;
      try {
        mounted = await _services;
      } on WalletSnapshotException catch (error) {
        return Err(error.failure);
      } on Exception {
        return const Err(SyncStorageFailure());
      }
      return await operation(mounted);
    } finally {
      _scopedRequests.remove(settled.future);
      settled.complete();
    }
  }

  Future<Result<WalletRevisionState, SyncFailure>> _readRevision(
    WalletKey key,
  ) async {
    try {
      if (_revisionLifetime case final lifetime?) {
        final grant = lifetime.capture();
        if (grant == null) return const Err(SyncClosedFailure());
        return await lifetime.run(grant, (mount) async {
          if (await mount.catalog.find(key) case Err(:final failure)) {
            return Err(failure);
          }
          if (!lifetime.isCurrent(grant)) return const Err(SyncClosedFailure());
          final state = await mount.mounted.stores.revisions.read(key);
          await _afterRevisionRead?.call();
          return state;
        });
      }
      if (_closing != null) return const Err(SyncClosedFailure());
      return await (await _services).stores.revisions.read(key);
    } on WalletSnapshotException catch (error) {
      return Err(error.failure);
    } on Exception {
      return const Err(SyncStorageFailure());
    }
  }

  Future<_MountedSync> get _services {
    if (_revisionLifetime != null) {
      throw const WalletSnapshotException(SyncClosedFailure());
    }
    if (_opening == null && _closing != null && _scopedRequests.isEmpty) {
      throw const WalletSnapshotException(SyncClosedFailure());
    }
    return _opening ??= _open().catchError((Object error, StackTrace trace) {
      _opening = null;
      Error.throwWithStackTrace(error, trace);
    });
  }

  void _publishStoreChange(WalletRevisionState state) {
    if (!_revisionStates.isClosed) _revisionStates.add(state);
    if (!_changes.isClosed) _changes.add(state.stamp);
  }

  Future<_MountedSync> _open() async {
    final mounted = _mountStores(
      directory: await _documentsDirectory(),
      catalog: _catalog,
      reservedAddresses: _reserved,
      freezes: _freezes,
      inputReservations: _inputReservations,
      fundingReservations: _fundingReservations,
      connections: _connections,
      onBroadcastAccepted: _onBroadcastAccepted,
      onChange: _publishStoreChange,
    );
    try {
      // Inject a failure after acquiring resources to verify cleanup in tests.
      _onStoresOpened?.call(mounted.stores);
      _mounted = mounted;
      _recoveryPending.set(mounted.stores.recoveredMetadata);
      return mounted;
    } catch (_) {
      await mounted.close();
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
    if (!_autoInitialize) return;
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
    final mounted = await _services;
    final descriptors = _value(await _catalog.list());
    final catalogKeys = descriptors.map((descriptor) => descriptor.key).toSet();
    _unavailable.removeWhere((key, _) => !catalogKeys.contains(key));
    for (final descriptor in descriptors) {
      try {
        final state = await _state(mounted, descriptor.key);
        if (state?.lifecycle == WalletLifecycle.deleted) {
          // A crash after the tombstone but before catalog removal must not resurrect.
          final result = await mounted.writer.delete(descriptor.key);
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
          mounted.stores.documentsDirectory,
          descriptor.key,
        );
        final existing =
            FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;
        var result = await mounted.writer.create(
          descriptor.key,
          existingOnly: mounted.stores.recoveredMetadata || existing,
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
          result = await mounted.writer.repair(descriptor.key);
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
    if (mounted.stores.recoveredMetadata) {
      // Every catalog entry has an outcome. completeRecovery durably invalidates
      // all retained spend observations before removing the global barrier,
      // including obligations whose native store could not be adopted.
      mounted.stores.completeRecovery();
      _recoveryPending.set(false);
    }
    log.fine(
      'Native wallet initialization finished count=${descriptors.length} unavailable=${_unavailable.length}',
    );
  }

  Future<WalletRevisionState?> _state(
    _MountedSync mounted,
    WalletKey key,
  ) async => switch (await mounted.stores.revisions.read(key)) {
    Ok(:final value) => value,
    Err(failure: SyncNotFoundFailure()) => null,
    Err(:final failure) => throw WalletSnapshotException(failure),
  };

  Future<void> _prepareCreate(WalletKey key) async {
    final mounted = await _services;
    final state = await _state(mounted, key);
    if (state != null && state.lifecycle == WalletLifecycle.deleted) {
      _value(await mounted.writer.prepareReimport(key));
    }
  }

  Future<void> _create(WalletKey key) async {
    final mounted = await _services;
    _value(await mounted.writer.create(key));
    _unavailable.remove(key);
  }

  Future<void> _delete(WalletKey key) async {
    final mounted = await _services;
    _value(await mounted.writer.delete(key));
    _unavailable.remove(key);
  }

  Future<({String address, int index})> _receive(
    WalletKey key, {
    bool advance = false,
  }) async {
    await _initializeBestEffort();

    final mounted = await _services;
    final issued = _value(await mounted.writer.receive(key, advance: advance));
    return (address: issued.address, index: issued.index);
  }

  Future<int?> _issuedReceiveIndex(WalletKey key) async {
    final state = await _state(await _services, key);
    if (state?.lifecycle == WalletLifecycle.deleted) {
      throw const WalletSnapshotException(SyncNotFoundFailure());
    }
    return state?.issuedReceiveIndex;
  }

  Future<Result<Wallet, SyncFailure>> _walletFromMounted(
    _MountedSync mounted,
    WalletKey key,
  ) async => switch (await mounted.snapshots.revision(key)) {
    Ok(value: final revision) => Ok(
      Wallet._(mounted.snapshots, mounted.stores.spend, key, revision),
    ),
    Err(:final failure) => Err(failure),
  };

  /// Returns a handle for an exact network and generation.
  Future<Wallet> _wallet(WalletKey key) async {
    if (_autoInitialize) {
      await _initializeBestEffort();
      // A stale native generation is insufficient: the current catalog must
      // still contain this exact identity and network.
      _value(await _catalog.find(key));
      final failure = _unavailable[key];
      if (failure != null) throw WalletSnapshotException(failure);
    }
    return _value(await _walletFromMounted(await _services, key));
  }

  /// Called before a Payjoin terminal transition releases owned-input guards.
  Future<bool> _protectObservedSpend(WalletKey key, String txid) async {
    try {
      if (key.network is! BitcoinNetwork) return false;
      final mounted = await _services;
      return await mounted.stores.spend.hasTransaction(key, txid);
    } on Exception {
      return false;
    }
  }

  /// The admission every load applies before reading a wallet: attempt the
  /// global pass without blocking a known wallet on it, then refuse a key that
  /// pass recorded as unavailable. Throws [WalletSnapshotException].
  Future<void> _admitLoad(WalletKey key) async {
    if (!_autoInitialize) return;
    await _initializeBestEffort();
    final failure = _unavailable[key];
    if (failure != null) throw WalletSnapshotException(failure);
  }

  /// A wallet whose values are loaded at its latest committed revision, from
  /// local stores only. Throws [WalletSnapshotException] with the failure.
  Future<Wallet> _loadWallet(
    WalletKey key,
    WalletCatalogueStamp? catalogue,
  ) async {
    await _admitLoad(key);
    final mounted = await _services;
    final wallet = _value(await _walletFromMounted(mounted, key));
    _value(await wallet._load(catalogue));
    return wallet;
  }

  /// Called after every worker outcome, including interrupted/failed writes.
  Future<void> _refreshLocalState(
    WalletKey key, {
    bool catalogChanged = false,
  }) async {
    final mounted = await _services;
    final state = await mounted.stores.revisions.read(key);
    // The worker has released the lease. Always invalidate the local
    // publication, including when this metadata read is busy or when a
    // same-stamp outcome produces no revision notification.
    unawaited(mounted.snapshots.requestFrameRefresh(key));
    if (state case Err(:final failure) when failure is! SyncNotFoundFailure) {
      throw WalletSnapshotException(failure);
    }
    if (state case Ok(:final value) when catalogChanged) {
      if (!_revisionStates.isClosed) _revisionStates.add(value);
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
    final mounted = await _services;
    _value(await mounted.writer.repair(key));
  }

  @useResult
  Result<void, SyncFailure> _completeRecovery() {
    if (_closing != null || _revisionLifetime != null) {
      return const Err(SyncClosedFailure());
    }
    final mounted = _mounted;
    if (mounted == null) return const Err(SyncStorageFailure());
    if (mounted.snapshots.isClosed) return const Err(SyncClosedFailure());
    try {
      mounted.stores.completeRecovery();
    } on FileSystemException {
      return const Err(SyncStorageFailure());
    }
    _recoveryPending.set(false);
    return const Ok(null);
  }

  Future<Result<void, SyncFailure>> _closeRevisionProof(
    ForegroundLifetime<_RevisionMount> lifetime,
  ) async {
    late final Result<void, SyncFailure> closed;
    try {
      await _syncSettled.cancel();
    } finally {
      try {
        closed = await lifetime.stop();
      } finally {
        _recoveryPending.close();
        try {
          await _revisionStates.close();
        } finally {
          await _changes.close();
        }
      }
    }
    return closed;
  }

  Future<void> _close() async {
    try {
      await _syncSettled.cancel();
    } finally {
      try {
        await Future.wait(_scopedRequests);
        final opening = _opening;
        if (opening != null) {
          final mounted = await opening;
          await mounted.close();
        }
      } finally {
        _recoveryPending.close();
        try {
          await _revisionStates.close();
        } finally {
          await _changes.close();
        }
      }
    }
  }
}

_MountedSync _mountStores({
  required String directory,
  required WalletCatalogPort catalog,
  required ReservedAddressPort reservedAddresses,
  required FreezeStorePort freezes,
  required InputReservationPort inputReservations,
  FundingReservationPort? fundingReservations,
  required WalletConnectionPort connections,
  required void Function(WalletKey key)? onBroadcastAccepted,
  required void Function(WalletRevisionState) onChange,
}) {
  final stores = stores_.openForeground(
    documentsDirectory: directory,
    catalog: catalog,
    reservedAddresses: reservedAddresses,
    freezes: freezes,
    inputReservations: inputReservations,
    fundingReservations: fundingReservations,
    connections: connections,
    onBroadcastAccepted: onBroadcastAccepted,
  );
  stores.freezes.demand();
  final ownerCatalogue = catalog is SecretsWalletCatalog ? catalog : null;
  final source = NativeSnapshotSource(stores.reader, catalog);
  final snapshots = SnapshotStore(
    revisions: stores.revisions,
    changes: stores.admissionChanges,
    source: source,
    freezes: stores.freezes,
    catalogueSignal: ownerCatalogue?.walletCatalogue,
    bindCatalogue: ownerCatalogue?.bindWalletCatalogue,
    admitSyncFrame: stores.admitSyncFrame,
    blocksPublishedFrame: stores.blocksPublishedFrame,
  );
  stores.observeWrites(
    snapshots.markPendingWrite,
    snapshots.requestFrameRefresh,
  );
  final subscription = stores.changes.listen(onChange);
  return _MountedSync(stores, snapshots, subscription);
}

T _value<T>(Result<T, SyncFailure> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final failure) => throw WalletSnapshotException(failure),
};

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

  WalletWriterRepository get writer => stores.writer;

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

final class _Cell<T> implements Observed<T> {
  T _value;
  final _changes = StreamController<T>.broadcast(sync: true);

  _Cell(this._value);

  void set(T value) {
    if (value == _value) return;
    _value = value;
    if (_changes.isClosed) return;
    _changes.add(value);
  }

  void close() => unawaited(_changes.close());

  @override
  T get now => _value;

  @override
  Stream<T> get stream {
    late final StreamController<T> controller;
    StreamSubscription<T>? subscription;
    controller = StreamController<T>(
      onListen: () {
        controller.add(_value);
        if (_changes.isClosed) {
          unawaited(controller.close());
          return;
        }
        subscription = _changes.stream.listen(
          controller.add,
          onDone: controller.close,
        );
      },
      onCancel: () => subscription?.cancel(),
    );
    return controller.stream;
  }
}

/// Package tests build handles over a fake snapshot source; not exported.
@visibleForTesting
Wallet walletOver(
  SnapshotStore snapshots,
  WalletRevision revision, {
  WalletSpender? spender,
}) =>
    Wallet._(snapshots, spender ?? const _NoSpender(), revision.key, revision);

/// Test wallets hold no native store: every spend command is refused.
final class _NoSpender implements WalletSpender {
  const _NoSpender();

  static Future<Result<T, SyncFailure>> _refused<T>() async =>
      const Err(SyncUnsupportedNetworkFailure());

  @override
  Future<Result<UnsignedSpend, SyncFailure>> build(
    WalletKey key,
    WalletRevision revision,
    SpendRequest request,
  ) => _refused();

  @override
  Future<Result<UnsignedSpend, SyncFailure>> prepareFunding(
    WalletKey key,
    WalletRevision revision,
    BitcoinSpendRequest request, {
    required String context,
  }) => _refused();

  @override
  Future<Result<UnsignedSpend, SyncFailure>> bump(
    WalletKey key,
    WalletRevision revision,
    BumpFeeRequest request,
  ) => _refused();

  @override
  Future<Result<List<UnsignedSpend>, SyncFailure>> consolidate(
    WalletKey key,
    WalletRevision revision,
    ConsolidationRequest request,
  ) => _refused();

  @override
  Future<Result<SpendReceipt, SyncFailure>> broadcast(SignedSpend spend) =>
      _refused();

  @override
  Future<Result<void, SyncFailure>> check(
    WalletKey key,
    WalletRevision revision,
  ) => _refused();

  @override
  Future<Result<SignatureCheck, SyncFailure>> originalSignatures(
    WalletKey key,
    WalletRevision revision,
    String txid,
  ) => _refused();

  @override
  Future<Result<String, SyncFailure>> annotate(
    WalletKey key,
    WalletRevision revision,
    String psbt,
  ) => _refused();

  @override
  Future<Result<BigInt, SyncFailure>> liquidAmountToAddress(
    WalletKey key,
    WalletRevision revision,
    String pset,
    String address,
  ) => _refused();

  @override
  Future<Result<LiquidPsetEffect, SyncFailure>> liquidEffect(
    WalletKey key,
    WalletRevision revision,
    String pset,
  ) => _refused();
}
