import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionPaymentStatusData;
import 'package:intl/intl.dart';

import 'transaction_payment_animation.dart';

/// Binds the status projection to the locale and the active wallet price.
TransactionPaymentStatusData transactionPaymentStatusData(
  BuildContext context,
  TransactionPaymentAnimation animation,
) {
  final sats = animation.amountSat;
  final fiat = animation.fiatAmount;
  final refund = animation.progress.refund == BullPaymentRefund.done
      ? animation.refundCreditSat
      : null;
  final sign = !animation.amountIsFunded
      ? BullAmountSign.none
      : animation.amountIsCredit
      ? BullAmountSign.credit
      : BullAmountSign.debit;
  return TransactionPaymentStatusData(
    network: animation.network,
    direction: animation.direction,
    title: animation.title,
    phase: animation.phase,
    progress: animation.progress,
    status: animation.status,
    fallbackChipLabel: animation.fallbackChipLabel,
    explanation: animation.explanation,
    amountSat: sats,
    amountSign: sign,
    fiatEquivalent: sats == null || animation.progress.refund != null
        ? null
        : BitcoinPriceFeature.watchFiatAmount(
            context,
            sats,
            localizedSymbol: true,
          ),
    refundCredit: refund == null
        ? null
        : (
            sats: refund,
            fiatEquivalent: BitcoinPriceFeature.watchFiatAmount(
              context,
              refund,
              localizedSymbol: true,
            ),
          ),
    fiatAmount: fiat == null
        ? null
        : NumberFormat.simpleCurrency(
            locale: Localizations.localeOf(context).toString(),
            name: fiat.currency,
          ).format(fiat.value),
    amountQualifier: animation.amountQualifier,
  );
}
