import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:sqlite3/sqlite3.dart';
import 'package:sync/src/data/freeze_authority.dart';
import 'package:sync/src/data/write/bdk_freeze_locks.dart';
import 'package:sync/src/data/write/datasources/bdk_wallet_store_datasource.dart';
import 'package:sync/src/data/write/freeze_mirror.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;
import 'package:sync/write.dart';

import '../support/connections.dart';
import '../support/regtest_wallet.dart';

/// A transaction paying [amounts] to [scripts], from an unknown outpoint.
bdk.Transaction _funding(List<Uint8List> scripts, List<int> amounts) {
  final bytes = BytesBuilder()
    ..add([2, 0, 0, 0, 1])
    ..add(List.filled(32, 0x11))
    ..add([0, 0, 0, 0, 0, 0xff, 0xff, 0xff, 0xff, scripts.length]);
  for (var index = 0; index < scripts.length; index++) {
    final value = ByteData(8)..setUint64(0, amounts[index], Endian.little);
    bytes
      ..add(value.buffer.asUint8List())
      ..add([scripts[index].length])
      ..add(scripts[index]);
  }
  bytes.add([0, 0, 0, 0]);
  return bdk.Transaction(transactionBytes: bytes.toBytes());
}

final class _NoReservations implements InputReservationPort {
  @override
  Future<Result<List<InputReservation>, SyncFailure>> reservations() async =>
      const Ok([]);
}

final class _Listed implements WalletCatalogPort {
  final List<PublicWalletDescriptor> descriptors;

  _Listed(this.descriptors);

  @override
  Future<Result<PublicWalletDescriptor, SyncFailure>> find(
    WalletKey key,
  ) async {
    for (final entry in descriptors) {
      if (entry.key == key) return Ok(entry);
    }
    return const Err(SyncNotFoundFailure());
  }

  @override
  Future<Result<List<PublicWalletDescriptor>, SyncFailure>> list() async =>
      Ok(descriptors);
}

void main() {
  late Directory dir;
  late BitcoinWalletDescriptor wallet;
  late BitcoinWalletDescriptor broken;
  late ForegroundStores stores;

  T ok<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => fail('Unexpected ${failure.logCode}'),
  };
  SyncFailure err<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok() => fail('Expected a failure'),
    Err(:final failure) => failure,
  };
  String storePath(WalletKey key) => nativeWalletStoragePath(dir.path, key);
  BdkWalletStoreDatasource open(BitcoinWalletDescriptor descriptor) =>
      BdkWalletStoreDatasource.load(storePath(descriptor.key), descriptor);
  void withStore(void Function(BdkWalletStoreDatasource store) body) {
    final store = open(wallet);
    try {
      body(store);
    } finally {
      store.close();
    }
  }

  Outpoint firstUnspent() {
    late Outpoint point;
    withStore((store) {
      final points = [
        for (final output in store.wallet.listUnspent())
          (txId: output.outpoint.txid.toString(), vout: output.outpoint.vout),
      ]..sort((a, b) => a.txId.compareTo(b.txId));
      point = points.first;
    });
    return point;
  }

  bool locked(Outpoint point) {
    late bool value;
    withStore((store) {
      value = store.wallet.isOutpointLocked(
        outpoint: bdk.OutPoint(
          txid: bdk.Txid.fromString(hex: point.txId),
          vout: point.vout,
        ),
      );
    });
    return value;
  }

  Set<Outpoint> claims(WalletKey key) {
    final database = sqlite3.open(storePath(key));
    try {
      final exists = database.select(
        "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = ?",
        [BdkFreezeLocks.claimsTable],
      );
      if (exists.isEmpty) return const {};
      return {
        for (final row in database.select(
          'SELECT txid, vout FROM ${BdkFreezeLocks.claimsTable}',
        ))
          (txId: row['txid'] as String, vout: row['vout'] as int),
      };
    } finally {
      database.close();
    }
  }

  void fund() {
    withStore((store) {
      final scripts = [
        for (var index = 0; index < 2; index++)
          store.wallet
              .peekAddress(keychain: bdk.KeychainKind.external_, index: index)
              .address
              .scriptPubkey()
              .toBytes(),
      ];
      store.wallet.applyUnconfirmedTxs(
        unconfirmedTxs: [
          bdk.UnconfirmedTx(
            tx: _funding(scripts, [1000000, 400000]),
            lastSeen: 1,
          ),
        ],
      );
      store.persist();
    });
  }

  FreezeAuthority authority(
    MemoryFreezeStore freezes,
    List<PublicWalletDescriptor> descriptors,
  ) {
    final value = FreezeAuthority(
      freezes,
      mirror: BdkFreezeMirror(
        documentsDirectory: dir.path,
        catalog: _Listed(descriptors),
      ),
    );
    addTearDown(value.close);
    return value;
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('freeze-authority-bdk-');
    wallet = regtestDescriptor();
    broken = regtestDescriptor(suffix: '-broken');
    stores = openForeground(
      documentsDirectory: dir.path,
      catalog: _Listed([wallet, broken]),
      reservedAddresses: NoReservedAddresses(),
      freezes: MemoryFreezeStore(),
      inputReservations: _NoReservations(),
      connections: FixtureConnections(const []),
    );
    ok(await stores.writer.create(wallet.key, expectedGeneration: 0));
    ok(await stores.writer.create(broken.key, expectedGeneration: 0));
    fund();
  });

  tearDown(() async {
    await stores.close();
    dir.deleteSync(recursive: true);
  });

  test('a labels delete that fails re-locks the real wallet', () async {
    final freezes = MemoryFreezeStore()
      ..unfreezeFailure = const SyncStorageFailure();
    final policy = authority(freezes, [wallet]);
    final point = firstUnspent();

    ok(await policy.freeze([FrozenOutpoint(point, origin: wallet.key.id)]));
    expect(locked(point), isTrue);
    expect(claims(wallet.key), {point});

    expect(err(await policy.unfreeze([point])), isA<SyncStorageFailure>());

    // The release had already completed on this wallet; the replay locks it
    // again before the failure is reported.
    expect(locked(point), isTrue);
    expect(claims(wallet.key), {point});
    expect(freezes.rows.map((row) => row.outpoint), contains(point));
    expect(ok(await policy.forbiddenInputs()), contains(point));
  });

  test('a release that stops at a second wallet is reconciled', () async {
    final freezes = MemoryFreezeStore();
    final policy = authority(freezes, [wallet, broken]);
    final point = firstUnspent();

    ok(await policy.freeze([FrozenOutpoint(point, origin: wallet.key.id)]));
    expect(locked(point), isTrue);

    // The second store stops opening between the freeze and the unfreeze.
    File(storePath(broken.key)).writeAsBytesSync(List.filled(64, 0x2a));

    expect(err(await policy.unfreeze([point])), isA<SyncStorageFailure>());

    // The first wallet was released before the second failed; the replay put
    // its lock and its claim back, so no store keeps a partial unfreeze.
    expect(locked(point), isTrue);
    expect(claims(wallet.key), {point});
    expect(freezes.rows.map((row) => row.outpoint), contains(point));
    expect(ok(await policy.forbiddenInputs()), contains(point));
  });
}
