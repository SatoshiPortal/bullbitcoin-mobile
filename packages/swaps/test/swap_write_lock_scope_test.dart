import 'dart:async';

import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart'
    show
        BitcoinNetwork,
        LiquidNetwork,
        Network,
        NetworkEnv,
        NetworkPersistenceCode;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

class _MockBoltzDatasource extends Mock implements BoltzDatasource {}

/// A row store that can hold a write inside the critical section, so the test
/// decides exactly when a by-id writer has entered its fetch-merge-store.
class _Rows extends Fake implements SwapRowStore {
  _Rows(this.values);

  final Map<String, SwapModel> values;
  final storeReached = Completer<void>();
  final stored = <String>[];
  Completer<void>? releaseStore;

  @override
  Future<SwapModel?> fetch(Network network, String id) async {
    final model = values[id];
    if (model == null) return null;
    return model.network == network.persistenceCode ? model : null;
  }

  @override
  Future<Set<String>> fetchNetworkCodes(String id) async {
    final model = values[id];
    return model == null ? <String>{} : {model.network};
  }

  @override
  Future<void> store(SwapModel model) async {
    stored.add(model.id);
    values[model.id] = model;
    final release = releaseStore;
    if (release != null && !storeReached.isCompleted) {
      storeReached.complete();
      await release.future;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const swapId = 'D5gdAL9UI29W';

  SwapModel liquidSend() => SwapModel.lnSend(
    id: swapId,
    type: SwapType.liquidToLightning.name,
    status: SwapStatus.pending.name,
    network: LiquidNetwork.mainnet.persistenceCode,
    keyIndex: 0,
    creationTime: 0,
    sendWalletId: 'w-liquid',
    paymentAddress: 'lq1lockup',
    paymentAmount: 100000,
    invoice: 'invoice',
  );

  late _MockBoltzDatasource boltz;
  late SwapStorage storage;
  late _Rows rows;

  setUpAll(() {
    registerFallbackValue(BitcoinNetwork.mainnet);
    registerFallbackValue(LiquidNetwork.mainnet);
    registerFallbackValue(<Network>{});
  });

  BoltzSwapRepository repository() => BoltzSwapRepository(
    boltz: boltz,
    environment: NetworkEnv.mainnet,
    electrum: ReproElectrumBackend(),
    lockupChain: ReproChainBackend(),
    newAddressFor: (_) async => throw StateError('No address needed'),
    walletTx: (_, {required walletId}) async => null,
    walletTxs: (_, {bool sync = false}) async => const [],
    fastestFee: ({
      required int txSize,
      required bool isLiquid,
      required NetworkEnv environment,
    }) async => 1,
    wallets: ({required NetworkEnv environment}) async => const [],
    zeroConf: () async => const ZeroConfPolicy(),
    swapMasterKeySource: ({required NetworkEnv environment}) async => null,
  );

  void build({required Map<String, SwapModel> values}) {
    rows = _Rows(values);
    storage = SwapStorage(
      rows: rows,
      secrets: ReproKeychainBackend().capability,
    );
    boltz = _MockBoltzDatasource();
    when(() => boltz.environment).thenReturn(NetworkEnv.mainnet);
    when(() => boltz.storage).thenReturn(storage);
  }

  test('a by-id write holds every candidate chain lock for its id', () async {
    build(values: {swapId: liquidSend()});
    rows.releaseStore = Completer<void>();

    // Reach into the repository's own writer, not a hand-written callback:
    // the lock scope it takes is the one under test.
    final write = repository().updatePaidSendSwap(
      swapId: swapId,
      txid: 'lockup-a',
    );
    await rows.storeReached.future;

    // Another writer that names Bitcoin for the same id. It must not reach
    // its callback while the by-id write is still inside its critical
    // section: the id alone decides no chain, so a by-id write has to hold
    // the locks of both chains the id may be stored on.
    final order = <String>['w1-store'];
    final other = storage.mutate(BitcoinNetwork.mainnet, swapId, () async {
      order.add('w2');
    });

    await pumpEventQueue();
    expect(
      order,
      ['w1-store'],
      reason:
          'a by-id write must exclude a writer naming the other chain for '
          'the same id',
    );

    rows.releaseStore?.complete();
    await Future.wait([write, other]).timeout(const Duration(seconds: 10));
    expect(order, ['w1-store', 'w2']);
  });

  test('two by-id writers of one row serialize and keep both fields', () async {
    build(values: {swapId: liquidSend()});

    await Future.wait([
      repository().updatePaidSendSwap(swapId: swapId, txid: 'lockup-a'),
      repository().updateSwapFields(swapId, preimage: 'pre-b'),
    ]).timeout(const Duration(seconds: 10));

    if (rows.values[swapId] case final LnSendSwapModel model) {
      expect(model.sendTxid, 'lockup-a');
      expect(model.preimage, 'pre-b');
    } else {
      fail('the row must stay a lightning send swap');
    }
  });
}
