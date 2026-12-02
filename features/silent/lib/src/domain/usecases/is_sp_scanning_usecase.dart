import 'package:silent/src/domain/ports/sp_scan_control_port.dart';

/// Whether a scan pass is running, tracked in Dart from notifications (no
/// FFI). The facade exposes this through a use-case seam so cross-feature
/// callers (the wallet) can defer their refresh until the scan ends.
class IsSpScanningUsecase {
  final SpScanControlPort _repository;

  IsSpScanningUsecase({required this._repository});

  bool execute() => _repository.isScanningCached;
}
