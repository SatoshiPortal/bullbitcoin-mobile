import 'package:primitives/primitives.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:labels/labels.dart';

import '../receive_failure.dart';

import 'package:meta/meta.dart';

/// Receive-owned wrapper around the labels feature's public contract.
class AddReceiveAddressLabelUsecase {
  final Labels _labelsFacade;

  const AddReceiveAddressLabelUsecase(this._labelsFacade);

  /// Adds [label] to the private labels of [address], next to any it has.
  @useResult
  Future<Result<void, ReceiveFailure>> execute({
    required String address,
    required String walletId,
    required String label,
  }) async {
    try {
      final result = await _labelsFacade.store(
        NewLabel.addr(address: address, origin: walletId, label: label),
      );
      if (result case Err(:final failure)) {
        log.warning(
          'Failed to add a receive address label: ${failure.runtimeType}',
        );
        return Err(ReceiveNoteNotSavedFailure(failure.logMessage));
      }
      return const Ok(null);
    } on Exception catch (e, st) {
      log.warning(
        'Failed to add a receive address label',
        error: e.runtimeType,
        trace: st,
      );
      return Err(ReceiveNoteNotSavedFailure(e.toString()));
    }
  }
}
