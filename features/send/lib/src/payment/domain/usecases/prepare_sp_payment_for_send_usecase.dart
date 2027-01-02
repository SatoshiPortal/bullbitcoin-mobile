import 'package:fees/fees.dart';
import 'package:primitives/primitives.dart';
import 'package:send/src/payment/domain/send_failure.dart';
import 'package:send/src/payment/domain/sp_failure_mapping.dart';
import 'package:silent/silent.dart';

class PrepareSpPaymentForSendUsecase {
  final Silent _silent;

  PrepareSpPaymentForSendUsecase(this._silent);

  Future<Result<SilentTxDraft, SendFailure>> execute({
    required List<SilentRecipient> recipients,
    required NetworkFee? fee,
  }) async {
    if (fee is AbsoluteFee) {
      return const Err(
        SendTransactionBuildFailure(
          'Silent Payments requires a fee rate, not an absolute fee',
        ),
      );
    }
    final prepared = await _silent.preparePayment(
      recipients: recipients,
      feerateSatVb: _feerateSatVb(fee),
    );
    // Read off the draft, which also holds the amount a MAX send ends up with.
    // Nodes refuse such a payment, so it must not reach the broadcast.
    if (prepared case Ok(value: final draft)
        when draft.outputs.any(
          (output) =>
              output.amountSat.value < BigInt.from(output.address.dustLimitSat),
        )) {
      return const Err(SendAmountBelowDustFailure());
    }
    return prepared.mapErr(
      (failure) =>
          failure.toSendFailure() ??
          SendTransactionBuildFailure(failure.logMessage),
    );
  }

  // SP spends at a whole sat/vB rate and never below the one sat/vB relay
  // floor, including when no fee has been picked yet.
  BigInt _feerateSatVb(NetworkFee? fee) {
    if (fee == null) return BigInt.one;
    final rate = fee.value.round();
    return BigInt.from(rate < 1 ? 1 : rate);
  }
}
