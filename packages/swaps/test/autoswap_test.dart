import 'package:primitives/primitives.dart';
import 'package:mocktail/mocktail.dart';
import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

abstract interface class _Host {
  Future<Result<AutoSwap, AutoswapFailure>> readSettings(LiquidNetwork network);
  Future<SwapRoute> getRoute();
}

class _MockHost extends Mock implements _Host {}

abstract interface class _Provider {
  Future<Result<String, AutoswapFailure>> execute(
    AutoSwap settings, {
    required LiquidNetwork network,
  });
}

class _MockProvider extends Mock implements _Provider {}

void main() {
  late _MockHost host;
  late _MockProvider boltz;
  late _MockProvider exchange;
  late Autoswap usecase;

  const valid = AutoSwap(
    enabled: true,
    showWarning: false,
    balanceThresholdSats: 100000,
    triggerBalanceSats: 200000,
    recipientWalletId: 'bitcoin-wallet',
  );

  setUpAll(() {
    registerFallbackValue(const AutoSwap());
    registerFallbackValue(LiquidNetwork.mainnet);
  });

  setUp(() {
    host = _MockHost();
    boltz = _MockProvider();
    exchange = _MockProvider();
    usecase = Autoswap.open(
      readSettings: host.readSettings,
      resolveRoute: host.getRoute,
      runBoltz: boltz.execute,
      runExchange: exchange.execute,
    );
    when(() => host.readSettings(any()))
        .thenAnswer((_) async => const Ok(valid));
    when(host.getRoute).thenAnswer((_) async => SwapRoute.boltz);
    when(() => boltz.execute(any(), network: any(named: 'network')))
        .thenAnswer((_) async => const Ok('boltz-swap'));
    when(() => exchange.execute(any(), network: any(named: 'network')))
        .thenAnswer((_) async => const Ok('exchange-order'));
  });

  String? okValue(Result<String, AutoswapFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err() => null,
  };

  test('reads only the settings of the network whose wallet synced', () async {
    when(() => host.readSettings(LiquidNetwork.regtest))
        .thenAnswer((_) async => const Ok(valid));

    expect(
      okValue(await usecase.execute(network: LiquidNetwork.regtest)),
      'boltz-swap',
    );

    verify(() => host.readSettings(LiquidNetwork.regtest)).called(1);
    verifyNever(() => host.readSettings(LiquidNetwork.mainnet));
    verifyNever(() => host.readSettings(LiquidNetwork.testnet));
  });

  test('runs Boltz by default', () async {
    expect(
      okValue(await usecase.execute(network: LiquidNetwork.mainnet)),
      'boltz-swap',
    );
    verifyNever(() => exchange.execute(any(), network: any(named: 'network')));
  });

  test('hands the synced network to the provider it runs', () async {
    expect(
      okValue(await usecase.execute(network: LiquidNetwork.testnet)),
      'boltz-swap',
    );

    verify(() => boltz.execute(valid, network: LiquidNetwork.testnet))
        .called(1);
    verifyNever(() => boltz.execute(any(), network: LiquidNetwork.mainnet));
    verifyNever(() => exchange.execute(any(), network: any(named: 'network')));
  });

  test('runs the exchange when the route is exchange-only', () async {
    when(host.getRoute).thenAnswer((_) async => SwapRoute.exchange);

    expect(
      okValue(await usecase.execute(network: LiquidNetwork.mainnet)),
      'exchange-order',
    );
    verifyNever(() => boltz.execute(any(), network: any(named: 'network')));
  });

  test('Boltz unreachable without the fallback stays a failure', () async {
    when(() => boltz.execute(any(), network: any(named: 'network')))
        .thenAnswer((_) async => const Err(AutoswapBoltzUnavailableFailure()));

    final result = await usecase.execute(network: LiquidNetwork.mainnet);

    expect((result as Err).failure, isA<AutoswapBoltzUnavailableFailure>());
    verifyNever(() => exchange.execute(any(), network: any(named: 'network')));
  });

  test('falls back to the exchange when the Boltz creation request failed '
      'and the fallback is on', () async {
    when(host.getRoute)
        .thenAnswer((_) async => SwapRoute.boltzWithExchangeFallback);
    when(() => boltz.execute(any(), network: any(named: 'network')))
        .thenAnswer((_) async => const Err(AutoswapBoltzUnavailableFailure()));

    expect(
      okValue(await usecase.execute(network: LiquidNetwork.mainnet)),
      'exchange-order',
    );
    verify(() => exchange.execute(valid, network: LiquidNetwork.mainnet))
        .called(1);
    verifyNever(() => exchange.execute(any(), network: LiquidNetwork.testnet));
  });

  test('never falls back on an amount Boltz refused', () async {
    when(host.getRoute)
        .thenAnswer((_) async => SwapRoute.boltzWithExchangeFallback);
    when(() => boltz.execute(any(), network: any(named: 'network')))
        .thenAnswer((_) async => const Err(AutoswapAmountOutOfBoundsFailure()));

    final result = await usecase.execute(network: LiquidNetwork.mainnet);

    expect((result as Err).failure, isA<AutoswapAmountOutOfBoundsFailure>());
    verifyNever(() => exchange.execute(any(), network: any(named: 'network')));
  });

  test('never falls back once Boltz has created a swap', () async {
    when(host.getRoute)
        .thenAnswer((_) async => SwapRoute.boltzWithExchangeFallback);
    for (final failure in const <AutoswapFailure>[
      AutoswapPendingFailure(),
      AutoswapPayinMismatchFailure(),
      AutoswapTargetBalanceFailure(),
      AutoswapExecutionFailure(),
    ]) {
      when(() => boltz.execute(any(), network: any(named: 'network')))
          .thenAnswer((_) async => Err(failure));

      final result = await usecase.execute(network: LiquidNetwork.mainnet);

      expect((result as Err).failure, failure);
    }
    verifyNever(() => exchange.execute(any(), network: any(named: 'network')));
  });

  test('does not call a provider while consent is pending', () async {
    when(() => host.readSettings(any()))
        .thenAnswer((_) async => Ok(valid.copyWith(showWarning: true)));

    final result = await usecase.execute(network: LiquidNetwork.mainnet);

    expect((result as Err).failure, isA<AutoswapDisabledFailure>());
    verifyNever(() => boltz.execute(any(), network: any(named: 'network')));
    verifyNever(() => exchange.execute(any(), network: any(named: 'network')));
  });

  test('does not call a provider with invalid settings', () async {
    when(() => host.readSettings(any()))
        .thenAnswer((_) async => Ok(valid.copyWith(recipientWalletId: null)));

    final result = await usecase.execute(network: LiquidNetwork.mainnet);

    expect((result as Err).failure, isA<AutoswapInvalidSettingsFailure>());
    verifyNever(() => boltz.execute(any(), network: any(named: 'network')));
  });

  test('refuses an unsupported network before resolving the route', () async {
    const failure = AutoswapUnsupportedNetworkFailure();
    when(() => host.readSettings(any()))
        .thenAnswer((_) async => const Err(failure));

    expect(
      await usecase.execute(network: LiquidNetwork.mainnet),
      isA<Err<String, AutoswapFailure>>().having(
        (result) => result.failure,
        'failure',
        same(failure),
      ),
    );
    verifyNever(host.getRoute);
    verifyNever(() => boltz.execute(any(), network: any(named: 'network')));
    verifyNever(() => exchange.execute(any(), network: any(named: 'network')));
  });

  test(
    'does not contact either provider if resolving the route throws',
    () async {
      when(host.getRoute)
          .thenAnswer((_) async => throw const FormatException());

      expect(
        await usecase.execute(network: LiquidNetwork.mainnet),
        isA<Err<String, AutoswapFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<AutoswapExecutionFailure>(),
        ),
      );
      verifyNever(() => boltz.execute(any(), network: any(named: 'network')));
      verifyNever(
        () => exchange.execute(any(), network: any(named: 'network')),
      );
    },
  );

  test('does not fall back if Boltz throws instead of refusing', () async {
    when(host.getRoute)
        .thenAnswer((_) async => SwapRoute.boltzWithExchangeFallback);
    when(() => boltz.execute(any(), network: any(named: 'network'))).thenAnswer(
      (_) async => throw const FormatException('private provider response'),
    );

    expect(
      await usecase.execute(network: LiquidNetwork.mainnet),
      isA<Err<String, AutoswapFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<AutoswapExecutionFailure>().having(
          (failure) => failure.logMessage,
          'safe log message',
          'FormatException',
        ),
      ),
    );
    verify(() => boltz.execute(valid, network: LiquidNetwork.mainnet))
        .called(1);
    verifyNever(() => exchange.execute(any(), network: any(named: 'network')));
  });
}
