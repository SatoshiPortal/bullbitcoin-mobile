import 'package:bull_logger/bull_logger.dart';

import 'check_backup_monitoring_usecase.dart';

/// One call from the foreground process root, independent of screen sessions.
final class StartBackupMonitoringUsecase {
  final CheckBackupMonitoringUsecase _check;
  bool _started = false;

  StartBackupMonitoringUsecase(this._check);

  Future<void> execute() async {
    if (_started) return;
    _started = true;
    log.fine('recoverbull.monitoring.start');
    await _check.execute();
    log.fine('recoverbull.monitoring.finished');
  }
}
