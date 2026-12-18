import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart';

import '../entities/transaction.dart';
import '../entities/wallet_transaction.dart';
import '../transaction_settlement.dart';
import 'get_wallet_transaction_usecase.dart';

final class ResolveSwapSettlementUsecase {
  final GetWalletTransactionUsecase _getWalletTransaction;

  const ResolveSwapSettlementUsecase(this._getWalletTransaction);

  /// Best-effort enrichment: a missing receipt leaves the amount unknown and
  /// does not prevent the payment from opening.
  Future<({int? claimSat, WalletTransaction? refund})> execute(
    Swap? swap, {
    WalletTransaction? linked,
  }) async {
    final target = settlementTargetOf(Transaction(swap: swap));
    if (target == null) return (claimSat: null, refund: null);
    final refund = swap?.refundTxId != null;
    if (!refund && swap is! ChainSwap) return (claimSat: null, refund: null);
    final credit =
        target.matchingCredit(linked) ??
        switch (await _getWalletTransaction.execute(
          txId: target.txId,
          walletId: target.walletId,
        )) {
          Ok(:final value) => target.matchingCredit(value),
          Err() => null,
        };
    return refund
        ? (claimSat: null, refund: credit)
        : (claimSat: credit?.amountSat, refund: null);
  }
}
