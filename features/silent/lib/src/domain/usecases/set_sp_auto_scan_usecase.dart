import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/repositories/sp_auto_scan_repository.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/stop_sp_scan_usecase.dart';

/// Turns scanning on or off. There is nothing in between: on, the scanner runs
/// whenever the app is in front; off, nothing scans.
///
/// This is what the Scan screen's button and the settings switch both do.
class SetSpAutoScanUsecase {
  final SpAutoScanRepository _repository;
  final ScanSpWalletUsecase _scanSpWalletUsecase;
  final StopSpScanUsecase _stopSpScanUsecase;

  SetSpAutoScanUsecase({
    required this._repository,
    required this._scanSpWalletUsecase,
    required this._stopSpScanUsecase,
  });

  /// [startHeight] is where a wallet that was never scanned begins (null
  /// resumes from the last scanned position); only read when turning on.
  ///
  /// Turning on starts the scanner now, however far behind the wallet is: the
  /// user asking is the go-ahead the month rule waits for. Turning off stops
  /// it, whatever it is doing.
  Future<Result<void, SilentFailure>> execute({
    required bool isEnabled,
    int? startHeight,
  }) => isEnabled ? _turnOn(startHeight) : _turnOff();

  // The scanner starts before the switch reads on. A sync tick that lands in
  // between sees scanning off and leaves it alone; one that lands after finds
  // the scanner running, or the record of this start. The other order would
  // let that tick judge the wallet before the start is on record, and turn
  // scanning back off under the user.
  Future<Result<void, SilentFailure>> _turnOn(int? startHeight) async {
    final started = await _scanSpWalletUsecase.execute(
      startHeight: startHeight,
    );
    if (started case Err()) return started;
    final saved = await _repository.save(isEnabled: true);
    if (saved case Err()) {
      // An on that was not saved reads off again as soon as the stored choice
      // is read back. Better off now, and said, than a scanner behind a
      // switch that reads off.
      await _turnOff();
    }
    return saved;
  }

  // The choice holds for this session even when it could not be saved, so the
  // scanner stops either way and the failed save is what is reported.
  Future<Result<void, SilentFailure>> _turnOff() async {
    final saved = await _repository.save(isEnabled: false);
    final stopped = await _stopSpScanUsecase.execute();
    return saved is Err ? saved : stopped;
  }
}
