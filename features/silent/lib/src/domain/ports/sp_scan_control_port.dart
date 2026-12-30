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
  /// Stop the scanner because scanning was turned off, whatever it is doing.
  /// Returns once the request is made: the scanner ends on its own thread and
  /// the scan status reports it. A catch-up the user had started is no longer
  /// resumed after a restart.
  @useResult
  Future<Result<void, SilentFailure>> stopScan();

  @useResult
  Future<Result<void, SilentFailure>> clearScanState();

  /// Whether a scan pass is running, tracked in Dart from notifications (no
  /// FFI). Callers defer their refreshes until it ends and never dispose the
  /// session under it.
  bool get isScanningCached;

  /// Restart the electrum listener in place (reconnect + re-subscribe +
  /// re-sync). No-op when there is no live session.
  @useResult
  Future<Result<void, SilentFailure>> restartElectrum();
}
