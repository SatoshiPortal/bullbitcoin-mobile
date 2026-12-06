import 'dart:async';

import 'package:silent/src/domain/entities/sp_backend_kind.dart';
import 'package:silent/src/domain/entities/sp_backend_defaults.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/ports/sp_backend_probe_port.dart';
import 'package:silent/src/domain/repositories/sp_backend_config_repository.dart';
import 'package:silent/src/domain/usecases/get_sp_backend_defaults_usecase.dart';
import 'package:silent/src/domain/usecases/load_sp_backend_config_usecase.dart';
import 'package:silent/src/domain/usecases/test_sp_backend_usecase.dart';
import 'package:silent/src/domain/usecases/update_sp_backend_config_usecase.dart';
import 'package:silent/src/presentation/sp_connection_status.dart';
import 'package:silent/src/domain/usecases/watch_sp_notification_log_usecase.dart';
import 'package:silent/src/domain/entities/sp_backend_config.dart';
import 'package:silent/src/domain/sp_config.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/entities/sp_notif_log.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/presentation/sp_notification_console_text.dart';
import 'package:silent/src/presentation/sp_settings_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockRecreateSpWalletUsecase extends Mock
    implements UpdateSpBackendConfigUsecase {}

class _MockWatchSpNotificationLogUsecase extends Mock
    implements WatchSpNotificationLogUsecase {}

class _MockSpBackendConfigRepository extends Mock
    implements SpBackendConfigRepository {}

class _MockSpBackendProbe extends Mock implements SpBackendProbePort {}

SpNotifLogLine _line(SpNotification notification) =>
    SpNotifLogLine(time: DateTime(2026, 6, 24), notification: notification);

void main() {
  setUpAll(() {
    registerFallbackValue(BitcoinNetwork.regtest);
    registerFallbackValue(SpBackendKind.blindbit);
  });

  // Stub the mock repo's backend test to run the injected blindbit/electrum
  // probes, mirroring the real adapter's try/catch mapping.
  void stubTestBackend(
    _MockSpBackendProbe probe, {
    Future<void> Function({required String url})? testBlindbit,
    Future<void> Function({required String url})? testElectrum,
  }) {
    when(() => probe.testBackend(any(), any())).thenAnswer((inv) async {
      final kind = inv.positionalArguments[0] as SpBackendKind;
      final url = inv.positionalArguments[1] as String;
      try {
        switch (kind) {
          case SpBackendKind.blindbit:
            await (testBlindbit ?? (({required String url}) async {}))(
              url: url,
            );
          case SpBackendKind.electrum:
            await (testElectrum ?? (({required String url}) async {}))(
              url: url,
            );
        }
        return const Ok<void, SilentFailure>(null);
      } catch (e) {
        return Err<void, SilentFailure>(
          SilentBackendUnreachable('SP backend test failed ($url): $e'),
        );
      }
    });
  }

  late _MockWatchSpNotificationLogUsecase logUsecase;
  late StreamController<SpNotifLogLine> logController;
  late _MockRecreateSpWalletUsecase recreateUsecase;

  SpSettingsCubit build({
    List<SpNotifLogLine> seed = const [],
    Future<void> Function({required String url})? testBlindbit,
    Future<void> Function({required String url})? testElectrum,
    _MockSpBackendConfigRepository? repository,
  }) {
    when(() => logUsecase.execute())
        .thenReturn((log: seed, updates: logController.stream));
    final configRepo = repository ?? _MockSpBackendConfigRepository();
    final probe = _MockSpBackendProbe();
    when(
      () => configRepo.fetch(),
    ).thenAnswer((_) async => const Ok<SpBackendConfig?, SilentFailure>(null));
    when(() => probe.fetchRegtestDefaults()).thenAnswer(
      (_) async => const Ok<SpBackendDefaults, SilentFailure>(
        SpBackendDefaults(
          blindbitUrl: 'http://127.0.0.1:8000',
          electrumUrl: 'tcp://127.0.0.1:50001',
        ),
      ),
    );
    stubTestBackend(
      probe,
      testBlindbit: testBlindbit,
      testElectrum: testElectrum,
    );
    recreateUsecase = _MockRecreateSpWalletUsecase();
    return SpSettingsCubit(
      updateSpBackendConfigUsecase: recreateUsecase,
      watchNotificationLogUsecase: logUsecase,
      testSpBackendUsecase: TestSpBackendUsecase(probe: probe),
      loadSpBackendConfigUsecase: LoadSpBackendConfigUsecase(
        configRepository: configRepo,
      ),
      // No build define decides what this test sees.
      getSpBackendDefaultsUsecase: GetSpBackendDefaultsUsecase(
        probe: probe,
        resolveRegtestProfile: () => null,
      ),
    );
  }

  void stubRecreate({SilentFailure? failure}) {
    final stub = when(
      () => recreateUsecase.execute(
        network: any(named: 'network'),
        blindbitUrl: any(named: 'blindbitUrl'),
        electrumUrl: any(named: 'electrumUrl'),
        fetchConcurrencyFactor: any(named: 'fetchConcurrencyFactor'),
        matchConcurrencyFactor: any(named: 'matchConcurrencyFactor'),
      ),
    );
    if (failure != null) {
      stub.thenAnswer((_) async => Err<bool, SilentFailure>(failure));
    } else {
      stub.thenAnswer((_) async => const Ok<bool, SilentFailure>(true));
    }
  }

  void verifyNeverRecreate() {
    verifyNever(
      () => recreateUsecase.execute(
        network: any(named: 'network'),
        blindbitUrl: any(named: 'blindbitUrl'),
        electrumUrl: any(named: 'electrumUrl'),
        fetchConcurrencyFactor: any(named: 'fetchConcurrencyFactor'),
        matchConcurrencyFactor: any(named: 'matchConcurrencyFactor'),
      ),
    );
  }

  setUp(() {
    logUsecase = _MockWatchSpNotificationLogUsecase();
    logController = StreamController<SpNotifLogLine>.broadcast();
  });

  tearDown(() => logController.close());

  group('SpSettingsCubit', () {
    test(
      'initial state is a placeholder until initialized from a network',
      () async {
        final cubit = build();
        // Construction does not block on backend defaults: URLs are empty until
        // initFromNetwork or setNetwork provides the network to load.
        expect(cubit.state.network, BitcoinNetwork.mainnet);
        expect(cubit.state.blindbitUrl, isEmpty);
        expect(cubit.state.isFetchingDefaults, isTrue);

        await cubit.setNetwork(BitcoinNetwork.regtest);

        expect(cubit.state.blindbitUrl, 'http://127.0.0.1:8000');
        expect(cubit.state.electrumUrl, 'tcp://127.0.0.1:50001');
        expect(cubit.state.isFetchingDefaults, isFalse);
        await cubit.close();
      },
    );

    test('setNetwork to regtest pre-fills default URLs', () async {
      final cubit = build();
      await cubit.setNetwork(BitcoinNetwork.mainnet);
      expect(
        cubit.state.blindbitUrl,
        SpConfig.staticDefaults(BitcoinNetwork.mainnet)!.blindbitUrl,
      );

      await cubit.setNetwork(BitcoinNetwork.regtest);

      expect(cubit.state.network, BitcoinNetwork.regtest);
      expect(cubit.state.blindbitUrl, 'http://127.0.0.1:8000');
      expect(cubit.state.electrumUrl, 'tcp://127.0.0.1:50001');
      await cubit.close();
    });

    test(
      'initFromNetwork loads the stored custom config over defaults',
      () async {
        when(() => logUsecase.execute())
            .thenReturn((log: const [], updates: logController.stream));
        final configRepo = _MockSpBackendConfigRepository();
        final probe = _MockSpBackendProbe();
        when(() => configRepo.fetch()).thenAnswer(
          (_) async => Ok<SpBackendConfig?, SilentFailure>(
            SpBackendConfig(
              network: BitcoinNetwork.mainnet,
              blindbitUrl: 'https://custom.blindbit',
              electrumUrl: 'ssl://custom.electrum:50002',
            ),
          ),
        );
        when(() => probe.fetchRegtestDefaults()).thenAnswer(
          (_) async => const Ok<SpBackendDefaults, SilentFailure>(
            SpBackendDefaults(
              blindbitUrl: 'http://127.0.0.1:8000',
              electrumUrl: 'tcp://127.0.0.1:50001',
            ),
          ),
        );
        stubTestBackend(probe);
        final cubit = SpSettingsCubit(
          updateSpBackendConfigUsecase: _MockRecreateSpWalletUsecase(),
          watchNotificationLogUsecase: logUsecase,
          testSpBackendUsecase: TestSpBackendUsecase(probe: probe),
          loadSpBackendConfigUsecase: LoadSpBackendConfigUsecase(
            configRepository: configRepo,
          ),
          // No build define decides what this test sees.
          getSpBackendDefaultsUsecase: GetSpBackendDefaultsUsecase(
            probe: probe,
            resolveRegtestProfile: () => null,
          ),
        );

        await cubit.initFromNetwork(BitcoinNetwork.regtest);

        expect(cubit.state.network, BitcoinNetwork.mainnet);
        expect(cubit.state.blindbitUrl, 'https://custom.blindbit');
        expect(cubit.state.electrumUrl, 'ssl://custom.electrum:50002');
        await cubit.close();
      },
    );
  });

  group('SpSettingsCubit console', () {
    test('seeds console from the buffered log', () async {
      final cubit = build(seed: [_line(const SpScanStarted(1, 2))]);
      expect(cubit.state.console.map((l) => l.notification.consoleText), [
        'ScanStarted 1 -> 2',
      ]);
      await cubit.close();
    });

    test('appends new lines from the stream', () async {
      final cubit = build();
      expect(cubit.state.console, isEmpty);

      logController.add(_line(SpNewOutput('abc', Sats.fromInt(100))));
      await Future.delayed(Duration.zero);

      expect(cubit.state.console.map((l) => l.notification.consoleText), [
        'NewOutput abc 100sat',
      ]);
      await cubit.close();
    });

    test('console survives a network change', () async {
      final cubit = build(seed: [_line(const SpScanCompleted())]);
      await cubit.setNetwork(BitcoinNetwork.mainnet);
      expect(cubit.state.console.map((l) => l.notification.consoleText), [
        'ScanCompleted',
      ]);
      await cubit.close();
    });

    test('clearConsole empties the console', () async {
      final cubit = build(seed: [_line(const SpScanCompleted())]);
      cubit.clearConsole();
      expect(cubit.state.console, isEmpty);
      await cubit.close();
    });
  });

  group('SpSettingsCubit saveBackendConfig', () {
    test('success sets saved and clears isSaving', () async {
      final cubit = build();
      stubRecreate();
      // Fill the URLs from the regtest defaults, then pass both connection
      // tests so canSave is satisfied.
      await cubit.setNetwork(BitcoinNetwork.regtest);
      await cubit.testBlindbit();
      await cubit.testElectrum();
      expect(cubit.state.canSave, isTrue);

      await cubit.saveBackendConfig();

      expect(cubit.state.saved, isTrue);
      expect(cubit.state.isSaving, isFalse);
      verify(
        () => recreateUsecase.execute(
          network: BitcoinNetwork.regtest,
          blindbitUrl: 'http://127.0.0.1:8000',
          electrumUrl: 'tcp://127.0.0.1:50001',
          fetchConcurrencyFactor: SpConfig.defaultFetchConcurrencyFactor,
          matchConcurrencyFactor: SpConfig.defaultMatchConcurrencyFactor,
        ),
      ).called(1);
      await cubit.close();
    });

    test(
      'a throwing recreate usecase sets error and clears isSaving',
      () async {
        final cubit = build();
        stubRecreate(failure: const SilentUnexpected('recreate failed'));
        await cubit.setNetwork(BitcoinNetwork.regtest);
        await cubit.testBlindbit();
        await cubit.testElectrum();

        await cubit.saveBackendConfig();

        expect(cubit.state.error, isA<SilentUnexpected>());
        expect(cubit.state.isSaving, isFalse);
        expect(cubit.state.saved, isFalse);
        await cubit.close();
      },
    );

    test(
      'rollback failure reloads the persisted config without probing',
      () async {
        final repository = _MockSpBackendConfigRepository();
        var probes = 0;
        final cubit = build(
          repository: repository,
          testBlindbit: ({required url}) async {
            probes++;
          },
          testElectrum: ({required url}) async {
            probes++;
          },
        );
        stubRecreate(failure: const SilentBackendRollbackFailed());
        await cubit.setNetwork(BitcoinNetwork.regtest);
        await cubit.testBlindbit();
        await cubit.testElectrum();
        final persisted = SpBackendConfig(
          network: BitcoinNetwork.regtest,
          blindbitUrl: 'http://persisted.example',
          electrumUrl: 'tcp://persisted.example:50001',
          fetchConcurrencyFactor: 3,
          matchConcurrencyFactor: 4,
          minScanAmountSat: 42,
        );
        when(() => repository.fetch()).thenAnswer((_) async => Ok(persisted));

        await cubit.saveBackendConfig();

        expect(cubit.state.error, isA<SilentBackendRollbackFailed>());
        expect(cubit.state.blindbitUrl, persisted.blindbitUrl);
        expect(cubit.state.electrumUrl, persisted.electrumUrl);
        expect(cubit.state.fetchConcurrencyFactor, 3);
        expect(cubit.state.matchConcurrencyFactor, 4);
        expect(cubit.state.minScanAmountSat, 42);
        expect(cubit.state.canSave, isFalse);
        expect(probes, 2);
        await cubit.close();
      },
    );

    test('the canSave gate no-ops and never calls recreate when tests have not '
        'passed', () async {
      final cubit = build();
      stubRecreate();
      await cubit.setNetwork(BitcoinNetwork.regtest);
      // No testBlindbit()/testElectrum(): the conn tests stay untested.
      expect(cubit.state.canSave, isFalse);

      await cubit.saveBackendConfig();

      verifyNeverRecreate();
      expect(cubit.state.saved, isFalse);
      expect(cubit.state.isSaving, isFalse);
      await cubit.close();
    });
  });

  group('SpSettingsCubit connection tests', () {
    test(
      'a failed blindbit connection test stores the error and blocks save',
      () async {
        final cubit = build(
          testBlindbit: ({required String url}) async =>
              throw Exception('blindbit down'),
        );
        stubRecreate();
        await cubit.setNetwork(BitcoinNetwork.regtest);

        await cubit.testBlindbit();
        await cubit.testElectrum();

        expect(cubit.state.blindbitStatus, SpConnectionStatus.failed);
        expect(
          cubit.state.blindbitStatusError,
          isA<SilentBackendUnreachable>(),
        );
        expect(cubit.state.electrumStatus, SpConnectionStatus.ok);
        expect(cubit.state.canSave, isFalse);

        await cubit.saveBackendConfig();

        verifyNeverRecreate();
        await cubit.close();
      },
    );

    test(
      'a failed electrum connection test stores the error and blocks save',
      () async {
        final cubit = build(
          testElectrum: ({required String url}) async =>
              throw Exception('electrum down'),
        );
        stubRecreate();
        await cubit.setNetwork(BitcoinNetwork.regtest);

        await cubit.testBlindbit();
        await cubit.testElectrum();

        expect(cubit.state.electrumStatus, SpConnectionStatus.failed);
        expect(
          cubit.state.electrumStatusError,
          isA<SilentBackendUnreachable>(),
        );
        expect(cubit.state.blindbitStatus, SpConnectionStatus.ok);
        expect(cubit.state.canSave, isFalse);

        await cubit.saveBackendConfig();

        verifyNeverRecreate();
        await cubit.close();
      },
    );
  });
}
