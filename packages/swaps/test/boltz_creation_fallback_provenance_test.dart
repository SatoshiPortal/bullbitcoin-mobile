import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart'
    show Err, Network, NetworkEnv, Ok, Result;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:swaps/src/domain/entities/zero_conf_policy.dart';
import 'package:swaps/src/data/boltz_swap_repository.dart';
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/data/swap_storage.dart';
import 'package:swaps/src/domain/boltz_swaps.dart';
import 'package:swaps/src/domain/entities/derived_swap_master_key.dart';
import 'package:swaps/src/domain/entities/swap.dart' as swap_entity;
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/domain/entities/swap_route.dart';
import 'package:swaps/src/util.dart';
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

class _MockRowStore extends Mock implements SwapRowStore {}

/// A real datasource whose fee snapshot comes from [refresh] instead of the
/// native client. Every creation needs that snapshot before it sends anything,
/// so a refresh that fails is the last failure that still proves nothing was
/// created.
class _StubbedFeesDatasource extends BoltzDatasource {
  _StubbedFeesDatasource({required super.boltzStore, required this.refresh})
    : super(environment: NetworkEnv.mainnet, url: 'https://boltz.test');

  final Future<void> Function() refresh;

  @override
  Future<void> updateFees({required swap_entity.SwapType swapType}) =>
      refresh();

  @override
  Future<swap_entity.SwapFees> getSwapFees(swap_entity.SwapType type) async =>
      const swap_entity.SwapFees();

  @override
  Future<(int, int)> getBtcReverseSwapLimits() async => (1000, 1000000);

  @override
  Future<(int, int)> getLbtcReverseSwapLimits() async => (1000, 1000000);

  @override
  Future<(int, int)> getBtcSubmarineSwapLimits() async => (1000, 1000000);

  @override
  Future<(int, int)> getLbtcSubmarineSwapLimits() async => (1000, 1000000);

  @override
  Future<(int, int)> getBtcToLbtcChainSwapLimits() async => (1000, 1000000);

  @override
  Future<(int, int)> getLbtcToBtcChainSwapLimits() async => (1000, 1000000);

  @override
  Future<(int, bool, String?, String?)> decodeInvoice(String invoice) async =>
      (100000, false, null, null);
}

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

BoltzApiException _noAnswer() =>
    BoltzApiException(kind: 'HTTP', message: 'Failed to send request');

BoltzApiException _answered(int status) => BoltzApiException(
  kind: 'HTTPStatusNotSuccess',
  statusCode: status,
  message: 'HTTP Status Not Success: $status, {"error":"fees unavailable"}',
);

/// Every creation starts by refreshing the fees the quote is checked against.
/// That refresh happens before the native request is built, so it is a
/// preflight failure: nothing exists, but Boltz is only proved unavailable by
/// the creation request itself, so the exchange fallback stays out of reach.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => registerFallbackValue(<Network>{}));

  const masterKey = DerivedSwapMasterKey(
    walletFingerprint: 'f00dbabe',
    xprv: 'xprv',
    xpub: 'xpub',
    mnemonic: 'ab cd',
    fingerprint: 'cafe0001',
    environment: NetworkEnv.mainnet,
  );
  const wallets = [
    SwapWalletInfo(id: 'w-btc', isLiquid: false, isDefault: true),
    SwapWalletInfo(id: 'w-liquid', isLiquid: true, isDefault: true),
  ];

  late _MockRowStore rows;
  late SwapStorage storage;

  setUp(() async {
    rows = _MockRowStore();
    when(
      () => rows.fetchAll(
        walletId: any(named: 'walletId'),
        networks: any(named: 'networks'),
      ),
    ).thenAnswer((_) async => const <SwapModel>[]);
    storage = SwapStorage(
      rows: rows,
      secrets: ReproKeychainBackend().capability,
    );
    // Keep the key index local: a missing one makes the engine ask Boltz's
    // native restore, which no unit test can run.
    await storage.setSwapKeyIndex(masterKey.fingerprint, 0);
  });

  BoltzSwapRepository repository(Future<void> Function() refresh) {
    final repository = BoltzSwapRepository(
      boltz: _StubbedFeesDatasource(boltzStore: storage, refresh: refresh),
      environment: NetworkEnv.mainnet,
      electrum: _PassthroughElectrum(),
      lockupChain: _NoChain(),
      newAddressFor: (walletId) async => Ok('addr-of-$walletId'),
      walletTx: (txid, {required walletId}) async => null,
      walletTxs: (walletId, {bool sync = false}) async => const [],
      fastestFee: ({
        required int txSize,
        required bool isLiquid,
        required NetworkEnv environment,
      }) async => 10,
      wallets: ({required NetworkEnv environment}) async => wallets,
      zeroConf: () async => const ZeroConfPolicy(),
      swapMasterKeySource: ({required NetworkEnv environment}) async =>
          masterKey,
    );
    addTearDown(repository.dispose);
    return repository;
  }

  Future<SwapsFailure> failureOf<T>(
    Future<Result<T, SwapsFailure>> created,
  ) async => switch (await created) {
    Err(:final failure) => failure,
    Ok() => fail('the creation must fail'),
  };

  // One per BoltzApi create method: reverse (BTC, L-BTC), submarine (BTC,
  // L-BTC) and chain (BTC to L-BTC, L-BTC to BTC).
  final creations =
      <
        String,
        Future<Result<Object?, SwapsFailure>> Function(BoltzSwapRepository)
      >{
        'lightning to bitcoin': (repository) => repository
            .createLightningToBitcoinSwap(walletId: 'w-btc', amountSat: 100000),
        'lightning to liquid': (repository) =>
            repository.createLightningToLiquidSwap(
              walletId: 'w-liquid',
              amountSat: 100000,
            ),
        'bitcoin to lightning': (repository) =>
            repository.createBitcoinToLightningSwap(
              walletId: 'w-btc',
              invoice: 'lnbc1invoice',
            ),
        'liquid to lightning': (repository) =>
            repository.createLiquidToLightningSwap(
              walletId: 'w-liquid',
              invoice: 'lnbc1invoice',
            ),
        'bitcoin to liquid': (repository) =>
            repository.createBitcoinToLiquidSwap(
              sendWalletId: 'w-btc',
              amountSat: 100000,
              destination: const ToAddress('bc1qexternal'),
            ),
        'liquid to bitcoin': (repository) =>
            repository.createLiquidToBitcoinSwap(
              sendWalletId: 'w-liquid',
              amountSat: 100000,
              destination: const ToAddress('bc1qexternal'),
            ),
      };

  for (final creation in creations.entries) {
    test('${creation.key}: a failed fee refresh before the request never '
        'falls back', () async {
      final failure = await failureOf(
        creation.value(repository(() async => throw _noAnswer())),
      );

      expect(failure, isA<SwapsNetworkFailure>());
      expect(
        SwapRoute.boltzWithExchangeFallback.fallsBackToExchangeAfter(failure),
        isFalse,
      );
    });
  }

  test('a fee refresh Boltz answered with a server error never falls back '
      'either', () async {
    final failure = await failureOf(
      repository(() async => throw _answered(503))
          .createLightningToLiquidSwap(walletId: 'w-liquid', amountSat: 100000),
    );

    expect(failure, isA<SwapsNetworkFailure>());
    expect(
      SwapRoute.boltzWithExchangeFallback.fallsBackToExchangeAfter(failure),
      isFalse,
    );
  });

  test(
    'a fee refresh Boltz answered with a refusal keeps its own meaning',
    () async {
      final failure = await failureOf(
        repository(
          () async => throw _answered(400),
        ).createLightningToLiquidSwap(walletId: 'w-liquid', amountSat: 100000),
      );

      expect(failure, isA<SwapsBoltzRejectedFailure>());
      expect(
        SwapRoute.boltzWithExchangeFallback.fallsBackToExchangeAfter(failure),
        isFalse,
      );
    },
  );

  test('a programmer error during the refresh is not a creation failure', () {
    expect(
      repository(() async => throw StateError('fee snapshot cannot be read'))
          .createLightningToLiquidSwap(walletId: 'w-liquid', amountSat: 100000),
      throwsStateError,
    );
  });
}
