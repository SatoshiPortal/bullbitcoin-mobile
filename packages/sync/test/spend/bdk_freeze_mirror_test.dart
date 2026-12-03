import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:sqlite3/sqlite3.dart';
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

final class _Unreadable implements WalletCatalogPort {
  @override
  Future<Result<PublicWalletDescriptor, SyncFailure>> find(
    WalletKey key,
  ) async => const Err(SyncStorageFailure());

  @override
  Future<Result<List<PublicWalletDescriptor>, SyncFailure>> list() async =>
      const Err(SyncStorageFailure());
}

void main() {
  late Directory dir;
  late BitcoinWalletDescriptor descriptor;
  late ForegroundStores stores;

  T ok<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => fail('Unexpected ${failure.logCode}'),
  };
  String storePath(WalletKey key) => nativeWalletStoragePath(dir.path, key);
  BdkWalletStoreDatasource openStore(WalletKey key) =>
      BdkWalletStoreDatasource.load(storePath(key), descriptor);
  void withStore(void Function(BdkWalletStoreDatasource store) body) {
    final store = openStore(descriptor.key);
    try {
      body(store);
    } finally {
      store.close();
    }
  }

  List<Outpoint> unspent() {
    late List<Outpoint> points;
    withStore((store) {
      points = [
        for (final output in store.wallet.listUnspent())
          (txId: output.outpoint.txid.toString(), vout: output.outpoint.vout),
      ]..sort((a, b) => a.txId.compareTo(b.txId));
    });
    return points;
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

  void fundCurrentStore() {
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

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('bdk-freeze-mirror-');
    descriptor = regtestDescriptor();
    stores = openForeground(
      documentsDirectory: dir.path,
      catalog: SingleWalletCatalog(descriptor),
      reservedAddresses: NoReservedAddresses(),
      freezes: MemoryFreezeStore(),
      inputReservations: _NoReservations(),
      connections: FixtureConnections(const []),
    );
    ok(await stores.writer.create(descriptor.key, expectedGeneration: 0));
    fundCurrentStore();
  });

  tearDown(() async {
    await stores.close();
    dir.deleteSync(recursive: true);
  });

  test('locks the held coin in the store and releases it', () async {
    final target = unspent().first;
    final mirror = BdkFreezeMirror(
      documentsDirectory: dir.path,
      catalog: SingleWalletCatalog(descriptor),
    );

    expect(await mirror.apply({target}), isA<Ok>());
    expect(locked(target), isTrue);
    expect(claims(descriptor.key), {target});

    expect(await mirror.release({target}), isA<Ok>());
    expect(locked(target), isFalse);
    expect(claims(descriptor.key), isEmpty);
  });

  test('a listed wallet without a store is skipped, never opened', () async {
    final absent = regtestDescriptor(suffix: '-absent');
    final mirror = BdkFreezeMirror(
      documentsDirectory: dir.path,
      catalog: _Listed([absent]),
    );

    expect(await mirror.apply({(txId: '00' * 32, vout: 0)}), isA<Ok>());
    expect(File(storePath(absent.key)).existsSync(), isFalse);
    expect(
      Directory(dir.path)
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.contains(absent.key.id)),
      isEmpty,
    );
  });

  test('a Liquid wallet is never opened as a Bitcoin store', () async {
    // Freezes are a Bitcoin selection fact; a Liquid wallet keeps its own
    // behaviour and must not gain a native lock file from the mirror.
    final liquid = LiquidWalletDescriptor(
      key: WalletKey(id: 'liquid', network: LiquidNetwork.testnet),
      scriptType: ScriptType.bip84,
      origin: 'ct-fixture',
      combinedCtDescriptor: 'ct(wpkh([73c5da0a/84h/1h/0h]fixture/0/*))',
    );
    final mirror = BdkFreezeMirror(
      documentsDirectory: dir.path,
      catalog: _Listed([liquid]),
    );

    expect(await mirror.apply({(txId: '00' * 32, vout: 0)}), isA<Ok>());
    expect(
      Directory(dir.path)
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.contains('liquid')),
      isEmpty,
    );
  });

  test('an unreadable catalog is a failure, never a success', () async {
    final mirror = BdkFreezeMirror(
      documentsDirectory: dir.path,
      catalog: _Unreadable(),
    );

    expect(await mirror.apply({(txId: '00' * 32, vout: 0)}), isA<Err>());
  });
}
