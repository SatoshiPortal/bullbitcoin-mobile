import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/domain/repositories/sp_account_repository.dart';

/// What the scanner is doing: the current value first, then every change.
class WatchSpScanStatusUsecase {
  final SpAccountRepository _repository;

  WatchSpScanStatusUsecase({required this._repository});

  Stream<SpScanStatus> execute() => _repository.scanStatus;
}
