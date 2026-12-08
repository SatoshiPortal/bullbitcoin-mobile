import 'package:bull_exchange/src/account/domain/usecases/get_user_summary_usecase.dart';
import 'package:bull_exchange/src/autobuy/domain/autobuy_state.dart';
import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart';

/// Reads what the AutoBuy flow opens with (and re-reads after KYC): the
/// session account's summary.
class LoadAutoBuyContextUsecase {
  final GetUserSummaryUsecase _getUserSummary;

  const LoadAutoBuyContextUsecase(this._getUserSummary);

  Future<Result<AutoBuyContext, ExchangeReadFailure>> execute(
    ExchangeSession session,
  ) async {
    final read = await _getUserSummary.execute(session);
    return switch (read) {
      Ok(:final value) => Ok(AutoBuyContext(value)),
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
