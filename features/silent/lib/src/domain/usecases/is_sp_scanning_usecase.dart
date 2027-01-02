import 'package:silent/src/domain/ports/sp_scan_control_port.dart';

/// Whether a scan pass is running. Cross-feature callers (the wallet) defer
/// their refresh until it ends.
class IsSpScanningUsecase {
  final SpScanControlPort _repository;

  IsSpScanningUsecase({required this._repository});

  bool execute() => _repository.isScanningCached;
}
