import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:backup_metadata/src/data/backup_metadata_repository_impl.dart';
import 'package:backup_metadata/src/data/backup_metadata_store.dart';
import 'package:backup_metadata/src/domain/backup_metadata_failure.dart';
import 'package:backup_metadata/src/domain/entities/backup_content.dart';
import 'package:backup_metadata/src/domain/entities/backup_inventory.dart';
import 'package:backup_metadata/src/domain/entities/backup_status.dart';
import 'package:backup_metadata/src/domain/ports/backup_inventory_port.dart';
import 'package:backup_metadata/src/domain/ports/backup_labels_port.dart';
import 'package:backup_metadata/src/domain/ports/backup_secrets_port.dart';
import 'package:backup_metadata/src/domain/repositories/backup_metadata_codec.dart';
import 'package:backup_metadata/src/domain/usecases/run_backup_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/backup.dart';
import 'package:primitives/primitives.dart';

import 'support/fake_backup_secrets.dart';
import 'support/memory_backup_storage.dart';

void main() {
  late MemoryBackupStorage storage;
  late BackupMetadataRepositoryImpl repository;
  late FakeBackupSecrets secrets;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('automatic-drive');
    addTearDown(() => directory.delete(recursive: true));
    storage = MemoryBackupStorage();
    secrets = FakeBackupSecrets();
    repository = BackupMetadataRepositoryImpl(
      store: BackupMetadataStore(
        path: '${directory.path}/metadata.sqlite',
        key: testJournalKey,
      ),
      inventory: _Inventory(),
      labels: _Labels(),
      secrets: secrets,
      codec: _Codec(),
      storages: [storage],
    );
    expect(
      await repository.configure(
        destination: storage.destination,
        groups: {'group'},
        deleteOwnedFiles: false,
      ),
      isA<Ok>(),
    );
    expect(await repository.run(), isA<Ok>());
    expect(storage.created, 1);
    storage.scopes.clear();
  });

  test('an unchanged automatic Drive run does not authorize', () async {
    final result = await repository.run(automatic: true);

    expect(result, isA<Ok<BackupRunStatus, BackupMetadataFailure>>());
    expect(storage.scopes, isEmpty);
  });

  for (final automaticFirst in [true, false]) {
    test(
      'a queued ${automaticFirst ? 'automatic then manual' : 'manual then automatic'} '
      'request verifies and repairs an unchanged Drive backup',
      () async {
        final run = RunBackupUsecase(repository, secrets);
        final started = Completer<void>();
        final release = Completer<void>();
        final first = run.execute(
          automatic: true,
          afterRun: () async {
            started.complete();
            await release.future;
          },
        );
        await started.future;
        expect(storage.scopes, isEmpty);
        storage.objects.clear();

        final pending = run.execute(automatic: automaticFirst);
        final joined = run.execute(automatic: !automaticFirst);
        await pumpEventQueue();
        release.complete();

        expect(await first, isA<Ok>());
        final result = await pending;
        expect(await joined, same(result), reason: 'one trailing run');
        expect(result, isA<Ok>());
        expect(storage.scopes, ['scope']);
        expect(storage.created, 2);
        expect(storage.objects, hasLength(1));
      },
    );
  }
}

final class _Inventory extends Fake implements BackupInventoryPort {
  @override
  Future<Result<BackupInventory, BackupMetadataFailure>> read() async => Ok(
    BackupInventory(
      groups: [
        BackupGroup(
          id: 'group',
          displayName: 'Group',
          network: BitcoinNetwork.regtest,
          bitcoinWalletIds: ['wallet'],
          liquidWalletIds: [],
          bitcoinPublicDescriptors: ['descriptor'],
          seedBackupVerified: true,
          secretReference: 'group',
        ),
      ],
      unsupported: [],
    ),
  );
}

final class _Labels extends Fake implements BackupLabelsPort {
  @override
  Future<Result<LabelsSnapshot, BackupMetadataFailure>> capture(
    BackupSessionRef session,
    BackupGroup group,
  ) async => Ok(
    LabelsSnapshot(records: const [], unattributedCount: 0, skippedCount: 0),
  );
}

final class _Codec extends Fake implements BackupMetadataCodec {
  @override
  Future<Result<PreparedBackup, BackupMetadataFailure>> prepare(
    BackupGroup group,
    BackupContent content,
  ) async => Ok((digest: 'unchanged', plaintext: Uint8List.fromList([1])));
}
