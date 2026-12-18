import 'dart:io';

import 'package:swaps/src/data/db/boltz_swaps_database.dart';
import 'package:swaps/src/data/db/drift_swap_row_store.dart';
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/domain/entities/swap.dart' show SwapType;
import 'package:swaps/src/util.dart' show SwapAmbiguousIdentityException;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, Network, NetworkPersistenceCode;
import 'package:test/test.dart';

void main() {
  late BoltzSwapsDatabase db;
  late DriftSwapRowStore rows;

  SwapModel chain(
    String id, {
    String? refundTxid,
    Network network = LiquidNetwork.mainnet,
    SwapType type = SwapType.liquidToBitcoin,
  }) => SwapModel.chain(
    id: id,
    type: type.name,
    status: refundTxid != null ? 'refunded' : 'refundable',
    network: network.persistenceCode,
    keyIndex: 0,
    creationTime: DateTime(2026, 7).millisecondsSinceEpoch,
    sendWalletId: 'w-liquid',
    paymentAddress: 'lq1lockup',
    paymentAmount: 100000,
    sendTxid: 'lockup-$id',
    refundTxid: refundTxid,
  );

  const Set<Network> liquid = {LiquidNetwork.mainnet};
  const Set<Network> both = {BitcoinNetwork.mainnet, LiquidNetwork.mainnet};

  setUp(() {
    db = BoltzSwapsDatabase(NativeDatabase.memory());
    rows = DriftSwapRowStore(db);
  });

  tearDown(() => db.close());

  for (final isClaim in [true, false]) {
    final side = isClaim ? 'claim' : 'refund';
    test('an independent writer cannot regress a settled $side', () async {
      final directory = await Directory.systemTemp.createTemp('swaps-rows-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/swaps.sqlite');
      final first = BoltzSwapsDatabase(NativeDatabase(file));
      final second = BoltzSwapsDatabase(NativeDatabase(file));
      addTearDown(first.close);
      addTearDown(second.close);
      final app = DriftSwapRowStore(first);
      final task = DriftSwapRowStore(second);
      const id = 'SAMEID000001';
      final initial = (chain(id) as ChainSwapModel).copyWith(
        claimFees: isClaim ? 1 : null,
        refundFees: isClaim ? null : 1,
        completionTime: 1,
      );
      await app.store(
        initial.copyWith(status: isClaim ? 'claimable' : 'refundable'),
      );
      await app.store(chain(id, network: BitcoinNetwork.mainnet));
      final stale = await app.fetch(LiquidNetwork.mainnet, id);
      if (stale == null) fail('The app did not load the initial row');
      final settled = initial.copyWith(
        status: isClaim ? 'completed' : 'refunded',
        receiveTxid: isClaim ? 'txid' : null,
        refundTxid: isClaim ? null : 'txid',
        claimFees: isClaim ? 500 : null,
        refundFees: isClaim ? null : 700,
        completionTime: 123,
      );
      await task.store(settled);
      await app.store(stale);

      expect(await task.fetch(LiquidNetwork.mainnet, id), settled);
      expect(
        await task.fetch(BitcoinNetwork.mainnet, id),
        chain(id, network: BitcoinNetwork.mainnet),
      );

      await app.store(settled.copyWith(receiveTxid: null, refundTxid: null));
      expect(await task.fetch(LiquidNetwork.mainnet, id), settled);

      expect(
        await app.reopenSettlement(
          LiquidNetwork.mainnet,
          id,
          isClaim: isClaim,
          verifiedTxid: 'stale-txid',
        ),
        isFalse,
      );
      expect(await task.fetch(LiquidNetwork.mainnet, id), settled);
      expect(
        await app.reopenSettlement(
          LiquidNetwork.mainnet,
          id,
          isClaim: isClaim,
          verifiedTxid: 'txid',
        ),
        isTrue,
      );
      expect(
        await task.fetch(LiquidNetwork.mainnet, id),
        settled.copyWith(
          status: isClaim ? 'claimable' : 'refundable',
          receiveTxid: null,
          refundTxid: null,
          claimFees: isClaim ? 0 : null,
        ),
      );
      expect(
        await task.fetch(BitcoinNetwork.mainnet, id),
        chain(id, network: BitcoinNetwork.mainnet),
      );
    });
  }

  test(
    'a chain completion without proof can reopen until a txid arrives',
    () async {
      const id = 'NOPROOF00001';
      final completed = (chain(id) as ChainSwapModel).copyWith(
        status: 'completed',
        claimFees: 800,
      );
      await rows.store(completed);
      expect(
        await rows.reopenSettlement(
          LiquidNetwork.mainnet,
          id,
          isClaim: true,
          verifiedTxid: null,
        ),
        isTrue,
      );
      expect(
        await rows.fetch(LiquidNetwork.mainnet, id),
        completed.copyWith(status: 'claimable'),
      );
      final claimed = completed.copyWith(receiveTxid: 'new-proof');
      await rows.store(claimed);
      expect(
        await rows.reopenSettlement(
          LiquidNetwork.mainnet,
          id,
          isClaim: true,
          verifiedTxid: null,
        ),
        isFalse,
      );
      expect(await rows.fetch(LiquidNetwork.mainnet, id), claimed);
    },
  );

  test('a damaged row is skipped; every other swap still loads', () async {
    await rows.store(chain('AAAAAAAAAAAA'));
    await rows.store(chain('BBBBBBBBBBBB'));
    await db.managers.swaps
        .filter((f) => f.id('BBBBBBBBBBBB'))
        .update((o) => o(sendWalletId: const Value(null)));

    final all = await rows.fetchAll(networks: liquid);

    expect(all.map((s) => s.id), ['AAAAAAAAAAAA']);
    expect(await rows.fetch(LiquidNetwork.mainnet, 'BBBBBBBBBBBB'), isNull);
  });

  test('a txid recorded on two rows is refused, never guessed', () async {
    await rows.store(chain('AAAAAAAAAAAA', refundTxid: 'shared'));
    await rows.store(chain('BBBBBBBBBBBB', refundTxid: 'shared'));

    await expectLater(
      rows.fetchByTxId(networks: liquid, txId: 'shared'),
      throwsA(isA<SwapAmbiguousIdentityException>()),
      reason: 'two rows match the txid; picking one would guess the swap',
    );
  });

  test('the same id on two networks is two independent swaps', () async {
    await rows.store(chain('SAMEID000001'));
    await rows.store(
      chain(
        'SAMEID000001',
        network: BitcoinNetwork.mainnet,
        type: SwapType.bitcoinToLiquid,
        refundTxid: 'btc-refund',
      ),
    );

    final onLiquid = await rows.fetch(LiquidNetwork.mainnet, 'SAMEID000001');
    final onBitcoin = await rows.fetch(BitcoinNetwork.mainnet, 'SAMEID000001');
    if (onLiquid is! ChainSwapModel || onBitcoin is! ChainSwapModel) {
      fail('Both stored rows must be chain swaps');
    }
    expect(onLiquid.refundTxid, isNull);
    expect(onBitcoin.refundTxid, 'btc-refund');
    expect(onLiquid.network, LiquidNetwork.mainnet.persistenceCode);
    expect(onBitcoin.network, BitcoinNetwork.mainnet.persistenceCode);

    expect(await rows.fetchAll(networks: liquid), hasLength(1));
    expect(
      await rows.fetchAll(networks: {BitcoinNetwork.mainnet}),
      hasLength(1),
    );
    expect(await rows.fetchAll(networks: both), hasLength(2));

    await rows.trash(LiquidNetwork.mainnet, 'SAMEID000001');
    expect(await rows.fetch(LiquidNetwork.mainnet, 'SAMEID000001'), isNull);
    expect(await rows.fetch(BitcoinNetwork.mainnet, 'SAMEID000001'), isNotNull);
  });

  test('import commits rows and marker atomically and only once', () async {
    await db.runDataMigration('test-import', () async {
      await rows.insertIfAbsent(chain('AAAAAAAAAAAA'));
    });

    expect(await db.dataMigrationDone('test-import'), isTrue);
    expect(await rows.fetch(LiquidNetwork.mainnet, 'AAAAAAAAAAAA'), isNotNull);

    var reran = false;
    await db.runDataMigration('test-import', () async {
      reran = true;
    });
    expect(reran, isFalse);
  });

  test(
    'a retried import never clobbers a row the engine already wrote',
    () async {
      // Engine recorded a refund between two import attempts.
      await rows.store(chain('BBBBBBBBBBBB', refundTxid: 'refund-done'));

      await db.runDataMigration('retry-import', () async {
        // Legacy source still holds the stale pre-refund row.
        await rows.insertIfAbsent(chain('BBBBBBBBBBBB'));
      });

      final kept = await rows.fetch(LiquidNetwork.mainnet, 'BBBBBBBBBBBB');
      expect((kept! as ChainSwapModel).refundTxid, 'refund-done');
      expect(kept.status, 'refunded');
    },
  );

  test('a failing import rolls back completely — no rows, no marker', () async {
    await expectLater(
      db.runDataMigration('broken-import', () async {
        await rows.insertIfAbsent(chain('CCCCCCCCCCCC'));
        throw StateError('row 2 was malformed');
      }),
      throwsStateError,
    );

    expect(await db.dataMigrationDone('broken-import'), isFalse);
    expect(await rows.fetch(LiquidNetwork.mainnet, 'CCCCCCCCCCCC'), isNull);
  });
}
