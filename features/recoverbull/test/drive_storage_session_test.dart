import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:backup_storage/backup_storage.dart';
import 'package:bull_recoverbull/src/data/datasources/google_drive_datasource.dart';
import 'package:bull_recoverbull/src/data/google_drive_repository.dart';
import 'package:bull_recoverbull/src/data/mappers/encrypted_vault_mapper.dart';
import 'package:bull_recoverbull/src/domain/entities/encrypted_vault.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_failure.dart';
import 'package:bull_recoverbull/src/domain/usecases/list_drive_vaults_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

void main() {
  late _Storage storage;
  late GoogleDriveAppDatasource datasource;

  setUp(() {
    storage = _Storage();
    datasource = GoogleDriveAppDatasource(storage: storage);
  });

  tearDown(() => datasource.dispose());

  test(
    'provider selection lists on the interactively connected account',
    () async {
      final session = _Session('selected');
      session.listNext = (_) async => const Ok([]);
      storage.authorizeNext = () async => Ok(session);
      final repository = GoogleDriveRepositoryImpl(datasource: datasource);
      addTearDown(repository.dispose);

      expect(
        await ListDriveVaultsUsecase(repository).execute(interactive: true),
        isA<Ok>(),
      );
      expect(storage.interactiveRequests, [true]);
    },
  );

  test('competing provider selections list their own accounts', () async {
    _Session sessionFor(String id) => _Session(id)
      ..listNext = (_) async => Ok([
        StoredObject(
          id: id,
          name: 'vault.json',
          createdAt: DateTime.utc(2026),
          durability: Durability.durable,
        ),
      ]);
    final firstSession = sessionFor('first');
    final secondSession = sessionFor('second');
    storage.authorizeNext = () async => Ok(
      storage.interactiveRequests.length == 1 ? firstSession : secondSession,
    );
    final repository = GoogleDriveRepositoryImpl(datasource: datasource);
    addTearDown(repository.dispose);
    final list = ListDriveVaultsUsecase(repository);

    final first = list.execute(interactive: true);
    final second = list.execute(interactive: true);

    expect(
      (await first).fold((files) => files.single.id, (_) => null),
      'first',
    );
    expect(
      (await second).fold((files) => files.single.id, (_) => null),
      'second',
    );
    expect(storage.interactiveRequests, [true, true]);
  });

  test(
    'opening and refreshing the full list reuse the active session',
    () async {
      final session = _Session('current');
      final object = StoredObject(
        id: 'file',
        name: 'vault.json',
        createdAt: DateTime.utc(2026),
        durability: Durability.durable,
      );
      session.listNext = (_) async => Ok([if (session.deletes == 0) object]);
      storage.authorizeNext = () async => Ok(session);
      final repository = GoogleDriveRepositoryImpl(datasource: datasource);
      addTearDown(repository.dispose);
      final list = ListDriveVaultsUsecase(repository);
      expect(await list.execute(interactive: true), isA<Ok>());

      final selected = (await list.execute(interactive: false)).fold(
        (files) => files.single,
        (_) => fail('Expected the vault in the full list'),
      );
      expect(storage.interactiveRequests, [true]);
      expect(await repository.trash(selected), isA<Ok>());
      expect(
        (await list.execute(interactive: false))
            .fold((files) => files, (_) => null),
        isEmpty,
      );
      expect(session.deletes, 1);
      expect(storage.interactiveRequests, [true]);
    },
  );

  for (final failure in [
    const BackupStorageAuthorizationRequiredFailure(),
    const BackupStorageCancelledFailure(),
  ]) {
    test('silent listing never prompts after ${failure.runtimeType}', () async {
      storage.authorizeNext = () async => Err(failure);
      final repository = GoogleDriveRepositoryImpl(datasource: datasource);
      addTearDown(repository.dispose);
      final list = ListDriveVaultsUsecase(repository);

      expect(
        (await list.execute(interactive: false)).fold(
          (_) => fail('Expected authorization to fail'),
          (failure) => failure,
        ),
        isA<VaultStorageFailure>(),
      );
      expect(storage.interactiveRequests, [false]);
    });
  }

  test('the full list can acquire a session silently', () async {
    final session = _Session('current');
    session.listNext = (_) async => const Ok([]);
    storage.authorizeNext = () async => Ok(session);
    final repository = GoogleDriveRepositoryImpl(datasource: datasource);
    addTearDown(repository.dispose);
    final list = ListDriveVaultsUsecase(repository);

    expect(await list.execute(interactive: false), isA<Ok>());
    expect(await list.execute(interactive: false), isA<Ok>());
    expect(storage.interactiveRequests, [false]);
  });

  test('disconnect without a grant completes after a silent probe', () async {
    storage.authorizeNext = () async =>
        const Err(BackupStorageAuthorizationRequiredFailure());

    await datasource.disconnect();

    expect(storage.interactiveRequests, [false]);
  });

  test('disconnect revokes the newly authorized session only', () async {
    final previous = _Session('previous');
    final current = _Session('current');
    storage.authorizeNext = () async => Ok(previous);
    await datasource.connect();
    storage.authorizeNext = () async => Ok(current);

    await datasource.disconnect();

    expect(storage.interactiveRequests, [true, false]);
    expect(previous.disconnects, 0);
    expect(previous.disposed, isTrue);
    expect(current.disconnects, 1);
    expect(current.disposed, isTrue);
  });

  test('a failed disconnect probe never revokes the old session', () async {
    final previous = _Session('previous');
    storage.authorizeNext = () async => Ok(previous);
    await datasource.connect();
    storage.authorizeNext = () async =>
        const Err(BackupStorageUnavailableFailure());

    await expectLater(datasource.disconnect(), throwsA(isA<Exception>()));

    expect(previous.disconnects, 0);
    expect(previous.disposed, isTrue);
  });

  test('an obsolete disconnect probe cannot revoke its session', () async {
    final lateSession = _Session('previous');
    final current = _Session('current');
    final pending = Completer<Result<StorageSession, BackupStorageFailure>>();
    storage.authorizeNext = () => pending.future;
    final disconnect = expectLater(
      datasource.disconnect(),
      throwsA(isA<Exception>()),
    );
    storage.authorizeNext = () async => Ok(current);
    await datasource.connect();
    pending.complete(Ok(lateSession));
    await disconnect;

    expect(lateSession.disconnects, 0);
    expect(lateSession.disposed, isTrue);
    expect(current.disconnects, 0);
    expect(current.disposed, isFalse);
  });

  test(
    'vault round trip preserves format, filename and the bound session account',
    () async {
      final session = _Session('current');
      storage.authorizeNext = () async => Ok(session);
      final repository = GoogleDriveRepositoryImpl(datasource: datasource);
      addTearDown(repository.dispose);
      final vault = EncryptedVault(
        id: 'aa' * 32,
        salt: 'bb' * 16,
        ciphertext: List.filled(64, 0xcc),
        createdAt: DateTime(2026, 11, 20, 12),
      );

      await repository.connect();
      expect(
        await repository.store(vault),
        isA<Ok<StorageAccount, RecoverBullFailure>>().having(
          (receipt) => receipt.value,
          'the writing session account',
          same(session.account),
        ),
      );
      expect(session.writes.single.name, '2026-11-20_encrypted_vault.json');
      expect(session.writes.single.mimeType, 'application/json');
      expect(
        utf8.decode(session.writes.single.bytes),
        EncryptedVaultMapper.fromEntity(vault).toFile(),
      );

      session.listNext = (mimeType) async {
        expect(mimeType, 'application/json');
        return Ok([
          StoredObject(
            id: 'older',
            name: 'older.json',
            createdAt: DateTime.utc(2026, 11, 19),
            modifiedAt: DateTime.utc(2026, 11, 21),
            durability: Durability.durable,
          ),
          StoredObject(
            id: 'latest',
            name: session.writes.single.name,
            createdAt: vault.createdAt,
            durability: Durability.durable,
          ),
        ]);
      };
      final listed = (await repository.fetchAllMetadata(interactive: false))
          .fold(
            (value) => value,
            (_) => throw StateError('Expected the Drive listing'),
          );
      final read = (await repository.fetchVault(listed.last)).fold(
        (value) => value,
        (_) => throw StateError('Expected the read receipt'),
      );
      expect(session.reads.single, (id: 'latest', maxBytes: 2 * 1024 * 1024));
      expect(read.account, same(session.account));
      expect(read.vault.ciphertext, vault.ciphertext);
    },
  );

  test(
    'a changed session cannot save under a previously offered account',
    () async {
      final selected = _Session('selected');
      final other = _Session('other');
      storage.authorizeNext = () async => Ok(selected);
      final repository = GoogleDriveRepositoryImpl(datasource: datasource);
      addTearDown(repository.dispose);
      await repository.connect();
      storage.authorizeNext = () async => Ok(other);
      await repository.connect();
      final vault = EncryptedVault(
        id: 'aa' * 32,
        salt: 'bb' * 16,
        ciphertext: List.filled(64, 0xcc),
        createdAt: DateTime(2026, 11, 20, 12),
      );
      expect(
        await repository.store(vault, expectedAccount: selected.account),
        isA<Err<StorageAccount, RecoverBullFailure>>(),
      );
      expect(other.writes, isEmpty);
    },
  );
}

final class _Storage extends Fake implements BackupStorage {
  final interactiveRequests = <bool>[];
  late Future<Result<StorageSession, BackupStorageFailure>> Function()
  authorizeNext;

  @override
  Future<Result<StorageSession, BackupStorageFailure>> authorize({
    required bool interactive,
    String scope = '',
  }) {
    interactiveRequests.add(interactive);
    return authorizeNext();
  }
}

final class _Session extends Fake implements AccountBoundStorageSession {
  @override
  final StorageAccount account;
  final writes = <({String name, String mimeType, Uint8List bytes})>[];
  final reads = <({String id, int maxBytes})>[];
  int disconnects = 0;
  int deletes = 0;
  bool disposed = false;
  late Future<Result<List<StoredObject>, BackupStorageFailure>> Function(String)
  listNext;

  _Session(String id) : account = StorageAccount(id: id);

  @override
  bool get isAccountCurrent => !disposed;

  @override
  Future<Result<List<StoredObject>, BackupStorageFailure>> list({
    required String mimeType,
    String? namePrefix,
  }) => listNext(mimeType);

  @override
  Future<Result<StoredObject, BackupStorageFailure>> create({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    writes.add((name: name, mimeType: mimeType, bytes: bytes));
    return Ok(
      StoredObject(id: 'latest', name: name, durability: Durability.durable),
    );
  }

  @override
  Future<Result<Uint8List, BackupStorageFailure>> read(
    StoredObject object, {
    required int maxBytes,
  }) async {
    reads.add((id: object.id, maxBytes: maxBytes));
    return Ok(writes.single.bytes);
  }

  @override
  Future<Result<void, BackupStorageFailure>> disconnect() async {
    disconnects++;
    return const Ok(null);
  }

  @override
  Future<Result<void, BackupStorageFailure>> delete(StoredObject object) async {
    deletes++;
    return const Ok(null);
  }

  @override
  void dispose() => disposed = true;
}
