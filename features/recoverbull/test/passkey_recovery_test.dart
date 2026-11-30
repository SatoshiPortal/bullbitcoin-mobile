import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/src/domain/entities/attempt_observation.dart';
import 'package:bull_recoverbull/src/domain/entities/backup_monitoring.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_backup_policy.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_ceremony.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_server_keys.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_key_fetch.dart';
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
import 'package:file_system/file_system.dart';
import 'package:flutter_test/flutter_test.dart';

final _context = VaultContext(
  fingerprint: Fingerprint('73c5da0a'),
  network: BitcoinNetwork.regtest,
);

void main() {
  final backupId = List<int>.generate(32, (i) => i + 1);
  final credentialId = List<int>.generate(16, (i) => 0x40 + i);
  final settings = BackupSettings(
    server: Uri.parse('http://backup.onion'),
    permissionGranted: true,
    monitoringEnabled: true,
    generation: 1,
  );

  late _Events events;
  late _Port port;
  late _Vaults vaults;
  late _Metadata metadata;
  late _Monitoring monitoring;
  late _Server server;
  late ManageVaultSessionUsecase session;

  setUp(() {
    events = _Events();
    port = _Port(events);
    vaults = _Vaults(events);
    metadata = _Metadata(events);
    monitoring = _Monitoring(events);
    server = _Server(events);
    session = _build(
      events: events,
      port: port,
      vaults: vaults,
      metadata: metadata,
      monitoring: monitoring,
      server: server,
      settings: settings,
      passkeys: true,
    );
  });

  tearDown(() => session.close());

  final passkeyVault = EncryptedVault.passkey(
    id: _hex(backupId),
    passkey: VaultPasskey(
      rpId: PasskeyBackupPolicy.relyingPartyId,
      credentialId: credentialId,
    ),
    ciphertext: List<int>.filled(64, 0x5a),
    createdAt: DateTime.utc(2026, 11, 20),
  );

  group('assertion before any network', () {
    test('recovery asserts, then reads metadata, opens and fetches', () async {
      final result = await session.verifyWithPasskey(
        vault: passkeyVault,
        recoveryNetwork: BitcoinNetwork.regtest,
        passphrase: 'correct',
      );

      expect(result, isA<Ok<VaultCompletion, RecoverBullFailure>>());
      expect(events.list.first, 'assert');
      expect(port.asserts, 1);
      expect(
        events.list.indexOf('assert'),
        lessThan(events.list.indexOf('settings')),
      );
      expect(
        events.list.indexOf('assert'),
        lessThan(events.list.indexOf('open')),
      );
      expect(
        events.list.indexOf('open'),
        lessThan(events.list.indexOf('fetchWithKeys')),
      );
      expect(server.fetches, 1);
      expect(monitoring.begins, 1);
      expect(monitoring.completes, 1);
      expect(vaults.restores, 1);
      expect(vaults.lastKey, '11' * 32);
      expect(vaults.lastPassphrase, 'correct');
    });

    test(
      'test flow uses the BIP85 key through the existing test path',
      () async {
        final result = await session.verifyWithPasskey(
          vault: passkeyVault,
          recoveryNetwork: null,
        );

        expect(result, isA<Ok<VaultCompletion, RecoverBullFailure>>());
        expect(vaults.fingerprints, 1);
        expect(vaults.lastKey, '11' * 32);
        expect(vaults.restores, 0);
      },
    );

    test('a fetch failure keeps monitoring and restores nothing', () async {
      server.fetchAnswer = const Err(VaultStorageFailure());

      final result = await session.verifyWithPasskey(
        vault: passkeyVault,
        recoveryNetwork: BitcoinNetwork.regtest,
      );

      expect(result, isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(monitoring.begins, 1);
      expect(monitoring.completes, 1);
      expect(vaults.restores, 0);
      expect(vaults.fingerprints, 0);
    });

    test('a wrong BIP39 passphrase stays the typed retry failure', () async {
      vaults.requiredPassphrase = 'correct';

      final wrong = await session.verifyWithPasskey(
        vault: passkeyVault,
        recoveryNetwork: BitcoinNetwork.regtest,
        passphrase: 'wrong',
      );

      final wrongFailure = switch (wrong) {
        Err(:final failure) => failure,
        Ok() => fail('a wrong passphrase was accepted'),
      };
      expect(wrongFailure, isA<VaultPassphraseRequiredFailure>());
      expect(vaults.restores, 1);
      expect(monitoring.completes, 1);

      final right = await session.verifyWithPasskey(
        vault: passkeyVault,
        recoveryNetwork: BitcoinNetwork.regtest,
        passphrase: 'correct',
      );

      expect(right, isA<Ok<VaultCompletion, RecoverBullFailure>>());
      expect(vaults.lastPassphrase, 'correct');
    });

    test('allowUnverified reaches the existing restore path', () async {
      vaults.requiredPassphrase = 'correct';

      final result = await session.verifyWithPasskey(
        vault: passkeyVault,
        recoveryNetwork: BitcoinNetwork.regtest,
        passphrase: 'wrong',
        allowUnverified: true,
      );

      expect(result, isA<Ok<VaultCompletion, RecoverBullFailure>>());
      expect(vaults.restores, 1);
      expect(vaults.lastUnverified, isTrue);
    });

    test('a version 1 vault never asserts nor opens the network', () async {
      final result = await session.verifyWithPasskey(
        vault: EncryptedVault(
          id: _hex(backupId),
          salt: '22' * 16,
          ciphertext: List<int>.filled(64, 0),
          createdAt: DateTime.utc(2026, 11, 20),
        ),
        recoveryNetwork: BitcoinNetwork.regtest,
      );

      expect(result, isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(port.asserts, 0);
      expect(events.list, isEmpty);
    });

    test('a cancelled assertion never opens metadata or the server', () async {
      final pending = port.defer();
      final future = session.verifyWithPasskey(
        vault: passkeyVault,
        recoveryNetwork: BitcoinNetwork.regtest,
      );
      await session.close();
      pending.complete(Ok(_assertion(credentialId, backupId)));

      expect(await future, isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(events.noNetwork(), isTrue);
      expect(vaults.restores, 0);
    });

    test('a wrong relying party never calls the authenticator', () async {
      final other = EncryptedVault.passkey(
        id: _hex(backupId),
        passkey: VaultPasskey(rpId: 'example.com', credentialId: credentialId),
        ciphertext: List<int>.filled(64, 0x5a),
        createdAt: DateTime.utc(2026, 11, 20),
      );

      final result = await session.verifyWithPasskey(
        vault: other,
        recoveryNetwork: BitcoinNetwork.regtest,
      );

      expect(result, isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(port.asserts, 0);
      expect(events.noNetwork(), isTrue);
    });

    test('a mismatched credential stops before the network', () async {
      port.answer = Ok(
        _assertion(List<int>.generate(16, (i) => i + 1), backupId),
      );

      final result = await session.verifyWithPasskey(
        vault: passkeyVault,
        recoveryNetwork: BitcoinNetwork.regtest,
      );

      expect(result, isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(port.asserts, 1);
      expect(events.noNetwork(), isTrue);
    });

    test('a mismatched user handle stops before the network', () async {
      port.answer = Ok(_assertion(credentialId, List<int>.filled(32, 9)));

      final result = await session.verifyWithPasskey(
        vault: passkeyVault,
        recoveryNetwork: BitcoinNetwork.regtest,
      );

      expect(result, isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(events.noNetwork(), isTrue);
    });

    test('a missing PRF output stops before the network', () async {
      port.answer = const Err(VaultPasskeyUnavailableFailure());

      final result = await session.verifyWithPasskey(
        vault: passkeyVault,
        recoveryNetwork: BitcoinNetwork.regtest,
      );

      expect(result, isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(events.noNetwork(), isTrue);
    });

    test('no injected ceremony refuses with no event at all', () async {
      final unavailable = _build(
        events: events,
        port: port,
        vaults: vaults,
        metadata: metadata,
        monitoring: monitoring,
        server: server,
        settings: settings,
        passkeys: false,
      );
      addTearDown(unavailable.close);

      final result = await unavailable.verifyWithPasskey(
        vault: passkeyVault,
        recoveryNetwork: BitcoinNetwork.regtest,
      );

      expect(result, isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(events.list, isEmpty);
    });

    test('version 1 verify never asserts a passkey', () async {
      final result = await session.verify(
        vault: EncryptedVault(
          id: _hex(backupId),
          salt: '22' * 16,
          ciphertext: List<int>.filled(64, 0),
          createdAt: DateTime.utc(2026, 11, 20),
        ),
        password: 'password',
        recoveryNetwork: BitcoinNetwork.regtest,
      );

      expect(result, isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(port.asserts, 0);
      expect(events.list, contains('fetch'));
      expect(events.list, isNot(contains('fetchWithKeys')));
    });
  });

  group('verification key and reveal', () {
    test(
      'verificationKeyWithPasskey returns the key and its settings only',
      () async {
        final result = present(
          await session.verificationKeyWithPasskey(vault: passkeyVault),
          'verification key',
        );

        final recovered = switch (result) {
          Ok(:final value) => value,
          Err(:final failure) => fail(
            'unexpected failure: ${failure.runtimeType}',
          ),
        };
        expect(recovered.key.hex, '11' * 32);
        expect(recovered.settings.server, settings.server);
        expect(port.asserts, 1);
        expect(server.fetches, 1);
      },
    );

    test('reveal with a passkey asserts again on every call', () async {
      final first = await session.revealWithPasskey(vault: passkeyVault);
      final second = await session.revealWithPasskey(vault: passkeyVault);

      expect(first, isA<Ok<VaultKey, RecoverBullFailure>>());
      expect(second, isA<Ok<VaultKey, RecoverBullFailure>>());
      expect(port.asserts, 2);
      expect(server.fetches, 2);
    });
  });

  group('cubit forwarding', () {
    late VaultFlowCubit cubit;

    setUp(() {
      final complete = CompleteVaultUsecase(
        TestVaultUsecase(vaults, _Wallets(_context)),
        RestoreVaultUsecase(vaults, _Wallets(_context)),
        metadata,
        monitoring,
      );
      cubit = VaultFlowCubit(
        ManageBackupSettingsUsecase(metadata, const VaultStorageFailure()),
        (
          pick: PickVaultUsecase(_Files(events)),
          list: ListDriveVaultsUsecase(_Drive()),
          select: ReadDriveVaultUsecase(_Drive()),
          delete: DeleteDriveVaultUsecase(_Drive()),
          export: ExportDriveVaultUsecase(_Files(events), _Drive()),
        ),
        session,
        complete,
        unavailable: const VaultStorageFailure(),
        vault: passkeyVault,
        passkeyAvailable: true,
      );
    });

    tearDown(() => cubit.close());

    test('keeps no key in its public state', () async {
      final recovered = await cubit.verificationKeyWithPasskey();

      expect(recovered?.key.hex, '11' * 32);
      expect(cubit.state.completion, isNull);
      expect(cubit.state.failure, isNull);
      expect(cubit.state.vault, same(passkeyVault));
      expect(cubit.state.busy, isFalse);
    });

    test('verify forwards the recovery and publishes its completion', () async {
      await cubit.verifyWithPasskey(BitcoinNetwork.regtest);

      expect(cubit.state.completion, isNotNull);
      expect(cubit.state.failure, isNull);
      expect(port.asserts, 1);
      expect(vaults.restores, 1);
    });

    test('publishes the typed failure when no ceremony is available', () async {
      final without = _build(
        events: events,
        port: port,
        vaults: vaults,
        metadata: metadata,
        monitoring: monitoring,
        server: server,
        settings: settings,
        passkeys: false,
      );
      final failing = VaultFlowCubit(
        ManageBackupSettingsUsecase(metadata, const VaultStorageFailure()),
        (
          pick: PickVaultUsecase(_Files(events)),
          list: ListDriveVaultsUsecase(_Drive()),
          select: ReadDriveVaultUsecase(_Drive()),
          delete: DeleteDriveVaultUsecase(_Drive()),
          export: ExportDriveVaultUsecase(_Files(events), _Drive()),
        ),
        without,
        CompleteVaultUsecase(
          TestVaultUsecase(vaults, _Wallets(_context)),
          RestoreVaultUsecase(vaults, _Wallets(_context)),
          metadata,
          monitoring,
        ),
        unavailable: const VaultStorageFailure(),
        vault: passkeyVault,
        passkeyAvailable: false,
      );
      addTearDown(failing.close);
      addTearDown(without.close);

      expect(await failing.verificationKeyWithPasskey(), isNull);
      expect(failing.state.failure, isA<VaultPasskeyUnavailableFailure>());
      expect(events.list, isEmpty);
    });
  });
}

ManageVaultSessionUsecase _build({
  required _Events events,
  required _Port port,
  required _Vaults vaults,
  required _Metadata metadata,
  required _Monitoring monitoring,
  required _Server server,
  required BackupSettings settings,
  required bool passkeys,
}) {
  final fetch = FetchVaultKeyUsecase(monitoring);
  final ceremony = passkeys
      ? PasskeyCeremonyUsecase(
          const PasskeyBackupPolicy(
            debug: true,
            android: true,
            network: BitcoinNetwork.regtest,
          ),
          port,
          random: Random(3),
        )
      : null;
  return ManageVaultSessionUsecase(
    metadata,
    OpenKeyServerUsecase(metadata, _Sessions(server, events)),
    fetch,
    CreateAndStoreVaultUsecase(
      CreateVaultUsecase(vaults, _Wallets(_context)),
      SaveVaultUsecase(_Files(events), _Drive()),
      metadata,
      monitoring,
      fetch,
      ceremony,
      Random(11),
    ),
    CompleteVaultUsecase(
      TestVaultUsecase(vaults, _Wallets(_context)),
      RestoreVaultUsecase(vaults, _Wallets(_context)),
      metadata,
      monitoring,
    ),
    ceremony,
  );
}

PasskeyAssertion _assertion(List<int> credential, List<int> handle) =>
    PasskeyAssertion(
      credentialId: List<int>.of(credential),
      userHandle: List<int>.of(handle),
      prfOutput: List<int>.generate(32, (i) => 0xa0 + i),
    );

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

T present<T>(T? value, String what) => switch (value) {
  final value? => value,
  null => fail('$what was not produced'),
};

final class _Events {
  final List<String> list = [];

  void add(String event) => list.add(event);

  bool noNetwork() => !list.any(
    (event) =>
        event == 'settings' ||
        event == 'open' ||
        event == 'probe' ||
        event == 'begin' ||
        event == 'fetch' ||
        event == 'fetchWithKeys' ||
        event == 'trash' ||
        event == 'trashWithKeys',
  );
}

final class _Port implements PasskeyAuthenticatorPort {
  _Port(this.events);
  final _Events events;
  int asserts = 0;
  Result<PasskeyAssertion, RecoverBullFailure>? answer;
  Completer<Result<PasskeyAssertion, RecoverBullFailure>>? _pending;

  Completer<Result<PasskeyAssertion, RecoverBullFailure>> defer() =>
      _pending = Completer<Result<PasskeyAssertion, RecoverBullFailure>>();

  @override
  Future<Result<PasskeyAssertion, RecoverBullFailure>> assertPasskey({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> credentialId,
    required List<int> prfSalt,
  }) {
    events.add('assert');
    asserts++;
    final pending = _pending;
    if (pending != null) return pending.future;
    return Future.value(answer ?? Ok(_assertion(credentialId, backupId)));
  }

  @override
  Future<Result<PasskeyRegistration, RecoverBullFailure>> register({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> prfSalt,
  }) => throw StateError('registration is not expected here');
}

final class _Vaults implements VaultRepository {
  _Vaults(this.events);
  final _Events events;
  String? lastKey;
  String? lastPassphrase;
  String? requiredPassphrase;
  bool lastUnverified = false;
  int fingerprints = 0;
  int restores = 0;

  @override
  Future<Result<Fingerprint, RecoverBullFailure>> fingerprint(
    EncryptedVault vault,
    VaultKey key, {
    String passphrase = '',
  }) async {
    events.add('fingerprint');
    fingerprints++;
    lastKey = key.hex;
    lastPassphrase = passphrase;
    return Ok(Fingerprint('73c5da0a'));
  }

  @override
  Future<Result<Fingerprint, RecoverBullFailure>> restore(
    EncryptedVault vault,
    VaultKey key, {
    String passphrase = '',
    bool allowUnverified = false,
  }) async {
    events.add('restore');
    restores++;
    lastKey = key.hex;
    lastPassphrase = passphrase;
    lastUnverified = allowUnverified;
    final required = requiredPassphrase;
    if (required != null && passphrase != required && !allowUnverified) {
      return const Err(VaultPassphraseRequiredFailure());
    }
    return Ok(Fingerprint('73c5da0a'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Metadata implements BackupMetadataRepository {
  _Metadata(this.events);
  final _Events events;

  @override
  Future<Result<BackupSettings, RecoverBullFailure>> settings() async {
    events.add('settings');
    return Ok(
      BackupSettings(
        server: Uri.parse('http://backup.onion'),
        permissionGranted: true,
        monitoringEnabled: true,
        generation: 1,
      ),
    );
  }

  @override
  Future<Result<void, RecoverBullFailure>> markVerified(
    VaultContext context,
    EncryptedVault vault,
  ) async {
    events.add('markVerified');
    return const Ok(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Monitoring implements AttemptMonitoringRepository {
  _Monitoring(this.events);
  final _Events events;
  int begins = 0;
  int completes = 0;

  @override
  Future<Result<void, RecoverBullFailure>> register(
    BackupSettings settings,
    EncryptedVault vault,
  ) async {
    events.add('register');
    return const Ok(null);
  }

  @override
  Future<Result<OwnBackupOperation, RecoverBullFailure>> begin(
    BackupSettings settings,
    EncryptedVault vault,
  ) async {
    events.add('begin');
    begins++;
    return Ok(OwnBackupOperation(1, settings));
  }

  @override
  Future<Result<void, RecoverBullFailure>> complete(
    OwnBackupOperation operation, {
    AttemptObservation? observation,
    bool lockout = false,
    bool trashed = false,
  }) async {
    events.add('complete');
    completes++;
    return const Ok(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Server implements KeyServerRepository {
  _Server(this.events);
  final _Events events;
  Result<VaultKeyFetch, RecoverBullFailure> fetchAnswer = Ok(
    VaultKeyFetch(VaultKey('11' * 32), null),
  );
  int fetches = 0;
  int trashes = 0;

  @override
  Duration get operationTimeout => const Duration(seconds: 1);

  @override
  Future<Result<void, RecoverBullFailure>> probe() async {
    events.add('probe');
    return const Ok(null);
  }

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> fetch(
    EncryptedVault vault,
    String password,
  ) async {
    events.add('fetch');
    return const Err(VaultStorageFailure());
  }

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> fetchWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
  ) async {
    events.add('fetchWithKeys');
    fetches++;
    return fetchAnswer;
  }

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> trash(
    EncryptedVault vault,
    String password,
  ) async {
    events.add('trash');
    trashes++;
    return const Err(VaultStorageFailure());
  }

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> trashWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
  ) async {
    events.add('trashWithKeys');
    trashes++;
    return const Err(VaultStorageFailure());
  }

  @override
  Future<Result<void, RecoverBullFailure>> store(
    EncryptedVault vault,
    String password,
    VaultKey key,
  ) async {
    events.add('store');
    return const Ok(null);
  }

  @override
  Future<Result<void, RecoverBullFailure>> storeWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
    VaultKey key,
  ) async {
    events.add('storeWithKeys');
    return const Ok(null);
  }

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Files extends Fake implements FileSystem {
  _Files(this.events);
  final _Events events;

  @override
  Future<Result<bool, FileSystemFailure>> save({
    required String filename,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  }) async => const Ok(true);
}

final class _Drive extends Fake implements GoogleDriveRepository {}

final class _Sessions implements KeyServerSessionRepository {
  _Sessions(this.server, this.events);
  final _Server server;
  final _Events events;

  @override
  Future<Result<KeyServerRepository, RecoverBullFailure>> open(
    Uri server, {
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async {
    events.add('open');
    return Ok(this.server);
  }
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
