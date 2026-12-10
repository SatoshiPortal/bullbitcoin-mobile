import 'dart:async';
import 'dart:io';

import 'package:legacy_storage/coordination.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart' show WalletCatalogueStamp;

import '../data/datasources/revision_store_datasource.dart';
import '../data/native_store_paths.dart';
import '../data/secrets_wallet_catalog.dart';
import '../data/write/sync/electrum_sync.dart';
import '../data/write/writer_stores.dart' as stores_;
import '../data/write/writer_stores.dart' show ExistingStores, ForegroundStores;
import '../domain/ports/freeze_store_port.dart';
import '../domain/ports/funding_reservation_port.dart';
import '../domain/ports/input_reservation_port.dart';
import '../domain/ports/reserved_address_port.dart';
import '../domain/ports/wallet_catalog_port.dart';
import '../domain/ports/wallet_connection_port.dart';
import '../domain/public_wallet_descriptor.dart';
import '../domain/sync_completion.dart';
import '../domain/sync_failure.dart';
import '../domain/sync_reason.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import '../domain/wallet_values.dart';
import 'sync.dart'
    show
        Sync,
        SyncInternalAccess,
        Wallet,
        internalForegroundRevisionProof,
        internalOpenSync;

/// Opens the foreground native wallet runtime. Stores are created or
/// quarantined lazily before any sync pass or command runs.
///
/// [freezes] is the app's freeze store: sync reads and changes it, and
/// schedules a first read on mount. Coins read unavailable, never unfrozen,
/// while it cannot answer. [inputReservations] is mandatory: spends check
/// their inputs against both. Spends are broadcast through the servers
/// [connections] selects.
///
/// [fundingReservations] optionally enables atomic funding preparation. Its
/// reads are always combined with [inputReservations] for every spend. A
/// missing port refuses preparation; it never falls back to an unreserved
/// build. Both providers must read directly, without reentering sync.
///
/// When [electrum] is omitted, creates an [ElectrumSync] wired to
/// `sync.readRevision`.
Sync openSync({
  required WalletCatalogPort catalog,
  required ReservedAddressPort reserved,
  required InputReservationPort inputReservations,
  FundingReservationPort? fundingReservations,
  Future<Result<void, SyncFailure>> Function(WalletKey)? deleteCatalogEntry,
  ElectrumSync? electrum,
  required Future<String> Function() documentsDirectory,
  required FreezeStorePort freezes,
  required WalletConnectionPort connections,
  bool collectIncoming = false,
  Future<Result<void, SyncFailure>> Function(SyncCompletion)? onCompletion,
  void Function(WalletKey key)? onBroadcastAccepted,
  @visibleForTesting void Function(ForegroundStores)? onStoresOpened,
}) {
  late final Sync sync;
  final engine =
      electrum ??
      ElectrumSync(
        connections: connections,
        documentsDirectory: documentsDirectory,
        readRevision: (key) => sync.readRevision(key),
        collectIncoming: collectIncoming,
        onCompletion: onCompletion,
      );
  sync = internalOpenSync(
    catalog: catalog,
    reserved: reserved,
    inputReservations: inputReservations,
    fundingReservations: fundingReservations,
    deleteCatalogEntry: deleteCatalogEntry,
    electrum: engine,
    documentsDirectory: documentsDirectory,
    freezes: freezes,
    connections: connections,
    onBroadcastAccepted: onBroadcastAccepted,
    onStoresOpened: onStoresOpened,
  );
  return sync;
}

/// Background access: refresh existing wallets, nothing else. Throws
/// [RevisionStoreUnavailable] when the foreground has not created the
/// stores at the current version, or while quarantined metadata awaits
/// adoption. Never creates, migrates or adopts.
BackgroundSync openBackgroundSync({
  required String documentsDirectory,
  required WalletCatalogPort catalog,
  required WalletConnectionPort connections,
}) {
  if (File(recoveryMarkerPath(documentsDirectory)).existsSync()) {
    throw const RevisionStoreUnavailable();
  }
  final stores = stores_.openExisting(documentsDirectory);
  return BackgroundSync._(
    stores,
    catalog,
    ElectrumSync(
      connections: connections,
      documentsDirectory: () async => documentsDirectory,
      readRevision: stores.revisions.read,
    ),
  );
}

/// Opt-in proof of the first scoped slice, not an app composition path.
/// The tracked owner can also serve as the eventual locator disposer.
@visibleForTesting
({Sync sync, LifecycleHandle owner}) foregroundRevisionProof({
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
}) => internalForegroundRevisionProof(
  admission: admission,
  catalog: catalog,
  reserved: reserved,
  inputReservations: inputReservations,
  electrum: electrum,
  documentsDirectory: documentsDirectory,
  freezes: freezes,
  connections: connections,
  onStoresOpened: onStoresOpened,
  afterRevisionRead: afterRevisionRead,
  afterStoresClosed: afterStoresClosed,
);

/// Composition, provisioning, and diagnostic operations on [Sync].
extension SyncSetup on Sync {
  ElectrumSync get electrum => internalElectrum;

  Future<Result<void, SyncFailure>> initialize() => internalInitialize();

  Future<Result<void, SyncFailure>> resumeProvisioning() =>
      internalResumeProvisioning();

  /// Re-reads local revision metadata and requests snapshot hydration when active.
  /// Does not synchronize with the network or wait for snapshot publication.
  Future<Result<void, SyncFailure>> refreshLocalState(
    WalletKey key, {
    bool catalogChanged = false,
  }) => internalRefreshLocalState(key, catalogChanged: catalogChanged);

  /// Refreshes local state for the catalog's wallets without network synchronization.
  Future<Result<void, SyncFailure>> refreshAllLocalStates() =>
      internalRefreshAllLocalStates();

  Future<Result<void, SyncFailure>> repair(WalletKey key) =>
      internalRepair(key);

  Future<Result<WalletRevisionState, SyncFailure>> readRevision(
    WalletKey key,
  ) => internalReadRevision(key);

  /// Live [WalletRevisionState] events from this isolate, without replay.
  Stream<WalletRevisionState> get revisionStates => internalRevisionStates;

  /// Loads [wallet] at its latest committed revision under [catalogue], from
  /// local stores only. Opening is separate from loading: an observer can
  /// subscribe to the handle's values before the first snapshot is published.
  ///
  /// A handle opened earlier still goes through the admission of a fresh load:
  /// it never reads a key the last global pass recorded as unavailable.
  Future<Result<WalletRevision, SyncFailure>> loadWalletFromCatalogue(
    Wallet wallet,
    WalletCatalogueStamp catalogue,
  ) => internalLoadWalletFromCatalogue(wallet, catalogue);
}

/// Diagnostic formatting for [WalletRevision] in setup and logging contexts.
extension WalletRevisionDiagnostics on WalletRevision {
  String get diagnosticLabel => internalWalletRevisionLabel(this);
}

/// What background code may do: refresh an existing wallet, read the
/// revision this isolate last saw, and close. Nothing else: no wallet
/// handle, address, freeze, spend, creation, discovery or initial scan.
final class BackgroundSync {
  final ExistingStores _stores;
  final WalletCatalogPort _catalog;
  final ElectrumSync _engine;
  final _revisions = <WalletKey, WalletValue<WalletRevisionState>>{};
  late final StreamSubscription<WalletRevisionState> _changes;
  bool _closed = false;

  BackgroundSync._(this._stores, this._catalog, this._engine) {
    _changes = _stores.changes.listen(_seen);
  }

  /// Synchronizes an existing store in a worker, without discovery or an
  /// initial scan: those wait for the foreground. Never creates, adopts or
  /// repairs. Incoming payment ids are collected only with
  /// [collectIncoming], for the background job's payment notifications.
  @useResult
  Future<Result<SyncCompletion, SyncFailure>> refresh(
    WalletKey key, {
    bool collectIncoming = false,
  }) async {
    if (_closed) return const Err(SyncClosedFailure());
    final descriptor = await _catalog.find(key);
    if (descriptor case Err(:final failure)) return Err(failure);
    final result = await _engine.execute(
      (descriptor as Ok<PublicWalletDescriptor, SyncFailure>).value,
      headless: true,
      reason: SyncReason.background,
      discover: false,
      allowInitialScan: false,
      collectIncoming: collectIncoming,
    );
    // Whatever the outcome, the revision it left is republished.
    await _read(key);
    return result;
  }

  /// `revision(key).now`: the revision state this isolate last read for
  /// [key]. The first demand schedules a read; `now` never reads.
  BackgroundRevision revision(WalletKey key) {
    if (!_closed && !_revisions.containsKey(key)) {
      _revisions[key] = const WalletValue.notLoaded();
      unawaited(Future.microtask(() => _read(key)));
    }
    return BackgroundRevision._((this, key));
  }

  Future<void> _read(WalletKey key) async {
    if (_closed) return;
    // A read publishes on [ExistingStores.changes]; only a failure is
    // recorded here.
    if (await _stores.revisions.read(key) case Err(:final failure)) {
      if (!_closed) _revisions[key] = WalletValue.unavailable(failure);
    }
  }

  void _seen(WalletRevisionState state) {
    if (_closed) return;
    _revisions[state.stamp.key] = state.syncFailed
        ? WalletValue.stale(state, state.stamp)
        : WalletValue.ready(state, state.stamp);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _revisions.clear();
    await _changes.cancel();
    await _stores.close();
  }
}

/// `backgroundSync.revision(key)`: read-only, without IO.
extension type const BackgroundRevision._((BackgroundSync, WalletKey) _of) {
  /// The last state read in this isolate: `notLoaded` until a first read,
  /// `stale` after a failed sync, `closed` once the sync is closed.
  WalletValue<WalletRevisionState> get now {
    final (sync, key) = _of;
    if (sync._closed) return const WalletValue.closed();
    return sync._revisions[key] ?? const WalletValue.notLoaded();
  }
}
