import 'dart:async';

import 'package:primitives/primitives.dart';

import '../backup_metadata_failure.dart';
import '../entities/backup_status.dart';
import '../repositories/backup_metadata_repository.dart';

final class RunBackupUsecase {
  final BackupMetadataRepository _repository;
  bool _running = false;
  Completer<Result<BackupRunStatus, BackupMetadataFailure>>? _trailing;

  RunBackupUsecase(this._repository);

  Future<Result<BackupRunStatus, BackupMetadataFailure>> execute() {
    if (_running) {
      return (_trailing ??= Completer()).future;
    }
    return _start();
  }

  Future<Result<BackupRunStatus, BackupMetadataFailure>> _start() {
    _running = true;
    return Future.sync(_repository.run).whenComplete(_advance);
  }

  void _advance() {
    final next = _trailing;
    _trailing = null;
    if (next == null) {
      _running = false;
    } else {
      next.complete(_start());
    }
  }
}
