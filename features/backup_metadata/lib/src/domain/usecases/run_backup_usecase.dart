import 'dart:async';
import 'dart:collection';

import 'package:primitives/primitives.dart';

import '../backup_metadata_failure.dart';
import '../entities/backup_content.dart';
import '../entities/backup_status.dart';
import '../ports/backup_secrets_port.dart';
import '../repositories/backup_metadata_repository.dart';

typedef _RunResult = Result<BackupRunStatus, BackupMetadataFailure>;

final class _PendingRun {
  final BackupSessionRef session;
  final Completer<_RunResult> result = Completer();
  Future<void> Function()? afterRun;

  /// Whether any caller joined this run with the automatic intent. One
  /// automatic caller makes the whole coalesced run automatic.
  bool automatic;

  _PendingRun(this.session, this.afterRun, {required this.automatic});
}

final class RunBackupUsecase {
  final BackupMetadataRepository _repository;
  final BackupSecretsPort _secrets;
  final Queue<_PendingRun> _pending = Queue();
  _PendingRun? _active;
  bool _running = false;

  RunBackupUsecase(this._repository, this._secrets);

  /// The currently in-flight run, if any.
  Future<Result<BackupRunStatus, BackupMetadataFailure>>? get activeRun =>
      _active?.result.future;

  BackupHashcoverState? confirmedHashcover(
    BackupRunStatus status,
    BitcoinNetwork network,
  ) => _repository.confirmedHashcover(status, network);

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
    if (_running) {
      // Two current references belong to the same live generation. A revoked
      // reference cannot coalesce with a later reopening, even of the same view.
      if (_pending.isNotEmpty && _pending.last.session.isCurrent) {
        final pending = _pending.last;
        pending.afterRun ??= afterRun;
        // Either join order keeps the automatic intent: a manual run that
        // absorbs an automatic one must not silence a failure it reports.
        pending.automatic = pending.automatic || automatic;
        return pending.result.future;
      }
      final pending = _PendingRun(session, afterRun, automatic: automatic);
      _pending.add(pending);
      return pending.result.future;
    }
    final pending = _PendingRun(session, afterRun, automatic: automatic);
    _active = pending;
    _running = true;
    unawaited(_start(pending));
    return pending.result.future;
  }

  Future<void> _start(_PendingRun pending) async {
    try {
      if (!pending.session.isCurrent) {
        pending.result.complete(const Err(BackupMetadataScopeChangedFailure()));
      } else {
        final result = await _repository.run(
          session: pending.session,
          automatic: pending.automatic,
        );
        await pending.afterRun?.call();
        pending.result.complete(result);
      }
    } catch (error, stack) {
      pending.result.completeError(error, stack);
    } finally {
      if (_pending.isEmpty) {
        _active = null;
        _running = false;
      } else {
        final next = _pending.removeFirst();
        _active = next;
        unawaited(_start(next));
      }
    }
  }
}
