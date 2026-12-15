import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart' show SwapConfirmInternalReview;
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart';

import '../swap_l10n.dart';
import 'transfer_bloc.dart';

/// The prepared lockup spends its output amount plus the source network fee.
/// The destination quote already accounts for the fees taken from the swap.
final class InternalSwapQuote {
  final int sourceDebit;
  final int? destinationCredit;
  final int? lockupFee;
  final int? claimFee;
  final int? refundFee;
  final int? serverFee;
  final int? serviceFee;
  final int? totalFee;

  InternalSwapQuote(ChainSwap swap, {int? preparedLockupFee})
    : this._(swap, swap.fees, swap.fees?.lockupFee ?? preparedLockupFee);

  InternalSwapQuote._(ChainSwap swap, SwapFees? fees, this.lockupFee)
    : sourceDebit = swap.paymentAmount + (lockupFee ?? 0),
      destinationCredit = switch (swap.receieveAmount) {
        final credit? when credit >= 0 => credit,
        _ => null,
      },
      claimFee = fees?.refundFee == null ? fees?.claimFee : null,
      refundFee = fees?.refundFee,
      serverFee = fees?.serverNetworkFees,
      serviceFee = fees?.boltzPercent == null
          ? fees?.boltzFee
          : fees?.boltzFeeFromPercent(swap.paymentAmount),
      totalFee = fees == null && lockupFee == null
          ? null
          : (fees?.totalFeesMinusLockup(swap.paymentAmount) ?? 0) +
                (lockupFee ?? 0);
}

SwapConfirmInternalReview? internalSwapReview(
  BuildContext context,
  TransferState state,
) {
  if (state.sendToExternal || state.isSameChainTransfer) return null;
  final swap = state.swap;
  final from = state.fromWallet;
  final to = state.toWallet;
  if (swap == null || from == null || to == null) return null;

  final quote = InternalSwapQuote(swap, preparedLockupFee: state.absoluteFees);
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

  BullFeeLine fee(String label, int value) =>
      BullFeeLine(label: label, value: sats(value, BullAmountSign.debit));
  final debit = sats(quote.sourceDebit, BullAmountSign.debit);
  final credit = quote.destinationCredit;
  final total = quote.totalFee;
  return (
    amount: credit == null
        ? null
        : hidden
        ? hiddenAmount
        : heroFormat.format(
            unit == BitcoinUnit.sats ? credit : ConvertAmount.satsToBtc(credit),
          ),
    unit: unit.code.toUpperCase(),
    amountsHidden: hidden,
    fiat: hidden || credit == null ? null : state.formattedFiatOf(credit),
    qualifier: copy.txDetailsExpectedCredit,
    fromLabel: copy.txDetailsFromWallet(from.swapWalletLabel(context)),
    debit: debit,
    toLabel: copy.coreScreensToLabel,
    destination: to.swapWalletLabel(context),
    idLabel: copy.coreScreensTransferIdLabel,
    id: swap.id,
    copiedMessage: copy.copiedToClipboard,
    feesLabel: copy.swapConfirmFees,
    fees: total == null
        ? null
        : BullFeeSheet(
            title: copy.txDetailsFeeDetails,
            rows: [
              BullFeeLine(label: copy.txDetailsOriginalFunding, value: debit),
              if (quote.lockupFee case final value?)
                fee(copy.txDetailsLockupNetworkFee, value),
              if (quote.claimFee case final value?)
                fee(copy.transactionLabelReceiveNetworkFee, value),
              if (quote.refundFee case final value?)
                fee(copy.txDetailsRefundNetworkFee, value),
              if (quote.serverFee case final value?)
                fee(copy.transactionLabelServerNetworkFees, value),
              if (quote.serviceFee case final value?)
                fee(copy.transactionDetailLabelTransferFee, value),
            ],
            total: fee(copy.txDetailsTotalFees, total),
            afterTotal: [
              if (credit != null)
                BullFeeLine(
                  label: copy.txDetailsExpectedCredit,
                  value: sats(credit, BullAmountSign.credit),
                ),
            ],
            explanation: copy.txDetailsFeeExplanation,
          ),
    loadingLabel: copy.txDetailsLoading,
    warnings: [
      if (state.orderSwap == null && swap.showFeeWarning())
        BullNotice(
          title: copy.swapHighFeeWarning,
          body: copy.swapHighFeeWarningDescription(
            swap.getFeeAsPercentOfAmount().toStringAsFixed(2),
          ),
          tone: BullNoticeTone.warning,
          tinted: true,
        ),
      if (state.orderSwap == null && swap.isProviderFeeHigh)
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
