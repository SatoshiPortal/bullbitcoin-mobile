import 'package:silent/src/domain/usecases/get_sp_feature_gate_usecase.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/ports/sp_scan_port.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:meta/meta.dart';

/// The single Dart entry point to the Rust scanner. Callers are limited to
/// `SetSpAutoScanUsecase` (the user turning scanning on, from the Scan screen,
/// the settings switch or wallet setup) and `SyncSpWalletUsecase` (the sync
/// tick, whose starts carry the month limit). Do NOT call it from a lifecycle
/// hook, timer, route observer or background service directly: the graph test
/// depends on `SyncSpWalletUsecase` staying the only automatic route.
class ScanSpWalletUsecase {
  final GetSpFeatureGateUsecase _getSpFeatureGateUsecase;
  final SpScanPort _repository;

  ScanSpWalletUsecase({
    required this._getSpFeatureGateUsecase,
    required this._repository,
  });

  /// `startHeight` overrides where the first pass begins (null resumes from
  /// the last scanned position); used by the first-scan start chooser.
  ///
  /// [automatic] marks a start the app decided on its own. Its admission is
  /// rechecked in the repository against the state at launch, and one that is
  /// refused returns `Ok(null)` rather than a failure.
  @useResult
  Future<Result<void, SilentFailure>> execute({
    int? startHeight,
    SpAutomaticScanAdmission? automatic,
  }) async {
    if (!await _getSpFeatureGateUsecase.execute()) {
      return const Err(SilentUnsupportedNetwork());
    }
    return _repository.startScan(
      startHeight: startHeight,
      automatic: automatic,
    );
  }
}
