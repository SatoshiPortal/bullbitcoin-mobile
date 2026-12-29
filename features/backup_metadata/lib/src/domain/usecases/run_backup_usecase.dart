import 'dart:async';
import 'dart:collection';

import 'package:primitives/primitives.dart';

import '../backup_metadata_failure.dart';
import '../entities/backup_status.dart';
import '../entities/drive_backup_creation.dart';
import '../ports/backup_secrets_port.dart';
import '../repositories/backup_metadata_repository.dart';
import '../repositories/drive_backup_repository.dart';

typedef _RunResult = Result<BackupRunStatus, BackupMetadataFailure>;

final class _PendingRun {
  final BackupSessionRef session;
  final Completer<_RunResult> result = Completer();
  Future<void> Function()? afterRun;

  /// Whether any caller joined this run with the automatic intent. One
  /// automatic caller makes the whole coalesced run automatic.
  bool automatic;

  /// Whether any caller asked to verify the backup on the destination.
  bool verifyRemote;

  _PendingRun(this.session, this.afterRun, {required this.automatic})
    : verifyRemote = !automatic;
}

final class RunBackupUsecase {
  final BackupMetadataRepository _repository;
  final BackupSecretsPort _secrets;
  final Queue<({Future<void> Function() start, _PendingRun? ordinary})>
  _pending = Queue();
  bool _running = false;

  RunBackupUsecase(this._repository, this._secrets);

  Future<Result<BackupRunStatus, BackupMetadataFailure>> execute({
    Future<void> Function()? afterRun,
    bool automatic = false,
  }) async {
    final captured = await _secrets.session();
    if (captured case Err(:final failure)) return Err(failure);
    final session =
        (captured as Ok<BackupSessionRef, BackupMetadataFailure>).value;
    if (!session.isCurrent) {
      return const Err(BackupMetadataScopeChangedFailure());
    }
    if (_pending.isNotEmpty) {
      // A revoked session cannot coalesce with a later reopening. A bound
      // Drive run cannot satisfy an ordinary run (or vice versa).
      final trailing = _pending.last.ordinary;
      if (trailing != null && trailing.session.isCurrent) {
        trailing.afterRun ??= afterRun;
        trailing.automatic = trailing.automatic || automatic;
        trailing.verifyRemote = trailing.verifyRemote || !automatic;
        return trailing.result.future;
      }
    }
    final pending = _PendingRun(session, afterRun, automatic: automatic);
    return _enqueue(pending.result, () async {
      if (!session.isCurrent) {
        return const Err(BackupMetadataScopeChangedFailure());
      }
      final result = await _repository.run(
        session: session,
        automatic: pending.automatic,
        verifyRemote: pending.verifyRemote,
      );
      await pending.afterRun?.call();
      return result;
    }, ordinary: pending);
  }

  Future<Result<DriveBackupCreation, BackupMetadataFailure>> executeForDrive(
    DriveBackupRepository repository,
    DriveBackupPlan configured, {
    required Future<void> Function() afterRun,
  }) => _enqueue(Completer(), () async {
    final result = await repository.runForDrive(configured);
    await afterRun();
    return result;
  });

  Future<T> _enqueue<T>(
    Completer<T> completer,
    Future<T> Function() action, {
    _PendingRun? ordinary,
  }) {
    Future<void> start() async {
      try {
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      } finally {
        if (_pending.isEmpty) {
          _running = false;
        } else {
          unawaited(_pending.removeFirst().start());
        }
      }
    }

    if (_running) {
      _pending.add((start: start, ordinary: ordinary));
    } else {
      _running = true;
      unawaited(start());
    }
    return completer.future;
  }
}
