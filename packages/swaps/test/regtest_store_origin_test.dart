import 'dart:async';

import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;

import 'support/real_swap_backends.dart';

import 'package:drift/native.dart';
import 'package:primitives/primitives.dart'
    show
        BitcoinNetwork,
        Err,
        LiquidNetwork,
        NetworkEnv,
        NetworkPersistenceCode,
        Ok;
import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'one store keeps a mainnet and a regtest swap with the same id apart',
    () async {
      final db = BoltzSwapsDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final storage = SwapStorage(
        rows: DriftSwapRowStore(db),
        secrets: ReproKeychainBackend().capability,
      );
      final production = SwapStoreImpl(
        storage: storage,
        environment: NetworkEnv.mainnet,
      );
      final regtest = SwapStoreImpl(
        storage: storage,
        environment: NetworkEnv.regtest,
      );
      SwapModel row(String network) => SwapModel.lnReceive(
        id: 'public-id001',
        type: SwapType.lightningToBitcoin.name,
        status: SwapStatus.pending.name,
        network: network,
        keyIndex: 1,
        creationTime: 0,
        receiveWalletId: 'public-wallet',
        invoice: 'public-placeholder',
        receiveTxid: 'public-tx',
      );
      await storage.store(row(BitcoinNetwork.mainnet.persistenceCode));
      await storage.store(row(BitcoinNetwork.regtest.persistenceCode));

      expect(
        (await production.get(
          'public-id001',
        ) as Ok<Swap, SwapsFailure>).value.network,
        BitcoinNetwork.mainnet,
      );
      expect(
        (await regtest.get(
          'public-id001',
        ) as Ok<Swap, SwapsFailure>).value.network,
        BitcoinNetwork.regtest,
      );
      expect(
        (await regtest.watch('public-id001').first).network,
        BitcoinNetwork.regtest,
      );
      expect(
        (await regtest.all() as Ok<List<Swap>, SwapsFailure>)
            .value
            .single
            .network,
        BitcoinNetwork.regtest,
      );
      expect(
        (await regtest.ongoing() as Ok<List<Swap>, SwapsFailure>)
            .value
            .single
            .network,
        BitcoinNetwork.regtest,
      );
      expect(
        (await regtest.byTxId(
          'public-tx',
        ) as Ok<Swap?, SwapsFailure>).value?.network,
        BitcoinNetwork.regtest,
      );

      // Deleting the regtest row never touches the mainnet row sharing its id.
      await storage.trash(BitcoinNetwork.regtest, 'public-id001');
      expect(
        await storage.fetch(BitcoinNetwork.regtest, 'public-id001'),
        isNull,
      );
      expect(
        await storage.fetch(BitcoinNetwork.mainnet, 'public-id001'),
        isNotNull,
      );
    },
  );

  test('a by-id read with the same id on both chains fails closed', () async {
    final db = BoltzSwapsDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final storage = SwapStorage(
      rows: DriftSwapRowStore(db),
      secrets: ReproKeychainBackend().capability,
    );
    final store = SwapStoreImpl(
      storage: storage,
      environment: NetworkEnv.mainnet,
    );
    SwapModel row(String network, SwapType type) => SwapModel.lnReceive(
      id: 'samechain001',
      type: type.name,
      status: SwapStatus.pending.name,
      network: network,
      keyIndex: 1,
      creationTime: 0,
      receiveWalletId: 'public-wallet',
      invoice: 'public-placeholder',
    );
    await storage.store(
      row(BitcoinNetwork.mainnet.persistenceCode, SwapType.lightningToBitcoin),
    );
    await storage.store(
      row(LiquidNetwork.mainnet.persistenceCode, SwapType.lightningToLiquid),
    );

    expect(
      await store.get('samechain001'),
      isA<Err<Swap, SwapsFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<SwapsStorageFailure>(),
      ),
    );
    await expectLater(
      store.watch('samechain001'),
      emitsError(isA<Exception>()),
    );
  });

  test(
    'a delayed network write stays isolated through a three-network switch',
    () async {
      final db = BoltzSwapsDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final storage = SwapStorage(
        rows: DriftSwapRowStore(db),
        secrets: ReproKeychainBackend().capability,
      );
      SwapModel row(String network, SwapStatus status) => SwapModel.lnReceive(
        id: 'delayed00001',
        type: SwapType.lightningToBitcoin.name,
        status: status.name,
        network: network,
        keyIndex: 1,
        creationTime: 0,
        receiveWalletId: 'wallet-$network',
        invoice: 'invoice-$network',
      );
      await storage.store(
        row(BitcoinNetwork.testnet.persistenceCode, SwapStatus.pending),
      );

      final mainnetStarted = Completer<void>();
      final releaseMainnet = Completer<void>();
      final delayed = storage.mutate(
        BitcoinNetwork.mainnet,
        'delayed00001',
        () async {
          await storage.store(
            row(BitcoinNetwork.mainnet.persistenceCode, SwapStatus.pending),
          );
          mainnetStarted.complete();
          await releaseMainnet.future;
          final current = await storage.fetch(
            BitcoinNetwork.mainnet,
            'delayed00001',
          );
          if (current == null) throw StateError('mainnet row disappeared');
          await storage.store(
            current.copyWith(status: SwapStatus.completed.name),
          );
        },
      );
      await mainnetStarted.future;
      await storage.store(
        row(BitcoinNetwork.regtest.persistenceCode, SwapStatus.refundable),
      );
      final testnetBefore = await storage.fetch(
        BitcoinNetwork.testnet,
        'delayed00001',
      );
      releaseMainnet.complete();
      await delayed;

      final mainnet = await storage.fetch(
        BitcoinNetwork.mainnet,
        'delayed00001',
      );
      final regtest = await storage.fetch(
        BitcoinNetwork.regtest,
        'delayed00001',
      );
      final testnetAfter = await storage.fetch(
        BitcoinNetwork.testnet,
        'delayed00001',
      );
      expect(
        mainnet,
        row(BitcoinNetwork.mainnet.persistenceCode, SwapStatus.completed),
      );
      expect(
        regtest,
        row(BitcoinNetwork.regtest.persistenceCode, SwapStatus.refundable),
      );
      expect(testnetAfter, testnetBefore);
      expect(
        testnetAfter,
        row(BitcoinNetwork.testnet.persistenceCode, SwapStatus.pending),
      );
    },
  );

  test(
    'a stored row with an unknown network code is refused, not guessed',
    () async {
      final row = SwapModel.lnReceive(
        id: 'public-id002',
        type: SwapType.lightningToBitcoin.name,
        status: SwapStatus.pending.name,
        network: BitcoinNetwork.mainnet.persistenceCode,
        keyIndex: 1,
        creationTime: 0,
        receiveWalletId: 'public-wallet',
        invoice: 'public-placeholder',
      );
      expect(row.toEntity().network, BitcoinNetwork.mainnet);
      expect(
        () => row.copyWith(network: 'regtest').toEntity(),
        throwsFormatException,
      );
    },
  );
}
