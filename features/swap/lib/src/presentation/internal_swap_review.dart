import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart'
    show SwapConfirmInternalReview, SwapFeeItem, SwapFeeLineKind;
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
  final unit = state.bitcoinUnit;
  SwapFeeItem fee(SwapFeeLineKind kind, int value) => (kind: kind, sats: value);
  final principal = quote?.sourcePrincipal;
  final sourceDebit = quote?.sourceDebit;
  final credit = quote?.destinationCredit;
  final total = quote?.totalFee;
  final heroAmount = state.sendToExternal ? principal : credit;
  return (
    amountSats: heroAmount,
    unit: unit,
    fiat: switch ((state.fiatCurrencyCode, state.exchangeRate)) {
      (final currency?, final rate?) => (currency: currency, rate: rate),
      _ => null,
    },
    fromWalletName: from?.swapWalletLabel(context),
    debitSats: sourceDebit,
    destinationWalletName: to?.swapWalletLabel(context),
    id: swap?.id,
    fees: total == null && principal == null
        ? null
        : (
            rows: [
              if (quote?.lockupFee case final value?)
                fee(SwapFeeLineKind.lockupNetworkFee, value),
              if (quote?.claimFee case final value?)
                fee(SwapFeeLineKind.receiveNetworkFee, value),
              if (quote?.refundFee case final value?)
                fee(SwapFeeLineKind.refundNetworkFee, value),
              if (quote?.serverFee case final value?)
                fee(SwapFeeLineKind.serverNetworkFees, value),
              if (quote?.serviceFee case final value?)
                fee(SwapFeeLineKind.transferFee, value),
              if (quote?.adjustment case final value? when value != 0)
                fee(SwapFeeLineKind.quoteAdjustment, value),
            ],
            totalSats: total,
            transferFeePercent: quote?.serviceFeePercent,
            afterTotal: [
              if (principal != null)
                fee(SwapFeeLineKind.originalFunding, principal),
              if (sourceDebit != null)
                fee(SwapFeeLineKind.totalDebit, sourceDebit),
              if (credit != null)
                fee(
                  state.sendToExternal
                      ? SwapFeeLineKind.receiveAmount
                      : SwapFeeLineKind.expectedCredit,
                  credit,
                ),
            ],
          ),
    warnings: [
      if (state.orderSwap == null && swap != null && swap.isProviderFeeHigh)
        (
          title: copy.swapHighProviderFeeWarning,
          body: copy.swapHighProviderFeeWarningDescription(
            swap.providerFeePercent.toStringAsFixed(2),
          ),
        ),
      if (state.orderSwap == null && swap != null && swap.showFeeWarning())
        (
          title: copy.swapHighFeeWarning,
          body: copy.swapHighFeeWarningDescription(
            swap.getFeeAsPercentOfAmount().toStringAsFixed(2),
          ),
        ),
    ],
  );
}
