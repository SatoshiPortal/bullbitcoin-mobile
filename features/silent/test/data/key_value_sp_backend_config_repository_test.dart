import 'dart:async';
import 'dart:io';

import 'package:silent/src/data/key_value_sp_backend_config_repository.dart';
import 'package:silent/src/domain/entities/sp_backend_config.dart';
import 'package:silent/src/domain/repositories/sp_backend_config_repository.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secrets/testing.dart';
import 'package:primitives/primitives.dart';
import 'package:mocktail/mocktail.dart';
import 'package:silent/src/domain/usecases/check_sp_wallet_setup_usecase.dart';
import 'package:silent/src/data/datasources/sp_account_files_datasource.dart';
import 'package:silent/src/data/sp_account_files_repository.dart';
import 'package:silent/src/data/sp_storage_names.dart';
import 'package:silent/src/domain/silent_send_link_availability.dart';
import 'package:silent/src/domain/sp_session_guard.dart';
import 'package:silent/src/domain/usecases/revoke_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/create_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/ensure_sp_session_usecase.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';
import 'package:preferences/preferences.dart';

import '../sp_fakes.dart';

class _SuspendedStorage extends FakeSecureStoragePlatform {
  Completer<String?>? pending;

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) => pending?.future ?? super.read(key: key, options: options);
}

class _Documents extends SpAccountFilesDatasource {
  final Directory directory;

  _Documents(this.directory);

  @override
  Future<String> dataDir() async => directory.path;
}

class _LocalFiles extends _Documents {
  final deleting = Completer<void>();
  final finishDelete = Completer<void>();

  _LocalFiles(super.directory);

  @override
  Future<void> deleteAccountDir() async {
    deleting.complete();
    await finishDelete.future;
    await super.deleteAccountDir();
  }
}

class _Settings extends Mock implements Preferences {}

class _CreatingAccount extends FakeSpAccountRepository {
  final enteredCursor = Completer<void>();
  final cursor = Completer<Result<int, SilentFailure>>();

  _CreatingAccount() : super(hasSessionValue: false);

  @override
  Future<Result<int, SilentFailure>> currentBlockHeight() {
    enteredCursor.complete();
    return cursor.future;
  }
}

void main() {
  group('KeyValueSpBackendConfigRepository storage boundary', () {
    KeyValueSpBackendConfigRepository build(
      FakeSecureStoragePlatform storage,
    ) => KeyValueSpBackendConfigRepository(storage: spKeychain(storage));

    SpBackendConfig config({BitcoinNetwork network = BitcoinNetwork.regtest}) =>
        SpBackendConfig(
          network: network,
          blindbitUrl: 'http://blindbit.example',
          electrumUrl: 'tcp://electrum.example:50001',
        );

    test(
      'permission denied cannot prove local revocation absent or cleared',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'sp-link-protected-',
        );
        addTearDown(() => root.delete(recursive: true));
        final directory = await Directory('${root.path}/docs').create();
        final files = SpAccountFilesRepository(files: _Documents(directory));
        final accountDir = await Directory(
          '${directory.path}/${SpStorageNames.accountName}',
        ).create();
        final repo = build(FakeSecureStoragePlatform());
        addTearDown(repo.close);
        expect(await repo.fetch(), isA<Ok>());
        final setup = CheckSpWalletSetupUsecase(
          configRepository: repo,
          files: files,
        );
        expect(
          (await setup.checkLink(
            BitcoinNetwork.testnet,
            enabled: true,
          )).fold((v) => v, (_) => null),
          SilentSendLinkAvailability.absent,
        );
        expect(await files.preserveRevocation(), isA<Ok>());
        Future<void> chmod(Directory target, String mode) async => expect(
          (await Process.run('chmod', [mode, target.path])).exitCode,
          0,
        );
        await chmod(directory, '000');
        try {
          expect(
            await setup.checkLink(BitcoinNetwork.testnet, enabled: true),
            isA<Err>(),
          );
          expect(await files.clearRevocationReceipt(), isA<Err>());
          expect(await files.accountDirExists(), isA<Err>());
        } finally {
          await chmod(directory, '700');
        }
        expect(
          (await files.hasRevocation()).fold((v) => v, (_) => null),
          isTrue,
        );
        expect(await files.clearRevocationReceipt(), isA<Ok>());
        await File('${accountDir.path}/${SpStorageNames.revokedSentinelFile}')
            .create();
        await chmod(accountDir, '000');
        try {
          expect(
            await setup.checkLink(BitcoinNetwork.testnet, enabled: true),
            isA<Err>(),
          );
        } finally {
          await chmod(accountDir, '700');
        }
      },
    );

    for (final (scenario, failCreate, interrupted) in [
      ('until create succeeds, not optional cursor work', false, false),
      ('legacy sentinel cleanup and create rollback', true, false),
      (
        'interruption before replacement commit, then a clean retry',
        false,
        true,
      ),
    ]) {
      test('receipt survives $scenario', () async {
        final directory = await Directory.systemTemp.createTemp(
          'sp-link-setup-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final accountDir = await Directory(
          '${directory.path}/${SpStorageNames.accountName}',
        ).create();
        final sentinel = File(
          '${accountDir.path}/${SpStorageNames.revokedSentinelFile}',
        );
        final files = SpAccountFilesRepository(files: _Documents(directory));
        if (failCreate) {
          // Simulate an installation that predates the external receipt.
          await sentinel.writeAsString('legacy');
        } else {
          expect(await files.writeRevokedSentinel(), isA<Ok>());
          expect(await files.deleteAccountDir(), isA<Ok>());
        }
        final account = _CreatingAccount()..createShouldFail = failCreate;
        final secret = await spSecret();
        final getSecret = MockGetSpSecretUsecase();
        when(() => getSecret.execute(BitcoinNetwork.testnet))
            .thenAnswer((_) async => Ok(secret));
        final settings = _Settings();
        when(settings.fetch).thenAnswer(
          (_) async => const Ok(
            SettingsEntity(
              environment: Environment.testnet,
              bitcoinUnit: BitcoinUnit.sats,
              currencyCode: 'CAD',
              isSuperuser: true,
              isDevModeEnabled: true,
            ),
          ),
        );
        final storage = FakeSecureStoragePlatform();
        final repo = build(storage);
        addTearDown(repo.close);
        if (interrupted) {
          // Simulate process death after native creation but before the
          // replacement commit: config and partial files both survived.
          await accountDir.create();
          final unfinished = File('${accountDir.path}/unfinished');
          await unfinished.create();
          expect(
            await repo.save(config(network: BitcoinNetwork.testnet)),
            isA<Ok>(),
          );
          final reopened = build(storage);
          addTearDown(reopened.close);
          final reopenedFiles = SpAccountFilesRepository(
            files: _Documents(directory),
          );
          final probe = CheckSpWalletSetupUsecase(
            configRepository: reopened,
            files: reopenedFiles,
          );
          expect((await probe.execute()).fold((v) => v, (_) => null), isFalse);
          final open = EnsureSpSessionUsecase(
            getSpFeatureGateUsecase: FakeSpFeatureGateUsecase(),
            repository: account,
            files: reopenedFiles,
            configRepository: reopened,
            getSpSecretUsecase: getSecret,
          );
          expect(
            await open.execute(),
            isA<Ok>().having((v) => v.value, 'session', isNull),
          );
          verifyNever(() => getSecret.execute(BitcoinNetwork.testnet));
        }
        final guard = SpSessionGuard();
        addTearDown(guard.close);
        final create = CreateSpWalletUsecase(
          guard: guard,
          getSpSecretUsecase: getSecret,
          settingsRepository: settings,
          repository: account,
          files: files,
          configRepository: repo,
          scanSpWalletUsecase: ScanSpWalletUsecase(
            getSpFeatureGateUsecase: FakeSpFeatureGateUsecase(),
            repository: account,
          ),
        );
        final creating = create.execute(
          network: BitcoinNetwork.testnet,
          blindbitUrl: 'http://blindbit.example',
          electrumUrl: 'tcp://electrum.example:50001',
          scanFromNow: !failCreate,
        );
        final reader = CheckSpWalletSetupUsecase(
          configRepository: repo,
          files: SpAccountFilesRepository(files: _Documents(directory)),
        );
        if (failCreate) {
          expect(await creating, isA<Err>());
          expect(await sentinel.exists(), isFalse);
          expect(
            (await reader.checkLink(
              BitcoinNetwork.testnet,
              enabled: true,
            )).fold((v) => v, (_) => null),
            SilentSendLinkAvailability.revoked,
          );
        } else {
          await Future.any<void>([
            account.enteredCursor.future,
            creating.then<void>(
              (result) =>
                  fail('Setup finished before cursor: ${result.runtimeType}'),
            ),
          ]);
          final beforeCursor = await reader.checkLink(
            BitcoinNetwork.testnet,
            enabled: true,
          );
          account.cursor.complete(
            const Err(SilentUnexpected('optional cursor stopped')),
          );
          expect(await creating, isA<Ok>());
          expect((await reader.execute()).fold((v) => v, (_) => null), isTrue);
          expect(await File('${accountDir.path}/unfinished').exists(), isFalse);
          expect(
            beforeCursor.fold((v) => v, (_) => null),
            SilentSendLinkAvailability.available,
          );
        }
      });
    }

    test(
      'revoke with a stored config and no account dir leaves a durable receipt',
      () async {
        final storage = FakeSecureStoragePlatform();
        final repo = build(storage);
        addTearDown(repo.close);
        final directory = await Directory.systemTemp.createTemp(
          'sp-link-no-dir-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final files = SpAccountFilesRepository(files: _Documents(directory));
        final guard = SpSessionGuard();
        addTearDown(guard.close);
        final account = FakeSpAccountRepository(hasSessionValue: false);
        expect(await repo.save(config()), isA<Ok>());
        final usecase = RevokeSpWalletUsecase(
          repository: account,
          files: files,
          configRepository: repo,
          guard: guard,
        );
        expect(await usecase.execute(), isA<Ok>());
        expect(await usecase.execute(), isA<Ok>());
        final reopened = build(storage);
        addTearDown(reopened.close);
        expect(
          await reopened.fetch(),
          isA<Ok<SpBackendConfig?, SilentFailure>>().having(
            (v) => v.value,
            'deleted configuration',
            isNull,
          ),
        );
        final setup = CheckSpWalletSetupUsecase(
          configRepository: reopened,
          files: SpAccountFilesRepository(files: _Documents(directory)),
        );
        expect(
          (await setup.checkLink(
            BitcoinNetwork.regtest,
            enabled: true,
          )).fold((v) => v, (_) => null),
          SilentSendLinkAvailability.revoked,
        );
      },
    );

    test('a closed gate does not turn unread, pending or failed config into absence', () async {
      final storage = _SuspendedStorage();
      final repo = build(storage);
      addTearDown(repo.close);
      final files = MockSpAccountRepository();
      when(files.hasRevocation).thenAnswer((_) async => const Ok(false));
      final setup = CheckSpWalletSetupUsecase(
        configRepository: repo,
        files: files,
      );
      Future<Result<SilentSendLinkAvailability, SilentFailure>> closedGate() =>
          setup.checkLink(BitcoinNetwork.regtest, enabled: false);
      final unread = await closedGate();
      expect(await repo.fetch(), isA<Ok>());
      final absent = await closedGate();
      final pending = Completer<String?>();
      storage.pending = pending;
      final read = repo.fetch();
      final during = await closedGate();
      pending.completeError(Exception('configuration read failed'));
      expect(await read, isA<Err>());
      final failed = await closedGate();
      storage.pending = null;
      expect(await repo.save(config()), isA<Ok>());
      expect(
        await closedGate(),
        isA<Ok<SilentSendLinkAvailability, SilentFailure>>().having(
          (v) => v.value,
          'closed gate with known config',
          SilentSendLinkAvailability.absent,
        ),
      );
      expect(
        (await setup.checkLink(
          BitcoinNetwork.testnet,
          enabled: true,
        )).fold((v) => v, (_) => null),
        SilentSendLinkAvailability.absent,
      );
      expect(
        (await setup.checkLink(
          BitcoinNetwork.regtest,
          enabled: true,
        )).fold((v) => v, (_) => null),
        SilentSendLinkAvailability.available,
      );
      for (final inconclusive in [unread, during, failed]) {
        expect(inconclusive, isA<Err>());
      }
      expect(
        absent,
        isA<Ok<SilentSendLinkAvailability, SilentFailure>>().having(
          (v) => v.value,
          'missing key',
          SilentSendLinkAvailability.absent,
        ),
      );
    });

    for (final (name, contents) in [('empty', ''), ('corrupt', '{')]) {
      test('a stored $name config is corruption, not a missing key', () async {
        final storage = FakeSecureStoragePlatform(
          entries: {'sp_backend_config': contents},
        );
        final repo = build(storage);
        addTearDown(repo.close);
        expect(
          await repo.fetch(),
          isA<Err<SpBackendConfig?, SilentFailure>>().having(
            (v) => v.failure,
            'failure',
            isA<SilentConfigInvalid>(),
          ),
        );
        expect(repo.observedNetwork, isA<Err>());
        final files = MockSpAccountRepository();
        when(files.hasRevocation).thenAnswer((_) async => const Ok(false));
        final setup = CheckSpWalletSetupUsecase(
          configRepository: repo,
          files: files,
        );
        expect(
          await setup.checkLink(BitcoinNetwork.regtest, enabled: false),
          isA<Err>(),
        );
      });
    }

    test('a suspended reread invalidates earlier certain absence', () async {
      final storage = _SuspendedStorage();
      final repo = build(storage);
      addTearDown(repo.close);
      expect(await repo.fetch(), isA<Ok>());
      expect(repo.observedNetwork, isA<Ok>());
      final pending = Completer<String?>();
      storage.pending = pending;
      final read = repo.fetch();
      final whileReading = repo.observedNetwork;
      pending.completeError(Exception('keystore read failed'));
      expect(await read, isA<Err>());
      expect(whileReading, isNull);
      expect(repo.observedNetwork, isA<Err>());
    });

    test('a revoke sentinel does not authorize Bitcoin fallback', () async {
      final repo = build(FakeSecureStoragePlatform());
      addTearDown(repo.close);
      final directory = await Directory.systemTemp.createTemp(
        'sp-link-revocation-',
      );
      addTearDown(() => directory.delete(recursive: true));
      await Directory('${directory.path}/${SpStorageNames.accountName}')
          .create();
      final datasource = _LocalFiles(directory);
      final files = SpAccountFilesRepository(files: datasource);
      final guard = SpSessionGuard();
      addTearDown(guard.close);
      expect(await repo.save(config()), isA<Ok>());
      final account = MockSpAccountRepository();
      when(() => account.hasSession).thenReturn(false);
      final setup = CheckSpWalletSetupUsecase(
        configRepository: repo,
        files: files,
        guard: guard,
      );
      final revoke = RevokeSpWalletUsecase(
        repository: account,
        files: files,
        configRepository: repo,
        guard: guard,
      );
      Future<SilentSendLinkAvailability> availability(
        CheckSpWalletSetupUsecase check, {
        bool enabled = true,
      }) async =>
          (await check.checkLink(
            BitcoinNetwork.regtest,
            enabled: enabled,
          )).fold(
            (value) => value,
            (failure) => fail(failure.runtimeType.toString()),
          );
      expect(await availability(setup), SilentSendLinkAvailability.available);
      final pending = revoke.execute();
      await datasource.deleting.future;
      expect(await availability(setup), SilentSendLinkAvailability.revoked);
      expect(
        await availability(setup, enabled: false),
        SilentSendLinkAvailability.revoked,
      );
      expect(
        await files.hasRevokedSentinel(),
        isA<Ok<bool, SilentFailure>>().having(
          (value) => value.value,
          'sentinel',
          true,
        ),
      );
      datasource.finishDelete.complete();
      expect(await pending, isA<Ok>());
      final reopened = CheckSpWalletSetupUsecase(
        configRepository: repo,
        files: SpAccountFilesRepository(files: _LocalFiles(directory)),
      );
      expect(await availability(reopened), SilentSendLinkAvailability.revoked);
      expect(
        await files.hasRevokedSentinel(),
        isA<Ok<bool, SilentFailure>>().having(
          (value) => value.value,
          'sentinel',
          false,
        ),
      );
      expect(await files.clearRevocationReceipt(), isA<Ok>());
      expect(await availability(reopened), SilentSendLinkAvailability.absent);
    });

    test('fetch returns Err when the storage read throws', () async {
      final result = await build(
        FakeSecureStoragePlatform(locked: true, writesFail: true),
      ).fetch();

      final failure = (result as Err<SpBackendConfig?, SilentFailure>).failure;
      expect(failure, isA<SilentUnexpected>());
      expect(failure.logMessage, contains('SP backend config read failed'));
    });

    test('save returns Err when the storage write throws', () async {
      final result = await build(
        FakeSecureStoragePlatform(locked: true, writesFail: true),
      ).save(config());

      final failure = (result as Err<void, SilentFailure>).failure;
      expect(failure, isA<SilentUnexpected>());
      expect(failure.logMessage, contains('SP backend config save failed'));
    });

    test('delete returns Err when the storage delete throws', () async {
      final result = await build(
        FakeSecureStoragePlatform(locked: true, writesFail: true),
      ).delete();

      final failure = (result as Err<void, SilentFailure>).failure;
      expect(failure, isA<SilentUnexpected>());
      expect(failure.logMessage, contains('SP backend config delete failed'));
    });

    test('fetch reports corrupt stored json as SilentConfigInvalid', () async {
      final storage = FakeSecureStoragePlatform();
      storage.entries['sp_backend_config'] = 'not json';

      final result = await build(storage).fetch();

      final failure = (result as Err<SpBackendConfig?, SilentFailure>).failure;
      expect(failure, isA<SilentConfigInvalid>());
    });

    test('fetchOrNull folds a corrupt config to absent but keeps a read '
        'failure as Err', () async {
      // Setup overwrites a corrupt config, so it reads as absent. A keystore
      // that cannot be read is not the same as "no wallet".
      final storage = FakeSecureStoragePlatform();
      storage.entries['sp_backend_config'] = 'not json';

      expect(
        (await build(storage).fetchOrNull()
                as Ok<SpBackendConfig?, SilentFailure>)
            .value,
        isNull,
      );
      expect(
        await build(FakeSecureStoragePlatform(locked: true, writesFail: true))
            .fetchOrNull(),
        isA<Err<SpBackendConfig?, SilentFailure>>(),
      );
    });

    test('save then fetch round-trips the config', () async {
      final repo = build(FakeSecureStoragePlatform());

      expect(await repo.save(config()), isA<Ok<void, SilentFailure>>());
      final result = await repo.fetch();

      expect((result as Ok<SpBackendConfig?, SilentFailure>).value, config());
    });

    test('link admission distinguishes cold, absent, failed and revoked without keychain access', () async {
      final storage = FakeSecureStoragePlatform();
      final repo = build(storage);
      addTearDown(repo.close);
      final files = MockSpAccountRepository();
      when(files.hasRevocation).thenAnswer((_) async => const Ok(false));
      final usecase = CheckSpWalletSetupUsecase(
        configRepository: repo,
        files: files,
      );
      const network = BitcoinNetwork.testnet;
      Future<void> expectLink(Object expected) async {
        final reads = storage.reads;
        expect(await usecase.checkLink(network, enabled: true), expected);
        expect(
          storage.reads,
          reads,
          reason: 'links must not enter the keychain',
        );
      }

      await expectLink(isA<Err<SilentSendLinkAvailability, SilentFailure>>());
      expect(await repo.fetch(), isA<Ok<SpBackendConfig?, SilentFailure>>());
      await expectLink(
        isA<Ok<SilentSendLinkAvailability, SilentFailure>>().having(
          (v) => v.value,
          'value',
          SilentSendLinkAvailability.absent,
        ),
      );

      expect(
        await repo.save(
          SpBackendConfig(
            network: network,
            blindbitUrl: 'http://blindbit.example',
            electrumUrl: 'tcp://electrum.example:50001',
          ),
        ),
        isA<Ok<void, SilentFailure>>(),
      );
      await expectLink(
        isA<Ok<SilentSendLinkAvailability, SilentFailure>>().having(
          (v) => v.value,
          'value',
          SilentSendLinkAvailability.available,
        ),
      );
      when(files.hasRevocation).thenAnswer((_) async => const Ok(true));
      await expectLink(
        isA<Ok<SilentSendLinkAvailability, SilentFailure>>().having(
          (v) => v.value,
          'value',
          SilentSendLinkAvailability.revoked,
        ),
      );
      when(files.hasRevocation)
          .thenAnswer((_) async => const Err(SilentUnexpected('sentinel I/O')));
      await expectLink(isA<Err<SilentSendLinkAvailability, SilentFailure>>());

      storage.locked = true;
      expect(await repo.fetch(), isA<Err<SpBackendConfig?, SilentFailure>>());
      await expectLink(isA<Err<SilentSendLinkAvailability, SilentFailure>>());
      storage.locked = false;
      storage.entries['sp_backend_config'] = 'not json';
      expect(await repo.fetch(), isA<Err<SpBackendConfig?, SilentFailure>>());
      await expectLink(isA<Err<SilentSendLinkAvailability, SilentFailure>>());
    });
  });
}
