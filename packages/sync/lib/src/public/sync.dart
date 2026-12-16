import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bull_logger/bull_logger.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart'
    show WalletCatalogueSignal, WalletCatalogueStamp;

import '../revision/revision_store_datasource.dart' show writerSchemaVersion;
import '../writer/spend/input_reservations.dart';
import '../writer/native_store_paths.dart';
import '../snapshot/native_snapshot_source.dart';
import '../snapshot/wallet_snapshot_reader.dart' show WalletSnapshotException;
import '../revision/foreground_lifetime.dart';
import 'secrets_wallet_catalog.dart';
import '../snapshot/snapshot_store.dart';
import '../writer/spend/spend_writer.dart';
import '../writer/sync/electrum_sync.dart';
import '../writer/writer_stores.dart' as stores_;
import '../writer/writer_stores.dart' show ForegroundStores;
import '../domain/coin_freezes.dart';
import '../domain/observed.dart';
import '../domain/ports/freeze_store_port.dart';
import '../domain/ports/funding_reservation_port.dart';
import '../domain/ports/input_reservation_port.dart';
import '../domain/ports/reserved_address_port.dart';
import '../domain/ports/wallet_catalog_port.dart';
import '../domain/ports/wallet_connection_port.dart';
import '../domain/public_wallet_descriptor.dart';
import '../writer/native_wallet_writer_repository.dart';
import '../domain/spend.dart';
import '../domain/sync_failure.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import '../domain/wallet_snapshot.dart';
import '../domain/wallet_values.dart';
import '../chain/electrum_chain.dart' show broadcastBitcoinTransaction;
import '../codec/bitcoin_transaction_decoder.dart'
    show DecodedBitcoinTransaction, decodeBitcoinTransaction;

part 'sync_internal.dart';
part 'wallet.dart';
part 'sync_support.dart';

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
        await Future.wait([_revisionStates.close(), _changes.close()]);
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
        await Future.wait([_revisionStates.close(), _changes.close()]);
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
