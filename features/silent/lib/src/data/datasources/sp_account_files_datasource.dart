import 'dart:convert';
import 'dart:io';

import 'package:silent/src/data/sp_storage_names.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:path_provider/path_provider.dart';

/// The Silent Payments account directory on disk.
///
/// Wraps `dart:io` and `path_provider`. Every method throws on failure; the
/// repository is the try/catch boundary that turns that into a failure. All
/// file work is async: a recursive delete of the account dir moves hundreds of
/// MB and would otherwise block the UI isolate.
class SpAccountFilesDatasource {
  /// Name suffix of a backup dir, followed by the microsecond timestamp that
  /// makes it unique and orders backups.
  static const String _backupSuffix = '.backup-';

  /// Backup dir a recreate moved the account aside to, so a failed create can
  /// be rolled back. Set by [backupAccountDir], cleared by restore/discard.
  Directory? _recreateBackupDir;

  Future<String> dataDir() async {
    final appDocsDir = await getApplicationDocumentsDirectory();
    return appDocsDir.path;
  }

  /// The pending-scan marker, or null when there is none.
  ///
  /// Throws [FormatException] when the file exists but does not hold this
  /// version's shape: the caller owns the decision to delete it. A marker an
  /// earlier version wrote as paused is such a file: the user had stopped that
  /// scan, so it approves nothing.
  Future<({int? startHeight})?> readPendingScan(String dataDir) async {
    final file = _pendingScanFile(dataDir);
    final String raw;
    try {
      raw = await file.readAsString();
    } on PathNotFoundException {
      // Only a missing file is evidence that there is nothing to resume.
      return null;
    }
    final data = jsonDecode(raw);
    if (data case {'startHeight': final int? height}
        when (height == null || height >= 0) && data['isPaused'] != true) {
      return (startHeight: height);
    }
    throw const FormatException('Invalid pending Silent Payments scan');
  }

  /// Replace the pending-scan marker, or delete it when [pending] is null.
  ///
  /// Written to a sibling temp file and renamed, so a process death mid-write
  /// leaves either the previous marker or the new one, never a truncated file.
  Future<void> writePendingScan(
    String dataDir,
    ({int? startHeight})? pending,
  ) async {
    final file = _pendingScanFile(dataDir);
    if (pending == null) {
      if (await file.exists()) await file.delete();
      return;
    }
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode({'startHeight': pending.startHeight}),
      flush: true,
    );
    await temporary.rename(file.path);
  }

  File _pendingScanFile(String dataDir) => File(
    '$dataDir/${SpStorageNames.accountName}/${SpStorageNames.pendingScanFile}',
  );

  /// Delete account data in a storage format this bwk cannot open. All of it
  /// derives from the seed, so it comes back with a rescan. Returns whether
  /// anything was deleted.
  Future<bool> discardOutdatedAccountData() async {
    final accountDir = await _accountDir();
    if (!await accountDir.exists()) return false;
    if (await _hasCurrentStorageFormat(accountDir)) return false;
    await accountDir.delete(recursive: true);
    return true;
  }

  /// Record that the account dir holds the current storage format.
  ///
  /// Written to a sibling temp file and renamed, like the pending-scan marker.
  Future<void> markStorageFormat() async {
    final accountDir = await _accountDir();
    if (await _hasCurrentStorageFormat(accountDir)) return;
    final file = _storageFormatFile(accountDir);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      '${SpStorageNames.storageFormat}',
      flush: true,
    );
    await temporary.rename(file.path);
  }

  Future<bool> _hasCurrentStorageFormat(Directory accountDir) async {
    final String raw;
    try {
      raw = await _storageFormatFile(accountDir).readAsString();
    } on PathNotFoundException {
      // Only a missing file is evidence of an older format: a marker that
      // cannot be read must not get the account deleted.
      return false;
    }
    return int.tryParse(raw.trim()) == SpStorageNames.storageFormat;
  }

  File _storageFormatFile(Directory accountDir) =>
      File('${accountDir.path}/${SpStorageNames.storageFormatFile}');

  Future<bool> accountDirExists() async => (await _accountDir()).exists();

  Future<bool> hasRevokedSentinel() async =>
      _sentinelFile(await _accountDir()).exists();

  /// Write the `.revoked` sentinel into the account dir. With [skipIfPresent]
  /// it leaves an existing sentinel untouched (the partial-delete recovery).
  Future<void> writeRevokedSentinel({bool skipIfPresent = false}) async {
    final sentinel = _sentinelFile(await _accountDir());
    if (skipIfPresent && await sentinel.exists()) return;
    final timestamp = DateTime.now().toUtc().toIso8601String();
    await sentinel.writeAsString('revoked-at: $timestamp\n', flush: true);
  }

  /// Recursively delete the account dir. No-op when it is already gone.
  Future<void> deleteAccountDir() async {
    final accountDir = await _accountDir();
    if (await accountDir.exists()) {
      await accountDir.delete(recursive: true);
    }
  }

  /// Move the account dir aside to a fresh backup. Returns whether one was
  /// taken; false when there is no account dir.
  Future<bool> backupAccountDir() async {
    final accountDir = await _accountDir();
    if (!await accountDir.exists()) {
      _recreateBackupDir = null;
      return false;
    }
    final backupDir = Directory(
      '${accountDir.path}$_backupSuffix${DateTime.now().microsecondsSinceEpoch}',
    );
    await accountDir.rename(backupDir.path);
    _recreateBackupDir = backupDir;
    return true;
  }

  /// Delete the (partial) account dir, then put the backup back in its place.
  /// Returns whether a backup was restored.
  Future<bool> restoreAccountDir() async {
    final accountDir = await _accountDir();
    if (await accountDir.exists()) {
      await accountDir.delete(recursive: true);
    }
    final backupDir = _recreateBackupDir;
    if (backupDir == null || !await backupDir.exists()) return false;
    await backupDir.rename(accountDir.path);
    _recreateBackupDir = null;
    return true;
  }

  /// Drop the backup after a recreate succeeded. Returns whether the backup is
  /// gone; false when the delete failed, so the caller can report it.
  Future<bool> discardBackup() async {
    final backupDir = _recreateBackupDir;
    _recreateBackupDir = null;
    if (backupDir == null || !await backupDir.exists()) return true;
    try {
      await backupDir.delete(recursive: true);
      return true;
    } on FileSystemException catch (e) {
      log.warning('SpAccountFiles: backup discard failed: ${e.runtimeType}');
      return false;
    }
  }

  /// Backup dirs sitting next to the account dir, newest first.
  Future<List<Directory>> findOrphanBackups() async {
    final root = Directory(await dataDir());
    if (!await root.exists()) return const [];
    final prefix = '${SpStorageNames.accountName}$_backupSuffix';
    final found = <(int, Directory)>[];
    await for (final entry in root.list(followLinks: false)) {
      if (entry is! Directory) continue;
      final name = entry.path.split(Platform.pathSeparator).last;
      if (!name.startsWith(prefix)) continue;
      final stamp = int.tryParse(name.substring(prefix.length));
      if (stamp == null) continue;
      found.add((stamp, entry));
    }
    found.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (_, dir) in found) dir];
  }

  /// Self-heal a recreate that died between the backup and the create: with no
  /// account dir but a backup on disk, move the newest one back into place and
  /// delete the rest. Returns whether one was adopted.
  Future<bool> adoptNewestBackup() async {
    final accountDir = await _accountDir();
    if (await accountDir.exists()) return false;
    final backups = await findOrphanBackups();
    if (backups.isEmpty) return false;
    await backups.first.rename(accountDir.path);
    _recreateBackupDir = null;
    for (final stale in backups.skip(1)) {
      await stale.delete(recursive: true);
    }
    return true;
  }

  /// Delete every leftover backup dir.
  Future<void> deleteOrphanBackups() async {
    _recreateBackupDir = null;
    for (final backup in await findOrphanBackups()) {
      await backup.delete(recursive: true);
    }
  }

  /// Delete every advisory lock left in the account dir. A lock that cannot be
  /// deleted is logged, not fatal: the create reports the real failure.
  Future<void> clearStaleLocks() async {
    final accountDir = await _accountDir();
    for (final name in SpStorageNames.lockFiles) {
      final lock = File('${accountDir.path}/$name');
      if (!await lock.exists()) continue;
      try {
        await lock.delete();
      } catch (e) {
        log.warning(
          'SpAccountFiles: stale lock delete failed ($name): ${e.runtimeType}',
        );
      }
    }
  }

  Future<Directory> _accountDir() async =>
      Directory('${await dataDir()}/${SpStorageNames.accountName}');

  File _sentinelFile(Directory accountDir) =>
      File('${accountDir.path}/${SpStorageNames.revokedSentinelFile}');
}
