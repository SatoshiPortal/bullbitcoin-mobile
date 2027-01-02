import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/repositories/sp_account_repository.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';

/// The SP side of a sync tick: with scanning on and the app in front, make
/// sure the scanner runs.
///
/// A wallet that was never scanned is not started: it needs a start height from
/// the user. Never runs in the background, where the process can be killed
/// mid-scan.
///
/// Registered as a singleton so the in-flight guard serializes ticks: the tip
/// watcher and the sync coordinator drive this independently, and several
/// awaits elapse before `startScan` marks the scanner as running.
class SyncSpWalletUsecase {
  /// How often a start is decided again when the scan state moved meanwhile.
  static const int _maxDecisions = 3;

  final SpAccountRepository _repository;
  final GetSpWalletUsecase _getSpWalletUsecase;
  final ScanSpWalletUsecase _scanSpWalletUsecase;
  final GetSpAutoScanUsecase _getSpAutoScanUsecase;
  final bool Function() _isForeground;

  SyncSpWalletUsecase({
    required this._repository,
    required this._getSpWalletUsecase,
    required this._scanSpWalletUsecase,
    required this._getSpAutoScanUsecase,
    required this._isForeground,
  });

  Future<Result<void, SilentFailure>>? _inFlight;

  Future<Result<void, SilentFailure>> execute() =>
      _inFlight ??= _run().whenComplete(() => _inFlight = null);

  Future<void> stopFollowing() => _repository.stopFollowingWhenIdle();

  /// A scanner that is being stopped does not count: it has to be started
  /// again.
  bool get _scannerRuns => _repository.isScannerRunning;

  Future<Result<void, SilentFailure>> _run() async {
    for (var decision = 0; decision < _maxDecisions; decision++) {
      switch (await _decide()) {
        case Err(:final failure):
          return Err(failure);
        case Ok(value: false):
          return const Ok(null);
        // Refused without a failure when the scan state moved: decide again.
        case Ok(value: true):
          if (_scannerRuns) return const Ok(null);
      }
    }
    return const Err(SilentScanBusy('SP scan state kept changing'));
  }

  /// One decision. `Ok(true)` when it asked for the scanner.
  Future<Result<bool, SilentFailure>> _decide() async {
    if (!_isForeground()) return const Ok(false);
    if (_scannerRuns) {
      // Read on every tick, so a Blindbit server that stopped advancing shows
      // as the wallet falling behind.
      await _repository.refreshChainTip();
      return const Ok(false);
    }

    // Ok(null) when the feature gate is closed or the wallet is not set up.
    switch (await _getSpWalletUsecase.execute()) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: null):
        return const Ok(false);
      case Ok():
        break;
    }

    // The screens measure how far behind the wallet is against it.
    await _repository.refreshChainTip();
    if (!await _getSpAutoScanUsecase.read() ||
        !_isForeground() ||
        !_repository.hasSession ||
        _repository.teardownInProgress ||
        _scannerRuns) {
      return const Ok(false);
    }
    // Read after the last await: the scan port rechecks it.
    final started = await _scanSpWalletUsecase.execute(
      automatic: (revision: _repository.scanRevision),
    );
    return switch (started) {
      Err(:final failure) => Err(failure),
      Ok() => Ok(_getSpAutoScanUsecase.execute() && _isForeground()),
    };
  }
}
