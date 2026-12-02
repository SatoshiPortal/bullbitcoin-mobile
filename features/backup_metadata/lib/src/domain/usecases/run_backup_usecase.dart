import 'dart:async';
import 'dart:collection';

import 'package:primitives/primitives.dart';

import '../backup_metadata_failure.dart';
import '../entities/backup_status.dart';
import '../ports/backup_secrets_port.dart';
import '../repositories/backup_metadata_repository.dart';

typedef _RunResult = Result<BackupRunStatus, BackupMetadataFailure>;

final class _PendingRun {
  final BackupSessionRef session;
  final Completer<_RunResult> result = Completer();
  Future<void> Function()? afterRun;

  _PendingRun(this.session, this.afterRun);
}

final class RunBackupUsecase {
  final BackupMetadataRepository _repository;
  final BackupSecretsPort _secrets;
  final Queue<_PendingRun> _pending = Queue();
  bool _running = false;

  RunBackupUsecase(this._repository, this._secrets);

  Future<Result<BackupRunStatus, BackupMetadataFailure>> execute({
    Future<void> Function()? afterRun,
  }) async {
    final captured = await _secrets.session();
    if (captured case Err(:final failure)) return Err(failure);
    final session =
        (captured as Ok<BackupSessionRef, BackupMetadataFailure>).value;
    if (!session.isCurrent) {
      return const Err(BackupMetadataScopeChangedFailure());
    }
    if (_running) {
      // Two current references belong to the same live generation. A revoked
      // reference cannot coalesce with a later reopening, even of the same view.
      if (_pending.isNotEmpty && _pending.last.session.isCurrent) {
        final pending = _pending.last;
        pending.afterRun ??= afterRun;
        return pending.result.future;
      }
      final pending = _PendingRun(session, afterRun);
      _pending.add(pending);
      return pending.result.future;
    }
    final pending = _PendingRun(session, afterRun);
    _running = true;
    unawaited(_start(pending));
    return pending.result.future;
  }

  Future<void> _start(_PendingRun pending) async {
    try {
      if (!pending.session.isCurrent) {
        pending.result.complete(const Err(BackupMetadataScopeChangedFailure()));
      } else {
        final result = await _repository.run(session: pending.session);
        await pending.afterRun?.call();
        pending.result.complete(result);
      }
    } catch (error, stack) {
      pending.result.completeError(error, stack);
    } finally {
      if (_pending.isEmpty) {
        _running = false;
      } else {
        unawaited(_start(_pending.removeFirst()));
      }
    }
  }
}
