import 'package:primitives/primitives.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:labels/labels.dart';

import '../receive_failure.dart';

import 'package:meta/meta.dart';

/// Receive-owned wrapper around the labels feature's public contract.
class RemoveReceiveAddressLabelUsecase {
  final Labels _labelsFacade;

  const RemoveReceiveAddressLabelUsecase(this._labelsFacade);

  /// Removes [label] from the private labels of [address], every copy of it,
  /// and leaves its other labels as they are.
  @useResult
  Future<Result<void, ReceiveFailure>> execute({
    required String address,
    required String label,
  }) async {
    try {
      final fetched = await _labelsFacade.fetch(reference: address);
      if (fetched case Err(:final failure)) {
        return Err(ReceiveNoteNotSavedFailure(failure.logMessage));
      }
      final labels = fetched.fold((value) => value, (_) => const <Label>[]);
      for (final stored in labels) {
        if (stored.type != LabelType.address || stored.label != label) {
          continue;
        }
        final result = await _labelsFacade.trash(stored.id);
        if (result case Err(:final failure)) {
          log.warning(
            'Failed to remove a receive address label: ${failure.runtimeType}',
          );
          return Err(ReceiveNoteNotSavedFailure(failure.logMessage));
        }
      }
      return const Ok(null);
    } on Exception catch (e, st) {
      log.warning(
        'Failed to remove a receive address label',
        error: e.runtimeType,
        trace: st,
      );
      return Err(ReceiveNoteNotSavedFailure(e.toString()));
    }
  }
}
