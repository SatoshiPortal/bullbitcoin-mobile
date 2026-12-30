import 'dart:async';

import 'package:swaps/src/switchable_swap_engine.dart';
import 'package:preferences/preferences.dart';
import 'package:swaps/src/domain/swap_server_setting_repository.dart';
import 'package:swaps/src/swap_engine_switcher.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/src/domain/swap_server_control.dart';
import 'package:swaps/swaps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockSwapServerSettingRepository extends Mock
    implements SwapServerSettingRepository {}

class _MockSettingsRepository extends Mock implements Preferences {}

class _MockSwapEngineSwitcher extends Mock implements SwapEngineSwitcher {}

class _MockSwapStore extends Mock implements SwapStore {}

class _MockBoltz extends Mock implements BoltzSwapRepository {}

class _MockWatcher extends Mock implements SwapWatcher {}

void main() {
  late _MockSwapServerSettingRepository serverSettings;
  late _MockSettingsRepository settingsRepository;
  late _MockSwapEngineSwitcher switcher;
  late _MockSwapStore swaps;
  late SwapServerControl usecase;

  setUpAll(() => registerFallbackValue(SwapServer.mainnetDefault));

  void stubEnvironment(Environment environment) =>
      when(() => settingsRepository.fetch()).thenAnswer(
        (_) async => Ok(
          SettingsEntity(
            environment: environment,
            bitcoinUnit: BitcoinUnit.sats,
            currencyCode: 'USD',
          ),
        ),
      );

  setUp(() {
    serverSettings = _MockSwapServerSettingRepository();
    settingsRepository = _MockSettingsRepository();
    switcher = _MockSwapEngineSwitcher();
    swaps = _MockSwapStore();
    when(() => swaps.ongoing()).thenAnswer((_) async => const Ok([]));
    when(() => serverSettings.save(any(), isTestnet: any(named: 'isTestnet')))
        .thenAnswer((_) async {});
    when(() => serverSettings.fetch(isTestnet: any(named: 'isTestnet')))
        .thenAnswer(
          (invocation) async => SwapServer.defaultFor(
            isTestnet: invocation.namedArguments[#isTestnet] as bool,
          ),
        );
    when(
      () => switcher.rebuild(
        environment: any(named: 'environment'),
        waitForCompletion: true,
      ),
    ).thenAnswer((_) async => const Ok(null));
    stubEnvironment(Environment.mainnet);
    usecase = SwapServerControl(
      swapServerSettingRepository: serverSettings,
      settingsRepository: settingsRepository,
      swapEngineSwitcher: switcher,
      swapStore: swaps,
    );
  });

  SwapsFailure? failureOf(Result<SwapServer, SwapsFailure> result) =>
      switch (result) {
        Ok() => null,
        Err(:final failure) => failure,
      };

  test('stores a valid server and moves the engine onto it', () async {
    final result = await usecase.setServer('https://boltz.example.com/v2');

    expect(failureOf(result), isNull);
    final saved = verify(
      () => serverSettings.save(captureAny(), isTestnet: false),
    ).captured.single;
    expect((saved as SwapServer).host, 'boltz.example.com/v2');
    verify(
      () => switcher.rebuild(
        environment: NetworkEnv.mainnet,
        waitForCompletion: true,
      ),
    ).called(1);
  });

  test('settings wait for a slow rebuild after saving the server', () async {
    final provider = _MockBoltz();
    final watcher = _MockWatcher();
    final updates = StreamController<Swap>.broadcast();
    when(() => provider.isTestnet).thenReturn(false);
    when(() => provider.environment).thenReturn(NetworkEnv.mainnet);
    when(() => provider.updates).thenAnswer((_) => updates.stream);
    when(() => provider.serverConnection)
        .thenAnswer((_) => const Stream.empty());
    when(() => provider.close()).thenAnswer((_) async {});
    when(() => watcher.stop()).thenAnswer((_) async => const Ok(null));
    when(() => watcher.drained).thenAnswer((_) => Future.value());
    when(() => watcher.start()).thenAnswer((_) async {});
    when(() => watcher.isRunning).thenReturn(true);
    final engine = SwitchableSwapEngine((store: swaps, boltz: provider));
    final entered = Completer<void>();
    final release = Completer<void>();
    final realSwitcher = SwapEngineSwitcher(
      settingsRepository: settingsRepository,
      engine: engine,
      swapWatcher: watcher,
      build: ({required environment}) async {
        entered.complete();
        await release.future;
        return (store: swaps, boltz: provider);
      },
    );
    final saving = SwapServerControl(
      swapServerSettingRepository: serverSettings,
      settingsRepository: settingsRepository,
      swapEngineSwitcher: realSwitcher,
      swapStore: swaps,
    );
    var returned = false;
    final result = saving.setServer('https://boltz.example.com/v2').then((
      value,
    ) {
      returned = true;
      return value;
    });
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await result;
      await realSwitcher.dispose();
      await updates.close();
    });
    await entered.future;
    verify(() => serverSettings.save(any(), isTestnet: false)).called(1);
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(
      returned,
      isFalse,
      reason: 'Saving succeeded; a slow active rebuild is not a busy-server refusal',
    );
    release.complete();
    expect(failureOf(await result), isNull);
    verify(() => watcher.start()).called(1);
  });

  test('stores a testnet server under testnet', () async {
    stubEnvironment(Environment.testnet);

    final result = await usecase.setServer('boltz.example.com/v2');

    expect(failureOf(result), isNull);
    verify(() => serverSettings.save(any(), isTestnet: true)).called(1);
    verify(
      () => switcher.rebuild(
        environment: NetworkEnv.testnet,
        waitForCompletion: true,
      ),
    ).called(1);
  });

  test('stores the basic authentication with the server', () async {
    const credentials = SwapServerCredentials(username: 'u', password: 'p');

    final result = await usecase.setServer(
      'boltz.example.com',
      credentials: credentials,
    );

    expect(failureOf(result), isNull);
    final saved = verify(
      () => serverSettings.save(captureAny(), isTestnet: false),
    ).captured.single;
    expect((saved as SwapServer).host, 'boltz.example.com/v2');
    expect(saved.credentials, credentials);
  });

  test('keeps basic authentication on the default server', () async {
    const credentials = SwapServerCredentials(username: 'u', password: 'p');

    final result = await usecase.setServer('', credentials: credentials);

    expect(failureOf(result), isNull);
    final saved = verify(
      () => serverSettings.save(captureAny(), isTestnet: false),
    ).captured.single;
    expect((saved as SwapServer).host, SwapServer.mainnetDefault.host);
    expect(saved.credentials, credentials);
  });

  test('refuses a username that basic authentication cannot carry', () async {
    final result = await usecase.setServer(
      'boltz.example.com',
      credentials: const SwapServerCredentials(username: 'a:b', password: 'p'),
    );

    expect(failureOf(result), isA<SwapsInvalidServerFailure>());
    verifyNever(
      () => serverSettings.save(any(), isTestnet: any(named: 'isTestnet')),
    );
  });

  test('refuses an address it cannot parse', () async {
    final result = await usecase.setServer('not a host');

    expect(failureOf(result), isA<SwapsInvalidServerFailure>());
    verifyNever(
      () => serverSettings.save(any(), isTestnet: any(named: 'isTestnet')),
    );
    verifyNever(
      () => switcher.rebuild(
        environment: any(named: 'environment'),
        waitForCompletion: true,
      ),
    );
  });

  test('refuses a plaintext server on mainnet', () async {
    final result = await usecase.setServer('http://10.0.2.2:9001/v2');

    expect(failureOf(result), isA<SwapsInvalidServerFailure>());
    verifyNever(
      () => serverSettings.save(any(), isTestnet: any(named: 'isTestnet')),
    );
  });

  test('allows a plaintext server on testnet', () async {
    stubEnvironment(Environment.testnet);

    final result = await usecase.setServer('http://10.0.2.2:9001/v2');

    expect(failureOf(result), isNull);
  });

  Swap openSwap(DateTime creationTime) => Swap.lnReceive(
    id: 'open-1',
    keyIndex: 0,
    type: SwapType.lightningToLiquid,
    status: SwapStatus.pending,
    network: LiquidNetwork.mainnet,
    creationTime: creationTime,
    receiveWalletId: 'w',
    invoice: 'lnbc1',
  );

  test('refuses a change while swaps on the current server are open', () async {
    when(() => swaps.ongoing()).thenAnswer(
      (_) async =>
          Ok([openSwap(DateTime.now().subtract(const Duration(hours: 2)))]),
    );

    final result = await usecase.setServer('boltz.example.com/v2');

    expect(failureOf(result), isA<SwapsBusyFailure>());
    verifyNever(
      () => serverSettings.save(any(), isTestnet: any(named: 'isTestnet')),
    );
    verifyNever(
      () => switcher.rebuild(
        environment: any(named: 'environment'),
        waitForCompletion: true,
      ),
    );
  });

  test(
    'new credentials for the same server are stored while swaps are open',
    () async {
      when(() => swaps.ongoing()).thenAnswer(
        (_) async =>
            Ok([openSwap(DateTime.now().subtract(const Duration(hours: 2)))]),
      );
      const credentials = SwapServerCredentials(username: 'u', password: 'p');

      final result = await usecase.setServer('', credentials: credentials);

      expect(failureOf(result), isNull);
      final saved = verify(
        () => serverSettings.save(captureAny(), isTestnet: false),
      ).captured.single;
      expect((saved as SwapServer).host, SwapServer.mainnetDefault.host);
      expect(saved.credentials, credentials);
      verify(
        () => switcher.rebuild(
          environment: NetworkEnv.mainnet,
          waitForCompletion: true,
        ),
      ).called(1);
    },
  );

  test('a swap older than a day does not pin the server', () async {
    when(() => swaps.ongoing()).thenAnswer(
      (_) async =>
          Ok([openSwap(DateTime.now().subtract(const Duration(days: 2)))]),
    );

    final result = await usecase.setServer('boltz.example.com/v2');

    expect(failureOf(result), isNull);
    verify(
      () => switcher.rebuild(
        environment: NetworkEnv.mainnet,
        waitForCompletion: true,
      ),
    ).called(1);
  });

  test('a failed write is a storage failure and leaves the engine', () async {
    when(() => serverSettings.save(any(), isTestnet: any(named: 'isTestnet')))
        .thenThrow(const SwapServerSettingException());

    final result = await usecase.setServer('boltz.example.com/v2');

    expect(failureOf(result), isA<SwapsStorageFailure>());
    verifyNever(
      () => switcher.rebuild(
        environment: any(named: 'environment'),
        waitForCompletion: true,
      ),
    );
  });
  test(
    'regtest refuses server edits before preferences or engine mutation',
    () async {
      stubEnvironment(Environment.regtest);
      final result = await usecase.setServer('https://other.example/v2');
      expect(failureOf(result), isA<SwapsUnsupportedNetworkFailure>());
      verifyZeroInteractions(serverSettings);
      verifyZeroInteractions(swaps);
      verifyZeroInteractions(switcher);
    },
  );
}
