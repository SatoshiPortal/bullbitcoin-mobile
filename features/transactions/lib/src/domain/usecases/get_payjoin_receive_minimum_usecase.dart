import 'package:bull_logger/bull_logger.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

/// The receive-side Payjoin minimum, so the transaction details can say why a
/// payment was received without Payjoin: the engine declines a request below
/// this anti-probing threshold before any negotiation, and only the stored
/// policy knows it.
///
/// A failed read yields null rather than a failure: the explanation then stays
/// generic. Guessing a threshold would let the details claim a decline reason
/// it cannot prove.
class GetPayjoinReceiveMinimumUsecase {
  final PayjoinPolicyAccess _policy;

  const GetPayjoinReceiveMinimumUsecase(this._policy);

  @useResult
  Future<int?> execute() async {
    try {
      return switch (await _policy.load()) {
        Ok(:final value) => value.minimumAmount.value.toInt(),
        Err(:final failure) => _unavailable(failure),
      };
    } on Object catch (e, st) {
      log.warning(
        'Failed to read the Payjoin receive minimum',
        error: e.runtimeType,
        trace: st,
      );
      return null;
    }
  }

  int? _unavailable(PayjoinFailure failure) {
    log.warning(
      'Failed to read the Payjoin receive minimum: ${failure.runtimeType}',
    );
    return null;
  }
}
