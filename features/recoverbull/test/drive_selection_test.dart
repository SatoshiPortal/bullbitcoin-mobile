import 'dart:typed_data';

import 'package:bull_recoverbull/src/data/google_drive_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:bull_recoverbull/src/data/datasources/google_drive_datasource.dart';
import 'package:primitives/primitives.dart';

void main() {
  for (final interactiveSwitch in [false, true]) {
    test(
      'stale Drive rows cannot cross an account change (interactive: $interactiveSwitch)',
      () async {
        final drive = _Drive();
        final repository = GoogleDriveRepositoryImpl(
          datasource: GoogleDriveAppDatasource(storage: drive),
        );
        addTearDown(repository.dispose);

        final files = await repository.fetchAllMetadata(interactive: true);
        final selected = files.fold(
          (files) => files.single,
          (_) => fail('could not list the account files'),
        );
        drive.account = 'second@example.invalid';
        if (interactiveSwitch) {
          expect(
            await repository.fetchAllMetadata(interactive: true),
            isA<Ok>(),
          );
        }
        expect(await repository.fetchVault(selected), isA<Err>());
        expect(await repository.fetchRawFile(selected), isA<Err>());
        expect(await repository.trash(selected), isA<Err>());
        expect(drive.reads, 0);
        expect(drive.deletes, 0);
      },
    );
  }
}

final class _Drive extends Fake implements BackupStorage {
  String account = 'first@example.invalid';
  int deletes = 0;
  int reads = 0;

  @override
  Future<Result<StorageSession, BackupStorageFailure>> authorize({
    required bool interactive,
    String scope = '',
  }) async => Ok(_Session(this, StorageAccount(id: account)));
}

final class _Session extends Fake implements AccountBoundStorageSession {
  final _Drive owner;
  @override
  final StorageAccount account;
  _Session(this.owner, this.account);

  @override
  bool get isAccountCurrent => owner.account == account.id;

  @override
  Future<Result<List<StoredObject>, BackupStorageFailure>> list({
    required String mimeType,
    String? namePrefix,
  }) async => Ok([
    StoredObject(
      id: 'file',
      name: 'vault.json',
      createdAt: DateTime.utc(2026, 11, 9),
      durability: Durability.durable,
    ),
  ]);

  @override
  Future<Result<void, BackupStorageFailure>> delete(StoredObject object) async {
    owner.deletes++;
    return const Ok(null);
  }

  @override
  Future<Result<Uint8List, BackupStorageFailure>> read(
    StoredObject object, {
    required int maxBytes,
  }) async {
    owner.reads++;
    return Ok(Uint8List(0));
  }

  @override
  void dispose() {}
}
