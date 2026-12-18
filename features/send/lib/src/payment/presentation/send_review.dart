import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart'
    show Icon, MaterialLocalizations, TimeOfDay;
import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';

import '../../review_presentation.dart';
import '../../send_localizations.dart';
import '../domain/send_review_amounts.dart';
import 'bloc/send_state.dart';
import 'send_wallet_view.dart';

extension SendReviewState on SendState {
  SendReviewAmounts get reviewAmounts {
    final state = this;
    final networkFee = state.absoluteFees;
    final swap = state.chainSwap;
    final order = state.lightningOrder;
    final lightning = isLightningSwapReview(state);
    final invoice =
        state.lightningInvoice?.amountSat ??
        (state.paymentRequest is Bolt11PaymentRequest
            ? state.paymentRequest?.amountSat
            : null);
    if (lightning || swap != null || order != null || invoice != null) {
      final recipient = lightning
          ? state.lightningPayoutAmountSat
          : order?.order?.payoutAmountSat.toInt() ??
                swap?.receieveAmount ??
                invoice;
      final funding = lightning
          ? state.lightningPayinAmountSat
          : order?.order?.payinAmountSat.toInt() ?? swap?.paymentAmount;
      return SendReviewAmounts.swap(
        credit: recipient,
        funding: funding,
        networkFee: networkFee,
        fees: swap?.fees,
      );
    }

    return SendReviewAmounts.payment(
      reviewedAmount: state.reviewedAmountSat,
      recipientCount: state.recipientDrafts.length,
      preparedRecipientAmounts: state.recipientAmountsSat,
      amountUnavailable:
          state.hasBuildFailure && state.confirmedAmountSat == null,
      networkFee: networkFee,
      preparedOutputTotal: state.bitcoinPreparation?.totalOutputsSat,
      session: state.payjoinSender,
      observed: state.walletTransaction,
      willAttemptPayjoin: state.willAttemptPayjoin,
    );
  }
}

bool isLightningSwapReview(SendState state) =>
    state.lightningSwap != null ||
    switch (state.lightningOrder) {
      OrderSwapRecord(:final inNetwork, :final outNetwork) =>
        inNetwork == OrderSwapNetwork.lightning ||
            outNetwork == OrderSwapNetwork.lightning,
      _ => false,
    };

final class SendReview {
  final BuildContext context;
  final SendState state;
  final BitcoinUnit unit;
  final ReviewMoney money;
  final SendReviewAmounts amounts;

  SendReview(this.context, this.state, this.unit)
    : money = ReviewMoney(context),
      amounts = state.reviewAmounts;

  BullAmountHero? hero({VoidCallback? onUnitTap}) {
    final recipient = amounts.recipient;
    if (recipient == null) return null;
    return sendReviewHero(
      amount: money.magnitude(recipient, unit),
      unit: unit.code.toUpperCase(),
      hidden: money.hidden,
      fiat: _fiat(recipient),
      unitTooltip: onUnitTap == null
          ? null
          : (unit == BitcoinUnit.sats
                ? BullUiLocalizations.of(context).amountSwitchToBtc
                : BullUiLocalizations.of(context).amountSwitchToSats),
      onUnitTap: onUnitTap,
    );
  }

  String? get enteredDetail {
    final conversion = state.confirmedConversion;
    if (money.hidden || conversion == null) return null;
    return _entered(
      conversion.enteredText,
      conversion.currencyCode,
      conversion.quotedAt,
    );
  }

  String _entered(String text, String currency, DateTime quotedAt) =>
      context.loc.amountEnteredAtRate(
        text,
        currency,
        MaterialLocalizations.of(context).formatTimeOfDay(
          TimeOfDay.fromDateTime(quotedAt.toLocal()),
          alwaysUse24HourFormat: true,
        ),
      );

  String? _fiat(int sats) {
    if (money.hidden) return null;
    return switch (state.formattedFiatOf(sats)) {
      final value? => '≈ $value',
      null => null,
    };
  }

  Network? get _recipientNetwork {
    final request = state.paymentRequest;
    if (request is Bip21PaymentRequest) return request.network;
    final wallet = state.selectedWallet;
    final env = wallet?.network.env;
    if (env == null) return null;
    if (request is LiquidPaymentRequest ||
        state.lightningOrder?.outNetwork == OrderSwapNetwork.liquid ||
        state.chainSwap?.type == SwapType.bitcoinToLiquid) {
      return LiquidNetwork.tryFromName(env.name);
    }
    if (request is BitcoinPaymentRequest ||
        state.lightningOrder?.outNetwork == OrderSwapNetwork.bitcoin ||
        state.chainSwap?.type == SwapType.liquidToBitcoin) {
      return BitcoinNetwork.tryFromName(env.name);
    }
    return wallet?.network;
  }

  List<Widget> facts({
    String? feeDetail,
    VoidCallback? onNote,
    ValueChanged<bool>? onPayjoin,
    bool showNote = false,
  }) {
    final loc = context.loc;
    final wallet = state.selectedWallet;
    final lightning =
        isLightningSwapReview(state) ||
        state.lightningInvoice != null ||
        state.paymentRequest is Bolt11PaymentRequest;
    final reference = switch (state) {
      SendState(lightningSwap: final swap?) => (loc.sendSwapId, swap.id),
      SendState(lightningOrder: OrderSwapRecord(order: final order?)) => (
        loc.sendReviewOrderNumber,
        order.orderNumber.toString(),
      ),
      SendState(chainSwap: final swap?) => (loc.sendReviewTransferId, swap.id),
      _ => null,
    };
    final fee = amounts.fee;
    final debit = amounts.debit;
    // A swap's fee sheet (prototype `s-review-busy-fees`).
    final swapFees =
        fee != null && (state.lightningSwap != null || state.chainSwap != null);
    final recipient = amounts.recipient;
    final swapExplanation =
        state.lightningSwap == null ||
            debit == null ||
            recipient == null ||
            wallet == null
        ? null
        : loc.sendReviewSwapFeeExplanation(
            money.sats(debit),
            wallet.displayLabel(context),
            money.sats(recipient),
          );
    final note = state.label;
    final unavailable = state.buildingTransaction || state.signingTransaction
        ? null
        : loc.coreScreensUnknown;
    return [
      if (wallet != null)
        sendReviewText(loc.sendFrom, wallet.displayLabel(context)),
      if (state.hasMultipleRecipients)
        for (final (i, recipient) in state.recipientDrafts.indexed)
          reviewIdentifier(
            context,
            label: loc.sendToRecipientNumber(i + 1),
            value: recipient.address,
            kind: ReviewIdentifierKind.address,
            network: _recipientNetwork,
            amount: i >= state.recipientAmountsSat.length
                ? null
                : BullAmount.signedSats(
                    state.recipientAmountsSat[i],
                    textAlign: TextAlign.end,
                  ),
            detail: _recipientConversion(recipient.id),
          )
      else
        reviewIdentifier(
          context,
          label: lightning ? loc.sendLightningInvoice : loc.sendTo,
          value: lightning
              ? state.lightningInvoice?.invoice ??
                    state.lightningSwap?.invoice ??
                    state.paymentRequestAddress
              : state.reviewedRecipient ?? state.paymentRequestAddress,
          kind: lightning
              ? ReviewIdentifierKind.copyOnly
              : ReviewIdentifierKind.address,
          network: wallet is SendWalletSp ? null : _recipientNetwork,
        ),
      if (reference case (final label, final value))
        reviewIdentifier(
          context,
          label: label,
          value: value,
          kind: ReviewIdentifierKind.copyOnly,
        ),
      if (state.isToSelf == true)
        BullDetailsTableItem(
          label: loc.sendSelfTransfer,
          mutedLabel: true,
          displayWidget: const Icon(BullIcons.check),
        ),
      if (state.isPayjoinAvailable)
        BullDetailsTableItem(
          label: loc.sendPayjoinLabel,
          mutedLabel: true,
          displayWidget: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: BullSizes.touchTarget,
              minHeight: BullSizes.touchTarget,
            ),
            child: BullSwitch(
              semanticLabel: loc.sendPayjoinLabel,
              value: state.willAttemptPayjoin,
              onChanged: onPayjoin,
            ),
          ),
        ),
      if (onNote != null)
        sendReviewRow(
          loc.transactionNoteHint,
          sendReviewLink(
            note.isEmpty ? loc.sendEdit : note,
            note.isEmpty
                ? '${loc.sendEdit}: ${loc.transactionNoteHint}'
                : '${loc.sendEdit}: ${loc.transactionNoteHint}, $note',
            onNote,
          ),
        )
      else if (note.isNotEmpty || showNote)
        sendReviewText(loc.transactionNoteHint, note),
      if (state.selectedUtxos.isNotEmpty)
        sendReviewText(
          loc.sendCoinControl,
          loc.coinsSelectedCount(state.selectedUtxos.length),
          detail: money.sats(state.selectedSpendableBalanceSat),
        ),
      reviewFees(
        context,
        fee == null
            ? null
            : sendReviewFeeSheet(
                title: loc.txDetailsFeeDetails,
                rows: [
                  for (final component in amounts.components)
                    (
                      label: _feeLabel(component.kind),
                      value: money.sats(
                        component.sats,
                        sign: BullAmountSign.debit,
                      ),
                    ),
                ],
                total: (
                  label: amounts.estimated
                      ? loc.sendReviewEstimatedFees
                      : swapFees
                      ? loc.sendReviewTotalFee
                      : loc.txDetailsTotalFees,
                  value: money.sats(fee, sign: BullAmountSign.debit),
                ),
                explanation: amounts.estimated
                    ? loc.sendReviewPayjoinEstimate
                    : swapExplanation ?? loc.txDetailsFeeExplanation,
                closeLabel: swapFees ? loc.sendClose : null,
              ),
        approximate: amounts.estimated && !money.hidden,
        detail: feeDetail,
        unavailable: unavailable,
      ),
      if (amounts.estimated)
        sendReviewText(
          loc.sendReviewTotalOutputs,
          switch (amounts.preparedOutputTotal) {
            final total? => money.sats(total),
            null => unavailable,
          },
        ),
      sendReviewText(
        amounts.estimated ? loc.sendReviewEstimatedDebit : loc.sendTotalDebited,
        debit == null
            ? unavailable
            : '${amounts.estimated && !money.hidden ? '≈ ' : ''}${money.sats(debit, sign: BullAmountSign.debit)}',
        detail: debit == null ? null : _fiat(debit),
        emphasized: true,
      ),
    ];
  }

  String? _recipientConversion(int id) {
    final conversion = state.confirmedRecipientConversions[id];
    return conversion == null || money.hidden
        ? null
        : _entered(
            conversion.enteredText,
            conversion.currencyCode,
            conversion.quotedAt,
          );
  }

  String _feeLabel(ReviewFeeKind kind) {
    final loc = context.loc;
    return switch (kind) {
      ReviewFeeKind.network => loc.sendNetworkFees,
      ReviewFeeKind.lockup => loc.sendReviewSendNetworkFee,
      ReviewFeeKind.claim => loc.transactionLabelReceiveNetworkFee,
      ReviewFeeKind.server => loc.transactionLabelServerNetworkFees,
      ReviewFeeKind.service => loc.transactionDetailLabelTransferFee,
      ReviewFeeKind.original => loc.sendReviewOriginalFee,
      ReviewFeeKind.sender => loc.sendReviewSenderFee,
    };
  }
}
