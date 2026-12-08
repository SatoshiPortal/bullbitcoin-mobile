import 'package:bull_exchange/src/exchange_answers.dart';
import 'package:bull_exchange/src/withdraw/domain/withdraw_state.dart';
import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart';

/// Reads what the withdraw flow opens with: the session account's summary.
class LoadWithdrawContextUsecase {
  final Exchange _exchange;

  const LoadWithdrawContextUsecase(this._exchange);

  Future<Result<WithdrawContext, ExchangeReadFailure>> execute(
    ExchangeSession session,
  ) async {
    final summary = readOfResult(
      await _exchange.getUserSummary(session.environment),
    );
    return switch (summary) {
      Ok(:final value) => Ok(WithdrawContext(value)),
      Err(failure: ExchangeMissingFailure()) => const Err(
        ExchangeMissingFailure(),
      ),
      Err(
        failure: ExchangeUnreachableFailure(:final reason, :final isNetwork),
      ) =>
        Err(ExchangeUnreachableFailure(reason, isNetwork: isNetwork)),
      Err(failure: ExchangeSessionRejectedFailure(:final why)) => Err(
        ExchangeSessionRejectedFailure(why),
      ),
      Err(failure: ExchangeMalformedFailure(:final reason)) => Err(
        ExchangeMalformedFailure(reason),
      ),
    };
  }
}
