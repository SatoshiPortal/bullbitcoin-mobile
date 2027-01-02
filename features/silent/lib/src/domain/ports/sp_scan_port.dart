import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:meta/meta.dart';

/// A start the app decided on its own, at this [revision] of the scan state.
/// The repository refuses it once that state has moved (a stop, a clear, a new
/// session), or when scanning is off or the app is not in front.
///
/// A wallet that was never scanned needs a start height from the user, so
/// scanning is turned off for it instead.
typedef SpAutomaticScanAdmission = ({int revision});

/// The single Dart entry point to the Rust chain scan.
///
/// This port exists to hold exactly one method. `ScanSpWalletUsecase` is the
/// only class the locator hands it to, so "nothing else starts a scan" is a
/// fact the compiler enforces rather than something a grep has to police. Scan
/// control that cannot start a scan (stop, clear, the running flag) lives on
/// [SpScanControlPort] instead, so its consumers never see this method.
///
/// Do not widen this port, and do not inject it anywhere else. Both would give
/// the capability away.
abstract interface class SpScanPort {
  /// Start the scanner. It scans up to the tip, then each new block, until it
  /// is stopped or fails. [startHeight] is where the first pass begins (null
  /// resumes). Returns once the scanner is spawned, or already running.
  ///
  /// Without [automatic] the user asked for it, and the start is recorded on
  /// disk so a restart resumes it. A refused [automatic] start is `Ok(null)`.
  @useResult
  Future<Result<void, SilentFailure>> startScan({
    int? startHeight,
    SpAutomaticScanAdmission? automatic,
  });
}
