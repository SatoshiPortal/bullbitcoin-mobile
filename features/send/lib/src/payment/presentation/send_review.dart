import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:intl/intl.dart' show Intl;
import 'package:material_ui/material_ui.dart' show MaterialLocalizations;
import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';

import '../../send_localizations.dart';
import '../domain/send_amount_conversion.dart';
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
  final SendReviewAmounts amounts;

  SendReview(this.context, this.state) : amounts = state.reviewAmounts;

  PaymentReviewData data({
    PaymentReviewFeePriority? feePriority,
    bool showNote = false,
  }) {
    final wallet = state.selectedWallet;
    final lightning =
        isLightningSwapReview(state) ||
        state.lightningInvoice != null ||
        state.paymentRequest is Bolt11PaymentRequest;
    final rate = state.exchangeRate;
    final currency = state.fiatCurrencyCode;
    return PaymentReviewData(
      recipientSat: amounts.recipient,
      debitSat: amounts.debit,
      feeSat: amounts.fee,
      preparedOutputSat: amounts.preparedOutputTotal,
      estimated: amounts.estimated,
      feeComponents: [
        for (final (:kind, :sats) in amounts.components)
          (
            kind: switch (kind) {
              ReviewFeeKind.network => PaymentReviewFeeKind.network,
              ReviewFeeKind.lockup => PaymentReviewFeeKind.lockup,
              ReviewFeeKind.claim => PaymentReviewFeeKind.claim,
              ReviewFeeKind.server => PaymentReviewFeeKind.server,
              ReviewFeeKind.service => PaymentReviewFeeKind.service,
              ReviewFeeKind.original => PaymentReviewFeeKind.original,
              ReviewFeeKind.sender => PaymentReviewFeeKind.sender,
            },
            sats: sats,
          ),
      ],
      feePriority: feePriority,
      walletLabel: wallet?.displayLabel(context),
      recipients: [
        if (state.hasMultipleRecipients)
          for (final (i, recipient) in state.recipientDrafts.indexed)
            _recipient(
              recipient.address,
              address: true,
              network: _recipientNetwork,
              amountSat: i < state.recipientAmountsSat.length
                  ? state.recipientAmountsSat[i]
                  : null,
              conversion: state.confirmedRecipientConversions[recipient.id],
            )
        else
          _recipient(
            lightning
                ? state.lightningInvoice?.invoice ??
                      state.lightningSwap?.invoice ??
                      state.paymentRequestAddress
                : state.reviewedRecipient ?? state.paymentRequestAddress,
            address: !lightning,
            network: wallet is SendWalletSp ? null : _recipientNetwork,
          ),
      ],
      lightning: lightning,
      multipleRecipients: state.hasMultipleRecipients,
      reference: switch (state) {
        SendState(lightningSwap: final swap?) => (
          kind: PaymentReviewReferenceKind.swap,
          value: swap.id,
        ),
        SendState(lightningOrder: OrderSwapRecord(order: final order?)) => (
          kind: PaymentReviewReferenceKind.order,
          value: order.orderNumber.toString(),
        ),
        SendState(chainSwap: final swap?) => (
          kind: PaymentReviewReferenceKind.transfer,
          value: swap.id,
        ),
        _ => null,
      },
      isSelfTransfer: state.isToSelf == true,
      payjoin: state.isPayjoinAvailable ? state.willAttemptPayjoin : null,
      note: state.label.isNotEmpty || showNote ? state.label : null,
      selection: state.selectedUtxos.isEmpty
          ? null
          : (
              count: state.selectedUtxos.length,
              spendableSat: state.selectedSpendableBalanceSat,
            ),
      conversion: _conversion(state.confirmedConversion),
      fiat: rate != null && currency.isNotEmpty
          ? (currency: currency, rate: rate, locale: Intl.getCurrentLocale())
          : null,
      awaitingAmounts: state.buildingTransaction || state.signingTransaction,
    );
  }

  PaymentReviewWarnings warnings({
    bool showProviderFee = true,
    bool showSlowPayment = false,
  }) => (
    feePercent: state.showFeeWarning ? state.getFeeAsPercentOfAmount() : null,
    providerFeePercent: showProviderFee && state.showProviderFeeWarning
        ? state.providerFeePercent
        : null,
    slow: showSlowPayment,
    unconfidential: state.isUnconfidentialLiquidDestination,
  );

  PaymentReviewRecipient _recipient(
    String value, {
    required bool address,
    required Network? network,
    int? amountSat,
    SendAmountConversion? conversion,
  }) => (
    value: value,
    amountSat: amountSat,
    conversion: _conversion(conversion),
    onOpen: address ? (title) => _openAddress(title, value, network) : null,
    onShare: null,
    onExplore: null,
  );

  PaymentReviewConversion? _conversion(SendAmountConversion? value) =>
      switch (value) {
        SendAmountConversion(
          :final enteredText,
          :final currencyCode,
          :final quotedAt,
        ) =>
          (
            enteredText: enteredText,
            currencyCode: currencyCode,
            quotedAt: quotedAt,
          ),
        null => null,
      };

  void _openAddress(String title, String address, Network? network) {
    final copy = context.loc;
    AddressIdentifierSheet.show(
      context,
      title: title,
      address: address,
      network: network,
      copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
      copiedMessage: copy.copiedToClipboard,
      shareLabel: copy.txDetailsShare,
      explorerLabel: copy.viewerViewInExplorer,
      failureMessage: copy.oopsSomethingWentWrong,
    );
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
}
