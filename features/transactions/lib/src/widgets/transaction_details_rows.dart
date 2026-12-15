import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mempool/mempool.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:url_launcher/url_launcher.dart';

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

String detailsSatsMagnitude(
  BuildContext context,
  int sats, {
  BitcoinUnit unit = BitcoinUnit.sats,
}) {
  final locale = bullDateLocale(context);
  if (unit == BitcoinUnit.sats) {
    return NumberFormat.decimalPattern(locale).format(sats);
  }
  final format = NumberFormat.decimalPattern(locale)
    ..minimumFractionDigits = 0
    ..maximumFractionDigits = 8;
  return format.format(ConvertAmount.satsToBtc(sats));
}

String detailsFiatMagnitude(BuildContext context, num value, String currency) =>
    NumberFormat.currency(
      locale: bullDateLocale(context),
      name: currency,
      symbol: '',
      decimalDigits: 2,
    ).format(value).trim();

String detailsFiatAmount(BuildContext context, num value, String currency) =>
    switch (currency) {
      'CAD' || 'USD' => NumberFormat.currency(
        locale: bullDateLocale(context),
        name: currency,
        symbol: currency == 'CAD' ? r'C$' : r'US$',
        decimalDigits: 2,
      ).format(value),
      _ => NumberFormat.simpleCurrency(
        locale: bullDateLocale(context),
        name: currency,
        decimalDigits: 2,
      ).format(value),
    };

String _sats(
  BuildContext context,
  int value, [
  BullAmountSign sign = BullAmountSign.none,
]) => detailsAmountsHidden(context)
    ? '${BullUiLocalizations.of(context).amountHidden} ${BitcoinUnit.sats.code}'
    : '${bullSignedAmount(detailsSatsMagnitude(context, value.abs()), sign)} ${BitcoinUnit.sats.code}';

class TransactionDetailsRowsView extends StatelessWidget {
  final TransactionDetailsModel model;
  final PendingBroadcast? pending;
  final TransactionUiActions actions;

  const TransactionDetailsRowsView({
    super.key,
    required this.model,
    required this.actions,
    this.pending,
  });

  @override
  Widget build(BuildContext context) {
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
        (swap != null && model.isRefund
            ? swap.isLiquid
                  ? LiquidNetwork.fromName(swap.network.env.name)
                  : BitcoinNetwork.fromName(swap.network.env.name)
            : tx?.explorerNetwork);
    final isInternal =
        swap is ChainSwap && swap.receiveWalletId != null ||
        orderSwap?.sourceWalletId != null &&
            orderSwap?.destinationWalletId != null;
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
    final address = model.isRefund
        ? walletTx?.toAddress ??
              switch (swap) {
                ChainSwap(:final refundAddress) ||
                LnSendSwap(:final refundAddress) => refundAddress,
                _ => null,
              }
        : swap?.receiveAddress ??
              tx?.orderSwapDestinationAddress ??
              tx?.toAddress ??
              pending?.recipient;
    final Network? addressNetwork = switch (swap) {
      ChainSwap() when !model.isRefund =>
        swap.type == SwapType.bitcoinToLiquid
            ? LiquidNetwork.fromName(swap.network.env.name)
            : BitcoinNetwork.fromName(swap.network.env.name),
      _ => explorer,
    };
    final payjoinUri = switch (payjoin) {
      PayjoinSenderSession(:final uri) => uri,
      PayjoinReceiverSession(:final payjoinUri) => payjoinUri,
      _ => null,
    };
    final swapId = swap?.id ?? orderSwap?.orderId ?? orderSwap?.localId;
    final swapIdLabel = tx?.isChainSwap == true
        ? loc.transactionDetailLabelTransferId
        : loc.transactionDetailLabelSwapId;
    final confirmed = walletTx?.isConfirmed == true;
    final payjoinStatus = tx?.displayPayjoinStatus;
    final invoice = switch (swap) {
      LnReceiveSwap(:final invoice) || LnSendSwap(:final invoice) => invoice,
      _ when orderSwap?.outNetwork == OrderSwapNetwork.lightning =>
        orderSwap?.destination,
      _ => orderSwap?.order?.lightningInvoice,
    };
    final counterpartTxId = state.swapCounterpartTxId;
    final separateLockup = model.separateLockupFee;
    final fees = [
      ...model.fees.where((fee) => fee != separateLockup),
      if (pending?.feeSat case final fee? when fee > 0)
        (fee: DetailsFee.transaction, sats: fee),
    ];
    final statusLabel = loc.transactionDetailLabelStatus;
    final orderRef =
        order?.orderNumber.toString() ??
        orderSwap?.order?.orderNumber.toString();
    final distinctOrderTime = order?.completedAt ?? order?.sentAt;
    final locale = bullDateLocale(context);
    final formatter = DateFormat.yMMMd(locale).add_jm();
    String date(DateTime time) {
      final local = time.toLocal();
      return Localizations.localeOf(context).languageCode == 'en'
          ? '${DateFormat.yMMMd(locale).format(local)}, ${DateFormat.jm(locale).format(local)}'
          : formatter.format(local);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (model.date case final timestamp?)
          _text(context, loc.txDetailsDate, date(timestamp), singleLine: true),
        if (_present(txId))
          _identifier(
            context,
            loc.transactionDetailLabelTransactionId,
            txId,
            network: explorer,
            transactionId: true,
            unblindedUrl: txId == walletTx?.txId
                ? walletTx?.unblindedUrl
                : null,
          )
        else if (_present(orderRef))
          _copy(context, loc.transactionDetailLabelOrderNumber, orderRef)
        else if (_present(swapId))
          _copy(context, swapIdLabel, swapId)
        else if (_present(payjoinUri))
          _copy(context, loc.txDetailsPayjoinUri, payjoinUri),
        if (isInternal || model.isRefund) ...[
          if (!model.isRefund)
            _text(
              context,
              loc.transactionDetailLabelToWallet,
              labelFor(targetId),
            ),
          if (model.sourceDebitSat case final debit?)
            _text(
              context,
              source == null
                  ? loc.txDetailsOriginalFunding
                  : loc.txDetailsFromWallet(source),
              _sats(context, debit, BullAmountSign.debit),
              wideLabel: true,
            )
          else
            _text(
              context,
              loc.transactionDetailLabelFromWallet,
              labelFor(sourceId),
            ),
        ] else
          _text(
            context,
            tx?.isReceivingWallet(registeredWallet?.id) == true
                ? loc.transactionDetailLabelToWallet
                : loc.transactionDetailLabelFromWallet,
            registeredWallet == null
                ? pending?.fromWallet
                : _walletLabel(context, registeredWallet),
          ),
        _identifier(
          context,
          loc.transactionDetailLabelAddress,
          address,
          network: order == null ? addressNetwork : null,
        ),
        if (walletTx != null || pending != null)
          _text(
            context,
            statusLabel,
            walletTx?.status.displayName(context) ??
                (pending?.txId.value == null
                    ? loc.transactionBroadcastWaiting
                    : loc.paymentStatusPendingMempool),
            tone: confirmed ? BullStatusTone.success : BullStatusTone.warning,
          ),
        if (order != null) ...[
          if (_present(txId))
            _copy(context, loc.transactionDetailLabelOrderNumber, orderRef),
          ..._orderRows(context, order),
          if (distinctOrderTime != null &&
              date(distinctOrderTime) != date(order.createdAt))
            _text(
              context,
              order.completedAt == null
                  ? loc.txDetailsSent
                  : loc.transactionDetailLabelCompletedAt,
              date(distinctOrderTime),
            ),
        ],
        if (_present(txId) && _present(swapId))
          _copy(context, swapIdLabel, swapId),
        if (swap != null)
          _text(
            context,
            swap.isChainSwap
                ? loc.transactionDetailLabelTransferStatus
                : loc.transactionDetailLabelSwapStatus,
            model.isRefund
                ? loc.transactionDetailLabelRefunded
                : swap.status.displayName(context),
            tone: model.isRefund || swap.swapCompleted
                ? BullStatusTone.success
                : _swapTone(swap.status),
          ),
        if (orderSwap != null) ...[
          if (_present(txId) || !_present(orderRef))
            _copy(context, loc.transactionDetailLabelOrderNumber, orderRef),
          if (orderSwap.order case final exchangeOrder?) ...[
            _text(
              context,
              tx?.isChainSwap == true
                  ? loc.transactionDetailLabelTransferStatus
                  : loc.transactionDetailLabelSwapStatus,
              exchangeOrder.orderStatus.toTranslatedOrderStatus(context),
            ),
            _text(
              context,
              loc.transactionDetailLabelPayinStatus,
              exchangeOrder.payinStatus.toTranslatedOrderStatus(context),
            ),
            _text(
              context,
              loc.transactionDetailLabelPayoutStatus,
              exchangeOrder.payoutStatus.toTranslatedOrderStatus(context),
            ),
          ],
        ],
        if (_present(txId) && _present(payjoinUri))
          _copy(context, loc.txDetailsPayjoinUri, payjoinUri),
        if (payjoinStatus != null)
          _text(
            context,
            loc.transactionDetailLabelPayjoinStatus,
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
                ? loc.transactionDetailLabelLiquidTxId
                : loc.transactionDetailLabelBitcoinTxId,
            counterpartTxId,
            network: counterpart?.network,
            transactionId: true,
          ),
        if (model.isRefund && swap?.sendTxId != txId)
          _identifier(
            context,
            switch (explorer) {
              BitcoinNetwork() => loc.transactionDetailLabelBitcoinTxId,
              LiquidNetwork() => loc.transactionDetailLabelLiquidTxId,
              _ => loc.transactionDetailLabelTransactionId,
            },
            swap?.sendTxId,
            network: explorer,
            transactionId: true,
          ),
        _copy(context, loc.txDetailsLightningInvoice, invoice),
        if (swap case LnSendSwap(:final preimage?))
          _copy(context, loc.transactionLabelPreimage, preimage),
        if (walletTx?.toAddressLabels case final addressLabels?)
          for (final label in addressLabels)
            _copy(
              context,
              loc.transactionDetailLabelAddressNotes,
              label.label,
              shorten: false,
            ),
        if (separateLockup case final lockup?)
          _feeRow(context, [lockup], standaloneLockup: true),
        if (fees.isNotEmpty) _feeRow(context, fees),
      ],
    );
  }

  List<Widget> _orderRows(BuildContext context, Order order) {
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
    String price(num value, String currency) {
      if (currency == 'BTC' || currency == 'LBTC') {
        return _sats(context, ConvertAmount.btcToSats(value.toDouble()));
      }
      return detailsAmountsHidden(context)
          ? '${BullUiLocalizations.of(context).amountHidden} $currency'
          : '${detailsFiatMagnitude(context, value, currency)} $currency';
    }

    return [
      if (order is GenericOrder) ...[
        _text(
          context,
          loc.transactionDetailLabelOrderType,
          order.orderTypeName,
        ),
        _copy(context, loc.txDetailsOrderId, order.orderId),
      ],
      if (order.payinStatus != OrderPayinStatus.unknown &&
          payinStatus != status)
        _text(context, loc.transactionDetailLabelPayinStatus, payinStatus),
      if (order.payoutStatus != OrderPayoutStatus.unknown &&
          payoutStatus != status)
        _text(context, loc.transactionDetailLabelPayoutStatus, payoutStatus),
      if (order.payinMethod != OrderPaymentMethod.unknown)
        _text(
          context,
          model.isExpiredUnfundedBuy
              ? loc.txDetailsPayWith
              : loc.transactionDetailLabelPayinMethod,
          order.payinMethod.toTranslated(context),
        ),
      if (order.payoutMethod != OrderPaymentMethod.unknown)
        _text(
          context,
          loc.transactionDetailLabelPayoutMethod,
          order.payoutMethod.toTranslated(context),
        ),
      if (model.orderHeroLeg == DetailsOrderLeg.payin)
        _text(
          context,
          loc.txDetailsRecipientAmount,
          price(order.payoutAmount, order.payoutCurrency),
        )
      else if (order is! FiatPaymentOrder)
        _text(
          context,
          loc.transactionDetailLabelPayinAmount,
          price(order.payinAmount, order.payinCurrency),
        ),
      if (order case final FiatPaymentOrder payment) ...[
        _text(
          context,
          loc.transactionDetailLabelPaymentDescription,
          payment.paymentDescription,
        ),
        _text(
          context,
          loc.transactionDetailLabelRecipient,
          payment.recipientToDisplay,
        ),
        _copy(
          context,
          loc.transactionOrderLabelReferenceNumber,
          payment.referenceNumber,
        ),
        _text(context, loc.transactionOrderLabelOriginName, payment.originName),
        _copy(
          context,
          loc.transactionOrderLabelOriginCedula,
          payment.originCedula,
        ),
      ],
      if (rate case (final amount, final currency))
        _text(
          context,
          loc.transactionDetailLabelExchangeRate,
          price(amount, currency),
        ),
    ];
  }

  Widget _feeRow(
    BuildContext context,
    List<DetailsFeeAmount> fees, {
    bool standaloneLockup = false,
  }) {
    final loc = context.loc;
    final lightningReceive = model.transaction?.swap is LnReceiveSwap;
    final singleNetwork =
        fees.length == 1 &&
        (standaloneLockup || fees.first.fee == DetailsFee.transaction);
    final invoiceSats = lightningReceive
        ? model.transaction?.swap?.sendAmount
        : null;
    final lightningCredit = lightningReceive
        ? model.state.walletTransaction
        : null;
    final total = fees.fold(0, (sum, line) => sum + line.sats);
    final formattedTotal = _sats(context, total, BullAmountSign.debit);
    final label = standaloneLockup
        ? loc.transactionLabelSendNetworkFees
        : model.isRefund
        ? loc.txDetailsTotalFees
        : model.transaction?.swap != null
        ? loc.transactionDetailLabelSwapFees
        : fees.length == 1
        ? _feeLabel(context, fees.first.fee)
        : loc.txDetailsTotalFees;
    return _DetailsRow(
      label: label,
      value: BullTextLink(
        text: formattedTotal,
        semanticsLabel: '$label: $formattedTotal',
        textAlign: TextAlign.end,
        onTap: () => BullBottomSheet.show<void>(
          context: context,
          child: BullFeeSheet(
            title: loc.txDetailsFeeDetails,
            rows: [
              if (model.sourceDebitSat case final source?
                  when !standaloneLockup)
                BullFeeLine(
                  label: loc.txDetailsOriginalFunding,
                  value: _sats(context, source, BullAmountSign.debit),
                ),
              if (model.originalDestinationQuoteSat case final quote?
                  when model.isRefund)
                BullFeeLine(
                  label: loc.txDetailsDestinationQuote,
                  value: _sats(context, quote),
                ),
              if (invoiceSats case final value? when value > 0)
                BullFeeLine(
                  label: loc.transactionDetailLabelPayinAmount,
                  value: _sats(context, value),
                ),
              if (!singleNetwork)
                for (final fee in fees)
                  BullFeeLine(
                    label: _feeLabel(context, fee.fee),
                    value: _sats(context, fee.sats, BullAmountSign.debit),
                  ),
            ],
            afterTotal: [
              if (lightningCredit case final credit? when credit.isIncoming)
                BullFeeLine(
                  label: loc.txDetailsReceived,
                  value: _sats(
                    context,
                    credit.amountSat,
                    BullAmountSign.credit,
                  ),
                ),
              if (model.refundTransaction case final refund?
                  when model.isRefund)
                BullFeeLine(
                  label: loc.txDetailsRefundCredit,
                  value: _sats(
                    context,
                    refund.amountSat,
                    BullAmountSign.credit,
                  ),
                ),
            ],
            total: BullFeeLine(
              label: singleNetwork
                  ? standaloneLockup
                        ? loc.txDetailsLockupNetworkFee
                        : loc.transactionLabelNetworkFees
                  : loc.txDetailsTotalFees,
              value: formattedTotal,
            ),
            explanation: singleNetwork
                ? ''
                : model.isRefund
                ? loc.txDetailsRefundFeeExplanation
                : fees.any((fee) => fee.fee == DetailsFee.payjoinContribution)
                ? loc.transactionPayjoinFeeContributionExplanation
                : loc.txDetailsFeeExplanation,
          ),
        ),
      ),
    );
  }

  String _feeLabel(BuildContext context, DetailsFee fee) {
    final loc = context.loc;
    return switch (fee) {
      DetailsFee.transaction => loc.transactionDetailLabelTransactionFee,
      DetailsFee.lockup => loc.txDetailsLockupNetworkFee,
      DetailsFee.claim => loc.transactionLabelReceiveNetworkFee,
      DetailsFee.refund => loc.txDetailsRefundNetworkFee,
      DetailsFee.server => loc.transactionLabelServerNetworkFees,
      DetailsFee.service => loc.transactionDetailLabelTransferFee,
      DetailsFee.network => loc.transactionLabelNetworkFees,
      DetailsFee.payjoinContribution =>
        loc.transactionDetailLabelPayjoinFeeContribution,
    };
  }

  Widget _copy(
    BuildContext context,
    String label,
    String? value, {
    bool shorten = true,
  }) {
    if (value == null || value.trim().isEmpty) return const SizedBox.shrink();
    final text = shorten ? bullShortIdentifier(value) : value;
    return _DetailsRow(
      label: label,
      value: BullCopyValue(
        value: value,
        text: text,
        semanticsLabel: '$label: $text',
        textAlign: TextAlign.end,
        copiedMessage: context.loc.copiedToClipboard,
      ),
    );
  }

  Widget _identifier(
    BuildContext context,
    String label,
    String? value, {
    required Network? network,
    bool transactionId = false,
    String? unblindedUrl,
  }) {
    if (value == null || value.trim().isEmpty) return const SizedBox.shrink();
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
    final short = bullShortIdentifier(value);
    final loc = context.loc;
    return _DetailsRow(
      label: label,
      wideLabel:
          label == loc.transactionDetailLabelLiquidTxId ||
          label == loc.transactionDetailLabelBitcoinTxId,
      value: BullTextLink(
        text: short,
        textAlign: TextAlign.end,
        semanticsLabel: '$label: $short',
        onTap: () {
          final links = explorer == null ? null : context.read<MempoolLinks>();
          BullBottomSheet.show<void>(
            context: context,
            child: BullIdentifierSheet(
              title: label,
              value: value,
              copyLabel: loc.txDetailsCopy,
              copiedMessage: loc.copiedToClipboard,
              explorerLabel: links == null ? null : loc.viewerViewInExplorer,
              splitTransactionId: transactionId,
              onExplorer: links == null || explorer == null
                  ? null
                  : () async {
                      final result = switch ((
                        transactionId,
                        explorer,
                        unblindedUrl,
                      )) {
                        (true, final LiquidNetwork liquid, final String path) =>
                          await links.unblindedTransaction(
                            path,
                            network: liquid,
                          ),
                        (true, _, _) => await links.transaction(
                          value,
                          network: explorer,
                        ),
                        (false, _, _) => await links.address(
                          value,
                          network: explorer,
                        ),
                      };
                      if (result case Ok(:final value)) {
                        if (await launchUrl(
                          value,
                          mode: LaunchMode.externalApplication,
                        )) {
                          return;
                        }
                      }
                      if (context.mounted) {
                        BullSnackBar.show(
                          context,
                          message: loc.transactionDetailLoadError,
                        );
                      }
                    },
              shareLabel: share == null ? null : loc.txDetailsShare,
              onShare: share == null
                  ? null
                  : () async {
                      if (await share(context, value) case Err()
                          when context.mounted) {
                        BullSnackBar.show(
                          context,
                          message: loc.transactionDetailLoadError,
                        );
                      }
                    },
            ),
          );
        },
      ),
    );
  }

  Widget _text(
    BuildContext context,
    String label,
    String? value, {
    BullStatusTone? tone,
    bool singleLine = false,
    bool wideLabel = false,
  }) {
    if (value == null || value.trim().isEmpty) return const SizedBox.shrink();
    return _DetailsRow(
      label: label,
      wideLabel: wideLabel,
      value: Text(
        value,
        textAlign: TextAlign.end,
        maxLines: singleLine ? 1 : null,
        overflow: singleLine ? TextOverflow.ellipsis : null,
        style: context.bullType.body.copyWith(
          color: tone?.textColor(context),
          fontWeight: FontWeight.w600,
        ),
      ),
    );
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

class _DetailsRow extends StatelessWidget {
  final String label;
  final Widget value;
  final bool wideLabel;

  const _DetailsRow({
    required this.label,
    required this.value,
    this.wideLabel = false,
  });

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.bull.border)),
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BullSizes.touchTarget),
      child: Row(
        children: [
          Flexible(
            flex: wideLabel ? 3 : 2,
            fit: FlexFit.tight,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.bullType.body.copyWith(
                  color: context.bull.textMuted,
                ),
              ),
            ),
          ),
          const Gap(BullSpacing.sm),
          Flexible(
            flex: wideLabel ? 2 : 3,
            fit: FlexFit.tight,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: value,
            ),
          ),
        ],
      ),
    ),
  );
}
