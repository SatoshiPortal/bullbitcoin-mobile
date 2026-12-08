import 'package:bull_ui/bull_ui.dart';
import 'package:transactions/src/ui/widgets/exchange_order_fiat_amount.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:transactions/src/ui/transactions_navigation.dart'
    show PendingBroadcast;

class TransactionDetailsAmount extends StatelessWidget {
  /// A send the wallet has not loaded yet: headlined with its reviewed amount.
  final PendingBroadcast? pending;

  const TransactionDetailsAmount({super.key, this.pending});

  @override
  Widget build(BuildContext context) {
    final tx = context.select(
      (TransactionDetailsCubit bloc) => bloc.state.transaction,
    );
    final isOrder = tx?.isOrder ?? false;
    // A recovered swap's canonical tx may be the lockup (send) leg, so
    // swapDisplayAmountSat would headline the SENT amount. The cubit resolves
    // what the user actually received on the counterpart leg (claim or refund);
    // use it so a refund headlines the refunded amount, not the lockup.
    final isRecoveredSwap = context.select(
      (TransactionDetailsCubit bloc) => bloc.state.isRecoveredSwap,
    );
    final recoveredReceivedSat = context.select(
      (TransactionDetailsCubit bloc) => bloc.state.getAmountReceived(),
    );
    final amountSat = isRecoveredSwap
        ? recoveredReceivedSat
        : tx?.swapDisplayAmountSat ?? pending?.amountSat;
    final orderAmountAndCurrency = tx?.order?.amountAndCurrencyToDisplay();
    final showOrderInFiat = isOrder && tx?.order?.displaysFiatAmount == true;

    return Row(
      mainAxisAlignment: .center,
      children: [
        if (showOrderInFiat && orderAmountAndCurrency != null)
          ExchangeOrderFiatAmount(
            amount: orderAmountAndCurrency.$1.toDouble(),
            currency: orderAmountAndCurrency.$2,
            style: context.bullType.headline.copyWith(
              color: context.bull.secondary,
              fontWeight: .w500,
            ),
          )
        else
          BullAmount.signedSats(
            isOrder && orderAmountAndCurrency != null
                ? orderAmountAndCurrency.$1.toInt()
                : amountSat ?? 0,
            interactive: true,
            style: context.bullType.headline.copyWith(
              color: context.bull.secondary,
              fontWeight: .w500,
            ),
          ),
      ],
    );
  }
}
