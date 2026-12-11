import 'package:primitives/primitives.dart';
import 'package:silent/src/data/datasources/sp_account_files_datasource.dart';
import 'package:silent/src/domain/ports/sp_account_files_port.dart';
import 'package:silent/src/domain/silent_failure.dart';

/// Secondary adapter for the Silent Payments account directory. One external
/// system (the filesystem) behind one datasource, and the try/catch boundary
/// that turns a thrown `dart:io` error into a typed [SilentFailure].
///
/// Kept apart from the session adapter on purpose: none of this touches the
/// FFI, and the sequencing a revoke or a recreate needs is orchestration that
/// belongs in a use case.
///
/// Shares its datasource instance with the session adapter, which still needs
/// the data dir and the stale-lock sweep when it opens an account. The
/// datasource carries the recreate backup across calls, so there must be
/// exactly one of it.
class SpAccountFilesRepository implements SpAccountFilesPort {
  final SpAccountFilesDatasource _files;

  SpAccountFilesRepository({required this._files});

  @override
  Future<Result<bool, SilentFailure>> accountDirExists() =>
      _guard(_files.accountDirExists, 'account dir lookup');

  @override
  Future<Result<void, SilentFailure>> writeRevokedSentinel({
    bool skipIfPresent = false,
  }) => _guard(
    () => _files.writeRevokedSentinel(skipIfPresent: skipIfPresent),
    'revoke sentinel write',
  );

  @override
  Future<Result<void, SilentFailure>> deleteAccountDir() =>
      _guard(_files.deleteAccountDir, 'account dir delete');

  @override
  Future<Result<bool, SilentFailure>> backupAccountDir() =>
      _guard(_files.backupAccountDir, 'account dir backup');

  @override
  Future<Result<bool, SilentFailure>> restoreAccountDir() =>
      _guard(_files.restoreAccountDir, 'account dir restore');

  @override
  Future<Result<void, SilentFailure>> discardBackup() async {
    // The datasource reports a failed delete as false rather than throwing, so
    // that case needs its own failure.
    final discarded = await _guard(_files.discardBackup, 'backup discard');
    return switch (discarded) {
      Ok(value: true) => const Ok(null),
      Ok() => const Err(SilentUnexpected('SP backup discard failed')),
      Err(:final failure) => Err(failure),
    };
  }

  @override
  Future<Result<bool, SilentFailure>> adoptNewestBackup() =>
      _guard(_files.adoptNewestBackup, 'backup adopt');

  @override
  Future<Result<void, SilentFailure>> deleteOrphanBackups() =>
      _guard(_files.deleteOrphanBackups, 'orphan backup delete');

  Future<Result<bool, SilentFailure>> hasRevokedSentinel() =>
      _guard(_files.hasRevokedSentinel, 'sentinel check');

  @override
  Future<Result<bool, SilentFailure>> hasRevocation() =>
      _guard(_files.hasRevocation, 'revocation check');

  @override
  Future<Result<void, SilentFailure>> preserveRevocation() =>
      _guard(_files.preserveRevocation, 'revocation receipt write');

  @override
  Future<Result<void, SilentFailure>> clearRevocationReceipt() =>
      _guard(_files.clearRevocationReceipt, 'revocation receipt clear');

  /// The one try/catch boundary: every datasource call throws on failure and
  /// comes back as a typed failure carrying only a log message.
  Future<Result<T, SilentFailure>> _guard<T>(
    Future<T> Function() body,
    String what,
  ) async {
    try {
      return Ok(await body());
    } catch (e) {
      return Err(SilentUnexpected('SP $what failed: $e'));
    }
  }
}
