import 'dart:async';

import 'package:swaps/swaps.dart';
import 'package:primitives/primitives.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:swap_feature/src/domain/usecases/check_swap_server_usecase.dart';
import 'package:swap_feature/src/domain/usecases/get_swap_route_settings_usecase.dart';
import 'package:swap_feature/src/domain/usecases/get_swap_server_usecase.dart';
import 'package:swap_feature/src/domain/usecases/get_zero_conf_policy_usecase.dart';
import 'package:swap_feature/src/domain/usecases/set_swap_exchange_fallback_usecase.dart';
import 'package:swap_feature/src/domain/usecases/set_swap_route_override_usecase.dart';
import 'package:swap_feature/src/domain/usecases/set_swap_server_usecase.dart';
import 'package:swap_feature/src/domain/usecases/set_zero_conf_policy_usecase.dart';
import 'package:swap_feature/src/presentation/swap_settings_cubit.dart';

class _MockGetSwapRouteSettingsUsecase extends Mock
    implements GetSwapRouteSettingsUsecase {}

class _MockSetSwapExchangeFallbackUsecase extends Mock
    implements SetSwapExchangeFallbackUsecase {}

class _MockSetSwapRouteOverrideUsecase extends Mock
    implements SetSwapRouteOverrideUsecase {}

class _MockGetSwapServerUsecase extends Mock implements GetSwapServerUsecase {}

class _MockSetSwapServerUsecase extends Mock implements SetSwapServerUsecase {}

class _MockCheckSwapServerUsecase extends Mock
    implements CheckSwapServerUsecase {}

class _MockGetZeroConfPolicyUsecase extends Mock
    implements GetZeroConfPolicyUsecase {}

class _MockSetZeroConfPolicyUsecase extends Mock
    implements SetZeroConfPolicyUsecase {}

void main() {
  late _MockGetSwapRouteSettingsUsecase getSettings;
  late _MockSetSwapExchangeFallbackUsecase setFallback;
  late _MockSetSwapRouteOverrideUsecase setOverride;
  late _MockGetSwapServerUsecase getServer;
  late _MockSetSwapServerUsecase setServer;
  late _MockCheckSwapServerUsecase checkServer;
  late _MockGetZeroConfPolicyUsecase getZeroConf;
  late _MockSetZeroConfPolicyUsecase setZeroConf;

  setUpAll(() {
    registerFallbackValue(SwapRouteOverride.auto);
    registerFallbackValue(const ZeroConfPolicy());
    registerFallbackValue(NetworkEnv.mainnet);
  });

  setUp(() {
    getSettings = _MockGetSwapRouteSettingsUsecase();
    setFallback = _MockSetSwapExchangeFallbackUsecase();
    setOverride = _MockSetSwapRouteOverrideUsecase();
    getServer = _MockGetSwapServerUsecase();
    setServer = _MockSetSwapServerUsecase();
    checkServer = _MockCheckSwapServerUsecase();
    getZeroConf = _MockGetZeroConfPolicyUsecase();
    setZeroConf = _MockSetZeroConfPolicyUsecase();
    when(() => getZeroConf.execute(any()))
        .thenAnswer((_) async => const Ok(ZeroConfPolicy()));
    when(
      () => setZeroConf.execute(any(), environment: any(named: 'environment')),
    ).thenAnswer((_) async => const Ok(null));
    when(() => getServer.execute()).thenAnswer(
      (_) async => const Ok((
        server: SwapServer.mainnetDefault,
        environment: NetworkEnv.mainnet,
      )),
    );
    when(() => getSettings.execute()).thenAnswer(
      (_) async => const Ok((
        exchangeFallbackEnabled: false,
        override: SwapRouteOverride.auto,
        devModeEnabled: true,
      )),
    );
    when(() => setFallback.execute(any()))
        .thenAnswer((_) async => const Ok(null));
    when(() => setOverride.execute(any()))
        .thenAnswer((_) async => const Ok(null));
  });

  SwapSettingsCubit build() => SwapSettingsCubit(
    getSwapRouteSettingsUsecase: getSettings,
    setSwapExchangeFallbackUsecase: setFallback,
    setSwapRouteOverrideUsecase: setOverride,
    getSwapServerUsecase: getServer,
    setSwapServerUsecase: setServer,
    checkSwapServerUsecase: checkServer,
    getZeroConfPolicyUsecase: getZeroConf,
    setZeroConfPolicyUsecase: setZeroConf,
  );

  test('loads the zero-conf choice of the environment in use', () async {
    when(() => getZeroConf.execute(NetworkEnv.mainnet)).thenAnswer(
      (_) async => const Ok(ZeroConfPolicy(bitcoin: true, liquid: false)),
    );
    final cubit = build();
    addTearDown(cubit.close);

    await cubit.load();

    expect(
      cubit.state.zeroConf,
      const ZeroConfPolicy(bitcoin: true, liquid: false),
    );
    verify(() => getZeroConf.execute(NetworkEnv.mainnet)).called(1);
  });

  test('a zero-conf choice that cannot be read stops the form', () async {
    when(() => getZeroConf.execute(any()))
        .thenAnswer((_) async => const Err(SwapsStorageFailure()));
    final cubit = build();
    addTearDown(cubit.close);

    await cubit.load();
    await cubit.setZeroConf(const ZeroConfPolicy(bitcoin: true));

    expect(cubit.state.loaded, isFalse);
    expect(cubit.state.failure, isA<SwapsStorageFailure>());
    verifyNever(
      () => setZeroConf.execute(any(), environment: any(named: 'environment')),
    );
  });

  test(
    'stores a zero-conf choice for the environment it was loaded for',
    () async {
      final cubit = build();
      addTearDown(cubit.close);
      await cubit.load();

      await cubit.setZeroConf(const ZeroConfPolicy(bitcoin: true));

      expect(cubit.state.zeroConf, const ZeroConfPolicy(bitcoin: true));
      verify(
        () => setZeroConf.execute(
          const ZeroConfPolicy(bitcoin: true),
          environment: NetworkEnv.mainnet,
        ),
      ).called(1);
    },
  );

  test('a zero-conf choice that cannot be stored keeps the old one', () async {
    when(
      () => setZeroConf.execute(any(), environment: any(named: 'environment')),
    ).thenAnswer((_) async => const Err(SwapsStorageFailure()));
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.load();

    await cubit.setZeroConf(const ZeroConfPolicy(bitcoin: true));

    expect(cubit.state.zeroConf, const ZeroConfPolicy());
    expect(cubit.state.failure, isA<SwapsStorageFailure>());
  });

  test('a save finishing after the screen closed emits nothing', () async {
    final saved = Completer<Result<SwapServer, SwapsFailure>>();
    when(() => setServer.execute(any())).thenAnswer((_) => saved.future);
    final cubit = build();

    final saving = cubit.setSwapServer('boltz.example.com');
    await cubit.close();
    saved.complete(const Ok(SwapServer.mainnetDefault));

    expect(await saving, isNull);
  });

  test('loads the stored choices', () async {
    final cubit = build();
    addTearDown(cubit.close);

    await cubit.load();

    expect(cubit.state.loaded, isTrue);
    expect(cubit.state.exchangeFallbackEnabled, isFalse);
    expect(cubit.state.routeOverride, SwapRouteOverride.auto);
    expect(cubit.state.devModeEnabled, isTrue);
  });

  test('nothing is written before the stored choices are known', () async {
    when(() => getSettings.execute())
        .thenAnswer((_) async => const Err(SwapsStorageFailure()));
    final cubit = build();
    addTearDown(cubit.close);

    await cubit.load();
    await cubit.setExchangeFallbackEnabled(true);

    expect(cubit.state.loaded, isFalse);
    expect(cubit.state.failure, isA<SwapsStorageFailure>());
    verifyNever(() => setFallback.execute(any()));
  });

  test('turning the fallback on persists it', () async {
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.load();

    await cubit.setExchangeFallbackEnabled(true);

    verify(() => setFallback.execute(true)).called(1);
    expect(cubit.state.exchangeFallbackEnabled, isTrue);
    expect(cubit.state.saving, isFalse);
  });

  test('a failed write keeps the previous value and reports it', () async {
    when(() => setFallback.execute(any()))
        .thenAnswer((_) async => const Err(SwapsStorageFailure()));
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.load();

    await cubit.setExchangeFallbackEnabled(true);

    expect(cubit.state.exchangeFallbackEnabled, isFalse);
    expect(cubit.state.failure, isA<SwapsStorageFailure>());
  });

  test('pins the swap provider', () async {
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.load();

    await cubit.setRouteOverride(SwapRouteOverride.exchangeOnly);

    verify(() => setOverride.execute(SwapRouteOverride.exchangeOnly)).called(1);
    expect(cubit.state.routeOverride, SwapRouteOverride.exchangeOnly);
  });

  test('loads and stores the swap server', () async {
    final custom = SwapServer.parse('boltz.example.com/v2', isTestnet: false);
    when(() => setServer.execute(any()))
        .thenAnswer((_) async => Ok(custom ?? SwapServer.mainnetDefault));
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.load();
    expect(cubit.state.swapServer, SwapServer.mainnetDefault);

    expect(await cubit.setSwapServer('boltz.example.com/v2'), isNull);

    expect(cubit.state.swapServer, custom);
    expect(cubit.state.isDefaultSwapServer, isFalse);
  });

  test('passes typed basic authentication with the server', () async {
    const credentials = SwapServerCredentials(username: 'u', password: 'p');
    final custom = SwapServer.parse(
      'boltz.example.com/v2',
      isTestnet: false,
    )?.withCredentials(credentials);
    when(() => setServer.execute(any(), credentials: credentials))
        .thenAnswer((_) async => Ok(custom ?? SwapServer.mainnetDefault));
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.load();

    expect(
      await cubit.setSwapServer(
        'boltz.example.com/v2',
        username: 'u',
        password: 'p',
      ),
      isNull,
    );

    expect(cubit.state.swapServer.credentials, credentials);
    verify(() => setServer.execute(any(), credentials: credentials)).called(1);
  });

  test(
    'basic authentication on the default server keeps it the default',
    () async {
      when(() => getServer.execute()).thenAnswer(
        (_) async => Ok((
          server: SwapServer.mainnetDefault.withCredentials(
            const SwapServerCredentials(username: 'u', password: 'p'),
          ),
          environment: NetworkEnv.mainnet,
        )),
      );
      final cubit = build();
      addTearDown(cubit.close);

      await cubit.load();

      expect(cubit.state.isDefaultSwapServer, isTrue);
    },
  );

  test(
    'a server check reports the answer without touching the state',
    () async {
      when(() => checkServer.execute()).thenAnswer((_) async => const Ok(null));
      final cubit = build();
      addTearDown(cubit.close);
      await cubit.load();
      final before = cubit.state;

      expect(await cubit.checkSwapServer(), isNull);
      expect(cubit.state, before);
    },
  );

  test('a refused server check returns its failure', () async {
    when(() => checkServer.execute())
        .thenAnswer((_) async => const Err(SwapsBoltzRejectedFailure('401')));
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.load();

    expect(await cubit.checkSwapServer(), isA<SwapsBoltzRejectedFailure>());
    expect(cubit.state.failure, isNull);
  });

  test('marks the testnet default as the default on testnet', () async {
    when(() => getServer.execute()).thenAnswer(
      (_) async => const Ok((
        server: SwapServer.testnetDefault,
        environment: NetworkEnv.testnet,
      )),
    );
    final cubit = build();
    addTearDown(cubit.close);

    await cubit.load();

    expect(cubit.state.isDefaultSwapServer, isTrue);
  });

  test('an invalid server is returned to the editor, not reported', () async {
    when(() => setServer.execute(any())).thenAnswer(
      (_) async => const Err(SwapsInvalidServerFailure('Invalid server')),
    );
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.load();

    final invalid = await cubit.setSwapServer('not a host');

    expect(invalid, isA<SwapsInvalidServerFailure>());
    expect(cubit.state.failure, isNull);
    expect(cubit.state.swapServer, SwapServer.mainnetDefault);
  });
}
