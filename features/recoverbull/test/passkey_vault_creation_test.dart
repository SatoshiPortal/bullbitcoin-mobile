import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/src/data/mappers/encrypted_vault_mapper.dart';
import 'package:bull_recoverbull/src/data/secrets_vault_repository.dart';
import 'package:bull_recoverbull/src/domain/entities/attempt_observation.dart';
import 'package:bull_recoverbull/src/domain/entities/backup_monitoring.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_backup_policy.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_ceremony.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_server_keys.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_key_fetch.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_provider.dart';
import 'package:bull_recoverbull/src/domain/repositories/attempt_monitoring_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/backup_metadata_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/google_drive_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_session_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/passkey_authenticator_port.dart';
import 'package:bull_recoverbull/src/domain/repositories/vault_repository.dart';
import 'package:bull_recoverbull/src/domain/usecases/complete_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_and_store_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/delete_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/export_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/fetch_vault_key_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/list_drive_vaults_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_backup_settings_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_vault_session_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/open_key_server_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/passkey_ceremony_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/pick_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/read_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/restore_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/save_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/test_vault_usecase.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_cubit.dart';
import 'package:convert/convert.dart' as convert;
import 'package:file_system/file_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:recoverbull/recoverbull.dart';
import 'package:secrets/secrets.dart' as custody;
import 'package:secrets/testing.dart';

void main() {
  const rpId = 'passkey-demo.ethicnology.com';
  final backupId = List<int>.generate(32, (i) => i + 1);
  final credentialId = List<int>.generate(16, (i) => 0x40 + i);
  final context = VaultContext(
    fingerprint: Fingerprint('73c5da0a'),
    network: BitcoinNetwork.regtest,
  );
  final settings = BackupSettings(
    server: Uri.parse('http://fixture.onion'),
    permissionGranted: true,
    monitoringEnabled: true,
    generation: 1,
  );

  group('repository contract', () {
    late custody.Secrets secrets;
    late SecretsVaultRepository vaults;

    setUp(() async {
      FakeSecureStoragePlatform().install();
      secrets = custody.Secrets(
        authority: unlockedSessionAuthority(),
        scratchDirectory: () async => '.',
      );
      ok(
        await secrets.import(
          words: '${'abandon ' * 11}about'.split(' '),
          language: custody.Language.english,
        ),
      );
      vaults = SecretsVaultRepository(secrets);
    });

    test(
      'seals a version 2 vault under the exact backup id and BIP85 key',
      () async {
        final backup = ok(
          await vaults.createPasskey(
            context,
            backupId: backupId,
            passkey: VaultPasskey(rpId: rpId, credentialId: credentialId),
          ),
        );

        expect(backup.vault.isPasskey, isTrue);
        expect(backup.vault.id, convert.hex.encode(backupId));
        expect(
          backup.vault.passkey,
          VaultPasskey(rpId: rpId, credentialId: credentialId),
        );
        expect(backup.key.hex, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(backup.context, same(context));

        final plaintext = jsonDecode(
          utf8.decode(
            RecoverBull.restoreBackup(
              backup: PasskeyBackup.fromJson(
                EncryptedVaultMapper.fromEntity(backup.vault).toFile(),
              ),
              backupKey: convert.hex.decode(backup.key.hex),
            ),
          ),
        );
        expect(plaintext['mnemonic'], hasLength(12));
      },
    );
  });

  group('creation orchestration', () {
    late List<String> events;
    late _RecordingPort port;
    late _RecordingVaults vaults;
    late _RecordingMetadata metadata;
    late _RecordingMonitoring monitoring;
    late _RecordingServer server;
    late _RecordingFiles files;
    late CreateAndStoreVaultUsecase store;

    setUp(() {
      events = [];
      port = _RecordingPort(events)..answer = _registration();
      vaults = _RecordingVaults(events);
      metadata = _RecordingMetadata(events, settings);
      monitoring = _RecordingMonitoring(events);
      server = _RecordingServer(events);
      files = _RecordingFiles(events);
      store = CreateAndStoreVaultUsecase(
        CreateVaultUsecase(vaults, _Wallets(context)),
        SaveVaultUsecase(files, _Drive()),
        metadata,
        monitoring,
        FetchVaultKeyUsecase(monitoring),
        _ceremony(port),
        Random(42),
      );
    });

    Future<Result<VaultCompletion, RecoverBullFailure>> execute() =>
        store.executeWithPasskey(
          settings: settings,
          server: server,
          provider: VaultProvider.customLocation,
        );

    test(
      'runs registration, BIP85 seal, monitoring, store and save in order',
      () async {
        final result = await execute();

        expect(result, isA<Ok<VaultCompletion, RecoverBullFailure>>());
        expect(events, [
          'register',
          'seal',
          'monitor',
          'settings',
          'store',
          'save',
          'markStored',
        ]);
        expect(port.backupId, hasLength(32));
        expect(vaults.backupId, port.backupId);
        expect(vaults.passkey?.rpId, rpId);
        expect(vaults.passkey?.credentialId, credentialId);
        expect(server.stores, 1);
        expect(server.storedVault?.isPasskey, isTrue);
        expect(files.saves, 1);
      },
    );

    test(
      'the sealed file id is the generated backup id, not the mnemonic',
      () async {
        final result = ok(await execute());

        expect(
          convert.hex.encode(present(port.backupId, 'backup id')),
          result.vault.id,
        );
        expect(
          convert.hex.encode(present(vaults.backupId, 'sealed backup id')),
          result.vault.id,
        );
        expect(result.vault.isPasskey, isTrue);
      },
    );

    test('two creations use distinct 32-byte backup ids', () async {
      final first = ok(await execute());
      final firstId = convert.hex.encode(present(port.backupId, 'first id'));
      final second = ok(await execute());
      final secondId = convert.hex.encode(present(port.backupId, 'second id'));

      expect(firstId, hasLength(64));
      expect(first.vault.id, firstId);
      expect(second.vault.id, secondId);
      expect(secondId, isNot(firstId));
      expect(first.vault.id, isNot(second.vault.id));
      expect(port.registers, 2);
    });

    test(
      'a cancelled passkey never seals, monitors, stores or saves',
      () async {
        port.answer = const Err(VaultPasskeyUnavailableFailure());

        expect(
          await execute(),
          isA<Err<VaultCompletion, RecoverBullFailure>>(),
        );
        expect(events, ['register']);
        expect(vaults.backupId, isNull);
        expect(monitoring.registers, 0);
        expect(server.stores, 0);
        expect(files.saves, 0);
      },
    );

    test('a seal failure stops before monitoring and store', () async {
      vaults.answer = const Err(VaultStorageFailure());

      expect(await execute(), isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(events, ['register', 'seal']);
      expect(monitoring.registers, 0);
      expect(server.stores, 0);
      expect(files.saves, 0);
    });

    test(
      'a monitoring failure stops before the current-context reread',
      () async {
        monitoring.registerAnswer = const Err(VaultStorageFailure());

        expect(
          await execute(),
          isA<Err<VaultCompletion, RecoverBullFailure>>(),
        );
        expect(events, ['register', 'seal', 'monitor']);
        expect(server.stores, 0);
        expect(files.saves, 0);
      },
    );

    test('a changed context stops before store and save', () async {
      metadata.settingsAnswer = Ok(
        BackupSettings(
          server: settings.server,
          permissionGranted: true,
          monitoringEnabled: true,
          generation: 2,
        ),
      );

      expect(await execute(), isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(events, ['register', 'seal', 'monitor', 'settings']);
      expect(server.stores, 0);
      expect(files.saves, 0);
    });

    test('a store failure leaves no pending save', () async {
      server.storeAnswer = const Err(VaultStorageFailure());

      expect(await execute(), isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(store.hasPendingProviderSave, isFalse);
      expect(files.saves, 0);
    });

    test('a rejected acknowledgement registers but never seals', () async {
      final protectedStore = CreateAndStoreVaultUsecase(
        CreateVaultUsecase(
          vaults,
          _Wallets(
            VaultContext(
              fingerprint: context.fingerprint,
              network: BitcoinNetwork.regtest,
              hasPassphrase: true,
            ),
          ),
        ),
        SaveVaultUsecase(files, _Drive()),
        metadata,
        monitoring,
        FetchVaultKeyUsecase(monitoring),
        _ceremony(port),
        Random(7),
      );

      expect(
        await protectedStore.executeWithPasskey(
          settings: settings,
          server: server,
          provider: VaultProvider.customLocation,
        ),
        isA<Err<VaultCompletion, RecoverBullFailure>>(),
      );
      expect(events, ['register']);
      expect(vaults.backupId, isNull);
      expect(server.stores, 0);
      expect(files.saves, 0);
    });

    test('a provider failure retries only the provider write', () async {
      files.succeed = false;
      expect(await execute(), isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(store.hasPendingProviderSave, isTrue);
      expect(server.stores, 1);
      expect(files.saves, 1);

      files.succeed = true;
      final retried = ok(await store.retryProviderSave());

      expect(retried.vault.isPasskey, isTrue);
      expect(port.registers, 1);
      expect(server.stores, 1);
      expect(files.saves, 2);
      expect(store.hasPendingProviderSave, isFalse);
    });

    test('closing after a successful store trashes through the keys', () async {
      final pending = server.pendingStore =
          Completer<Result<void, RecoverBullFailure>>();
      final saving = execute();
      await server.started.future;
      store.close();
      pending.complete(const Ok(null));

      expect(await saving, isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(server.trashes, 1);
      expect(server.trashedWithKeys, isTrue);
      expect(files.saves, 0);
    });

    test('close clears the pending provider save', () async {
      files.succeed = false;
      await execute();
      expect(store.hasPendingProviderSave, isTrue);

      store.close();
      expect(store.hasPendingProviderSave, isFalse);
      expect(
        await store.retryProviderSave(),
        isA<Err<VaultCompletion, RecoverBullFailure>>(),
      );
    });

    test(
      'a missing passkey ceremony is refused without side effects',
      () async {
        final withoutPasskeys = CreateAndStoreVaultUsecase(
          CreateVaultUsecase(vaults, _Wallets(context)),
          SaveVaultUsecase(files, _Drive()),
          metadata,
          monitoring,
          FetchVaultKeyUsecase(monitoring),
        );

        expect(
          await withoutPasskeys.executeWithPasskey(
            settings: settings,
            server: server,
            provider: VaultProvider.customLocation,
          ),
          isA<Err<VaultCompletion, RecoverBullFailure>>(),
        );
        expect(events, isEmpty);
      },
    );
  });

  group('passphrase acknowledgement', () {
    test(
      'a protected wallet needs the same acknowledgement as version 1',
      () async {
        final events = <String>[];
        final vaults = _RecordingVaults(events);
        final create = CreateVaultUsecase(
          vaults,
          _Wallets(
            VaultContext(
              fingerprint: context.fingerprint,
              network: BitcoinNetwork.regtest,
              hasPassphrase: true,
            ),
          ),
        );
        final passkey = VaultPasskey(rpId: rpId, credentialId: credentialId);

        expect(
          await create.executeWithPasskey(backupId: backupId, passkey: passkey),
          isA<Err<VaultBackup, RecoverBullFailure>>(),
        );
        expect(vaults.backupId, isNull);

        expect(
          ok(
            await create.executeWithPasskey(
              backupId: backupId,
              passkey: passkey,
              passphraseWarningAccepted: true,
            ),
          ).vault.id,
          convert.hex.encode(backupId),
        );
        expect(events, ['seal']);
      },
    );

    test('a missing wallet is refused before sealing', () async {
      final events = <String>[];
      final vaults = _RecordingVaults(events);
      final create = CreateVaultUsecase(vaults, _MissingWallet());

      expect(
        await create.executeWithPasskey(
          backupId: backupId,
          passkey: VaultPasskey(rpId: rpId, credentialId: credentialId),
        ),
        isA<Err<VaultBackup, RecoverBullFailure>>(),
      );
      expect(events, isEmpty);
    });
  });

  group('session and cubit', () {
    late VaultFlowCubit cubit;

    setUp(() {
      final events = <String>[];
      final port = _RecordingPort(events)..answer = _registration();
      final vaults = _RecordingVaults(events);
      final metadata = _RecordingMetadata(events, settings);
      final monitoring = _RecordingMonitoring(events);
      final server = _RecordingServer(events);
      final files = _RecordingFiles(events);
      final complete = CompleteVaultUsecase(
        TestVaultUsecase(vaults, _Wallets(context)),
        RestoreVaultUsecase(vaults, _Wallets(context)),
        metadata,
        monitoring,
      );
      final session = ManageVaultSessionUsecase(
        metadata,
        OpenKeyServerUsecase(metadata, _Sessions(server)),
        FetchVaultKeyUsecase(monitoring),
        CreateAndStoreVaultUsecase(
          CreateVaultUsecase(vaults, _Wallets(context)),
          SaveVaultUsecase(files, _Drive()),
          metadata,
          monitoring,
          FetchVaultKeyUsecase(monitoring),
          _ceremony(port),
          Random(11),
        ),
        complete,
      );
      cubit = VaultFlowCubit(
        ManageBackupSettingsUsecase(metadata, const VaultStorageFailure()),
        (
          pick: PickVaultUsecase(files),
          list: ListDriveVaultsUsecase(_Drive()),
          select: ReadDriveVaultUsecase(_Drive()),
          delete: DeleteDriveVaultUsecase(_Drive()),
          export: ExportDriveVaultUsecase(files, _Drive()),
        ),
        session,
        complete,
        unavailable: const VaultStorageFailure(),
        passkeyAvailable: true,
      );
    });

    tearDown(() => cubit.close());

    test(
      'a successful cubit creation publishes only the vault result',
      () async {
        expect(cubit.passkeyAvailable, isTrue);

        await cubit.createWithPasskey(VaultProvider.customLocation);

        final completion = present(cubit.state.completion, 'completion');
        expect(completion.vault.isPasskey, isTrue);
        expect(cubit.state.vault?.isPasskey, isTrue);
        expect(cubit.state.failure, isNull);
        expect(cubit.state.busy, isFalse);
      },
    );

    test(
      'a cancelled passkey publishes one typed failure and no vault',
      () async {
        await cubit.createWithPasskey(VaultProvider.customLocation);
        expect(cubit.state.completion, isNotNull);

        cubit.clearFailure();
        final failing = _cancelledCubit(settings, context);
        await failing.createWithPasskey(VaultProvider.customLocation);

        expect(failing.state.failure, isA<VaultPasskeyUnavailableFailure>());
        expect(failing.state.completion, isNull);
        expect(failing.state.vault, isNull);
        expect(failing.state.busy, isFalse);
        await failing.close();
      },
    );
  });
}

PasskeyCeremonyUsecase _ceremony(_RecordingPort port) => PasskeyCeremonyUsecase(
  const PasskeyBackupPolicy(
    debug: true,
    android: true,
    network: BitcoinNetwork.regtest,
  ),
  port,
  random: Random(3),
);

Result<PasskeyRegistration, RecoverBullFailure> _registration() => Ok(
  PasskeyRegistration(
    credentialId: List<int>.generate(16, (i) => 0x40 + i),
    prfOutput: List<int>.generate(32, (i) => 0xa0 + i),
  ),
);

VaultFlowCubit _cancelledCubit(BackupSettings settings, VaultContext context) {
  final events = <String>[];
  final port = _RecordingPort(events)
    ..answer = const Err(VaultPasskeyUnavailableFailure());
  final vaults = _RecordingVaults(events);
  final metadata = _RecordingMetadata(events, settings);
  final monitoring = _RecordingMonitoring(events);
  final server = _RecordingServer(events);
  final files = _RecordingFiles(events);
  final complete = CompleteVaultUsecase(
    TestVaultUsecase(vaults, _Wallets(context)),
    RestoreVaultUsecase(vaults, _Wallets(context)),
    metadata,
    monitoring,
  );
  return VaultFlowCubit(
    ManageBackupSettingsUsecase(metadata, const VaultStorageFailure()),
    (
      pick: PickVaultUsecase(files),
      list: ListDriveVaultsUsecase(_Drive()),
      select: ReadDriveVaultUsecase(_Drive()),
      delete: DeleteDriveVaultUsecase(_Drive()),
      export: ExportDriveVaultUsecase(files, _Drive()),
    ),
    ManageVaultSessionUsecase(
      metadata,
      OpenKeyServerUsecase(metadata, _Sessions(server)),
      FetchVaultKeyUsecase(monitoring),
      CreateAndStoreVaultUsecase(
        CreateVaultUsecase(vaults, _Wallets(context)),
        SaveVaultUsecase(files, _Drive()),
        metadata,
        monitoring,
        FetchVaultKeyUsecase(monitoring),
        _ceremony(port),
        Random(11),
      ),
      complete,
    ),
    complete,
    unavailable: const VaultStorageFailure(),
    passkeyAvailable: true,
  );
}

T ok<T, F extends Failure>(Result<T, F> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final failure) => fail('unexpected failure: ${failure.runtimeType}'),
};

/// Rejects a missing value with the test's own failure instead of an unchecked
/// postfix assertion.
T present<T>(T? value, String what) => switch (value) {
  final value? => value,
  null => fail('$what was not recorded'),
};

final class _RecordingPort implements PasskeyAuthenticatorPort {
  _RecordingPort(this.events);
  final List<String> events;
  List<int>? backupId;
  int registers = 0;
  Result<PasskeyRegistration, RecoverBullFailure> answer = const Err(
    VaultPasskeyUnavailableFailure(),
  );

  @override
  Future<Result<PasskeyRegistration, RecoverBullFailure>> register({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> prfSalt,
  }) async {
    events.add('register');
    registers++;
    this.backupId = List<int>.of(backupId);
    return answer;
  }

  @override
  Future<Result<PasskeyAssertion, RecoverBullFailure>> assertPasskey({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> credentialId,
    required List<int> prfSalt,
  }) async => throw StateError('unexpected assertion');
}

final class _RecordingVaults implements VaultRepository {
  _RecordingVaults(this.events);
  final List<String> events;
  List<int>? backupId;
  VaultPasskey? passkey;
  Result<VaultBackup, RecoverBullFailure>? answer;

  @override
  Future<Result<VaultBackup, RecoverBullFailure>> createPasskey(
    VaultContext context, {
    required List<int> backupId,
    required VaultPasskey passkey,
  }) async {
    events.add('seal');
    this.backupId = List<int>.of(backupId);
    this.passkey = passkey;
    final configured = answer;
    if (configured != null) return configured;
    return Ok(
      VaultBackup(
        vault: EncryptedVault.passkey(
          id: convert.hex.encode(backupId),
          passkey: passkey,
          ciphertext: List<int>.filled(29, 0x5a),
          createdAt: DateTime.utc(2026, 11, 20),
        ),
        key: VaultKey('11' * 32),
        context: context,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _RecordingMetadata implements BackupMetadataRepository {
  _RecordingMetadata(this.events, this.current);
  final List<String> events;
  final BackupSettings current;
  Result<BackupSettings, RecoverBullFailure>? settingsAnswer;

  @override
  Future<Result<BackupSettings, RecoverBullFailure>> settings() {
    events.add('settings');
    return Future.value(settingsAnswer ?? Ok(current));
  }

  @override
  Future<Result<void, RecoverBullFailure>> markStored(
    VaultContext context,
    EncryptedVault vault,
  ) {
    events.add('markStored');
    return Future.value(const Ok(null));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _RecordingMonitoring implements AttemptMonitoringRepository {
  _RecordingMonitoring(this.events);
  final List<String> events;
  int registers = 0;
  Result<void, RecoverBullFailure>? registerAnswer;

  @override
  Future<Result<void, RecoverBullFailure>> register(
    BackupSettings settings,
    EncryptedVault vault,
  ) {
    events.add('monitor');
    registers++;
    return Future.value(registerAnswer ?? const Ok(null));
  }

  @override
  Future<Result<OwnBackupOperation, RecoverBullFailure>> begin(
    BackupSettings settings,
    EncryptedVault vault,
  ) {
    events.add('begin');
    return Future.value(Ok(OwnBackupOperation(1, settings)));
  }

  @override
  Future<Result<void, RecoverBullFailure>> complete(
    OwnBackupOperation operation, {
    AttemptObservation? observation,
    bool lockout = false,
    bool trashed = false,
  }) {
    events.add('complete');
    return Future.value(const Ok(null));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _RecordingServer implements KeyServerRepository {
  _RecordingServer(this.events);
  final List<String> events;
  final started = Completer<void>();
  Completer<Result<void, RecoverBullFailure>>? pendingStore;
  Result<void, RecoverBullFailure>? storeAnswer;
  int stores = 0;
  int trashes = 0;
  bool trashedWithKeys = false;
  EncryptedVault? storedVault;

  @override
  Future<Result<void, RecoverBullFailure>> storeWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
    VaultKey key,
  ) {
    events.add('store');
    stores++;
    storedVault = vault;
    if (!started.isCompleted) started.complete();
    final pending = pendingStore;
    if (pending != null) return pending.future;
    return Future.value(storeAnswer ?? const Ok(null));
  }

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> trashWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
  ) {
    events.add('trash');
    trashes++;
    trashedWithKeys = true;
    return Future.value(Ok(VaultKeyFetch(VaultKey('22' * 32), null)));
  }

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _RecordingFiles extends Fake implements FileSystem {
  _RecordingFiles(this.events);
  final List<String> events;
  bool succeed = true;
  int saves = 0;

  @override
  Future<Result<bool, FileSystemFailure>> save({
    required String filename,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  }) {
    events.add('save');
    saves++;
    return Future.value(Ok(succeed));
  }
}

final class _Drive extends Fake implements GoogleDriveRepository {}

final class _Sessions implements KeyServerSessionRepository {
  _Sessions(this.server);
  final _RecordingServer server;

  @override
  Future<Result<KeyServerRepository, RecoverBullFailure>> open(
    Uri server, {
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async => Ok(this.server);
}

final class _Wallets implements RecoverBullWalletPort {
  _Wallets(this.context);
  final VaultContext? context;

  @override
  Future<Result<VaultContext?, RecoverBullFailure>> currentDefault() async =>
      Ok(context);

  @override
  Future<Result<VaultContext, RecoverBullFailure>> restoreDefaults(
    VaultContext requested,
  ) async => Ok(requested);
}

final class _MissingWallet implements RecoverBullWalletPort {
  @override
  Future<Result<VaultContext?, RecoverBullFailure>> currentDefault() async =>
      const Ok(null);

  @override
  Future<Result<VaultContext, RecoverBullFailure>> restoreDefaults(
    VaultContext requested,
  ) async => Ok(requested);
}
