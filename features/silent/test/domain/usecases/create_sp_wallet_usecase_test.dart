import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_backend_config.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/create_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/set_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/usecases/stop_sp_scan_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../sp_fakes.dart';

class _MockSettingsRepository extends Mock implements Preferences {}

SettingsEntity _settings({
  bool? isSuperuser = true,
  bool? isDevModeEnabled = true,
}) => const SettingsEntity(
  environment: Environment.testnet,
  bitcoinUnit: BitcoinUnit.sats,
  currencyCode: 'USD',
  isSuperuser: null,
).copyWith(isSuperuser: isSuperuser, isDevModeEnabled: isDevModeEnabled);

void main() {
  late MockGetSpSecretUsecase secretUsecase;
  late _MockSettingsRepository settingsRepo;
  late FakeSpAccountRepository accountRepo;
  late FakeSpBackendConfigRepository configRepo;
  late FakeSpAutoScanRepository autoScanRepo;
  late CreateSpWalletUsecase usecase;

  CreateSpWalletUsecase build() => CreateSpWalletUsecase(
    getSpSecretUsecase: secretUsecase,
    settingsRepository: settingsRepo,
    repository: accountRepo,
    files: accountRepo,
    configRepository: configRepo,
    setSpAutoScanUsecase: SetSpAutoScanUsecase(
      repository: autoScanRepo,
      scanSpWalletUsecase: ScanSpWalletUsecase(
        getSpFeatureGateUsecase: FakeSpFeatureGateUsecase(),
        repository: accountRepo,
        configRepository: configRepo,
      ),
      stopSpScanUsecase: StopSpScanUsecase(repository: accountRepo),
    ),
  );

  Future<Result<void, SilentFailure>> run({bool scanFromNow = false}) =>
      usecase.execute(
        network: BitcoinNetwork.testnet,
        blindbitUrl: 'http://blindbit.example',
        electrumUrl: 'tcp://electrum.example:50001',
        scanFromNow: scanFromNow,
      );

  setUpAll(() => registerFallbackValue(BitcoinNetwork.testnet));

  setUp(() async {
    secretUsecase = MockGetSpSecretUsecase();
    final secret = await spSecret();
    settingsRepo = _MockSettingsRepository();
    // hasSessionValue false so create actually reaches createFromSecret.
    accountRepo = FakeSpAccountRepository(hasSessionValue: false);
    configRepo = FakeSpBackendConfigRepository();
    autoScanRepo = FakeSpAutoScanRepository();

    when(() => settingsRepo.fetch()).thenAnswer((_) async => Ok(_settings()));
    when(() => secretUsecase.execute(any()))
        .thenAnswer((_) async => Ok(secret));
    usecase = build();
  });

  test(
    'metadata recovery respects the parent, session and revocation',
    () async {
      final secret = await spSecret();
      Future<Result<void, SilentFailure>> recover(
        Fingerprint parent,
        bool live,
      ) => usecase.execute(
        network: BitcoinNetwork.testnet,
        blindbitUrl: 'http://blindbit.example',
        electrumUrl: 'tcp://electrum.example:50001',
        scanFromNow: false,
        recovery: (parent: parent, current: () => live, birthdayHeight: null),
      );

      accountRepo.accountDir = false;
      expect(await recover(secret.id, false), isA<Err>());
      expect(await recover(Fingerprint('deadbeef'), true), isA<Err>());
      accountRepo.sentinel = true;
      expect(await recover(secret.id, true), isA<Err>());
      expect(accountRepo.sentinel, isTrue);
      expect(accountRepo.createCount, 0);
      accountRepo.sentinel = false;
      accountRepo.accountDir = true;
      expect(await recover(secret.id, true), isA<Err>());
      expect(accountRepo.createCount, 0);
      accountRepo.accountDir = false;
      expect(await recover(secret.id, true), isA<Ok>());
      expect(accountRepo.createCount, 1);
      expect(accountRepo.startScanCount, 0);
      final saved = await configRepo.fetch();
      expect(saved, isA<Ok<SpBackendConfig?, SilentFailure>>());
      if (saved case Ok(:final value)) expect(value?.minScanAmountSat, 0);
    },
  );

  test('a recovery keeps the birthday its backup recorded', () async {
    final secret = await spSecret();
    accountRepo.accountDir = false;
    accountRepo.currentBlockHeightValue = 912345;

    final result = await usecase.execute(
      network: BitcoinNetwork.testnet,
      blindbitUrl: 'http://blindbit.example',
      electrumUrl: 'tcp://electrum.example:50001',
      scanFromNow: false,
      recovery: (
        parent: secret.id,
        current: () => true,
        birthdayHeight: 850000,
      ),
    );

    expect(result, isA<Ok<void, SilentFailure>>());
    // Kept for the start chooser; nothing is scanned by the restore itself.
    expect(accountRepo.startScanCount, 0);
    expect(configRepo.birthday, 850000);
  });

  group('CreateSpWalletUsecase gates', () {
    test(
      'regtest active refuses creation before custody or backend access',
      () async {
        when(() => settingsRepo.fetch()).thenAnswer(
          (_) async =>
              Ok(_settings().copyWith(environment: Environment.regtest)),
        );
        final result = await run();
        expect((result as Err).failure, isA<SilentUnsupportedNetwork>());
        verifyZeroInteractions(secretUsecase);
        expect(accountRepo.createCount, 0);
      },
    );

    test(
      'regtest requested refuses creation before custody or backend access',
      () async {
        final directory = await Directory.systemTemp.createTemp('sp-refusal-');
        log = Logger.replace(directory: directory);
        addTearDown(() async {
          await log.flush();
          await directory.delete(recursive: true);
        });
        final result = await usecase.execute(
          network: BitcoinNetwork.regtest,
          blindbitUrl: 'http://blindbit.example',
          electrumUrl: 'tcp://electrum.example:50001',
          scanFromNow: false,
        );
        expect((result as Err).failure, isA<SilentUnsupportedNetwork>());
        verifyZeroInteractions(secretUsecase);
        expect(accountRepo.createCount, 0);
        expect((await log.readLogs()).map((row) => row.split('\t')[2]), [
          'Capability refused feature=sp reason=unsupported',
        ]);
      },
    );

    test(
      'refuses with SilentRequiresSuperuser when superuser is off',
      () async {
        when(() => settingsRepo.fetch())
            .thenAnswer((_) async => Ok(_settings(isSuperuser: false)));

        final result = await run();

        expect(result, isA<Err<void, SilentFailure>>());
        expect((result as Err).failure, isA<SilentRequiresSuperuser>());
        expect(
          accountRepo.createCount,
          0,
          reason: 'no create on a gated setup',
        );
      },
    );

    test('refuses with SilentRequiresDevMode when dev mode is off', () async {
      when(() => settingsRepo.fetch())
          .thenAnswer((_) async => Ok(_settings(isDevModeEnabled: false)));

      final result = await run();

      expect((result as Err).failure, isA<SilentRequiresDevMode>());
      expect(accountRepo.createCount, 0);
    });

    test('checks superuser before dev mode', () async {
      when(() => settingsRepo.fetch()).thenAnswer(
        (_) async => Ok(_settings(isSuperuser: false, isDevModeEnabled: false)),
      );

      final result = await run();

      expect(
        (result as Err).failure,
        isA<SilentRequiresSuperuser>(),
        reason: 'the superuser gate is evaluated first',
      );
    });
  });

  group('CreateSpWalletUsecase double-setup', () {
    test(
      'refuses with SilentAlreadySetUp when a config is stored and no sentinel',
      () async {
        await configRepo.save(
          SpBackendConfig(
            network: BitcoinNetwork.testnet,
            blindbitUrl: 'http://existing.example',
            electrumUrl: 'tcp://existing.example:50001',
          ),
        );

        final result = await run();

        expect((result as Err).failure, isA<SilentAlreadySetUp>());
        expect(
          accountRepo.createCount,
          0,
          reason: 'never recreate over a wallet',
        );
      },
    );

    test('a failed config read refuses rather than creating over a wallet', () async {
      // Folding the read failure to "no config" would defeat the guard above
      // and let this create run over a live wallet, re-seeding its scan cursor.
      configRepo.readShouldFail = true;

      final result = await run();

      expect((result as Err).failure, isA<SilentUnexpected>());
      expect(accountRepo.createCount, 0);
    });

    test(
      'a corrupt stored config does not block setup (counts as absent)',
      () async {
        configRepo.failFetch = true;

        final result = await run();

        expect(result, isA<Ok<void, SilentFailure>>());
        expect(accountRepo.createCount, 1);
      },
    );
  });

  group('CreateSpWalletUsecase stale-sentinel cleanup', () {
    test(
      'wipes the stale account dir, then creates and persists the config',
      () async {
        accountRepo.sentinel = true; // a prior revoke left a sentinel behind

        final result = await run();

        expect(result, isA<Ok<void, SilentFailure>>());
        expect(accountRepo.sentinel, isFalse, reason: 'stale dir was wiped');
        expect(accountRepo.createCount, 1);
        expect(
          (await configRepo.fetch()),
          isA<Ok<SpBackendConfig?, SilentFailure>>().having(
            (r) => (r as Ok).value,
            'config',
            isNotNull,
          ),
        );
      },
    );

    test(
      'refuses with SilentSetupCleanupFailed when the stale wipe throws',
      () async {
        accountRepo.sentinel = true;
        accountRepo.wipeShouldFail = true;

        final result = await run();

        expect((result as Err).failure, isA<SilentSetupCleanupFailed>());
        expect(
          accountRepo.createCount,
          0,
          reason: 'no create if cleanup failed',
        );
      },
    );
  });

  group('CreateSpWalletUsecase secret + create failures', () {
    test('looks the secret up on the network being set up', () async {
      await run();

      verify(() => secretUsecase.execute(BitcoinNetwork.testnet)).called(1);
    });

    test('forwards a secret lookup failure and never creates', () async {
      when(() => secretUsecase.execute(any()))
          .thenAnswer((_) async => const Err(SilentUnexpected()));

      final result = await run();

      expect((result as Err).failure, isA<SilentUnexpected>());
      expect(accountRepo.createCount, 0);
    });

    test('maps a createFromSecret throw to SilentUnexpected', () async {
      accountRepo.createShouldFail = true;

      final result = await run();

      expect((result as Err).failure, isA<SilentUnexpected>());
    });

    test('rolls the config back on a createFromSecret throw so retry is not '
        'wedged by SilentAlreadySetUp', () async {
      accountRepo.createShouldFail = true;

      final result = await run();

      expect((result as Err).failure, isA<SilentUnexpected>());
      final stored =
          (await configRepo.fetch()) as Ok<SpBackendConfig?, SilentFailure>;
      expect(
        stored.value,
        isNull,
        reason:
            'a failed first-time setup must leave no persisted config, '
            'else the next setup hits the double-setup guard',
      );
    });

    test('a save failure returns Err and never reaches create', () async {
      configRepo.saveShouldFail = true;

      final result = await run();

      expect((result as Err).failure, isA<SilentUnexpected>());
      expect(accountRepo.createCount, 0, reason: 'save is before create');
    });

    test(
      'a secret lookup throw returns Err (execute is total, does not throw)',
      () async {
        when(() => secretUsecase.execute(any()))
            .thenThrow(Exception('secret read failed'));

        final result = await run();

        final failure = (result as Err).failure;
        expect(failure, isA<SilentUnexpected>());
        expect(
          failure.logMessage,
          'SP wallet create failed',
          reason:
              'the block opens the account from the secret, so nothing caught may be '
              'written to the exportable log',
        );
        expect(accountRepo.createCount, 0);
      },
    );

    test('happy path returns Ok and persists the checked config', () async {
      final result = await run();

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(accountRepo.createCount, 1);
      final stored =
          (await configRepo.fetch()) as Ok<SpBackendConfig?, SilentFailure>;
      expect(stored.value?.network, BitcoinNetwork.testnet);
      expect(stored.value?.blindbitUrl, 'http://blindbit.example');
    });
  });

  group('CreateSpWalletUsecase setup status', () {
    test('is not set up before create', () {
      expect(configRepo.isSetUpNow, isFalse);
    });

    test('is set up synchronously once create returns Ok', () async {
      final result = await run();

      expect(result, isA<Ok<void, SilentFailure>>());
      // The route gate reads this synchronously, so it has to be true by the
      // time the caller navigates, not a few turns later.
      expect(configRepo.isSetUpNow, isTrue);
    });

    test('stays not set up when create fails', () async {
      accountRepo.createShouldFail = true;

      final result = await run();

      expect(result, isA<Err<void, SilentFailure>>());
      expect(configRepo.isSetUpNow, isFalse);
    });
  });

  group('CreateSpWalletUsecase scanning from now', () {
    test('scanFromNow starts the scanner at the live tip', () async {
      accountRepo.currentBlockHeightValue = 912345;

      final result = await run(scanFromNow: true);

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(accountRepo.startScanCount, 1);
      expect(accountRepo.lastScanStartHeight, 912345);
      // The user's own start, so it is recorded and resumes after a restart.
      expect(accountRepo.lastScanWasAutomatic, isFalse);
    });

    // A wallet deleted with scanning off must not come back as one that never
    // scans.
    test('scanFromNow turns scanning back on', () async {
      await autoScanRepo.save(isEnabled: false);

      await run(scanFromNow: true);

      expect(autoScanRepo.isEnabledNow, isTrue);
      expect(autoScanRepo.stored, isTrue);
    });

    test('scanFromNow records the tip as the wallet birthday', () async {
      accountRepo.currentBlockHeightValue = 912345;

      await run(scanFromNow: true);

      expect(configRepo.birthday, 912345);
    });

    test('without scanFromNow no birthday is recorded', () async {
      accountRepo.currentBlockHeightValue = 912345;

      await run();

      expect(configRepo.birthday, isNull);
    });

    test('without scanFromNow nothing is scanned', () async {
      accountRepo.currentBlockHeightValue = 912345;

      final result = await run();

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(accountRepo.startScanCount, 0);
      expect(accountRepo.lastScanStartHeight, isNull);
    });

    test('a tip read throw still returns Ok, the wallet exists', () async {
      accountRepo.currentBlockHeightShouldFail = true;

      final result = await run(scanFromNow: true);

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(accountRepo.createCount, 1);
      expect(accountRepo.startScanCount, 0);
    });
  });
}
