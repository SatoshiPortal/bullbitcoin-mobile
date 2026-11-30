import 'package:bull_recoverbull/src/data/attempt_monitoring_repository_impl.dart';
import 'package:bull_recoverbull/src/data/backup_metadata_repository_impl.dart';
import 'package:bull_recoverbull/src/data/database/recoverbull_database.dart';
import 'package:bull_recoverbull/src/domain/entities/attempt_observation.dart';
import 'package:bull_recoverbull/src/domain/entities/backup_monitoring.dart';
import 'package:bull_recoverbull/src/domain/entities/backup_settings.dart';
import 'package:bull_recoverbull/src/domain/entities/encrypted_vault.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_server_keys.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_key_fetch.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_passkey.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_failure.dart';
import 'package:bull_recoverbull/src/domain/repositories/attempt_monitoring_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_repository.dart';
import 'package:bull_recoverbull/src/domain/usecases/fetch_vault_key_usecase.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show VaultKey;

void main() {
  final settings = BackupSettings(
    server: Uri.parse('http://example.onion'),
    permissionGranted: true,
    monitoringEnabled: true,
    generation: 0,
  );
  final keys = PasskeyServerKeys(
    authenticationKey: List<int>.filled(32, 0x11),
    encryptionKey: List<int>.filled(32, 0x22),
  );
  final key = VaultKey('ab' * 32);
  final vault = EncryptedVault.passkey(
    id: '11' * 32,
    passkey: VaultPasskey(
      rpId: 'passkeys.example.com',
      credentialId: List<int>.filled(16, 0x33),
    ),
    ciphertext: List<int>.filled(29, 0),
    createdAt: DateTime.utc(2026),
  );
  final observation = AttemptObservation(
    attempts: 1,
    requests: 2,
    failures: 0,
    windowStartedAt: DateTime.utc(2026, 11, 9),
  );

  test('a version 2 fetch goes through the same monitored gate', () async {
    final monitoring = _Monitoring();
    final server = _Server()
      ..fetchWithKeysResult = Ok(VaultKeyFetch(key, observation));

    final result = await FetchVaultKeyUsecase(monitoring).executeWithKeys(
      settings: settings,
      server: server,
      vault: vault,
      keys: keys,
    );

    switch (result) {
      case Ok(value: final fetched):
        expect(fetched.key.hex, key.hex);
        expect(fetched.observation, same(observation));
      case Err():
        fail('Expected a fetched key');
    }
    expect(monitoring.begins, 1);
    expect(server.fetchWithKeysCalls, 1);
    expect(server.fetchCalls, 0);
    expect(monitoring.completed?.observation, same(observation));
    expect(monitoring.completed?.trashed, isFalse);
    expect(monitoring.completed?.lockout, isFalse);
  });

  test('a version 2 trash completes the monitored operation', () async {
    final monitoring = _Monitoring();
    final server = _Server()
      ..trashWithKeysResult = Ok(VaultKeyFetch(key, null));

    final result = await FetchVaultKeyUsecase(monitoring).executeWithKeys(
      settings: settings,
      server: server,
      vault: vault,
      keys: keys,
      trash: true,
    );

    expect(result, isA<Ok<VaultKeyFetch, RecoverBullFailure>>());
    expect(server.trashWithKeysCalls, 1);
    expect(server.fetchWithKeysCalls, 0);
    expect(monitoring.completed?.trashed, isTrue);
    expect(monitoring.completed?.lockout, isFalse);
  });

  test('a locked version 2 fetch reports the lockout', () async {
    final monitoring = _Monitoring();
    final server = _Server()
      ..fetchWithKeysResult = const Err(
        KeyServerFailure(
          KeyServerFailureKind.locked,
          retryAfter: Duration(seconds: 15),
        ),
      );

    final result = await FetchVaultKeyUsecase(monitoring).executeWithKeys(
      settings: settings,
      server: server,
      vault: vault,
      keys: keys,
    );

    expect(result, isA<Err<VaultKeyFetch, RecoverBullFailure>>());
    expect(monitoring.completed?.lockout, isTrue);
    expect(monitoring.completed?.trashed, isFalse);
  });

  test('a refused begin performs no version 2 request', () async {
    const failure = RecoverBullStorageFullFailure();
    final monitoring = _Monitoring()..beginResult = const Err(failure);
    final server = _Server();

    final result = await FetchVaultKeyUsecase(monitoring).executeWithKeys(
      settings: settings,
      server: server,
      vault: vault,
      keys: keys,
      trash: true,
    );

    expect(
      result,
      isA<Err<VaultKeyFetch, RecoverBullFailure>>().having(
        (result) => result.failure,
        'failure',
        same(failure),
      ),
    );
    expect(monitoring.begins, 1);
    expect(monitoring.completed, isNull);
    expect(server.trashWithKeysCalls, 0);
  });

  test('an obtained key survives a failed reconciliation', () async {
    final monitoring = _Monitoring()
      ..completeResult = const Err(RecoverBullStorageFullFailure());
    final server = _Server()
      ..fetchWithKeysResult = Ok(VaultKeyFetch(key, null));

    final result = await FetchVaultKeyUsecase(monitoring).executeWithKeys(
      settings: settings,
      server: server,
      vault: vault,
      keys: keys,
    );

    expect(result, isA<Ok<VaultKeyFetch, RecoverBullFailure>>());
  });

  test('the version 1 path keeps the same gate', () async {
    final monitoring = _Monitoring();
    final server = _Server()..fetchResult = Ok(VaultKeyFetch(key, null));

    final result = await FetchVaultKeyUsecase(monitoring).execute(
      settings: settings,
      server: server,
      vault: EncryptedVault(
        id: '11' * 32,
        salt: '22' * 16,
        ciphertext: List<int>.filled(64, 0),
        createdAt: DateTime.utc(2026),
      ),
      password: 'synthetic password',
    );

    expect(result, isA<Ok<VaultKeyFetch, RecoverBullFailure>>());
    expect(server.fetchCalls, 1);
    expect(monitoring.completed?.trashed, isFalse);
  });

  test('a version 2 trash is admitted by the durable SQLite gate', () async {
    final database = RecoverBullDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    await database.forceOpen();
    final metadata = BackupMetadataRepositoryImpl(database);
    var current = _ok(await metadata.settings());
    _ok(await metadata.acceptServer(current.server));
    current = _ok(await metadata.settings());
    final monitoring = AttemptMonitoringRepositoryImpl(database, durable: true);
    final server = _Server()
      ..trashWithKeysResult = Ok(VaultKeyFetch(key, null));

    final result = await FetchVaultKeyUsecase(monitoring).executeWithKeys(
      settings: current,
      server: server,
      vault: vault,
      keys: keys,
      trash: true,
    );

    expect(result, isA<Ok<VaultKeyFetch, RecoverBullFailure>>());
    expect(server.trashWithKeysCalls, 1);
    // A completed deletion removes the marker instead of leaving it open.
    expect(
      await database.select(database.recoverbullOwnOperations).get(),
      isEmpty,
    );
    expect(
      await database.select(database.recoverbullMonitoredVaults).get(),
      isEmpty,
    );
  });
}

T _ok<T>(Result<T, RecoverBullFailure> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final failure) => throw StateError(failure.runtimeType.toString()),
};

final class _Monitoring extends Fake implements AttemptMonitoringRepository {
  Result<OwnBackupOperation, RecoverBullFailure>? beginResult;
  Result<void, RecoverBullFailure> completeResult = const Ok(null);
  int begins = 0;
  ({int id, AttemptObservation? observation, bool lockout, bool trashed})?
  completed;

  @override
  Future<Result<OwnBackupOperation, RecoverBullFailure>> begin(
    BackupSettings settings,
    EncryptedVault vault,
  ) async {
    begins++;
    return beginResult ?? Ok(OwnBackupOperation(1, settings));
  }

  @override
  Future<Result<void, RecoverBullFailure>> complete(
    OwnBackupOperation operation, {
    AttemptObservation? observation,
    bool lockout = false,
    bool trashed = false,
  }) async {
    completed = (
      id: operation.id,
      observation: observation,
      lockout: lockout,
      trashed: trashed,
    );
    return completeResult;
  }
}

final class _Server extends Fake implements KeyServerRepository {
  Result<VaultKeyFetch, RecoverBullFailure> fetchResult = const Err(
    KeyServerFailure(KeyServerFailureKind.credentials),
  );
  Result<VaultKeyFetch, RecoverBullFailure> fetchWithKeysResult = const Err(
    KeyServerFailure(KeyServerFailureKind.credentials),
  );
  Result<VaultKeyFetch, RecoverBullFailure> trashWithKeysResult = const Err(
    KeyServerFailure(KeyServerFailureKind.credentials),
  );
  int fetchCalls = 0;
  int fetchWithKeysCalls = 0;
  int trashWithKeysCalls = 0;

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> fetch(
    EncryptedVault vault,
    String password,
  ) async {
    fetchCalls++;
    return fetchResult;
  }

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> fetchWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
  ) async {
    fetchWithKeysCalls++;
    return fetchWithKeysResult;
  }

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> trashWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
  ) async {
    trashWithKeysCalls++;
    return trashWithKeysResult;
  }
}
