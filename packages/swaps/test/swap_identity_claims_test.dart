import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, Network, NetworkPersistenceCode;
import 'package:swaps/src/util.dart' show SwapAmbiguousIdentityException;
import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

/// A stored row claims an identity or a transaction, whether or not it still
/// maps to a complete model. Counting only converted models lets a damaged row
/// hide behind another row: two claims then look like one, and a by-id read
/// silently answers with the chain it happened to reach.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const id = 'claimshared1';
  const bitcoin = BitcoinNetwork.mainnet;
  const liquid = LiquidNetwork.mainnet;
  final networks = <Network>{bitcoin, liquid};

  late BoltzSwapsDatabase db;
  late DriftSwapRowStore rows;
  late SwapStorage storage;

  setUp(() {
    db = BoltzSwapsDatabase(NativeDatabase.memory());
    rows = DriftSwapRowStore(db);
    storage = SwapStorage(
      rows: rows,
      secrets: ReproKeychainBackend().capability,
    );
  });

  tearDown(() => db.close());

  SwapModel receive(Network network, {String swapId = id}) =>
      SwapModel.lnReceive(
        id: swapId,
        type: SwapType.lightningToBitcoin.name,
        status: 'pending',
        network: network.persistenceCode,
        keyIndex: 0,
        creationTime: 0,
        receiveWalletId: 'public-wallet',
        invoice: 'public-invoice',
      );

  SwapModel send(String swapId, Network network, {required String txid}) =>
      SwapModel.lnSend(
        id: swapId,
        type: SwapType.liquidToLightning.name,
        status: 'pending',
        network: network.persistenceCode,
        keyIndex: 0,
        creationTime: 0,
        sendWalletId: 'public-wallet',
        paymentAddress: 'public-address',
        paymentAmount: 100000,
        invoice: 'public-invoice',
        sendTxid: txid,
      );

  /// A row a swap type cannot be rebuilt from: its invoice is gone.
  Future<void> damageInvoice(Network network, String swapId) async {
    await db.managers.swaps
        .filter((f) => f.network(network.persistenceCode) & f.id(swapId))
        .update((o) => o(invoice: const Value(null)));
  }

  group('fetchUnique counts raw claims', () {
    test(
      'one complete row and one incomplete row are still two claims',
      () async {
        await storage.store(receive(bitcoin));
        await storage.store(receive(liquid));
        await damageInvoice(liquid, id);

        expect(
          await rows.fetch(liquid, id),
          isNull,
          reason: 'the incomplete row no longer converts to a model',
        );

        await expectLater(
          storage.fetchUnique(networks, id),
          throwsA(isA<SwapAmbiguousIdentityException>()),
          reason: 'a damaged row still claims the id; it must not be ignored',
        );
      },
    );

    test(
      'an incomplete row alone is absent, never another chain\'s row',
      () async {
        await storage.store(receive(bitcoin));
        await damageInvoice(bitcoin, id);

        expect(await storage.fetchUnique(networks, id), isNull);
      },
    );

    test('one complete row is resolved from its own chain', () async {
      await storage.store(receive(bitcoin));

      final found = await storage.fetchUnique(networks, id);

      expect(found?.network, bitcoin.persistenceCode);
    });
  });

  group('fetchByTxId refuses duplicate raw matches', () {
    test('a second incomplete row matching the txid is an ambiguity', () async {
      await rows.store(send('txidsend0001', bitcoin, txid: 'shared-tx'));
      await rows.store(send('txidsend0002', liquid, txid: 'shared-tx'));
      await damageInvoice(liquid, 'txidsend0002');

      expect(await rows.fetch(liquid, 'txidsend0002'), isNull);

      await expectLater(
        rows.fetchByTxId(networks: networks, txId: 'shared-tx'),
        throwsA(isA<SwapAmbiguousIdentityException>()),
      );
    });

    test('a single matching row is returned', () async {
      await rows.store(send('txidsend0001', bitcoin, txid: 'single-tx'));

      final found = await rows.fetchByTxId(
        networks: networks,
        txId: 'single-tx',
      );

      expect(found?.id, 'txidsend0001');
    });

    test('a single incomplete matching row is absent, not ambiguous', () async {
      await rows.store(send('txidsend0001', bitcoin, txid: 'single-tx'));
      await damageInvoice(bitcoin, 'txidsend0001');

      expect(
        await rows.fetchByTxId(networks: networks, txId: 'single-tx'),
        isNull,
      );
    });
  });
}
