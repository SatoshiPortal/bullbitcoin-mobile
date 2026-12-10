import 'dart:async';
import 'dart:typed_data';

import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:rust_bindings/lwk.dart' as lwk;
import 'package:primitives/primitives.dart';

import '../data/freeze_authority.dart';
import '../data/snapshot_loader.dart';
import '../data/snapshot_store.dart';
import '../data/write/spend/spend_writer.dart' show WalletSpender;
import '../data/read/wallet_snapshot_mapper.dart';
import '../domain/coin_freezes.dart';
import '../domain/ports/freeze_store_port.dart';
import '../domain/ports/wallet_revision_reader_port.dart';
import '../domain/sync_failure.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import '../domain/wallet_snapshot.dart';
import '../domain/wallet_values.dart';
import '../public/sync.dart';

/// Builds a [WalletRevision] for tests.
WalletRevision testRevision({
  required WalletKey key,
  int generation = 0,
  int revision = 0,
}) => WalletRevision.internal(
  key: key,
  generation: generation,
  revision: revision,
);

/// Builds a [WalletLifecycleToken] for tests.
WalletLifecycleToken testLifecycle({
  required WalletKey key,
  int generation = 0,
}) => WalletRevision.internal(
  key: key,
  generation: generation,
  revision: 0,
).lifecycle;

/// Native balance facts without an admitted freeze policy.
WalletSnapshot testBalanceSnapshot(Balances balances) => WalletSnapshot(
  balances: balances,
  history: ChainTransactionList(const []),
  addresses: AddressBook(
    receiveIndex: -1,
    changeIndex: null,
    receive: const [],
    change: const [],
  ),
  utxos: const [],
  coins: null,
  ownership: null,
);

/// A wallet that publishes the given values at revision 0. Set [load] to false
/// to exercise the first load. [frozen] seeds its [MemoryFreezeStore].
/// Supply [freezeStore] to replace that store, including its [freezeFailure].
/// [frameFailure] can refuse a source read even after the wallet was loaded.
Future<Wallet> testWallet({
  required WalletKey key,
  WalletRevision? revision,
  Balances? balances,
  List<Coin> coins = const [],
  Set<Outpoint> frozen = const {},
  List<ChainTransaction> transactions = const [],
  AddressBook? addresses,
  List<Uint8List> ownedScripts = const [],
  List<Outpoint> ownedOutpoints = const [],
  bool stale = false,
  bool load = true,
  WalletSpender? spender,
  Future<void> Function()? beforeFirstFrame,
  SyncFailure? Function()? frameFailure,
  SyncFailure? freezeFailure,
  FreezeStorePort? freezeStore,
}) {
  if (revision != null && revision.key != key) {
    throw ArgumentError.value(
      revision,
      'revision',
      'Revision key does not match wallet key',
    );
  }
  final resolvedRevision = revision ?? testRevision(key: key);
  return _wallet(
    key,
    revision: resolvedRevision,
    frozen: frozen,
    load: load,
    spender: spender,
    frameFailure: frameFailure,
    freezeFailure: freezeFailure,
    freezeStore: freezeStore,
    (_) async {
      if (beforeFirstFrame != null) await beforeFirstFrame();
      return MappedWalletSnapshot(
        WalletSnapshotData(
          revision: resolvedRevision,
          balances:
              balances ??
              Balances(
                confirmedSat: BigInt.zero,
                immatureSat: BigInt.zero,
                trustedPendingSat: BigInt.zero,
                untrustedPendingSat: BigInt.zero,
                spendableSat: BigInt.zero,
                totalSat: BigInt.zero,
              ),
          coins: CoinList(coins),
          transactions: ChainTransactionList(transactions),
          addresses:
              addresses ??
              AddressBook(
                receiveIndex: -1,
                changeIndex: -1,
                receive: const [],
                change: const [],
              ),
          ownership: OwnershipIndex(
            revision: resolvedRevision,
            scripts: ownedScripts,
            outpoints: ownedOutpoints,
          ),
        ),
        stale: stale,
      );
    },
  );
}

/// A loaded wallet mapped from a `bdk.Wallet` or `lwk.Wallet` the test built,
/// with the production mapper. The test keeps ownership of [native].
Future<Wallet> testWalletFromNative(Object native, {required WalletKey key}) {
  final revision = testRevision(key: key);
  return _wallet(
    key,
    (_) async {
      final data = switch (native) {
        final bdk.Wallet wallet => bitcoinSnapshotData(wallet, revision),
        final lwk.Wallet wallet => await liquidSnapshotData(wallet, revision),
        _ => throw ArgumentError('Not a native wallet: ${native.runtimeType}'),
      };
      return MappedWalletSnapshot(data, stale: false);
    },
    revision: revision,
    derive: native,
  );
}

Future<Wallet> _wallet(
  WalletKey key,
  Future<MappedWalletSnapshot> Function(WalletKey) snapshot, {
  WalletRevision? revision,
  Object? derive,
  Set<Outpoint> frozen = const {},
  bool load = true,
  WalletSpender? spender,
  SyncFailure? Function()? frameFailure,
  SyncFailure? freezeFailure,
  FreezeStorePort? freezeStore,
}) async {
  final resolvedRevision = revision ?? testRevision(key: key);
  final store = SnapshotStore(
    revisions: _Revisions(resolvedRevision),
    changes: const Stream.empty(),
    source: _Source(snapshot, derive, frameFailure),
    freezes: FreezeAuthority(
      freezeStore ??
          (MemoryFreezeStore(
            frozen.map((o) => FrozenOutpoint(o, origin: key.id)),
          )..failure = freezeFailure),
    ),
  );
  // Test-support library (`package:sync/testing.dart`), imported from test/ only.
  // ignore: invalid_use_of_visible_for_testing_member
  final wallet = walletOver(store, resolvedRevision, spender: spender);
  if (!load) return wallet;
  switch (await wallet.load()) {
    case Ok():
      return wallet;
    case Err(:final failure):
      throw StateError('Test wallet failed to load: ${failure.logCode}');
  }
}

final class _Revisions implements WalletRevisionReaderPort {
  final WalletRevisionState _state;

  _Revisions(WalletRevision stamp)
    : _state = WalletRevisionState(
        stamp: stamp,
        lifecycle: WalletLifecycle.active,
        initializedSchema: 1,
      );

  @override
  Future<Result<WalletRevisionState, SyncFailure>> read(WalletKey key) async =>
      Ok(_state);

  @override
  Stream<WalletRevisionState> watch(WalletKey key) => const Stream.empty();
}

final class _Source implements SnapshotSource {
  final Future<MappedWalletSnapshot> Function(WalletKey) _snapshot;
  final Object? _native;
  final SyncFailure? Function()? _failure;

  _Source(this._snapshot, this._native, this._failure);

  @override
  Future<Result<LoadedSnapshot, SyncFailure>> load(
    WalletKey key,
    MappedWalletSnapshot? current,
  ) async {
    if (_failure?.call() case final failure?) return Err(failure);
    return Ok((snapshot: current ?? await _snapshot(key), admitted: true));
  }

  @override
  Future<Result<DerivedAddress, SyncFailure>> derive(
    WalletKey key,
    Keychain keychain,
    int index,
  ) async => switch (_native) {
    final bdk.Wallet wallet => Ok(bitcoinAddress(wallet, keychain, index)),
    final lwk.Wallet wallet => Ok(await liquidAddress(wallet, index)),
    _ => const Err(SyncNotFoundFailure()),
  };
}

/// An in-memory [FreezeStorePort]. For tests only.
///
/// [failure], while set, fails every operation, as an unreadable store does.
final class MemoryFreezeStore implements FreezeStorePort {
  final _rows = <FrozenOutpoint>{};
  SyncFailure? failure;

  MemoryFreezeStore([Iterable<FrozenOutpoint> rows = const []]) {
    _rows.addAll(rows);
  }

  /// What the store holds, for assertions.
  Set<FrozenOutpoint> get rows => Set.unmodifiable(_rows);

  @override
  Future<Result<List<FrozenOutpoint>, SyncFailure>> readAll() async =>
      _answer(() => _rows.toList());

  @override
  Future<Result<void, SyncFailure>> freeze(List<FrozenOutpoint> rows) =>
      _answer(() => _rows.addAll(rows));

  @override
  Future<Result<void, SyncFailure>> unfreeze(List<Outpoint> outpoints) =>
      _answer(
        () => _rows.removeWhere((row) => outpoints.contains(row.outpoint)),
      );

  Future<Result<T, SyncFailure>> _answer<T>(T Function() body) async {
    final failure = this.failure;
    return failure == null ? Ok(body()) : Err(failure);
  }
}
