import 'package:bull_recoverbull/src/domain/recoverbull_failure.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_context.dart';
import 'package:bull_recoverbull/src/domain/usecases/back_up_drive_vault_data_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/back_up_folder_vault_data_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/restore_and_reactivate_folder_vault_data_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/restore_drive_vault_data_usecase.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

final class _NoGrantWrites implements FolderGrantStore {
  @override
  Future<T> exclusive<T>(Future<T> Function() operation) =>
      throw StateError('Vault-only access must not enter the grant store');

  @override
  Future<String?> read() => throw StateError('No grant read expected');

  @override
  Future<void> write(String? state) =>
      throw StateError('No grant write expected');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.bullbitcoin.backup_storage/folder');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late FolderSelection folder;
  late List<String> events;
  late bool available;
  late DriveVaultDataBackup answer;

  final recovered = VaultContext(
    fingerprint: Fingerprint('00000000'),
    network: BitcoinNetwork.testnet,
  );

  setUp(() async {
    events = [];
    available = true;
    answer = DriveVaultDataBackup.verified;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'pickVaultFolder':
          return {'id': 'directory', 'token': 'tree', 'lease': 'first'};
        case 'closeSelection':
          return null;
        default:
          throw StateError('Unexpected folder operation');
      }
    });
    final selected = await FolderBackupStorage(_NoGrantWrites())
        .selectVaultFolder(writable: true);
    folder = switch (selected) {
      Ok(:final value) => value,
      Err() => fail('Expected a folder selection'),
    };
  });

  tearDown(() async {
    await folder.close();
    messenger.setMockMethodCallHandler(channel, null);
  });

  BackUpFolderVaultDataUsecase backup() => BackUpFolderVaultDataUsecase(
    () async => null,
    ({required writable}) async => const Err(VaultStorageFailure()),
    (_) async => null,
    reactivate: (selection, _) async {
      events.add('reactivate');
      expect(identical(selection, folder), isTrue);
      return answer;
    },
  );

  Future<FolderVaultDataOutcome> run(
    DriveVaultDataRestoreStatus status, {
    BackUpFolderVaultDataUsecase? data,
  }) =>
      RestoreAndReactivateFolderVaultDataUsecase(
        (_, _) async => (notice: (status: status, counts: null), source: null),
        data,
        () => available,
      ).execute(
        folder,
        recovered,
        onRestored: (_, _) => events.add('restored'),
        onReactivating: () => events.add('reactivating'),
      );

  for (final status in [
    DriveVaultDataRestoreStatus.restored,
    DriveVaultDataRestoreStatus.notFound,
  ]) {
    test(
      'reactivates the folder after a restore that is ${status.name}',
      () async {
        final outcome = await run(status, data: backup());
        expect(events, ['restored', 'reactivating', 'reactivate']);
        expect(outcome.backup, DriveVaultDataBackup.verified);
      },
    );
  }

  test('reports a data backup active elsewhere without moving it', () async {
    answer = DriveVaultDataBackup.elsewhere;
    final outcome = await run(
      DriveVaultDataRestoreStatus.restored,
      data: backup(),
    );
    expect(outcome.backup, DriveVaultDataBackup.elsewhere);
  });

  test('a partial restore leaves the data backup off', () async {
    final outcome = await run(
      DriveVaultDataRestoreStatus.partial,
      data: backup(),
    );
    expect(events, ['restored']);
    expect(outcome.backup, DriveVaultDataBackup.notConfigured);
  });

  for (final status in [
    DriveVaultDataRestoreStatus.failed,
    DriveVaultDataRestoreStatus.skipped,
    DriveVaultDataRestoreStatus.chooseCopy,
  ]) {
    test('a ${status.name} restore reactivates nothing', () async {
      final outcome = await run(status, data: backup());
      expect(events, ['restored']);
      expect(outcome.backup, isNull);
    });
  }

  test('nothing starts once the flag went off during the restore', () async {
    final outcome =
        await RestoreAndReactivateFolderVaultDataUsecase(
          (_, _) async {
            available = false;
            return (
              notice: (
                status: DriveVaultDataRestoreStatus.restored,
                counts: null,
              ),
              source: null,
            );
          },
          backup(),
          () => available,
        ).execute(
          folder,
          recovered,
          onRestored: (_, _) => events.add('restored'),
          onReactivating: () => events.add('reactivating'),
        );
    expect(events, ['restored']);
    expect(outcome.backup, isNull);
  });

  test('a folder closed during the restore is not reactivated', () async {
    final outcome =
        await RestoreAndReactivateFolderVaultDataUsecase(
          (_, _) async {
            await folder.close();
            return (
              notice: (
                status: DriveVaultDataRestoreStatus.restored,
                counts: null,
              ),
              source: null,
            );
          },
          backup(),
          () => available,
        ).execute(
          folder,
          recovered,
          onRestored: (_, _) => events.add('restored'),
          onReactivating: () => events.add('reactivating'),
        );
    expect(events, ['restored']);
    expect(outcome.backup, isNull);
  });
}
