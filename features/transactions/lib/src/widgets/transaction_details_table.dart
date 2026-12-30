import '../presentation/wallet_transaction_status_l10n.dart';

import 'package:primitives/primitives.dart'
    show BitcoinNetwork, ConvertAmount, LiquidNetwork, StringFormatting;
import 'package:primitives/primitives.dart' as primitives show Network;
import 'package:exchange/exchange.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/src/presentation/swap_l10n_x.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullThemeX, BullTypographyX, bullDateLocale;
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionDetailsExplanation,
        TransactionDetailsFeeBreakdown,
        TransactionDetailsId,
        TransactionDetailsRow,
        TransactionDetailsRows;
import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:secrets/secrets.dart';

import '../transaction_ui_actions.dart';
import '../transactions_navigation.dart' show PendingBroadcast;

import 'package:mempool/mempool.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/order_l10n.dart';
import 'package:transactions/src/presentation/order_payment_method_l10n.dart';
import 'package:transactions/src/presentation/order_swap_status_l10n.dart';
import 'package:transactions/src/widgets/labels_table_item.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:clock/clock.dart';

import '../domain/payjoin_receiver_outcome.dart';

import 'package:intl/intl.dart';
import 'package:bull_payjoin/bull_payjoin.dart';

class TransactionDetailsTable extends StatelessWidget {
  final TransactionUiActions actions;

  /// A send whose transaction the wallet has not loaded yet: its reviewed
  /// facts fill the rows until it does; the id comes with the transaction.
  final PendingBroadcast? pending;

  const TransactionDetailsTable({
    super.key,
    required this.actions,
    this.pending,
  });

  static String _walletLabel(BuildContext context, WalletRegistration wallet) =>
      !wallet.isDefault
      ? wallet.label ?? wallet.id.replaceFirst(RegExp(r':regtest$'), '')
      : switch (wallet.network) {
          BitcoinNetwork() => context.loc.globalDefaultBitcoinWalletLabel,
          LiquidNetwork() => context.loc.globalDefaultLiquidWalletLabel,
        };

  /// Without a public explorer [network] is null and the viewer offers only
  /// its copy action.
  Widget _transactionViewer(
    BuildContext context,
    String txId, {
    required primitives.Network? network,
    required String? unblindedUrl,
    required String? payjoinFragment,
  }) {
    return TransactionDetailsId(
      id: txId,
      title: context.loc.transactionViewerTitle,
      copiedMessage: context.loc.copiedToClipboard,
      copyLabel: context.loc.viewerTapToCopy,
      explorerActions: [
        if (network case final explorer?) ...[
          (
            copyLabel: context.loc.viewerCopyLink,
            openLabel: context.loc.viewerViewInExplorer,
            resolveUrl: () async {
              final links = context.read<MempoolLinks>();
              final link = await switch ((explorer, unblindedUrl)) {
                (final LiquidNetwork liquid, final String path) =>
                  links.unblindedTransaction(path, network: liquid),
                _ => links.transaction(txId, network: explorer),
              };
              return link.fold((uri) => uri.toString(), (_) => null);
            },
          ),
          if (explorer is BitcoinNetwork && payjoinFragment != null)
            (
              copyLabel: context.loc.viewerCopyLinkDisclosePayjoin,
              openLabel: context.loc.viewerViewInExplorerDisclosePayjoin,
              resolveUrl: () async {
                final link = await context.read<MempoolLinks>().transaction(
                  txId,
                  network: explorer,
                  fragment: payjoinFragment,
                );
                return link.fold((uri) => uri.toString(), (_) => null);
              },
            ),
        ],
      ],
      openUrl: (url) async {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final dateTime = DateFormat.yMMMd(bullDateLocale(context)).add_jm();
    final transaction = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.transaction,
    );
    final pendingSend = transaction == null ? pending : null;
    final txId = transaction?.txId;
    final explorerNetwork = transaction?.supportsPublicExplorer == true
        ? transaction?.explorerNetwork
        : null;
    final labels = transaction?.labels ?? [];
    final wallet = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.wallet,
    );
    final walletLabel = wallet != null
        ? _walletLabel(context, wallet)
        : pendingSend?.fromWallet ?? '';

    final counterpartWallet = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.counterpartWallet,
    );
    final counterpartWalletLabel = counterpartWallet != null
        ? _walletLabel(context, counterpartWallet)
        : '';
    final addressLabels = transaction?.walletTransaction?.toAddressLabels ?? [];
    final isOrder = transaction?.isOrder ?? false;
    final walletTransaction = transaction?.walletTransaction;

    final swap = transaction?.swap;
    final orderSwap = transaction?.orderSwap;
    final toAddress =
        swap?.receiveAddress ??
        transaction?.orderSwapDestinationAddress ??
        transaction?.toAddress ??
        pendingSend?.recipient;
    final payjoin = transaction?.payjoin;
    final payjoinDisplayStatus = transaction?.displayPayjoinStatus;
    final receiverOutcome =
        payjoin is PayjoinReceiverSession && payjoinDisplayStatus != null
        ? payjoinReceiverOutcome(
            payjoin,
            displayStatus: payjoinDisplayStatus,
            now: clock.now(),
          )
        : null;
    final order = transaction?.order;
    final txFee =
        transaction?.payjoinSenderFeeSat ??
        walletTransaction?.feeSat ??
        pendingSend?.feeSat;
    final swapSendNetworkFee = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.swapSendNetworkFeeSat,
    );

    final amountSent = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.getAmountSent(),
    );
    // Null when the sent amount is genuinely unknown (e.g. a recovered swap
    // whose lockup leg isn't linked) — the row is hidden rather than showing 0.
    final displayAmountSent =
        context.select(
          (TransactionDetailsCubit cubit) => cubit.state.displayAmountSentSat,
        ) ??
        pendingSend?.amountSat;
    final amountReceived = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.getAmountReceived(),
    );
    final swapCounterpartTxId = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.swapCounterpartTxId,
    );
    // A recovered swap shows only trustworthy figures; the derivation lives in
    // TransactionDetailsState (see Swap.recovered).
    final recovered = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.isRecoveredSwap,
    );
    final recoveredBoltzFee = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.recoveredBoltzFeeSat,
    );
    final recoveredNetworkFee = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.recoveredNetworkFeeSat,
    );
    return TransactionDetailsRows(
      rows: [
        if (txId != null)
          TransactionDetailsRow(
            label: context.loc.transactionDetailLabelTransactionId,
            copyValue: txId,
            copiedMessage: context.loc.copiedToClipboard,
            valueWidget: _transactionViewer(
              context,
              txId,
              network: explorerNetwork,
              unblindedUrl: walletTransaction?.unblindedUrl,
              payjoinFragment: transaction?.payjoinOwnershipFragment,
            ),
          ),

        if (labels.isNotEmpty && txId != null)
          LabelsTableItem(
            title: context.loc.transactionNotesLabel,
            labels: labels,
          ),
        if (walletLabel.isNotEmpty)
          TransactionDetailsRow(
            label: transaction?.isReceivingWallet(wallet?.id) == true
                ? context.loc.transactionDetailLabelToWallet
                : context.loc.transactionDetailLabelFromWallet,
            value: walletLabel,
          ),
        if (counterpartWalletLabel.isNotEmpty && !recovered)
          TransactionDetailsRow(
            label:
                transaction?.isReceivingWallet(
                      counterpartWallet?.id,
                      isCounterpart: true,
                    ) ==
                    true
                ? context.loc.transactionDetailLabelToWallet
                : context.loc.transactionDetailLabelFromWallet,
            value: counterpartWalletLabel,
          ),
        if (toAddress != null)
          TransactionDetailsRow(
            label: swap?.receiveAddress?.isNotEmpty == true
                ? context.loc.transactionDetailLabelRecipientAddress
                : context.loc.transactionDetailLabelAddress,
            copyValue: toAddress,
            copiedMessage: context.loc.copiedToClipboard,
            valueWidget: actions.addressViewer(
              toAddress,
              style: context.bullType.body.copyWith(
                fontWeight: FontWeight.w500,
              ),
              color: context.bull.onSurface,
            ),
          ),
        if (addressLabels.isNotEmpty && toAddress != null)
          LabelsTableItem(
            title: context.loc.transactionDetailLabelAddressNotes,
            labels: addressLabels,
          ),
        if (!isOrder &&
            (transaction?.isIncoming == true || displayAmountSent != null))
          TransactionDetailsRow(
            label: transaction?.isIncoming == true
                ? context.loc.transactionDetailLabelAmountReceived
                : context.loc.transactionDetailLabelAmountSent,
            sats: transaction?.isIncoming == true
                ? amountReceived
                : (displayAmountSent ?? amountSent),
          ),
        // A pending send has its reviewed fee and waits for its transaction.
        if (walletTransaction != null || pendingSend != null) ...[
          if (walletTransaction?.isToSelf == true)
            TransactionDetailsRow(
              label: context.loc.transactionDetailLabelAmountReceived,
              sats: amountReceived,
            ),
          if (pendingSend != null
              ? txFee != null
              : transaction?.isOutgoing == true && transaction?.isSwap != true)
            TransactionDetailsRow(
              label: context.loc.transactionDetailLabelTransactionFee,
              sats: txFee ?? 0,
            ),
          TransactionDetailsRow(
            label: context.loc.transactionDetailLabelStatus,
            value:
                walletTransaction?.status.displayName(context) ??
                (pendingSend?.txId.value == null
                    ? context.loc.transactionBroadcastWaiting
                    : context.loc.paymentStatusPendingMempool),
          ),
          if (walletTransaction?.confirmationTime case final confirmedAt?)
            TransactionDetailsRow(
              label: context.loc.transactionDetailLabelConfirmationTime,
              value: dateTime.format(confirmedAt),
            ),
        ],
        if (orderSwap != null) ...[
          if (orderSwap.order case final swapOrder?)
            TransactionDetailsRow(
              label: context.loc.transactionDetailLabelOrderNumber,
              value: swapOrder.orderNumber.toString(),
              copyValue: swapOrder.orderNumber.toString(),
              copiedMessage: context.loc.copiedToClipboard,
            ),
          TransactionDetailsRow(
            label: context.loc.transactionDetailLabelPayinAmount,
            sats:
                orderSwap.order?.payinAmountSat.toInt() ??
                orderSwap.requestedAmountSat.toInt(),
          ),
          if (orderSwap.order case final swapOrder?)
            TransactionDetailsRow(
              label: context.loc.transactionDetailLabelPayoutAmount,
              sats: swapOrder.payoutAmountSat.toInt(),
            ),
          if (txFee != null)
            TransactionDetailsRow(
              label: context.loc.transactionDetailLabelTransactionFee,
              sats: txFee,
            ),
          if (orderSwap.order case final swapOrder?) ...[
            TransactionDetailsRow(
              label: context.loc.transactionDetailLabelPayinStatus,
              value: swapOrder.payinStatus.toTranslatedOrderStatus(context),
            ),
            TransactionDetailsRow(
              label: context.loc.transactionDetailLabelOrderStatus,
              value: swapOrder.orderStatus.toTranslatedOrderStatus(context),
            ),
            TransactionDetailsRow(
              label: context.loc.transactionDetailLabelPayoutStatus,
              value: swapOrder.payoutStatus.toTranslatedOrderStatus(context),
            ),
          ],
        ],
        if (isOrder) ..._orderRows(context, order, dateTime),
        // Transfer info
        if (swap != null) ...[
          TransactionDetailsRow(
            label: swap.isChainSwap
                ? context.loc.transactionDetailLabelTransferId
                : context.loc.transactionDetailLabelSwapId,
            value: StringFormatting.truncateMiddle(swap.id),
            copyValue: swap.id,
            copiedMessage: context.loc.copiedToClipboard,
          ),
          TransactionDetailsRow(
            label: swap.isChainSwap
                ? context.loc.transactionDetailLabelTransferStatus
                : context.loc.transactionDetailLabelSwapStatus,
            value:
                (swap.isChainSwap && (swap as ChainSwap).refundTxid != null ||
                    swap.isLnSendSwap &&
                        (swap as LnSendSwap).refundTxid != null)
                ? context.loc.transactionDetailLabelRefunded
                : swap.shownStatus.displayName(context),
            expansion: TransactionDetailsExplanation(
              message: swap.detailsNotice(context)?.resolve(context) ?? '',
              maxLines: 5,
            ),
          ),
          if (swap case LnSendSwap(:final preimage?) when preimage.isNotEmpty)
            TransactionDetailsRow(
              label: context.loc.transactionLabelPreimage,
              value: StringFormatting.truncateMiddle(
                preimage,
                head: 6,
                tail: 6,
              ),
              copyValue: preimage,
              copiedMessage: context.loc.copiedToClipboard,
            ),
          if (swapCounterpartTxId != null)
            TransactionDetailsRow(
              label: counterpartWallet?.network is LiquidNetwork
                  ? context.loc.transactionDetailLabelLiquidTxId
                  : context.loc.transactionDetailLabelBitcoinTxId,
              value: StringFormatting.truncateMiddle(swapCounterpartTxId),
              copyValue: swapCounterpartTxId,
              copiedMessage: context.loc.copiedToClipboard,
            ),
          if (recovered) ...[
            if (amountSent > 0)
              TransactionDetailsRow(
                label: context.loc.transactionLabelSendAmount,
                sats: amountSent,
              ),
            if (amountReceived > 0)
              TransactionDetailsRow(
                label: context.loc.transactionLabelReceiveAmount,
                sats: amountReceived,
              ),
            if (recoveredBoltzFee > 0)
              TransactionDetailsRow(
                label: context.loc.transactionDetailLabelTransferFee,
                sats: recoveredBoltzFee,
              ),
            if (amountReceived > 0 && recoveredNetworkFee > 0)
              TransactionDetailsRow(
                label: context.loc.transactionLabelNetworkFees,
                sats: recoveredNetworkFee,
              ),
          ],
          if (!recovered && swap.fees != null) ...[
            if (swap.isChainSwap) ...[
              TransactionDetailsRow(
                label: context.loc.transactionLabelSendAmount,
                sats: (swap as ChainSwap).paymentAmount,
              ),
              if (swap.receieveAmount case final receiveAmount?)
                TransactionDetailsRow(
                  label: context.loc.transactionLabelReceiveAmount,
                  sats: receiveAmount,
                ),
              if (swapSendNetworkFee != null)
                TransactionDetailsRow(
                  label: context.loc.transactionLabelSendNetworkFees,
                  sats: swapSendNetworkFee,
                ),
            ] else if (swap.isLnSendSwap) ...[
              TransactionDetailsRow(
                label: context.loc.transactionLabelSendAmount,
                sats: (swap as LnSendSwap).paymentAmount,
              ),
              if (swap.receieveAmount case final receiveAmount?)
                TransactionDetailsRow(
                  label: context.loc.transactionLabelReceiveAmount,
                  sats: receiveAmount,
                ),
              if (swapSendNetworkFee != null)
                TransactionDetailsRow(
                  label: context.loc.transactionLabelSendNetworkFees,
                  sats: swapSendNetworkFee,
                ),
            ] else if (swap.isLnReceiveSwap) ...[
              if (swap.sendAmount case final sendAmount?)
                TransactionDetailsRow(
                  label: context.loc.transactionLabelSendAmount,
                  sats: sendAmount,
                ),
              if (swap.receieveAmount case final receiveAmount?)
                TransactionDetailsRow(
                  label: context.loc.transactionLabelReceiveAmount,
                  sats: receiveAmount,
                ),
            ],
          ],
          if (swap.fees case final fees? when !recovered)
            TransactionDetailsRow(
              label: swap.type.isChain
                  ? context.loc.transactionDetailLabelTransferFees
                  : context.loc.transactionDetailLabelSwapFees,
              sats: swap.isLnReceiveSwap
                  ? fees.totalFees(swap.amountSat)
                  : fees.totalFeesMinusLockup(swap.amountSat),
              expansion: TransactionDetailsFeeBreakdown(
                explanation: swap.isLnReceiveSwap
                    ? context.loc.transactionFeesDeductedFrom
                    : context.loc.transactionFeesTotalDeducted,
                fees: [
                  if (fees.lockupFee case final lockupFee?
                      when swap.isLnReceiveSwap)
                    (
                      label: context.loc.transactionDetailLabelSendNetworkFee,
                      sats: lockupFee,
                    ),
                  if (fees.claimFee case final claimFee?)
                    (
                      label: context.loc.transactionLabelReceiveNetworkFee,
                      sats: claimFee,
                    ),
                  if (fees.serverNetworkFees case final serverNetworkFees?)
                    (
                      label: context.loc.transactionLabelServerNetworkFees,
                      sats: serverNetworkFees,
                    ),
                  (
                    label: context.loc.transactionDetailLabelTransferFee,
                    sats: fees.boltzFee ?? 0,
                  ),
                ],
              ),
            ),
          TransactionDetailsRow(
            label: context.loc.transactionDetailLabelCreatedAt,
            value: dateTime.format(swap.creationTime),
          ),
          if (swap.completionTime case final completedAt?)
            TransactionDetailsRow(
              label: context.loc.transactionDetailLabelCompletedAt,
              value: dateTime.format(completedAt),
            ),
        ],
        if (payjoin != null && payjoinDisplayStatus != null) ...[
          TransactionDetailsRow(
            label: context.loc.transactionDetailLabelPayjoinStatus,
            // Display status, derived from the broadcast transaction when it
            // is visible (see Transaction.displayPayjoinStatus): a stale
            // session row can't surface a raw "requested"/"proposed" for a
            // payment already on-chain. The exhaustive switch makes a new
            // PayjoinStatus a compile error rather than a leaked enum name.
            value: switch (payjoinDisplayStatus) {
              PayjoinStatus.completed =>
                context.loc.transactionDetailLabelPayjoinCompleted,
              PayjoinStatus.aborted =>
                context.loc.transactionDetailLabelPayjoinAborted,
              PayjoinStatus.expired =>
                context.loc.transactionDetailLabelPayjoinExpired,
              PayjoinStatus.started ||
              PayjoinStatus.requested ||
              PayjoinStatus.proposed =>
                context.loc.transactionDetailLabelPayjoinInProgress,
            },
            // A sender's aborted Payjoin landed as a plain transaction; a
            // receiver's terminal outcome and its fallback deadline belong
            // here too, since the flow no longer shows its own explanation.
            expansion: _payjoinOutcome(
              context,
              payjoin: payjoin,
              displayStatus: payjoinDisplayStatus,
              receiverOutcome: payjoin is PayjoinReceiverSession
                  ? receiverOutcome
                  : null,
            ),
            initiallyExpanded: true,
          ),
          TransactionDetailsRow(
            label: context.loc.transactionDetailLabelPayjoinCreationTime,
            value: dateTime.format(payjoin.createdAt),
          ),
          if (transaction?.payjoinFeeContributionSat
              case final feeContribution?)
            TransactionDetailsRow(
              label: context.loc.transactionDetailLabelPayjoinFeeContribution,
              sats: feeContribution,
              expansion: TransactionDetailsExplanation(
                message:
                    context.loc.transactionPayjoinFeeContributionExplanation,
                maxLines: 5,
              ),
            ),
        ],
      ],
    );
  }
}

List<TransactionDetailsRow> _orderRows(
  BuildContext context,
  Order? order,
  DateFormat dateTime,
) {
  final loc = context.loc;
  final type = TransactionDetailsRow(
    label: loc.transactionDetailLabelOrderType,
    value: order?.typeLabel(context),
  );
  if (order == null || order is GenericOrder) return [type];

  final orderNumber = order.orderNumber.toString();
  final showBitcoinAmounts =
      order is BuyOrder || order is RewardOrder || order is RefundOrder;
  final showPayinSats =
      order is SellOrder ||
      (showBitcoinAmounts && _isBitcoinCurrency(order.payinCurrency));
  final showPayoutSats =
      showBitcoinAmounts && _isBitcoinCurrency(order.payoutCurrency);
  final fiatPayment = order is FiatPaymentOrder ? order : null;
  final exchangeRate = switch (order) {
    BuyOrder(:final exchangeRateAmount?, :final exchangeRateCurrency?) ||
    SellOrder(:final exchangeRateAmount?, :final exchangeRateCurrency?) ||
    FiatPaymentOrder(
      :final exchangeRateAmount?,
      :final exchangeRateCurrency?,
    ) ||
    WithdrawOrder(:final exchangeRateAmount?, :final exchangeRateCurrency?) ||
    RewardOrder(:final exchangeRateAmount?, :final exchangeRateCurrency?) ||
    RefundOrder(:final exchangeRateAmount?, :final exchangeRateCurrency?) ||
    BalanceAdjustmentOrder(
      :final exchangeRateAmount?,
      :final exchangeRateCurrency?,
    ) => '$exchangeRateAmount $exchangeRateCurrency',
    _ => null,
  };
  return [
    type,
    TransactionDetailsRow(
      label: loc.transactionDetailLabelOrderNumber,
      value: orderNumber,
      copyValue: orderNumber,
      copiedMessage: loc.copiedToClipboard,
    ),
    if (fiatPayment == null)
      TransactionDetailsRow(
        label: loc.transactionDetailLabelPayinAmount,
        value: showPayinSats
            ? null
            : '${order.payinAmount.toStringAsFixed(2)} ${order.payinCurrency}',
        sats: showPayinSats ? ConvertAmount.btcToSats(order.payinAmount) : null,
      )
    else ...[
      if (fiatPayment.paymentDescription case final description?
          when description.isNotEmpty)
        TransactionDetailsRow(
          label: loc.transactionDetailLabelPaymentDescription,
          value: description,
        ),
      if (fiatPayment.recipientToDisplay case final recipient?)
        TransactionDetailsRow(
          label: loc.transactionDetailLabelRecipient,
          value: recipient,
        ),
    ],
    TransactionDetailsRow(
      label: loc.transactionDetailLabelPayoutAmount,
      value: showPayoutSats
          ? null
          : fiatPayment?.payoutAmountToDisplay ??
                '${order.payoutAmount} ${order.payoutCurrency}',
      sats: showPayoutSats ? ConvertAmount.btcToSats(order.payoutAmount) : null,
    ),
    if (exchangeRate != null)
      TransactionDetailsRow(
        label: loc.transactionDetailLabelExchangeRate,
        value: exchangeRate,
      ),
    TransactionDetailsRow(
      label: loc.transactionDetailLabelPayinMethod,
      value: order.payinMethod.toTranslated(context),
    ),
    TransactionDetailsRow(
      label: loc.transactionDetailLabelPayoutMethod,
      value: order.payoutMethod.toTranslated(context),
    ),
    if (fiatPayment?.referenceNumber case final reference?)
      TransactionDetailsRow(
        label: loc.transactionOrderLabelReferenceNumber,
        value: reference,
        copyValue: reference,
        copiedMessage: loc.copiedToClipboard,
      ),
    if (fiatPayment?.originName case final name?)
      TransactionDetailsRow(
        label: loc.transactionOrderLabelOriginName,
        value: name,
      ),
    if (fiatPayment?.originCedula case final cedula?)
      TransactionDetailsRow(
        label: loc.transactionOrderLabelOriginCedula,
        value: cedula,
      ),
    TransactionDetailsRow(
      label: loc.transactionDetailLabelPayinStatus,
      value: order.payinStatus.toTranslated(context),
    ),
    TransactionDetailsRow(
      label: loc.transactionDetailLabelOrderStatus,
      value: order.orderStatus.toTranslated(context),
    ),
    TransactionDetailsRow(
      label: loc.transactionDetailLabelPayoutStatus,
      value: order.payoutStatus.toTranslated(context),
    ),
    TransactionDetailsRow(
      label: loc.transactionDetailLabelCreatedAt,
      value: dateTime.format(order.createdAt.toLocal()),
    ),
    if (order.completedAt case final completedAt?)
      TransactionDetailsRow(
        label: loc.transactionDetailLabelCompletedAt,
        value: dateTime.format(completedAt.toLocal()),
      ),
  ];
}

bool _isBitcoinCurrency(String currency) =>
    currency == 'BTC' || currency == 'LBTC';

/// What the Payjoin status row says beyond the status name: a sender's
/// fallback, a receiver's terminal outcome, or the imminent fallback countdown.
///
/// The receive page owned the receiver's explanations while it stayed on
/// screen. It now hands its payment to the details, so without this a bare
/// "Aborted" or "Expired" would never say what happened to the payment or
/// whether it landed.
Widget? _payjoinOutcome(
  BuildContext context, {
  required PayjoinSession payjoin,
  required PayjoinStatus displayStatus,
  required PayjoinReceiverOutcome? receiverOutcome,
}) {
  if (payjoin is PayjoinSenderSession) {
    if (displayStatus != PayjoinStatus.aborted) return null;
    return TransactionDetailsExplanation(
      message: context.loc.transactionPayjoinSentWithout,
    );
  }
  final receiver = payjoin as PayjoinReceiverSession;
  final now = clock.now();
  final copy = switch (receiverOutcome) {
    PayjoinReceiverOutcome.receivedWithoutPayjoin => (
      title: context.loc.receivePayjoinFallbackCompleted,
      subtext: context.loc.receivePayjoinFallbackCompletedSubtext,
    ),
    PayjoinReceiverOutcome.expired => (
      title: context.loc.receivePayjoinExpired,
      subtext: context.loc.receivePayjoinExpiredSubtext,
    ),
    PayjoinReceiverOutcome.expiredWithoutPayment => (
      title: context.loc.receivePayjoinExpired,
      subtext: context.loc.receivePayjoinExpiredNoPayment,
    ),
    null || PayjoinReceiverOutcome.none => null,
  };
  final countdown = payjoinReceiverCountdownVisible(receiver, now: now);
  if (copy == null && !countdown) return null;
  return TransactionDetailsExplanation(
    title: copy?.title,
    message: copy?.subtext,
    maxLines: 5,
    countdownLabel: context.loc.transactionPayjoinFallbackCountdown,
    countdownUntil: countdown ? receiver.expiresAt : null,
  );
}
