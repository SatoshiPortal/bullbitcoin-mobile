import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, Err, Network, NetworkEnv, NetworkPersistenceCode, Ok, Result;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:swaps/src/data/boltz_swap_repository.dart';
import 'package:swaps/src/data/models/swap_master_key_model.dart';
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/data/models/swap_tx_outspend_model.dart';
import 'package:swaps/src/data/swap_storage.dart';
import 'package:swaps/src/domain/boltz_swaps.dart';
import 'package:swaps/src/domain/entities/derived_swap_master_key.dart';
import 'package:swaps/src/domain/entities/swap.dart' as swap_entity;
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/domain/entities/swap_tx_outspend.dart' as outspend;
import 'package:swaps/src/util.dart';
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

class _MockBoltzDatasource extends Mock implements BoltzDatasource {}

class _MockRowStore extends Mock implements SwapRowStore {}

class _PassthroughElectrum implements ElectrumRunner {
  static const connection = ElectrumConnection(
    url: 'ssl://working.electrum:50002',
    validateDomain: true,
    timeout: 10,
  );

  @override
  Future<T> run<T>({
    required bool isLiquid,
    required NetworkEnv environment,
    required Future<T> Function(ElectrumConnection connection) operation,
    bool Function(Object error)? isTransient,
  }) => operation(connection);

  @override
  Future<bool> usesCustomServers({
    required bool isLiquid,
    required NetworkEnv environment,
  }) async => false;
}

class _NoChain implements LockupChain {
  @override
  Future<String?> txidOf({
    required String signedTx,
    required bool isLiquid,
  }) async => null;

  @override
  Future<bool> isKnown({
    required String txid,
    required String signedTx,
    required bool isLiquid,
    required NetworkEnv environment,
  }) async => false;

  @override
  Future<LockupBroadcast> broadcast({
    required String signedTx,
    required bool isLiquid,
    required NetworkEnv environment,
    void Function()? requireAdmission,
  }) async => const LockupOutcomeUnknown();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(BitcoinNetwork.mainnet);
    registerFallbackValue(<Network>{});
    registerFallbackValue(swap_entity.SwapType.bitcoinToLiquid);
    registerFallbackValue(NetworkEnv.mainnet);
    registerFallbackValue(_PassthroughElectrum.connection);
    registerFallbackValue(outspend.SwapDirection.bitcoinToLiquid);
    registerFallbackValue(
      const SwapModel.chain(
        id: 'fallback-swap1',
        type: 'bitcoinToLiquid',
        status: 'pending',
        network: 'bitcoin_mainnet',
        keyIndex: 0,
        creationTime: 0,
        sendWalletId: 'w-btc',
        receiveWalletId: 'w-liquid',
        paymentAddress: 'bc1q',
        paymentAmount: 100000,
      ),
    );
  });

  const masterKey = DerivedSwapMasterKey(
    walletFingerprint: 'f00dbabe',
    xprv: 'xprv',
    xpub: 'xpub',
    mnemonic: 'ab cd',
    fingerprint: 'cafe0001',
    environment: NetworkEnv.mainnet,
  );
  const liquidWallet = SwapWalletInfo(
    id: 'w-liquid',
    isLiquid: true,
    isDefault: true,
  );
  const btcWallet = SwapWalletInfo(
    id: 'w-btc',
    isLiquid: false,
    isDefault: true,
  );

  late _MockBoltzDatasource boltz;
  late _MockRowStore rows;
  late SwapStorage storage;
  late List<SwapModel> stored;
  late List<String> newAddressCalls;
  late List<String> walletTxCalls;
  late List<String> walletTxsCalls;
  late int walletsCalls;
  late List<SwapWalletInfo> inventoryWallets;

  setUp(() async {
    boltz = _MockBoltzDatasource();
    rows = _MockRowStore();
    stored = [];
    newAddressCalls = [];
    walletTxCalls = [];
    walletTxsCalls = [];
    walletsCalls = 0;
    inventoryWallets = [liquidWallet];

    storage = SwapStorage(
      rows: rows,
      secrets: ReproKeychainBackend().capability,
    );
    await storage.setSwapKeyIndex(masterKey.fingerprint, 0);

    when(() => rows.store(any())).thenAnswer((inv) async {
      final model = inv.positionalArguments.first as SwapModel;
      stored.removeWhere((s) => s.id == model.id && s.network == model.network);
      stored.add(model);
    });
    when(
      () => rows.fetchAll(
        walletId: any(named: 'walletId'),
        networks: any(named: 'networks'),
      ),
    ).thenAnswer((_) async => stored);
    when(() => rows.fetchNetworkCodes(any())).thenAnswer((inv) async {
      final id = inv.positionalArguments.first as String;
      return stored.where((s) => s.id == id).map((s) => s.network).toSet();
    });
    when(() => rows.fetch(any(), any())).thenAnswer((inv) async {
      final net = inv.positionalArguments[0] as Network;
      final id = inv.positionalArguments[1] as String;
      for (final s in stored) {
        if (s.network == net.persistenceCode && s.id == id) return s;
      }
      return null;
    });

    when(() => boltz.environment).thenReturn(NetworkEnv.mainnet);
    when(() => boltz.storage).thenReturn(storage);
    when(
      () => boltz.getSwapMasterKey(environment: any(named: 'environment')),
    ).thenAnswer((_) async => SwapMasterKeyModel.fromDerived(masterKey));
    when(
      () => boltz.swapMasterKeyReady(
        walletFingerprint: any(named: 'walletFingerprint'),
        environment: any(named: 'environment'),
      ),
    ).thenAnswer((_) async => true);
    when(
      () => boltz.getChainRefundTxSize(
        swapId: any(named: 'swapId'),
        refundAddress: any(named: 'refundAddress'),
        isCooperative: any(named: 'isCooperative'),
        counterpartyElectrum: any(named: 'counterpartyElectrum'),
        electrum: any(named: 'electrum'),
      ),
    ).thenAnswer((_) async => 200);
    when(
      () => boltz.broadcastChainSwapRefund(
        swapId: any(named: 'swapId'),
        signedTxHex: any(named: 'signedTxHex'),
        broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
        electrum: any(named: 'electrum'),
      ),
    ).thenAnswer((_) async => 'refund-txid-1');
    when(
      () => boltz.updateFees(swapType: any(named: 'swapType')),
    ).thenAnswer((_) async {});
    when(
      () => boltz.getSwapFees(any()),
    ).thenAnswer((_) async => const swap_entity.SwapFees());
    when(
      () => boltz.getBtcToLbtcChainSwapLimits(),
    ).thenAnswer((_) async => (1000, 1000000));
    when(() => boltz.dispose()).thenAnswer((_) async {});
  });

  BoltzSwapRepository buildRepo({
    bool Function(String walletId)? isExternalPayer,
  }) {
    final repo = BoltzSwapRepository(
      boltz: boltz,
      environment: NetworkEnv.mainnet,
      electrum: _PassthroughElectrum(),
      lockupChain: _NoChain(),
      newAddressFor: (walletId) async {
        newAddressCalls.add(walletId);
        return Ok('inv-addr-$walletId');
      },
      walletTx: (txid, {required walletId}) async {
        walletTxCalls.add('$walletId:$txid');
        return null;
      },
      walletTxs: (walletId, {bool sync = false}) async {
        walletTxsCalls.add(walletId);
        return const [];
      },
      fastestFee: ({
        required int txSize,
        required bool isLiquid,
        required NetworkEnv environment,
      }) async => 10,
      wallets: ({required NetworkEnv environment}) async {
        walletsCalls++;
        return inventoryWallets;
      },
      swapMasterKeySource: ({required NetworkEnv environment}) async =>
          masterKey,
      isExternalPayer: isExternalPayer,
    );
    addTearDown(repo.dispose);
    return repo;
  }

  SwapModel externalChainModel({
    required String status,
    String? refundTxid,
  }) => SwapModel.chain(
    id: 'swap-ext-0001',
    type: swap_entity.SwapType.bitcoinToLiquid.name,
    status: status,
    network: BitcoinNetwork.mainnet.persistenceCode,
    keyIndex: 1,
    creationTime: DateTime(2026, 7).millisecondsSinceEpoch,
    sendWalletId: 'ext-btc',
    receiveWalletId: 'w-liquid',
    paymentAddress: 'bc1qlockup0000',
    paymentAmount: 100000,
    refundAddress: 'bc1qextrefund00',
    sendTxid: 'lockup-tx-1',
    refundTxid: refundTxid,
    expectedOnchainAmount: 98000,
  );

  test(
    'external payer requires a non-empty refund address before creation',
    () async {
      final repo = buildRepo();
      final res = await repo.createBitcoinToLiquidSwap(
        sendWalletId: 'ext-btc',
        amountSat: 100000,
        destination: const ToWallet('w-liquid'),
        payer: const FromExternal('ext-btc', refundAddress: '   '),
      );

      expect(res, isA<Err<swap_entity.ChainSwap, SwapsFailure>>());
      verifyNever(
        () => boltz.createBtcToLbtcChainSwap(
          sendWalletId: any(named: 'sendWalletId'),
          index: any(named: 'index'),
          amountSat: any(named: 'amountSat'),
          environment: any(named: 'environment'),
          btcElectrum: any(named: 'btcElectrum'),
          lbtcElectrum: any(named: 'lbtcElectrum'),
          receiveWalletId: any(named: 'receiveWalletId'),
          externalRecipientAddress: any(named: 'externalRecipientAddress'),
          refundAddress: any(named: 'refundAddress'),
        ),
      );
      expect(newAddressCalls, isEmpty);
    },
  );

  test(
    'external payer creates swap with stored refundAddress and skips payer inventory lookup',
    () async {
      final createdModel = externalChainModel(status: 'pending');
      when(
        () => boltz.createBtcToLbtcChainSwap(
          sendWalletId: any(named: 'sendWalletId'),
          index: any(named: 'index'),
          amountSat: any(named: 'amountSat'),
          environment: any(named: 'environment'),
          btcElectrum: any(named: 'btcElectrum'),
          lbtcElectrum: any(named: 'lbtcElectrum'),
          receiveWalletId: any(named: 'receiveWalletId'),
          externalRecipientAddress: any(named: 'externalRecipientAddress'),
          refundAddress: any(named: 'refundAddress'),
        ),
      ).thenAnswer((_) async => createdModel);

      // Only the Liquid destination is in inventory; 'ext-btc' is absent.
      inventoryWallets = [liquidWallet];
      final repo = buildRepo();
      final res = await repo.createBitcoinToLiquidSwap(
        sendWalletId: 'ext-btc',
        amountSat: 100000,
        destination: const ToWallet('w-liquid'),
        payer: const FromExternal('ext-btc', refundAddress: 'bc1qextrefund00'),
      );

      expect(res, isA<Ok<swap_entity.ChainSwap, SwapsFailure>>());
      final swap = (res as Ok<swap_entity.ChainSwap, SwapsFailure>).value;
      expect(swap.sendWalletId, 'ext-btc');
      expect(swap.refundAddress, 'bc1qextrefund00');
      expect(swap.receiveWalletId, 'w-liquid');
      verify(
        () => boltz.createBtcToLbtcChainSwap(
          sendWalletId: 'ext-btc',
          index: any(named: 'index'),
          amountSat: 100000,
          environment: NetworkEnv.mainnet,
          btcElectrum: any(named: 'btcElectrum'),
          lbtcElectrum: any(named: 'lbtcElectrum'),
          receiveWalletId: 'w-liquid',
          externalRecipientAddress: null,
          refundAddress: 'bc1qextrefund00',
        ),
      ).called(1);
      expect(newAddressCalls, isEmpty);
    },
  );

  test(
    'refund uses stored external refundAddress and never calls newAddressFor',
    () async {
      final model = externalChainModel(status: 'refundable');
      stored = [model];
      when(
        () => boltz.refundBtcToLbtcChainSwap(
          swapId: any(named: 'swapId'),
          refundBitcoinAddress: any(named: 'refundBitcoinAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 'refund-tx-hex');

      final repo = buildRepo();
      final entity = model.toEntity() as swap_entity.ChainSwap;
      await repo.refund(entity);

      verify(
        () => boltz.refundBtcToLbtcChainSwap(
          swapId: 'swap-ext-0001',
          refundBitcoinAddress: 'bc1qextrefund00',
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).called(1);
      expect(newAddressCalls, isEmpty);
      expect(stored.last.status, swap_entity.SwapStatus.refunded.name);
      expect((stored.last as ChainSwapModel).refundAddress, 'bc1qextrefund00');
    },
  );

  test(
    'failed refund skips inventory walletTx lookup for external payer',
    () async {
      final model = externalChainModel(status: 'refundable');
      stored = [model];
      when(
        () => boltz.refundBtcToLbtcChainSwap(
          swapId: any(named: 'swapId'),
          refundBitcoinAddress: any(named: 'refundBitcoinAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(Exception('broadcast failed'));
      when(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: any(named: 'isClaim'),
        ),
      ).thenAnswer(
        (_) async => [const SwapTxOutspendModel(txid: 'candidate-refund')],
      );

      final repo = buildRepo(isExternalPayer: (id) => id == 'ext-btc');
      await expectLater(
        repo.refund(model.toEntity()),
        throwsA(isA<SwapsException>()),
      );
      expect(newAddressCalls, isEmpty);
      expect(walletTxCalls, isEmpty);
    },
  );

  test(
    'verifyCompletions skips inventory walletTxs lookup for external payer',
    () async {
      stored = [
        externalChainModel(status: 'refunded', refundTxid: 'refund-txid'),
      ];
      final repo = buildRepo(isExternalPayer: (id) => id == 'ext-btc');
      await repo.verifyCompletions();

      expect(walletTxsCalls, isEmpty);
      verifyNever(() => rows.store(any()));
    },
  );

  test(
    'inventory payer retains wallet requirement and newAddressFor fallback on refund',
    () async {
      inventoryWallets = [liquidWallet]; // 'w-btc' missing
      final repo = buildRepo();
      final missingRes = await repo.createBitcoinToLiquidSwap(
        sendWalletId: 'w-btc',
        amountSat: 100000,
        destination: const ToWallet('w-liquid'),
        payer: const FromWallet('w-btc'),
      );
      expect(missingRes, isA<Err<swap_entity.ChainSwap, SwapsFailure>>());

      inventoryWallets = [btcWallet, liquidWallet];
      final invModel = SwapModel.chain(
        id: 'swap-inv-0001',
        type: swap_entity.SwapType.bitcoinToLiquid.name,
        status: 'refundable',
        network: BitcoinNetwork.mainnet.persistenceCode,
        keyIndex: 2,
        creationTime: DateTime(2026, 7).millisecondsSinceEpoch,
        sendWalletId: 'w-btc',
        receiveWalletId: 'w-liquid',
        paymentAddress: 'bc1qlockupinv',
        paymentAmount: 100000,
        sendTxid: 'lockup-inv',
        expectedOnchainAmount: 98000,
      );
      stored = [invModel];
      when(
        () => boltz.refundBtcToLbtcChainSwap(
          swapId: any(named: 'swapId'),
          refundBitcoinAddress: any(named: 'refundBitcoinAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 'refund-inv-hex');

      await repo.refund(invModel.toEntity());
      expect(newAddressCalls, ['w-btc']);
    },
  );
}
