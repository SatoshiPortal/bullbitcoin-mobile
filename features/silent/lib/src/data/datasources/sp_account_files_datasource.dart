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
  /// version's shape: the caller owns the decision to delete it.
  Future<({int? startHeight, bool isPaused})?> readPendingScan(
    String dataDir,
  ) async {
    final file = _pendingScanFile(dataDir);
    final String raw;
    try {
      raw = await file.readAsString();
    } on PathNotFoundException {
      // Only a missing file is evidence that there is nothing to resume.
      return null;
    }
    final data = jsonDecode(raw);
    if (data
        case {'startHeight': final int? height, 'isPaused': final bool paused}
        when height == null || height >= 0) {
      return (startHeight: height, isPaused: paused);
    }
    throw const FormatException('Invalid pending Silent Payments scan');
  }

  /// Replace the pending-scan marker, or delete it when [pending] is null.
  ///
  /// Written to a sibling temp file and renamed, so a process death mid-write
  /// leaves either the previous marker or the new one, never a truncated file.
  Future<void> writePendingScan(
    String dataDir,
    ({int? startHeight, bool isPaused})? pending,
  ) async {
    final file = _pendingScanFile(dataDir);
    if (pending == null) {
      if (await file.exists()) await file.delete();
      return;
    }
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode({
        'startHeight': pending.startHeight,
        'isPaused': pending.isPaused,
      }),
      flush: true,
    );
    await temporary.rename(file.path);
  }

  File _pendingScanFile(String dataDir) => File(
    '$dataDir/${SpStorageNames.accountName}/${SpStorageNames.pendingScanFile}',
  );

  // Unlike exists()/stat(), realpath distinguishes inaccessible paths from
  // missing ones. Only the latter may remove a revocation veto.
  Future<bool> _existsOrThrow(FileSystemEntity entity) async {
    try {
      await entity.resolveSymbolicLinks();
      return true;
    } on PathNotFoundException catch (error) {
      if (error.osError?.errorCode != 2) rethrow; // ENOENT
      return false;
    }
  }

  Future<bool> accountDirExists() async => _existsOrThrow(await _accountDir());

  Future<bool> hasRevokedSentinel() async =>
      _existsOrThrow(_sentinelFile(await _accountDir()));

  /// Write the `.revoked` sentinel into the account dir. With [skipIfPresent]
  /// it leaves an existing sentinel untouched (the partial-delete recovery).
  Future<void> writeRevokedSentinel({bool skipIfPresent = false}) async {
    final root = await dataDir();
    final sentinel = _sentinelFile(
      Directory('$root/${SpStorageNames.accountName}'),
    );
    final timestamp = DateTime.now().toUtc().toIso8601String();
    if (!skipIfPresent || !await _existsOrThrow(sentinel)) {
      await sentinel.writeAsString('revoked-at: $timestamp\n', flush: true);
    }
    await _linkRevocationFile(root).writeAsString('', flush: true);
  }

  // Preserve revocation even when the account directory (and its sentinel)
  // does not survive. Presence alone is the receipt; it contains no data.
  Future<void> preserveRevocation() async {
    await _linkRevocationFile(await dataDir()).writeAsString('', flush: true);
  }

  Future<bool> hasRevocation() async {
    final root = await dataDir();
    return await _existsOrThrow(_linkRevocationFile(root)) ||
        await _existsOrThrow(
          _sentinelFile(Directory('$root/${SpStorageNames.accountName}')),
        );
  }

  Future<void> clearRevocationReceipt() async {
    final receipt = _linkRevocationFile(await dataDir());
    if (!await _existsOrThrow(receipt)) return;
    try {
      await receipt.delete();
    } on PathNotFoundException {
      // Dart's delete can report ENOENT even on EACCES. Recheck the path.
      if (await _existsOrThrow(receipt)) rethrow;
    }
  }

  /// Recursively delete the account dir. No-op when it is already gone.
  Future<void> deleteAccountDir() async {
    final accountDir = await _accountDir();
    if (await _existsOrThrow(accountDir)) {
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
      log.warning('SpAccountFiles: backup discard failed: $e');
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
        log.warning('SpAccountFiles: stale lock delete failed ($name): $e');
      }
    }
  }

  Future<Directory> _accountDir() async =>
      Directory('${await dataDir()}/${SpStorageNames.accountName}');

  File _sentinelFile(Directory accountDir) =>
      File('${accountDir.path}/${SpStorageNames.revokedSentinelFile}');

  File _linkRevocationFile(String root) =>
      File('$root/${SpStorageNames.accountName}.link-revoked');
}
