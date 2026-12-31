import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:meta/meta.dart';

/// A start the app decided on its own: the state it was decided on.
///
/// The sync path reads whether a scanner runs, then asks for one; between
/// those steps the session can be recycled or the user can turn scanning off
/// or clear the scan. Carrying the [revision] lets the repository refuse a
/// decision that no longer applies. The repository additionally checks live
/// foreground and opt-in at the native boundary, without passing a callback in
/// the request.
///
/// A wallet that was never scanned is not scanned unasked: it needs a start
/// height, which only the user can give, so scanning is turned off instead.
/// Any other wallet is caught up however far behind it is.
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
  /// Start the scanner. It scans up to the tip, then keeps following the chain
  /// and scans each new block, until it is stopped or fails. `startHeight`
  /// overrides where the first pass begins (null resumes from the last scanned
  /// position). Returns as soon as the scanner is spawned, or at once when it
  /// is already running; what it does arrives as the scan status.
  ///
  /// Without [automatic] the user asked for it: the start is recorded on disk,
  /// so a restart resumes the catch-up from the height they chose. [automatic]
  /// marks a
  /// start the app decided on its own: the repository checks its revision
  /// before spawning anything, reports `Ok(null)` for a decision that no
  /// longer applies or that only the user may make, and records nothing.
  @useResult
  Future<Result<void, SilentFailure>> startScan({
    int? startHeight,
    SpAutomaticScanAdmission? automatic,
  });
}
