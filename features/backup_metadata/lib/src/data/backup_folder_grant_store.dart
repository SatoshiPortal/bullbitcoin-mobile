import 'package:backup_storage/backup_storage.dart' show FolderGrantStore;

import 'backup_metadata_store.dart';

/// Keeps the chosen folder's grant and write receipts in the encrypted
/// journal, so a continuous backup reuses the folder without a new pick.
final class BackupFolderGrantStore implements FolderGrantStore {
  final BackupMetadataStore _store;

  const BackupFolderGrantStore(this._store);

  @override
  Future<T> exclusive<T>(Future<T> Function() operation) =>
      _store.folderGrantLocked(operation);

  @override
  Future<String?> read() => _store.readFolderGrant();

  @override
  Future<void> write(String? state) => _store.writeFolderGrant(state);
}
