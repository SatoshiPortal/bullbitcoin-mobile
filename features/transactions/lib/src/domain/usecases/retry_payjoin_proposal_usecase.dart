import 'package:primitives/primitives.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:meta/meta.dart';

/// Retries a Payjoin sender's retained proposal, the recovery action the Send
/// page used to own: after the handoff the transaction details are the only
/// screen left, so they must be able to retry it too. Never starts another
/// payment.
class RetryPayjoinProposalUsecase {
  final PayjoinSender _sender;

  const RetryPayjoinProposalUsecase(this._sender);

  @useResult
  Future<Result<PayjoinSession, TransactionFailure>> execute(
    PayjoinSession payjoin,
  ) async {
    return switch (await _sender.retryProposal(payjoin.id)) {
      Ok(:final value) => Ok(value),
      Err(failure: PayjoinUnavailableFailure()) => const Err(
        TransactionPayjoinVerificationFailure('retryProposal: unavailable'),
      ),
      Err(:final failure) => Err(
        TransactionPayjoinProposalRetryFailure(
          'retryProposal failed: ${failure.runtimeType}',
        ),
      ),
    };
  }
}
