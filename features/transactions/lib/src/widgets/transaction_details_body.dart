import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:labels/labels.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart';

import '../domain/payjoin_receiver_outcome.dart';
import '../domain/transaction_payment_projection.dart'
    show DetailsAmount, DetailsQualifier, DetailsSign;
import '../presentation/blocs/transaction_details/transaction_details_cubit.dart';
import '../presentation/order_l10n.dart';
import '../presentation/swap_l10n_x.dart';
import '../presentation/transaction_details_l10n.dart';
import '../presentation/transaction_details_model.dart';
import '../presentation/transaction_failure_l10n.dart';
import '../presentation/transactions_localizations_x.dart';
import '../transaction_ui_actions.dart';
import '../transactions_navigation.dart';
import 'transaction_details_rows.dart';

/// One scroll surface for the transaction facts and one pinned action stack.
class TransactionDetailsBody extends StatefulWidget {
  final TransactionDetailsModel model;
  final PendingBroadcast? pending;
  final TransactionUiActions actions;
  final VoidCallback? onClose;
  final bool fromHistory;
  final VoidCallback? onStatus;
  final TransactionDetailsNoticeText? waitingMessage;
  final VoidCallback? retryWaiting;
  final TransactionDetailsAction? payjoinFallback;

  const TransactionDetailsBody({
    super.key,
    required this.model,
    required this.actions,
    required this.onClose,
    required this.fromHistory,
    this.pending,
    this.onStatus,
    this.waitingMessage,
    this.retryWaiting,
    this.payjoinFallback,
  });

  @override
  State<TransactionDetailsBody> createState() => _TransactionDetailsBodyState();
}

class _TransactionDetailsBodyState extends State<TransactionDetailsBody> {
  ({int generation, BitcoinUnit unit})? _unitOverride;

  TransactionDetailsModel get model => widget.model;
  PendingBroadcast? get pending => widget.pending;
  TransactionUiActions get actions => widget.actions;
  VoidCallback? get onClose => widget.onClose;
  bool get fromHistory => widget.fromHistory;
  VoidCallback? get onStatus => widget.onStatus;
  TransactionDetailsNoticeText? get waitingMessage => widget.waitingMessage;
  VoidCallback? get retryWaiting => widget.retryWaiting;

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final state = model.state;
    final tx = model.transaction;
    final failure = state.loadFailure;
    final cubit = context.read<TransactionDetailsCubit>();
    final pending = this.pending;
    final loading =
        tx == null &&
        pending == null &&
        failure == null &&
        retryWaiting == null;
    final walletTx = state.walletTransaction;
    final swap = state.swap;
    final order = tx?.order;
    final payjoin = tx?.payjoin;
    final title = pending != null
        ? TransactionDetailsTitle.kind(
            pending.isLiquid ? .liquidPayment : .bitcoinPayment,
          )
        : model.detailsTitle(context);
    final pendingAmount = pending?.amountSat;
    final amount =
        model.hero ??
        (pendingAmount == null
            ? null
            : (
                magnitude: pendingAmount,
                currency: 'sats',
                sign: DetailsSign.debit,
                qualifier: null,
              ));
    final askAboutOrder = actions.askAboutOrder;
    final actionList = <TransactionDetailsAction>[
      if (swap != null && swap.requiresAction)
        (
          kind: swap.nextAction == SwapAction.refund
              ? .retryRefund
              : .retryClaim,
          onPressed: state.retryingSwap
              ? null
              : () {
                  if (cubit.retrySwap()) {
                    BullSnackBar.show(
                      context,
                      message: loc.transactionDetailSwapRetryStarted,
                    );
                  }
                },
        ),
      if (model.canAddNote)
        (kind: .addNote, onPressed: () => _addNote(context)),
      if (retryWaiting case final retry?) (kind: .retry, onPressed: retry),
      if (payjoin is PayjoinSenderSession && payjoin.canRetryProposal)
        (
          kind: .retry,
          onPressed: state.isRetryingPayjoinProposal
              ? null
              : cubit.retryPayjoinProposal,
        ),
      if (model.canSpeedUp && walletTx != null)
        (
          kind: .accelerate,
          onPressed: () =>
              actions.accelerateWalletTransaction(context, walletTx),
        ),
      if (onStatus case final showStatus?)
        (kind: .viewStatus, onPressed: showStatus),
      ?widget.payjoinFallback,
      if (order is FiatPaymentOrder &&
          order.payoutMethod == OrderPaymentMethod.sinpe &&
          order.payoutCurrency == 'CRC')
        (
          kind: .viewReceipt,
          onPressed: () => actions.showReceipt(context, order),
        ),
      if (order != null && askAboutOrder != null)
        (
          kind: .askAboutOrder,
          onPressed: () => askAboutOrder(
            context,
            '${loc.transactionDetailLabelOrderNumber}: ${order.orderNumber}',
          ),
        ),
    ];
    final notices = _notice(context);
    return TransactionDetailsViewPage(
      title: title,
      onClose: onClose,
      fromHistory: fromHistory,
      busy: state.retryingSwap || state.isBroadcastingPayjoinOriginalTx,
      loading: loading,
      loadingMessage: waitingMessage,
      errorMessage: pending == null ? failure?.toTranslated(context) : null,
      onRetry: cubit.refresh,
      onRefresh: cubit.refresh,
      hero: amount == null ? null : _heroData(context, amount, order),
      rows: TransactionDetailsRowsBuilder(
        model: model,
        pending: pending,
        actions: actions,
      ).build(context),
      extras: [
        ?notices,
        if (order is BuyOrder && model.payment.canAccelerateBuy)
          actions.accelerateOrder(context, order.orderId),
        if (tx?.orderSwap case final orderSwap? when tx?.isOngoingSwap == true)
          actions.orderSwapUnderReview(orderSwap),
        if (walletTx != null && walletTx.labels.isNotEmpty)
          TransactionDetailsNotes(
            children: [
              for (final label in walletTx.labels)
                if (LabelSystem.isSystemLabel(label.label))
                  BullCopyValue(
                    key: ValueKey(label.id),
                    value: label.label,
                    copiedMessage: loc.copiedToClipboard,
                  )
                else
                  TransactionDetailsNote(
                    key: ValueKey(label.id),
                    note: label.label,
                    onDelete: () => _deleteNote(context, label),
                  ),
            ],
          ),
      ],
      actions: actionList,
    );
  }

  Widget? _notice(BuildContext context) {
    final state = model.state;
    final swap = state.swap;
    final payjoin = state.payjoin;
    final loc = context.loc;
    final isFailedSwap =
        swap?.status == SwapStatus.failed || swap?.status == SwapStatus.expired;
    final payjoinStatus = model.transaction?.displayPayjoinStatus;
    final now = clock.now();
    final receiverOutcome =
        payjoin is PayjoinReceiverSession && payjoinStatus != null
        ? payjoinReceiverOutcome(
            payjoin,
            displayStatus: payjoinStatus,
            now: now,
          )
        : null;
    final swapFailure = state.swapRetryFailure;
    final payjoinFailure = state.payjoinProposalRetryFailure;
    final fallbackFailure = state.payjoinBroadcastFailure;
    TransactionDetailsNoticeText? text(String message) => message.trim().isEmpty
        ? null
        : TransactionDetailsNoticeText.text(message);
    final messages = <TransactionDetailsNoticeText>[
      ?waitingMessage,
      if (model.transaction?.isOngoingSwap == true) ...[
        const TransactionDetailsNoticeText.kind(.swapDoNotUninstall),
        if (model.transaction?.isChainSwap == true)
          const TransactionDetailsNoticeText.kind(.swapOpenWithin24h),
      ],
      if (swap != null && !model.isRefund && !swap.swapCompleted)
        ?swap.detailsNotice(context),
      if (swapFailure != null) ?text(swapFailure.toTranslated(context)),
      if (payjoin is PayjoinSenderSession && payjoin.spendFailure != null)
        ?text(
          payjoinFailure?.toTranslated(context) ?? loc.transactionPayjoinPaused,
        ),
      if (fallbackFailure != null) ?text(fallbackFailure.toTranslated(context)),
      if (payjoin is PayjoinSenderSession &&
          payjoinStatus == PayjoinStatus.aborted)
        const TransactionDetailsNoticeText.kind(.payjoinSentWithout),
      ?switch (receiverOutcome) {
        PayjoinReceiverOutcome.receivedWithoutPayjoin => text(
          loc.receivePayjoinFallbackCompletedSubtext,
        ),
        PayjoinReceiverOutcome.expired => text(
          loc.receivePayjoinExpiredSubtext,
        ),
        PayjoinReceiverOutcome.expiredWithoutPayment => text(
          loc.receivePayjoinExpiredNoPayment,
        ),
        null || PayjoinReceiverOutcome.none => null,
      },
    ];
    final countdownVisible = switch (payjoin) {
      final PayjoinReceiverSession receiver => payjoinReceiverCountdownVisible(
        receiver,
        now: now,
      ),
      final PayjoinSenderSession sender =>
        sender.isOngoing &&
            sender.canManuallyBroadcastOriginal &&
            sender.expiresAt.difference(now) <= const Duration(hours: 1),
      _ => false,
    };
    if (messages.isEmpty && !countdownVisible) return null;
    return TransactionDetailsNotice(
      messages: messages,
      tone:
          isFailedSwap ||
              swapFailure != null ||
              payjoinFailure != null ||
              fallbackFailure != null
          ? BullNoticeTone.error
          : BullNoticeTone.warning,
      action: payjoin != null && countdownVisible
          ? Row(
              children: [
                Flexible(child: Text(loc.transactionPayjoinFallbackCountdown)),
                const Gap(BullSpacing.xs),
                BullCountdown(until: payjoin.expiresAt),
              ],
            )
          : null,
    );
  }

  Future<void> _addNote(BuildContext context) async {
    final cubit = context.read<TransactionDetailsCubit>();
    final note = await TransactionDetailsViewPage.editNote(
      context,
      suggestionsFuture: cubit.fetchDistinctLabels(),
    );
    if (note == null || !context.mounted) return;
    final result = await cubit.saveTransactionLabel(note);
    if (result case Err(:final failure) when context.mounted) {
      BullSnackBar.show(context, message: failure.toTranslated(context));
    }
  }

  Future<void> _deleteNote(BuildContext context, Label label) async {
    final result = await context
        .read<TransactionDetailsCubit>()
        .deleteTransactionNote(label);
    if (result case Err(:final failure) when context.mounted) {
      BullSnackBar.show(context, message: failure.toTranslated(context));
    }
  }

  TransactionDetailsHeroData _heroData(
    BuildContext context,
    DetailsAmount amount,
    Order? order,
  ) {
    final scope = BullAmountScope.maybeOf(context);
    final hidden = detailsAmountsHidden(context);
    final sats = amount.currency == 'sats' ? amount.magnitude.toInt() : null;
    final unit = _unitOverride?.generation == scope?.generation
        ? _unitOverride?.unit ?? scope?.snapshot.unit ?? BitcoinUnit.sats
        : scope?.snapshot.unit ?? BitcoinUnit.sats;
    final status = [
      if (amount.qualifier case final qualifier?)
        qualifier.displayName(context),
      if (order != null &&
          order.orderStatus != OrderStatus.unknown &&
          amount.qualifier != DetailsQualifier.notFundedExpired)
        order.orderStatus.toTranslated(context),
    ].join(' · ');
    final generation = scope?.generation;
    final tone = switch (order?.orderStatus) {
      OrderStatus.completed => BullStatusTone.success,
      OrderStatus.failed || OrderStatus.rejected => BullStatusTone.error,
      OrderStatus.inProgress ||
      OrderStatus.awaitingConfirmation ||
      OrderStatus.expired ||
      OrderStatus.orderExpired => BullStatusTone.warning,
      _ => BullStatusTone.neutral,
    };
    final muted = amount.qualifier == DetailsQualifier.notFundedExpired;
    final qualifier = status.isEmpty ? null : status;
    if (sats != null) {
      return transactionDetailsBitcoinHero(
        context,
        sats: sats,
        unit: unit,
        sign: detailsAmountSign(amount.sign),
        muted: muted,
        fiat: hidden ? null : actions.watchFiatAmount?.call(context, sats),
        status: qualifier,
        statusTone: tone,
        onToggleUnit: generation == null
            ? null
            : () => setState(() {
                _unitOverride = (
                  generation: generation,
                  unit: unit == BitcoinUnit.btc
                      ? BitcoinUnit.sats
                      : BitcoinUnit.btc,
                );
              }),
      );
    }
    return transactionDetailsCurrencyHero(
      context,
      amount: amount.magnitude,
      currency: amount.currency,
      sign: detailsAmountSign(amount.sign),
      muted: muted,
      status: qualifier,
      statusTone: tone,
    );
  }
}
