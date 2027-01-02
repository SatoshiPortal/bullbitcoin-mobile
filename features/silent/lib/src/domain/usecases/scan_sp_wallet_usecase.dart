import 'package:bull_logger/bull_logger.dart';
import 'package:silent/src/domain/usecases/get_sp_feature_gate_usecase.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/ports/sp_scan_port.dart';
import 'package:silent/src/domain/repositories/sp_backend_config_repository.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:meta/meta.dart';

/// The single Dart entry point to the Rust scanner, called only by
/// `SetSpAutoScanUsecase` (the user) and `SyncSpWalletUsecase` (the sync tick).
/// Do NOT call it from a lifecycle hook, timer, route observer or background
/// service: the graph test depends on it.
class ScanSpWalletUsecase {
  final GetSpFeatureGateUsecase _getSpFeatureGateUsecase;
  final SpScanPort _repository;
  final SpBackendConfigRepository _configRepository;

  ScanSpWalletUsecase({
    required this._getSpFeatureGateUsecase,
    required this._repository,
    required this._configRepository,
  });

  /// `startHeight` overrides where the first pass begins (null resumes from
  /// the last scanned position); used by the first-scan start chooser.
  @useResult
  Future<Result<void, SilentFailure>> execute({
    int? startHeight,
    SpAutomaticScanAdmission? automatic,
  }) async {
    if (!await _getSpFeatureGateUsecase.execute()) {
      return const Err(SilentUnsupportedNetwork());
    }
    final result = await _repository.startScan(
      startHeight: startHeight,
      automatic: automatic,
    );
    if (result case Ok() when startHeight != null) {
      await _recordBirthday(startHeight);
    }
    return result;
  }

  /// The birthday is the lowest block a scan was asked to start from. A failed
  /// write never fails the start.
  Future<void> _recordBirthday(int height) async {
    try {
      final saved = await _configRepository.recordBirthdayHeight(height);
      if (saved case Err(:final failure)) {
        log.warning('SP birthday save failed: ${failure.runtimeType}');
      }
    } catch (e) {
      log.warning('SP birthday save failed: ${e.runtimeType}');
    }
  }
}
