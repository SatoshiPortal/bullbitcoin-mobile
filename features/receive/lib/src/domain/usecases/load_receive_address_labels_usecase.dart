import 'package:primitives/primitives.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:labels/labels.dart';

import '../receive_failure.dart';

import 'package:meta/meta.dart';

/// Receive-owned wrapper around the labels feature's public contract.
class LoadReceiveAddressLabelsUsecase {
  final Labels _labelsFacade;

  const LoadReceiveAddressLabelsUsecase(this._labelsFacade);

  /// The private labels on [address], once each, in the order they were
  /// added. System labels are not the user's and are left out.
  @useResult
  Future<Result<List<String>, ReceiveFailure>> execute(String address) async {
    try {
      final result = await _labelsFacade.fetch(reference: address);
      return switch (result) {
        Ok(value: final labels) => Ok([
          ...{
            for (final label in labels)
              if (label.type == LabelType.address &&
                  !LabelSystem.isSystemLabel(label.label))
                label.label,
          },
        ]),
        Err(:final failure) => Err(
          ReceiveUnexpectedFailure(failure.logMessage),
        ),
      };
    } on Exception catch (e, st) {
      log.warning(
        'Failed to load the receive address labels',
        error: e.runtimeType,
        trace: st,
      );
      return Err(ReceiveUnexpectedFailure(e.toString()));
    }
  }
}
