import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/repositories/sp_auto_scan_repository.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/stop_sp_scan_usecase.dart';

/// Turns scanning on or off. On, the scanner runs whenever the app is in front.
class SetSpAutoScanUsecase {
  final SpAutoScanRepository _repository;
  final ScanSpWalletUsecase _scanSpWalletUsecase;
  final StopSpScanUsecase _stopSpScanUsecase;

  SetSpAutoScanUsecase({
    required this._repository,
    required this._scanSpWalletUsecase,
    required this._stopSpScanUsecase,
  });

  /// [startHeight] is where a wallet that was never scanned begins; only read
  /// when turning on.
  Future<Result<void, SilentFailure>> execute({
    required bool isEnabled,
    int? startHeight,
  }) => isEnabled ? _turnOn(startHeight) : _turnOff();

  // The scanner starts before the switch reads on. The other way round, a sync
  // tick in between could judge a never-scanned wallet before this start is on
  // record, and turn scanning back off under the user.
  Future<Result<void, SilentFailure>> _turnOn(int? startHeight) async {
    final started = await _scanSpWalletUsecase.execute(
      startHeight: startHeight,
    );
    if (started case Err()) return started;
    final saved = await _repository.save(isEnabled: true);
    if (saved case Err()) {
      // An unsaved on would read off again later: turn it off now, and say so.
      await _turnOff();
    }
    return saved;
  }

  // The scanner stops even when the choice could not be saved.
  Future<Result<void, SilentFailure>> _turnOff() async {
    final saved = await _repository.save(isEnabled: false);
    final stopped = await _stopSpScanUsecase.execute();
    return saved is Err ? saved : stopped;
  }
}
