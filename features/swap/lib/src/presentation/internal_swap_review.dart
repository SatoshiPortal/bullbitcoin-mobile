import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart' show SwapConfirmInternalReview;
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart';

import '../domain/internal_swap_quote.dart';
import '../swap_l10n.dart';
import 'transfer_bloc.dart';

SwapConfirmInternalReview transferReview(
  BuildContext context,
  TransferState state,
) {
  final swap = state.swap;
  final from = state.fromWallet;
  final to = state.toWallet;

  final quote = state.isSameChainTransfer
      ? InternalSwapQuote.sameChain(
          principal: state.reviewedBitcoinAmountSat,
          lockupFee: state.signedPsbt.isEmpty ? null : state.absoluteFees,
        )
      : swap == null
      ? null
      : InternalSwapQuote(
          swap,
          preparedLockupFee: state.absoluteFees,
          orderCredit: state.orderSwap?.order?.payoutAmountSat.toInt(),
        );
  final copy = context.swapCopyForLocale;
  final snapshot = BullAmountScope.maybeOf(context)?.snapshot;
  final hidden = snapshot == null || !snapshot.isReady || snapshot.hideAmounts;
  final hiddenAmount = BullUiLocalizations.of(context).amountHidden;
  final unit = state.bitcoinUnit;
  final satsFormat = NumberFormat.decimalPattern(bullDateLocale(context));
  final heroFormat = unit == BitcoinUnit.sats
      ? satsFormat
      : (NumberFormat.decimalPattern(bullDateLocale(context))
          ..maximumFractionDigits = unit.decimals);
  String sats(int value, BullAmountSign sign) {
    final amount = hidden
        ? hiddenAmount
        : bullSignedAmount(satsFormat.format(value.abs()), sign);
    return '$amount ${BitcoinUnit.sats.code}';
  }

  BullFeeLine fee(String label, int value) => BullFeeLine(
    label: label,
    value: sats(
      value,
      value < 0 ? BullAmountSign.credit : BullAmountSign.debit,
    ),
  );
  final principal = quote?.sourcePrincipal;
  final sourceDebit = quote?.sourceDebit;
  final debit = sourceDebit == null
      ? null
      : sats(sourceDebit, BullAmountSign.debit);
  final credit = quote?.destinationCredit;
  final total = quote?.totalFee;
  final heroAmount = state.sendToExternal ? principal : credit;
  return (
    amount: heroAmount == null
        ? null
        : hidden
        ? hiddenAmount
        : heroFormat.format(
            unit == BitcoinUnit.sats
                ? heroAmount
                : ConvertAmount.satsToBtc(heroAmount),
          ),
    unit: unit.code.toUpperCase(),
    amountsHidden: hidden,
    fiat: hidden || heroAmount == null
        ? null
        : state.formattedFiatOf(heroAmount),
    qualifier: state.sendToExternal
        ? copy.coreScreensExternalTransfer
        : copy.txDetailsExpectedCredit,
    fromLabel: from == null
        ? copy.coreScreensFromLabel
        : copy.txDetailsFromWallet(from.swapWalletLabel(context)),
    debit: debit,
    toLabel: copy.coreScreensToLabel,
    destination: to?.swapWalletLabel(context) ?? copy.swapRescueAmountUnknown,
    idLabel: copy.swapRescueTransferId,
    id: swap?.id,
    copiedMessage: copy.copiedToClipboard,
    feesLabel: copy.swapConfirmFees,
    fees: total == null && principal == null
        ? null
        : BullFeeSheet(
            title: copy.txDetailsFeeDetails,
            rows: [
              if (quote?.lockupFee case final value?)
                fee(copy.txDetailsLockupNetworkFee, value),
              if (quote?.claimFee case final value?)
                fee(copy.transactionLabelReceiveNetworkFee, value),
              if (quote?.refundFee case final value?)
                fee(copy.txDetailsRefundNetworkFee, value),
              if (quote?.serverFee case final value?)
                fee(copy.transactionLabelServerNetworkFees, value),
              if (quote?.serviceFee case final value?)
                fee(copy.transactionDetailLabelTransferFee, value),
              if (quote?.adjustment case final value? when value != 0)
                fee(copy.swapReviewQuoteAdjustment, value),
            ],
            total: total == null
                ? BullFeeLine(
                    label: copy.txDetailsTotalFees,
                    value: copy.swapRescueAmountUnknown,
                  )
                : fee(copy.txDetailsTotalFees, total),
            afterTotal: [
              if (principal != null)
                fee(copy.txDetailsOriginalFunding, principal),
              if (debit != null)
                BullFeeLine(label: copy.swapReviewTotalDebit, value: debit),
              if (credit != null)
                BullFeeLine(
                  label: state.sendToExternal
                      ? copy.coreScreensReceiveAmountLabel
                      : copy.txDetailsExpectedCredit,
                  value: sats(
                    credit,
                    state.sendToExternal
                        ? BullAmountSign.none
                        : BullAmountSign.credit,
                  ),
                ),
            ],
            explanation: copy.txDetailsFeeExplanation,
          ),
    loadingLabel: copy.txDetailsLoading,
    warnings: [
      if (state.orderSwap == null && swap != null && swap.showFeeWarning())
        BullNotice(
          title: copy.swapHighFeeWarning,
          body: copy.swapHighFeeWarningDescription(
            swap.getFeeAsPercentOfAmount().toStringAsFixed(2),
          ),
          tone: BullNoticeTone.warning,
          tinted: true,
        ),
      if (state.orderSwap == null && swap != null && swap.isProviderFeeHigh)
        BullNotice(
          title: copy.swapHighProviderFeeWarning,
          body: copy.swapHighProviderFeeWarningDescription(
            swap.providerFeePercent.toStringAsFixed(2),
          ),
          tone: BullNoticeTone.warning,
          tinted: true,
        ),
    ],
  );
}
