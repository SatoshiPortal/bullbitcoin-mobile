import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/repositories/sp_account_repository.dart';
import 'package:silent/src/domain/entities/sp_wallet.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/sp_scan_policy.dart';
import 'package:silent/src/domain/usecases/get_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/is_sp_scanning_usecase.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';

/// The SP side of an automatic sync tick: resume the chain scan when the wallet
/// already had one in flight, or when [SpScanPolicy] says it is close enough to
/// the tip to do it without asking.
///
/// Never runs outside the foreground: a backgrounded process can be frozen or
/// killed mid-scan, and a scanner waiting for blocks asks the server every two
/// seconds. A wallet with no
/// cursor, or one far enough behind that the scan would be long, is left for
/// the user to start by hand.
///
/// Registered as a singleton so the in-flight guard serializes ticks: the tip
/// watcher and the sync coordinator drive this independently, and the
/// `isScanning` check below cannot separate them on its own (two awaits elapse
/// before `startScan` sets the flag, so both would pass it).
class SyncSpWalletUsecase {
  final SpAccountRepository _repository;
  final GetSpWalletUsecase _getSpWalletUsecase;
  final IsSpScanningUsecase _isSpScanningUsecase;
  final ScanSpWalletUsecase _scanSpWalletUsecase;
  final GetSpAutoScanUsecase _getSpAutoScanUsecase;
  final bool Function() _isForeground;

  SyncSpWalletUsecase({
    required this._repository,
    required this._getSpWalletUsecase,
    required this._isSpScanningUsecase,
    required this._scanSpWalletUsecase,
    required this._getSpAutoScanUsecase,
    required this._isForeground,
  });

  Future<Result<void, SilentFailure>>? _inFlight;
  bool _inFlightResumeOnly = false;

  /// [resumeOnly] is the retry path: it picks up a scan the app already had in
  /// flight and never starts one from the policy, so a failed scan is retried
  /// without turning every tick into a fresh automatic scan.
  Future<Result<void, SilentFailure>> execute({bool resumeOnly = false}) {
    if (_inFlight case final active?) {
      // A full tick that arrives behind a resume-only one must not be dropped:
      // queue it, so the policy still gets its say this round.
      if (_inFlightResumeOnly && !resumeOnly) {
        return active.then((_) => execute());
      }
      return active;
    }
    _inFlightResumeOnly = resumeOnly;
    return _inFlight = _run(resumeOnly: resumeOnly)
        .whenComplete(() => _inFlight = null);
  }

  /// The app left the foreground: an idle scanner stops watching for blocks.
  Future<void> stopFollowing() => _repository.stopFollowingWhenIdle();

  Future<Result<void, SilentFailure>> _run({required bool resumeOnly}) async {
    if (!_isForeground() || _isSpScanningUsecase.execute()) {
      return const Ok(null);
    }

    // Ok(null) when the feature gate is closed or the wallet is not set up.
    switch (await _getSpWalletUsecase.execute()) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: null):
        return const Ok(null);
      case Ok():
        break;
    }

    // bwk does not report a tip it reaches one block at a time, so read it
    // before the policy judges against it.
    await _repository.refreshChainTip();
    if (!await _getSpAutoScanUsecase.read() ||
        !_isForeground() ||
        _isSpScanningUsecase.execute() ||
        !_repository.hasSession ||
        _repository.teardownInProgress ||
        // The scanner is alive and watching for the next block.
        _repository.isFollowingChain) {
      return const Ok(null);
    }
    // Read the snapshot and its revision together, without yielding to Clear,
    // Stop or session replacement. The scan port rechecks this revision.
    final admission = (revision: _repository.scanRevision);
    final SilentWallet wallet;
    switch (_repository.snapshot()) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        wallet = value;
    }
    if (wallet.isPendingScanPaused) return const Ok(null);
    if (wallet.hasPendingScan) {
      return _scanSpWalletUsecase.execute(automatic: admission);
    }
    if (resumeOnly && !_repository.canRetryAutomaticScan) return const Ok(null);

    final policy = SpScanPolicy(
      lastScannedHeight: wallet.lastScannedHeight,
      chainTip: _repository.chainTip(),
    );
    // An up-to-date wallet still starts the scanner: it stays alive to watch
    // for the next block, and it is what scans it.
    if (policy.trigger != SpScanTrigger.automatic &&
        policy.trigger != SpScanTrigger.upToDate) {
      return const Ok(null);
    }

    return _scanSpWalletUsecase.execute(automatic: admission);
  }
}
