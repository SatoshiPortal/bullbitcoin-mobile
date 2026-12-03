import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:sqlite3/sqlite3.dart';
import 'package:sync/src/data/write/bdk_freeze_locks.dart';
import 'package:sync/src/data/write/datasources/bdk_wallet_store_datasource.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;
import 'package:sync/write.dart';

import '../support/connections.dart';
import '../support/regtest_wallet.dart';

/// BIP173's regtest P2WPKH vector, outside the test wallet.
const _recipient = 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080';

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

void main() {
  late Directory dir;
  late BitcoinWalletDescriptor descriptor;
  late MemoryFreezeStore freezes;
  late ForegroundStores stores;

  T ok<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => fail('Unexpected ${failure.logCode}'),
  };

  String storePath() => nativeWalletStoragePath(dir.path, descriptor.key);

  BdkWalletStoreDatasource openStore() =>
      BdkWalletStoreDatasource.load(storePath(), descriptor);

  void withStore(void Function(BdkWalletStoreDatasource store) body) {
    final store = openStore();
    try {
      body(store);
    } finally {
      store.close();
    }
  }

  bdk.OutPoint native(Outpoint point) => bdk.OutPoint(
    txid: bdk.Txid.fromString(hex: point.txId),
    vout: point.vout,
  );

  Outpoint outpoint(bdk.OutPoint point) =>
      (txId: point.txid.toString(), vout: point.vout);

  List<Outpoint> unspent() {
    late List<Outpoint> points;
    withStore((store) {
      points = [
        for (final output in store.wallet.listUnspent())
          outpoint(output.outpoint),
      ]..sort((a, b) => a.txId.compareTo(b.txId));
    });
    return points;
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

  Set<Outpoint> claims() {
    final database = sqlite3.open(storePath());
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

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('bdk-freeze-locks-');
    descriptor = regtestDescriptor();
    freezes = MemoryFreezeStore();
    stores = openForeground(
      documentsDirectory: dir.path,
      catalog: SingleWalletCatalog(descriptor),
      reservedAddresses: NoReservedAddresses(),
      freezes: freezes,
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

  test('a freeze locks only the held outpoint and survives reopening', () {
    final coins = unspent();
    expect(coins, hasLength(2));
    final target = coins.first;
    withStore((store) {
      expect(
        BdkFreezeLocks.apply(store.wallet, storePath(), {
          target,
        }, persist: store.persist),
        {target},
      );
      expect(store.wallet.isOutpointLocked(outpoint: native(target)), isTrue);
    });
    expect(claims(), {target});
    withStore((store) {
      expect(store.wallet.isOutpointLocked(outpoint: native(target)), isTrue);
    });
  });

  test('applying the same freeze again writes nothing', () {
    final target = unspent().first;
    var writes = 0;
    withStore((store) {
      bool persist() {
        writes++;
        return store.persist();
      }

      BdkFreezeLocks.apply(store.wallet, storePath(), {
        target,
      }, persist: persist);
      BdkFreezeLocks.apply(store.wallet, storePath(), {
        target,
      }, persist: persist);
    });
    expect(writes, 1);
  });

  test('an outpoint the wallet does not hold is never claimed', () {
    final unknown = (txId: '00' * 32, vout: 0);
    withStore((store) {
      expect(
        BdkFreezeLocks.apply(store.wallet, storePath(), {
          unknown,
        }, persist: store.persist),
        isEmpty,
      );
      expect(store.wallet.isOutpointLocked(outpoint: native(unknown)), isFalse);
    });
    expect(claims(), isEmpty);
  });

  test('releasing a claim never unlocks another user of the store', () {
    final coins = unspent();
    final ours = coins.first;
    final foreign = coins.last;
    withStore((store) {
      BdkFreezeLocks.apply(store.wallet, storePath(), {
        ours,
      }, persist: store.persist);
      store.wallet.lockOutpoint(outpoint: native(foreign));
      expect(store.persist(), isTrue);
    });
    withStore((store) {
      BdkFreezeLocks.release(store.wallet, storePath(), {
        ours,
        foreign,
      }, persist: store.persist);
      expect(store.wallet.isOutpointLocked(outpoint: native(ours)), isFalse);
      expect(store.wallet.isOutpointLocked(outpoint: native(foreign)), isTrue);
    });
    expect(claims(), isEmpty);
  });

  test('a failed lock write keeps the claim for the next replay', () {
    final target = unspent().first;
    withStore((store) {
      expect(
        () => BdkFreezeLocks.apply(store.wallet, storePath(), {
          target,
        }, persist: () => false),
        throwsA(isA<FreezeLockUnconfirmed>()),
      );
    });
    expect(claims(), {target});
    withStore((store) {
      expect(store.wallet.isOutpointLocked(outpoint: native(target)), isFalse);
    });
    withStore((store) {
      expect(
        BdkFreezeLocks.apply(store.wallet, storePath(), {
          target,
        }, persist: store.persist),
        {target},
      );
      expect(store.wallet.isOutpointLocked(outpoint: native(target)), isTrue);
    });
  });

  test('a failed unlock keeps the claim and stays locked', () {
    final target = unspent().first;
    withStore((store) {
      BdkFreezeLocks.apply(store.wallet, storePath(), {
        target,
      }, persist: store.persist);
    });
    withStore((store) {
      expect(
        () => BdkFreezeLocks.release(store.wallet, storePath(), {
          target,
        }, persist: () => false),
        throwsA(isA<FreezeLockUnconfirmed>()),
      );
    });
    expect(claims(), {target});
    withStore((store) {
      expect(store.wallet.isOutpointLocked(outpoint: native(target)), isTrue);
      BdkFreezeLocks.release(store.wallet, storePath(), {
        target,
      }, persist: store.persist);
      expect(store.wallet.isOutpointLocked(outpoint: native(target)), isFalse);
    });
    expect(claims(), isEmpty);
  });

  test(
    'a recreated store takes the local freezes again before a spend',
    () async {
      final coins = unspent();
      final frozen = coins.first;
      final available = coins.last;
      ok(
        await freezes.freeze([
          FrozenOutpoint(frozen, origin: descriptor.key.id),
        ]),
      );
      BdkWalletStoreDatasource.delete(storePath());
      BdkWalletStoreDatasource.create(storePath(), descriptor);
      fundCurrentStore();
      expect(claims(), isEmpty);
      final sync = Sync.foreground(
        documentsDirectory: dir.path,
        catalog: SingleWalletCatalog(descriptor),
        reservedAddresses: NoReservedAddresses(),
        freezes: freezes,
        inputReservations: _NoReservations(),
        connections: FixtureConnections(const []),
      );
      try {
        final wallet = ok(await sync.wallet(descriptor.key));
        final spend = ok(
          await wallet.tx.build(
            BitcoinSpendRequest(
              recipients: [SpendRecipient(_recipient, amountSat: 10000)],
              fee: SpendFeeRate(500),
            ),
          ),
        );
        expect(spend.inputs, isNot(contains(frozen)));
        expect(spend.inputs, [available]);
      } finally {
        await sync.close();
      }
      withStore((store) {
        expect(store.wallet.isOutpointLocked(outpoint: native(frozen)), isTrue);
      });
      expect(claims(), {frozen});
    },
  );
}
