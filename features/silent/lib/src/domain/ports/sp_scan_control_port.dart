import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:meta/meta.dart';

/// Scan operations that cannot start a scan: stopping the scanner, clearing
/// the cursor, reading whether a pass is running, and restarting the electrum
/// listener.
///
/// Deliberately separate from [SpScanPort]: these have several consumers, and
/// none of them may reach `startScan`.
abstract interface class SpScanControlPort {
  /// Scanning was turned off. Returns once the request is made; the scan status
  /// reports the end.
  @useResult
  Future<Result<void, SilentFailure>> stopScan();

  @useResult
  Future<Result<void, SilentFailure>> clearScanState();

  /// Whether a scan pass is running. Callers defer their refreshes until it
  /// ends and never dispose the session under it.
  bool get isScanningCached;

  /// Restart the electrum listener in place (reconnect + re-subscribe +
  /// re-sync). No-op when there is no live session.
  @useResult
  Future<Result<void, SilentFailure>> restartElectrum();
}
