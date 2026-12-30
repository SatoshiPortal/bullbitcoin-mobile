import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/repositories/sp_account_repository.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/sp_scan_policy.dart';
import 'package:silent/src/domain/usecases/get_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';

/// The SP side of a sync tick: with scanning on and the app in front, make
/// sure the scanner runs.
///
/// It asks for the scanner as a start the app decided on its own, which the
/// scan port admits only up to [spAutoScanMaxBlocksBehind]: a wallet that was
/// never scanned, or one further behind than that, is not scanned unasked.
/// Scanning is turned off instead, and the user turns it back on. A catch-up
/// the user had already started is resumed however far behind it still is.
///
/// Never runs outside the foreground: a backgrounded process can be frozen or
/// killed mid-scan, and a scanner waiting for blocks asks the server every two
/// seconds.
///
/// Registered as a singleton so the in-flight guard serializes ticks: the tip
/// watcher and the sync coordinator drive this independently, and several
/// awaits elapse before `startScan` marks the scanner as running.
class SyncSpWalletUsecase {
  /// A start is refused when the scan state moved while it was being decided.
  /// It is then decided again, this many times at most.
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

  /// The app left the foreground: a scanner that only waits for blocks stops.
  Future<void> stopFollowing() => _repository.stopFollowingWhenIdle();

  /// Whether a scanner runs and is staying. One that is being stopped is not
  /// left alone: the app came back to the front before it had ended, and it
  /// has to be started again.
  bool get _scannerRuns => _repository.isScannerRunning;

  Future<Result<void, SilentFailure>> _run() async {
    for (var decision = 0; decision < _maxDecisions; decision++) {
      switch (await _decide()) {
        case Err(:final failure):
          return Err(failure);
        // Nothing to start, or the scanner was started.
        case Ok(value: false):
          return const Ok(null);
        // The start was asked for. It is refused, without a failure, when the
        // scan state moved meanwhile: a tip, or the end of an earlier scanner.
        // That is a reason to decide again, not to leave scanning on with
        // nothing running.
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
      // A scanner that waits says so once, with the Blindbit tip of that
      // moment. The header tip is read on every tick, so a Blindbit server
      // that stopped advancing shows as the wallet falling behind.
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

    // bwk does not report a tip it reaches one block at a time, so it is read
    // here. The scanner does not need it; the screens measure how far behind
    // the wallet is against it, most of all while scanning is off.
    await _repository.refreshChainTip();
    if (!await _getSpAutoScanUsecase.read() ||
        !_isForeground() ||
        !_repository.hasSession ||
        _repository.teardownInProgress ||
        _scannerRuns) {
      return const Ok(false);
    }
    // The revision is read after the last await. The scan port rechecks it,
    // so a Clear, a Stop or a session replacement in between is not undone.
    final started = await _scanSpWalletUsecase.execute(
      automatic: (
        revision: _repository.scanRevision,
        maxBlocks: spAutoScanMaxBlocksBehind,
      ),
    );
    return switch (started) {
      Err(:final failure) => Err(failure),
      // Turned off while it was asked for: by the user, or by the scan port
      // for a wallet only the user may start.
      Ok() => Ok(_getSpAutoScanUsecase.execute() && _isForeground()),
    };
  }
}
