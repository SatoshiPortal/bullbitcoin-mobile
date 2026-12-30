import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:label_editor/label_editor.dart' show displayedLabel;
import 'package:mempool/mempool.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/transaction_payment_projection.dart'
    show DetailsFee, DetailsOrderLeg, DetailsSign, TransactionFeeSummary;
import '../presentation/order_l10n.dart';
import '../presentation/order_payment_method_l10n.dart';
import '../presentation/order_swap_status_l10n.dart';
import '../presentation/swap_l10n_x.dart';
import '../presentation/transaction_details_model.dart';
import '../presentation/transactions_localizations_x.dart';
import '../presentation/wallet_transaction_status_l10n.dart';
import '../transaction_ui_actions.dart';
import '../transactions_navigation.dart';

bool detailsAmountsHidden(BuildContext context) {
  final snapshot = BullAmountScope.maybeOf(context)?.snapshot;
  return snapshot == null || !snapshot.isReady || snapshot.hideAmounts;
}

BullAmountSign detailsAmountSign(DetailsSign sign) => switch (sign) {
  DetailsSign.credit => BullAmountSign.credit,
  DetailsSign.debit => BullAmountSign.debit,
  DetailsSign.none => BullAmountSign.none,
};

class TransactionDetailsRowsBuilder {
  final TransactionDetailsModel model;
  final PendingBroadcast? pending;
  final TransactionUiActions actions;

  const TransactionDetailsRowsBuilder({
    required this.model,
    required this.actions,
    this.pending,
  });

  List<TransactionDetailsRowItem> build(BuildContext context) {
    final loc = context.loc;
    final state = model.state;
    final tx = model.transaction;
    final pending = this.pending;
    final swap = tx?.swap;
    final orderSwap = tx?.orderSwap;
    final order = tx?.order;
    final payjoin = tx?.payjoin;
    final walletTx = model.isRefund
        ? model.refundTransaction
        : state.walletTransaction;
    final txId =
        model.refundTransaction?.txId ??
        (model.isRefund
            ? swap?.refundTxId
            : payjoin != null
            ? walletTx?.txId
            : tx?.txId) ??
        pending?.txId.value;
    final Network? explorer =
        model.refundTransaction?.network ??
        (model.isRefund ? tx?.swapRefundNetwork : tx?.explorerNetwork);
    final payment = model.payment;
    final registeredWallet = state.wallet;
    final counterpart = swap?.recovered == true
        ? null
        : state.counterpartWallet;
    final sourceId = switch (swap) {
      ChainSwap(:final sendWalletId) => sendWalletId,
      LnSendSwap(:final sendWalletId) => sendWalletId,
      _ => orderSwap?.sourceWalletId,
    };
    final targetId = switch (swap) {
      ChainSwap(:final receiveWalletId) => receiveWalletId,
      LnReceiveSwap(:final receiveWalletId) => receiveWalletId,
      _ => orderSwap?.destinationWalletId,
    };
    String? labelFor(String? id) => id == null
        ? null
        : switch ((registeredWallet, counterpart)) {
            (final from?, _) when from.id == id => _walletLabel(context, from),
            (_, final other?) when other.id == id => _walletLabel(
              context,
              other,
            ),
            _ => null,
          };
    final source = labelFor(sourceId);
    final address = model.recipientAddress;
    final Network? addressNetwork = switch (swap) {
      ChainSwap() when !model.isRefund =>
        swap.type == SwapType.bitcoinToLiquid
            ? LiquidNetwork.tryFromName(swap.network.env.name)
            : BitcoinNetwork.tryFromName(swap.network.env.name),
      _ when orderSwap != null => tx?.orderSwapDestinationNetwork,
      _ => explorer,
    };
    final payjoinUri = switch (payjoin) {
      PayjoinSenderSession(:final uri) => uri,
      PayjoinReceiverSession(:final payjoinUri) => payjoinUri,
      _ => null,
    };
    final swapId = swap?.id ?? orderSwap?.orderId ?? orderSwap?.localId;
    final swapIdLabel = tx?.isChainSwap == true
        ? const TransactionDetailsLabel.kind(.transferId)
        : TransactionDetailsLabel.text(loc.transactionDetailLabelSwapId);
    final confirmed = walletTx?.isConfirmed == true;
    final payjoinStatus = tx?.displayPayjoinStatus;
    final invoice = switch (swap) {
      LnReceiveSwap(:final invoice) || LnSendSwap(:final invoice) => invoice,
      _ when orderSwap?.outNetwork == OrderSwapNetwork.lightning =>
        orderSwap?.destination,
      _ => orderSwap?.order?.lightningInvoice,
    };
    final counterpartTxId = state.swapCounterpartTxId;
    final orderRef =
        order?.orderNumber.toString() ??
        orderSwap?.order?.orderNumber.toString();
    return <TransactionDetailsRowItem?>[
      if (model.date case final timestamp?)
        TransactionDetailsDateRow(time: timestamp),
      if (_present(txId))
        _identifier(
          context,
          const TransactionDetailsLabel.kind(.transactionId),
          txId,
          network: explorer,
          transactionId: true,
          unblindedUrl: txId == walletTx?.txId ? walletTx?.unblindedUrl : null,
        )
      else if (_present(orderRef))
        _copy(
          context,
          const TransactionDetailsLabel.kind(.orderNumber),
          orderRef,
        )
      else if (_present(swapId))
        _copy(context, swapIdLabel, swapId)
      else if (_present(payjoinUri))
        _copy(
          context,
          const TransactionDetailsLabel.kind(.payjoinUri),
          payjoinUri,
        ),
      if (payment.isInternalTransfer || model.isRefund) ...[
        if (!model.isRefund)
          _text(
            context,
            const TransactionDetailsLabel.kind(.toWallet),
            labelFor(targetId),
          ),
        if (payment.detailsSourceDebitSat case final debit?)
          TransactionDetailsAmountRow(
            label: source == null
                ? const TransactionDetailsLabel.kind(.originalFunding)
                : TransactionDetailsLabel.fromNamedWallet(source),
            amount: TransactionDetailsAmount.sats(
              debit,
              sign: BullAmountSign.debit,
            ),
          )
        else
          _text(
            context,
            const TransactionDetailsLabel.kind(.fromWallet),
            labelFor(sourceId),
          ),
      ] else
        _text(
          context,
          tx?.isReceivingWallet(registeredWallet?.id) == true
              ? const TransactionDetailsLabel.kind(.toWallet)
              : const TransactionDetailsLabel.kind(.fromWallet),
          registeredWallet == null
              ? pending?.fromWallet
              : _walletLabel(context, registeredWallet),
        ),
      _identifier(
        context,
        payment.isUnconfidentialRecipient(address)
            ? const TransactionDetailsLabel.kind(.unconfidentialAddress)
            : const TransactionDetailsLabel.kind(.address),
        address,
        network: order == null ? addressNetwork : null,
      ),
      if (walletTx != null || pending != null)
        _text(
          context,
          const TransactionDetailsLabel.kind(.status),
          walletTx?.status.displayName(context) ??
              (pending?.txId.value == null
                  ? loc.transactionBroadcastWaiting
                  : TransactionPaymentWord.pendingMempool.resolve(context)),
          tone: confirmed ? BullStatusTone.success : BullStatusTone.warning,
        ),
      if (order != null) ...[
        if (_present(txId))
          _copy(
            context,
            const TransactionDetailsLabel.kind(.orderNumber),
            orderRef,
          ),
        ..._orderRows(context, order),
      ],
      if (_present(txId) && _present(swapId))
        _copy(context, swapIdLabel, swapId),
      if (swap != null)
        _text(
          context,
          swap.isChainSwap
              ? const TransactionDetailsLabel.kind(.transferStatus)
              : TransactionDetailsLabel.text(
                  loc.transactionDetailLabelSwapStatus,
                ),
          model.isRefund
              ? loc.transactionDetailLabelRefunded
              : swap.shownStatus.displayName(context),
          tone: model.isRefund || swap.swapCompleted
              ? BullStatusTone.success
              : _swapTone(swap.shownStatus),
        ),
      if (orderSwap != null) ...[
        if (_present(txId) || !_present(orderRef))
          _copy(
            context,
            const TransactionDetailsLabel.kind(.orderNumber),
            orderRef,
          ),
        if (orderSwap.order case final exchangeOrder?) ...[
          _text(
            context,
            tx?.isChainSwap == true
                ? const TransactionDetailsLabel.kind(.transferStatus)
                : TransactionDetailsLabel.text(
                    loc.transactionDetailLabelSwapStatus,
                  ),
            exchangeOrder.orderStatus.toTranslatedOrderStatus(context),
          ),
          _text(
            context,
            const TransactionDetailsLabel.kind(.payinStatus),
            exchangeOrder.payinStatus.toTranslatedOrderStatus(context),
          ),
          _text(
            context,
            const TransactionDetailsLabel.kind(.payoutStatus),
            exchangeOrder.payoutStatus.toTranslatedOrderStatus(context),
          ),
        ],
      ],
      if (_present(txId) && _present(payjoinUri))
        _copy(
          context,
          const TransactionDetailsLabel.kind(.payjoinUri),
          payjoinUri,
        ),
      if (payjoinStatus != null)
        _text(
          context,
          const TransactionDetailsLabel.kind(.payjoinStatus),
          switch (payjoinStatus) {
            PayjoinStatus.expired => loc.transactionDetailLabelPayjoinExpired,
            PayjoinStatus.completed =>
              loc.transactionDetailLabelPayjoinCompleted,
            PayjoinStatus.aborted => loc.transactionDetailLabelPayjoinAborted,
            _ => loc.transactionDetailLabelPayjoinInProgress,
          },
          tone: switch (payjoinStatus) {
            PayjoinStatus.completed => BullStatusTone.success,
            PayjoinStatus.expired ||
            PayjoinStatus.aborted => BullStatusTone.error,
            _ => BullStatusTone.warning,
          },
        ),
      if (counterpartTxId != null && counterpartTxId != txId)
        _identifier(
          context,
          counterpart?.network is LiquidNetwork
              ? const TransactionDetailsLabel.kind(.liquidTxId)
              : const TransactionDetailsLabel.kind(.bitcoinTxId),
          counterpartTxId,
          network: counterpart?.network,
          transactionId: true,
        ),
      if (model.isRefund && swap?.sendTxId != txId)
        _identifier(
          context,
          switch (explorer) {
            BitcoinNetwork() => const TransactionDetailsLabel.kind(
              .bitcoinTxId,
            ),
            LiquidNetwork() => const TransactionDetailsLabel.kind(.liquidTxId),
            _ => const TransactionDetailsLabel.kind(.transactionId),
          },
          swap?.sendTxId,
          network: explorer,
          transactionId: true,
        ),
      _copy(
        context,
        const TransactionDetailsLabel.kind(.lightningInvoice),
        invoice,
      ),
      if (swap case LnSendSwap(:final preimage?))
        _copy(context, const TransactionDetailsLabel.kind(.preimage), preimage),
      if (walletTx?.toAddressLabels case final addressLabels?
          when address == walletTx?.toAddress)
        for (final label in addressLabels)
          _copy(
            context,
            const TransactionDetailsLabel.kind(.addressNotes),
            displayedLabel(context, label.label),
            shorten: false,
          ),
      if (payment.feeSummary(pendingFeeSat: pending?.feeSat) case final fees?)
        _feeRow(context, fees),
    ].whereType<TransactionDetailsRowItem>().toList();
  }

  List<TransactionDetailsRowItem?> _orderRows(
    BuildContext context,
    Order order,
  ) {
    final loc = context.loc;
    final status = order.orderStatus.toTranslated(context);
    final payinStatus = order.payinStatus.toTranslated(context);
    final payoutStatus = order.payoutStatus.toTranslated(context);
    final rate = switch (order) {
      BuyOrder(:final exchangeRateAmount?, :final exchangeRateCurrency?) ||
      SellOrder(:final exchangeRateAmount?, :final exchangeRateCurrency?) ||
      FiatPaymentOrder(
        :final exchangeRateAmount?,
        :final exchangeRateCurrency?,
      ) ||
      WithdrawOrder(:final exchangeRateAmount?, :final exchangeRateCurrency?) ||
      GenericOrder(
        :final exchangeRateAmount?,
        :final exchangeRateCurrency?,
      ) => (exchangeRateAmount, exchangeRateCurrency),
      _ => null,
    };
    TransactionDetailsAmount price(num value, String currency) =>
        currency == 'BTC' || currency == 'LBTC'
        ? TransactionDetailsAmount.sats(
            ConvertAmount.btcToSats(value.toDouble()),
          )
        : TransactionDetailsAmount.currency(value, currency);

    return [
      if (order is GenericOrder) ...[
        _text(
          context,
          const TransactionDetailsLabel.kind(.orderType),
          order.orderTypeName,
        ),
        _copy(
          context,
          const TransactionDetailsLabel.kind(.orderId),
          order.orderId,
        ),
      ],
      if (order.payinStatus != OrderPayinStatus.unknown &&
          payinStatus != status)
        _text(
          context,
          const TransactionDetailsLabel.kind(.payinStatus),
          payinStatus,
        ),
      if (order.payoutStatus != OrderPayoutStatus.unknown &&
          payoutStatus != status)
        _text(
          context,
          const TransactionDetailsLabel.kind(.payoutStatus),
          payoutStatus,
        ),
      if (order.payinMethod != OrderPaymentMethod.unknown)
        _text(
          context,
          model.isExpiredUnfundedBuy
              ? const TransactionDetailsLabel.kind(.payWith)
              : const TransactionDetailsLabel.kind(.payinMethod),
          order.payinMethod.toTranslated(context),
        ),
      if (order.payoutMethod != OrderPaymentMethod.unknown)
        _text(
          context,
          const TransactionDetailsLabel.kind(.payoutMethod),
          order.payoutMethod.toTranslated(context),
        ),
      if (model.orderHeroLeg == DetailsOrderLeg.payin)
        TransactionDetailsAmountRow(
          label: const TransactionDetailsLabel.kind(.recipientAmount),
          amount: price(order.payoutAmount, order.payoutCurrency),
        )
      else if (order is! FiatPaymentOrder)
        TransactionDetailsAmountRow(
          label: const TransactionDetailsLabel.kind(.payinAmount),
          amount: price(order.payinAmount, order.payinCurrency),
        ),
      if (order case final FiatPaymentOrder payment) ...[
        _text(
          context,
          const TransactionDetailsLabel.kind(.paymentDescription),
          payment.paymentDescription,
        ),
        _text(
          context,
          const TransactionDetailsLabel.kind(.recipient),
          payment.recipientToDisplay,
        ),
        _copy(
          context,
          const TransactionDetailsLabel.kind(.referenceNumber),
          payment.referenceNumber,
        ),
        _text(
          context,
          const TransactionDetailsLabel.kind(.originName),
          payment.originName,
        ),
        _copy(
          context,
          const TransactionDetailsLabel.kind(.originCedula),
          payment.originCedula,
        ),
      ],
      ...switch (order) {
        SellOrder(:final claveDeRastreo, :final cepLink) ||
        FiatPaymentOrder(:final claveDeRastreo, :final cepLink) ||
        WithdrawOrder(:final claveDeRastreo, :final cepLink) => [
          _copy(
            context,
            const TransactionDetailsLabel.kind(.claveDeRastreo),
            claveDeRastreo,
          ),
          _cepLink(context, cepLink),
        ],
        _ => const <TransactionDetailsRowItem?>[],
      },
      if (rate case (final amount, final currency))
        TransactionDetailsAmountRow(
          label: TransactionDetailsLabel.text(
            loc.transactionDetailLabelExchangeRate,
          ),
          amount: price(amount, currency),
        ),
    ];
  }

  TransactionDetailsRowItem _feeRow(
    BuildContext context,
    TransactionFeeSummary summary,
  ) {
    final payment = model.payment;
    final fees = summary.lines;
    TransactionDetailsAmount amount(int sats) => TransactionDetailsAmount.sats(
      sats,
      sign: sats < 0 ? BullAmountSign.credit : BullAmountSign.debit,
      fiat: actions.watchFiatAmount?.call(context, sats.abs()),
    );
    return TransactionDetailsFeeRow(
      fees: [
        for (final fee in fees)
          (
            label: fee.fee == DetailsFee.service || fee.fee == DetailsFee.swap
                ? TransactionDetailsLabel.transferFee(
                    percent: summary.serviceFeePercent,
                  )
                : _feeLabel(fee.fee),
            amount: amount(fee.sats),
          ),
      ],
      afterTotal: [
        if (payment.sourceDebitSat case final source?)
          (
            label: model.transaction?.swap != null && !model.isRefund
                ? const TransactionDetailsLabel.kind(.lockupAmount)
                : const TransactionDetailsLabel.kind(.originalFunding),
            amount: TransactionDetailsAmount.sats(
              source,
              sign: BullAmountSign.debit,
            ),
          ),
        if (payment.lightningSendWalletDebitSat case final debit?)
          (
            label: const TransactionDetailsLabel.kind(.totalDebit),
            amount: TransactionDetailsAmount.sats(
              debit,
              sign: BullAmountSign.debit,
            ),
          ),
        if (payment.originalDestinationQuoteSat case final quote?
            when model.isRefund)
          (
            label: const TransactionDetailsLabel.kind(.destinationQuote),
            amount: TransactionDetailsAmount.sats(quote),
          ),
        if (payment.lightningInvoiceSat case final value?)
          (
            label: const TransactionDetailsLabel.kind(.payinAmount),
            amount: TransactionDetailsAmount.sats(value),
          ),
        if (payment.feeSettlementCreditSat case final credit?)
          (
            label: const TransactionDetailsLabel.kind(.received),
            amount: TransactionDetailsAmount.sats(
              credit,
              sign: BullAmountSign.credit,
            ),
          ),
        if (model.refundTransaction case final refund? when model.isRefund)
          (
            label: const TransactionDetailsLabel.kind(.refundCredit),
            amount: TransactionDetailsAmount.sats(
              refund.amountSat,
              sign: BullAmountSign.credit,
            ),
          ),
      ],
      estimate: summary.isEstimate,
      total: amount(summary.totalSat),
      explanation: model.isRefund
          ? TransactionDetailsFeeExplanation.refund
          : fees.any((fee) => fee.fee == DetailsFee.payjoinContribution)
          ? TransactionDetailsFeeExplanation.payjoinContribution
          : TransactionDetailsFeeExplanation.payment,
    );
  }

  TransactionDetailsLabel _feeLabel(DetailsFee fee) => switch (fee) {
    DetailsFee.transaction ||
    DetailsFee.network => const TransactionDetailsLabel.kind(.networkFee),
    DetailsFee.lockup => const TransactionDetailsLabel.kind(.lockupNetworkFee),
    DetailsFee.claim => const TransactionDetailsLabel.kind(.receiveNetworkFee),
    DetailsFee.refund => const TransactionDetailsLabel.kind(.refundNetworkFee),
    DetailsFee.server => const TransactionDetailsLabel.kind(.serverNetworkFees),
    DetailsFee.service ||
    DetailsFee.swap => const TransactionDetailsLabel.kind(.transferFee),
    DetailsFee.payjoinContribution => const TransactionDetailsLabel.kind(
      .payjoinFeeContribution,
    ),
    DetailsFee.adjustment => const TransactionDetailsLabel.kind(.feeAdjustment),
  };

  TransactionDetailsRowItem? _copy(
    BuildContext context,
    TransactionDetailsLabel label,
    String? value, {
    bool shorten = true,
  }) {
    if (value == null || value.trim().isEmpty) return null;
    return TransactionDetailsCopyRow(
      label: label,
      value: value,
      shorten: shorten,
    );
  }

  TransactionDetailsRowItem? _identifier(
    BuildContext context,
    TransactionDetailsLabel label,
    String? value, {
    required Network? network,
    bool transactionId = false,
    String? unblindedUrl,
  }) {
    if (value == null || value.trim().isEmpty) return null;
    final explorer =
        network != null &&
            NetworkCapabilities.supports(
              network,
              NetworkCapability.publicExplorer,
            )
        ? network
        : null;
    final share = actions.shareIdentifier;
    if (!transactionId && explorer == null && share == null) {
      return _copy(context, label, value);
    }
    return TransactionDetailsIdentifierRow(
      label: label,
      value: value,
      transactionId: transactionId,
      onExplorer: explorer == null
          ? null
          : () async {
              final links = context.read<MempoolLinks>();
              final result = switch ((transactionId, explorer, unblindedUrl)) {
                (true, final LiquidNetwork liquid, final String path) =>
                  await links.unblindedTransaction(path, network: liquid),
                (true, _, _) => await links.transaction(
                  value,
                  network: explorer,
                ),
                (false, _, _) => await links.address(value, network: explorer),
              };
              if (!context.mounted) return;
              await _openLink(context, switch (result) {
                Ok(:final value) => value,
                Err() => null,
              });
            },
      onShare: share == null
          ? null
          : () => shareTransactionIdentifier(context, value, share: share),
    );
  }

  /// The receipt opens outside the app, so only a secure link is offered.
  TransactionDetailsRowItem? _cepLink(BuildContext context, String? value) {
    final link = Uri.tryParse(value ?? '');
    if (link == null || !link.isScheme('https')) return null;
    return TransactionDetailsLinkRow(
      label: const TransactionDetailsLabel.kind(.cepLink),
      value: context.loc.transactionOrderSeeCepReceipt,
      onTap: () => _openLink(context, link),
    );
  }

  Future<void> _openLink(BuildContext context, Uri? link) async {
    if (link != null &&
        await launchUrl(link, mode: LaunchMode.externalApplication)) {
      return;
    }
    if (context.mounted) {
      BullSnackBar.show(
        context,
        message: context.loc.transactionDetailLoadError,
      );
    }
  }

  TransactionDetailsRowItem? _text(
    BuildContext context,
    TransactionDetailsLabel label,
    String? value, {
    BullStatusTone? tone,
  }) {
    if (value == null || value.trim().isEmpty) return null;
    return TransactionDetailsTextRow(label: label, value: value, tone: tone);
  }

  static String _walletLabel(BuildContext context, WalletRegistration wallet) =>
      !wallet.isDefault
      ? wallet.label ?? wallet.id.replaceFirst(RegExp(r':regtest$'), '')
      : switch (wallet.network) {
          BitcoinNetwork() => context.loc.globalDefaultBitcoinWalletLabel,
          LiquidNetwork() => context.loc.globalDefaultLiquidWalletLabel,
        };
}

bool _present(String? value) => value != null && value.trim().isNotEmpty;

BullStatusTone _swapTone(SwapStatus status) => switch (status) {
  SwapStatus.completed || SwapStatus.refunded => BullStatusTone.success,
  SwapStatus.failed || SwapStatus.expired => BullStatusTone.error,
  _ => BullStatusTone.warning,
};
