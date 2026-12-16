import 'dart:io';

import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';

import '../domain/backup_metadata_failure.dart';
import 'backup_metadata_store.dart';

/// The Data backup switch, kept in the module's own journal.
final class DataBackupFlagRepository {
  final BackupMetadataStore _store;

  const DataBackupFlagRepository(this._store);

  Future<Result<bool, BackupMetadataFailure>> read() =>
      _guard(_store.readFeatureEnabled);

  Future<Result<void, BackupMetadataFailure>> write(bool enabled) =>
      _guard(() => _store.writeFeatureEnabled(enabled));

  Future<Result<T, BackupMetadataFailure>> _guard<T>(
    Future<T> Function() action,
  ) async {
    try {
      return Ok(await action());
    } on BackupMetadataGuardBusy {
      return const Err(BackupMetadataBusyFailure());
    } on BackupMetadataStoreNotReady {
      return const Err(BackupMetadataNotReadyFailure());
    } on SqliteException {
      return const Err(BackupMetadataUnexpectedFailure());
    } on FileSystemException {
      return const Err(BackupMetadataUnexpectedFailure());
    }
  }
}
