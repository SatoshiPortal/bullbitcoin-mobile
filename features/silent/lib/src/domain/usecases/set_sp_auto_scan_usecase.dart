import 'dart:async';

import 'package:bull_logger/bull_logger.dart';
import 'package:silent/src/domain/repositories/sp_account_repository.dart';
import 'package:silent/src/domain/repositories/sp_auto_scan_repository.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/sync_sp_wallet_usecase.dart';

/// Turns automatic scanning on or off. The repository owns the cached value the
/// sync path and the UI read.
class SetSpAutoScanUsecase {
  final SpAutoScanRepository _repository;
  final SpAccountRepository? _account;
  final SyncSpWalletUsecase? _sync;

  SetSpAutoScanUsecase({required this._repository, this._account, this._sync});

  Future<Result<void, SilentFailure>> execute({required bool isEnabled}) async {
    final result = await _repository.save(isEnabled: isEnabled);
    // Turned off: the scanner stops watching for the next block.
    if (result case Ok() when !isEnabled) {
      await _account?.stopFollowingWhenIdle();
    }
    // Turned on: start scanning now. Sync ticks otherwise come only from Home
    // and the app returning to the front, so the wallet would wait for one.
    if (result case Ok() when isEnabled) {
      if (_sync case final sync?) {
        unawaited(
          sync.execute().then((synced) {
            if (synced case Err(:final failure)) {
              log.warning('SetSpAutoScanUsecase: ${failure.logMessage}');
            }
          }),
        );
      }
    }
    return result;
  }
}
