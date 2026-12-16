import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Icon, MaterialLocalizations, TimeOfDay;
import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';

import '../../review_presentation.dart';
import '../../send_localizations.dart';
import 'bloc/send_state.dart';
import 'send_wallet_view.dart';

enum ReviewFeeKind { network, lockup, claim, server, service, original, sender }

/// Review-only projection: the output amount is distinct from the source
/// wallet debit and only the wallet's own fee is attributed to Payjoin.
final class SendReviewAmounts {
  final int? recipient;
  final int? debit;
  final int? fee;
  final bool estimated;
  final List<({ReviewFeeKind kind, int sats})> components;

  const SendReviewAmounts({
    this.recipient,
    this.debit,
    this.fee,
    this.estimated = false,
    this.components = const [],
  });

  factory SendReviewAmounts.from(SendState state) {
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
      final debit = funding == null || networkFee == null
          ? null
          : funding + networkFee;
      final providerFees =
          funding != null && recipient != null && funding >= recipient
          ? funding - recipient
          : null;
      final components = <({ReviewFeeKind kind, int sats})>[
        if (networkFee != null) (kind: ReviewFeeKind.lockup, sats: networkFee),
      ];
      if (providerFees != null) {
        final fees = swap?.fees;
        final claim = fees?.claimFee ?? 0;
        final server = fees?.serverNetworkFees ?? 0;
        // Some rails only provide the payin/payout difference. Do not invent
        // individual components, or show a breakdown that exceeds the quote.
        if (claim + server <= providerFees) {
          if (claim > 0) {
            components.add((kind: ReviewFeeKind.claim, sats: claim));
          }
          if (server > 0) {
            components.add((kind: ReviewFeeKind.server, sats: server));
          }
          final service = providerFees - claim - server;
          if (service > 0) {
            components.add((kind: ReviewFeeKind.service, sats: service));
          }
        } else {
          components.add((kind: ReviewFeeKind.service, sats: providerFees));
        }
      }
      return SendReviewAmounts(
        recipient: recipient,
        debit: debit,
        fee: networkFee == null || providerFees == null
            ? null
            : networkFee + providerFees,
        components: components,
      );
    }

    final session = state.payjoinSender;
    final reviewed =
        state.hasMultipleRecipients &&
            state.recipientAmountsSat.length == state.recipientDrafts.length
        ? state.recipientAmountsSat.fold(0, (sum, sats) => sum + sats)
        : state.reviewedAmountSat;
    final payment = session?.amount?.value.toInt() ?? reviewed;
    final recipient =
        payment > 0 &&
            !(state.hasBuildFailure && state.confirmedAmountSat == null)
        ? payment
        : null;
    final observed = state.walletTransaction;
    if (session != null &&
        observed != null &&
        observed.txId == session.txId &&
        observed.walletId == session.walletId &&
        observed.network == session.network &&
        observed.isOutgoing) {
      // Wallet-relative amount plus fee is the sender's spend; subtract the
      // requested payment, not the receiver's negotiated output.
      final senderFee = observed.amountSat + observed.feeSat - payment;
      if (senderFee >= 0) {
        return SendReviewAmounts(
          recipient: recipient,
          debit: payment + senderFee,
          fee: senderFee,
          components: [
            (
              kind: observed.txId == session.originalTxId
                  ? ReviewFeeKind.network
                  : ReviewFeeKind.sender,
              sats: senderFee,
            ),
          ],
        );
      }
    }
    if (session?.isCompleted == true &&
        session?.txId != session?.originalTxId) {
      return SendReviewAmounts(recipient: recipient);
    }
    final estimated = session?.isOngoing ?? state.willAttemptPayjoin;
    return SendReviewAmounts(
      recipient: recipient,
      debit: recipient == null || networkFee == null
          ? null
          : recipient + networkFee,
      fee: networkFee,
      estimated: estimated,
      components: [
        if (networkFee != null)
          (
            kind: estimated ? ReviewFeeKind.original : ReviewFeeKind.network,
            sats: networkFee,
          ),
      ],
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
      amounts = SendReviewAmounts.from(state);

  BullAmountHero? hero({VoidCallback? onUnitTap}) {
    final recipient = amounts.recipient;
    if (recipient == null) return null;
    return BullAmountHero(
      amount: money.magnitude(recipient, unit),
      unit: unit.code.toUpperCase(),
      sign: money.hidden ? BullAmountSign.none : BullAmountSign.debit,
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
    final reference = state.lightningSwapReference ?? state.chainSwap?.id;
    final fee = amounts.fee;
    final debit = amounts.debit;
    final note = state.label;
    final unavailable = state.buildingTransaction || state.signingTransaction
        ? null
        : loc.coreScreensUnknown;
    return [
      if (wallet != null)
        reviewText(loc.sendFrom, wallet.displayLabel(context)),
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
      if (reference != null)
        reviewIdentifier(
          context,
          label: loc.sendSwapId,
          value: reference,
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
        BullDetailsTableItem(
          label: loc.transactionNoteHint,
          mutedLabel: true,
          displayWidget: BullTextLink(
            text: note.isEmpty ? loc.sendEdit : note,
            semanticsLabel: note.isEmpty
                ? '${loc.sendEdit}: ${loc.transactionNoteHint}'
                : '${loc.sendEdit}: ${loc.transactionNoteHint}, $note',
            textAlign: .end,
            onTap: onNote,
          ),
        )
      else if (note.isNotEmpty || showNote)
        reviewText(loc.transactionNoteHint, note),
      if (state.selectedUtxos.isNotEmpty)
        reviewText(
          loc.sendCoinControl,
          loc.coinsSelectedCount(state.selectedUtxos.length),
          detail: money.sats(state.selectedSpendableBalanceSat),
        ),
      reviewFees(
        context,
        fee == null
            ? null
            : BullFeeSheet(
                title: loc.txDetailsFeeDetails,
                rows: [
                  for (final component in amounts.components)
                    BullFeeLine(
                      label: _feeLabel(component.kind),
                      value: money.sats(
                        component.sats,
                        sign: BullAmountSign.debit,
                      ),
                    ),
                ],
                total: BullFeeLine(
                  label: amounts.estimated
                      ? loc.sendReviewEstimatedFees
                      : loc.txDetailsTotalFees,
                  value: money.sats(fee, sign: BullAmountSign.debit),
                ),
                explanation: amounts.estimated
                    ? loc.sendReviewPayjoinEstimate
                    : loc.txDetailsFeeExplanation,
              ),
        approximate: amounts.estimated && !money.hidden,
        detail: feeDetail,
        unavailable: unavailable,
      ),
      reviewText(
        amounts.estimated ? loc.sendReviewEstimatedDebit : loc.sendTotalDebited,
        debit == null
            ? unavailable
            : money.sats(debit, sign: BullAmountSign.debit),
        detail: debit == null ? null : _fiat(debit),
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
      ReviewFeeKind.lockup => loc.txDetailsLockupNetworkFee,
      ReviewFeeKind.claim => loc.transactionLabelReceiveNetworkFee,
      ReviewFeeKind.server => loc.transactionLabelServerNetworkFees,
      ReviewFeeKind.service => loc.transactionDetailLabelTransferFee,
      ReviewFeeKind.original => loc.sendReviewOriginalFee,
      ReviewFeeKind.sender => loc.sendReviewSenderFee,
    };
  }
}
