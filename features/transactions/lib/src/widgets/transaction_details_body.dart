import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart';

import '../domain/payjoin_receiver_outcome.dart';
import '../presentation/blocs/transaction_details/transaction_details_cubit.dart';
import '../presentation/order_l10n.dart';
import '../presentation/swap_l10n_x.dart';
import '../presentation/transaction_details_l10n.dart';
import '../presentation/transaction_details_model.dart';
import '../presentation/transaction_failure_l10n.dart';
import '../presentation/transactions_localizations_x.dart';
import '../transaction_ui_actions.dart';
import '../transactions_navigation.dart';
import 'broadcast_payjoin_original_tx_button.dart';
import 'transaction_details_rows.dart';

/// One scroll surface for the transaction facts and one pinned action stack.
class TransactionDetailsBody extends StatelessWidget {
  final TransactionDetailsModel model;
  final PendingBroadcast? pending;
  final TransactionUiActions actions;
  final VoidCallback? onClose;
  final bool fromHistory;
  final VoidCallback? onStatus;
  final String? waitingMessage;
  final VoidCallback? retryWaiting;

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
  });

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
    final shareValue =
        model.refundTransaction?.txId ??
        (walletTx?.txId ??
            tx?.swap?.txId ??
            tx?.order?.orderId ??
            tx?.orderSwap?.orderId ??
            tx?.orderSwap?.localId);
    final share = actions.shareIdentifier;
    final title = pending != null
        ? pending.isLiquid
              ? loc.txDetailsLiquidPayment
              : loc.txDetailsBitcoinPayment
        : model.titleText(context);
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
    final actionList = [
      if (retryWaiting case final retry?)
        BullStackAction(label: loc.retry, onPressed: retry),
      if (swap != null && swap.requiresAction)
        BullStackAction(
          label: swap.nextAction == SwapAction.refund
              ? loc.txDetailsRetryRefund
              : loc.txDetailsRetryClaim,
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
      if (payjoin is PayjoinSenderSession && payjoin.canRetryProposal)
        BullStackAction(
          label: loc.retry,
          onPressed: state.isRetryingPayjoinProposal
              ? null
              : cubit.retryPayjoinProposal,
        ),
      if (model.canSpeedUp && walletTx != null)
        BullStackAction(
          label: loc.transactionDetailAccelerate,
          onPressed: () =>
              actions.accelerateWalletTransaction(context, walletTx),
        ),
      if (model.canAddNote)
        BullStackAction(
          label: loc.transactionDetailAddNote,
          onPressed: () => _addNote(context),
        ),
      if (onStatus case final showStatus?)
        BullStackAction(
          label: loc.paymentStatusViewStatus,
          onPressed: showStatus,
        ),
      if (order is FiatPaymentOrder &&
          order.payoutMethod == OrderPaymentMethod.sinpe &&
          order.payoutCurrency == 'CRC')
        BullStackAction(
          label: loc.payViewReceipt,
          onPressed: () => actions.showReceipt(context, order),
        ),
      if (order != null && askAboutOrder != null)
        BullStackAction(
          label: loc.txDetailsAskAboutOrder,
          onPressed: () => askAboutOrder(
            context,
            '${loc.transactionDetailLabelOrderNumber}: ${order.orderNumber}',
          ),
        ),
    ];
    final notices = _notice(context);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        forceMaterialTransparency: true,
        flexibleSpace: TransactionDetailsTopBar(
          title: title,
          onClose: onClose,
          fromHistory: fromHistory,
          onShare: share == null || shareValue == null || shareValue.isEmpty
              ? null
              : () => share(context, shareValue),
        ),
        bottom: state.retryingSwap || state.isBroadcastingPayjoinOriginalTx
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: SafeArea(
        bottom: actionList.isEmpty,
        child: switch ((loading, failure)) {
          (true, _) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
            child: BullDetailsSkeleton(
              loadingLabel: waitingMessage ?? loc.txDetailsLoading,
            ),
          ),
          (_, final error?) when pending == null => Padding(
            padding: const EdgeInsets.all(BullSpacing.lg),
            child: Center(
              child: BullErrorState(
                message: error.toTranslated(context),
                retryLabel: loc.retry,
                onRetry: cubit.refresh,
              ),
            ),
          ),
          _ => BullRefreshIndicator(
            onRefresh: cubit.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                BullSpacing.md,
                BullSpacing.page,
                BullSpacing.lg,
              ),
              children: [
                if (amount != null) ...[
                  _DetailsHero(
                    amount: amount,
                    order: order,
                    watchFiat: actions.watchFiatAmount,
                  ),
                  const Gap(BullSpacing.lg),
                ],
                TransactionDetailsRowsView(
                  model: model,
                  pending: pending,
                  actions: actions,
                ),
                if (notices != null) ...[const Gap(BullSpacing.md), notices],
                if (payjoin != null)
                  BroadcastPayjoinOriginalTxButton(payjoin: payjoin),
                if (order is BuyOrder &&
                    order.bitcoinAddress != null &&
                    order.sentAt == null)
                  actions.accelerateOrder(context, order.orderId),
                if (tx?.orderSwap case final orderSwap?
                    when tx?.isOngoingSwap == true)
                  actions.orderSwapUnderReview(orderSwap),
                if (walletTx != null && walletTx.labels.isNotEmpty) ...[
                  const Gap(BullSpacing.md),
                  for (final label in walletTx.labels)
                    if (LabelSystem.isSystemLabel(label.label))
                      BullCopyValue(
                        key: ValueKey(label.id),
                        value: label.label,
                        copiedMessage: loc.copiedToClipboard,
                      )
                    else
                      BullNoteRow(
                        key: ValueKey(label.id),
                        note: label.label,
                        label: loc.transactionNoteHint,
                        deleteLabel: MaterialLocalizations.of(context)
                            .deleteButtonTooltip,
                        onDelete: () => _deleteNote(context, label),
                        copiedMessage: loc.copiedToClipboard,
                        copyLabel: loc.txDetailsCopy,
                      ),
                ],
              ],
            ),
          ),
        },
      ),
      bottomNavigationBar: actionList.isEmpty
          ? null
          : BullActionBarSurface(
              onScene: false,
              child: BullActionStack(
                primary: actionList.first,
                secondary: actionList.skip(1).toList(),
              ),
            ),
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
    final messages = [
      ?waitingMessage,
      if (model.transaction?.isOngoingSwap == true) ...[
        loc.transactionSwapDoNotUninstall,
        if (model.transaction?.isChainSwap == true)
          loc.transactionSwapOpenWithin24h,
      ],
      if (swap != null && !model.isRefund && !swap.swapCompleted)
        swap.getDisplayMessage(context),
      if (swapFailure != null) swapFailure.toTranslated(context),
      if (payjoin is PayjoinSenderSession && payjoin.spendFailure != null)
        payjoinFailure?.toTranslated(context) ?? loc.transactionPayjoinPaused,
      if (payjoin is PayjoinSenderSession &&
          payjoinStatus == PayjoinStatus.aborted)
        loc.transactionPayjoinSentWithout,
      switch (receiverOutcome) {
        PayjoinReceiverOutcome.receivedWithoutPayjoin =>
          loc.receivePayjoinFallbackCompletedSubtext,
        PayjoinReceiverOutcome.expired => loc.receivePayjoinExpiredSubtext,
        PayjoinReceiverOutcome.expiredWithoutPayment =>
          loc.receivePayjoinExpiredNoPayment,
        null || PayjoinReceiverOutcome.none => '',
      },
    ].where((message) => message.trim().isNotEmpty).toSet();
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
    return BullNotice(
      body: messages.join('\n\n'),
      tinted: true,
      tone: isFailedSwap || swapFailure != null || payjoinFailure != null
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
    final loc = context.loc;
    final note = await BullBottomSheet.show<String>(
      context: context,
      avoidKeyboard: true,
      child: Builder(
        builder: (sheetContext) => BullNoteSheet(
          title: loc.transactionNoteAddTitle,
          inputLabel: loc.transactionNoteHint,
          saveLabel: loc.txDetailsSave,
          onSave: (note) => Navigator.of(sheetContext).pop(note),
        ),
      ),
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
}

class TransactionDetailsTopBar extends StatelessWidget {
  final String title;
  final bool fromHistory;
  final VoidCallback? onClose;
  final VoidCallback? onShare;

  const TransactionDetailsTopBar({
    super.key,
    required this.title,
    required this.fromHistory,
    this.onClose,
    this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    final close = onClose;
    return Stack(
      fit: StackFit.expand,
      children: [
        BullTopBar(
          title: title,
          onBack: fromHistory ? null : close,
          trailing: onShare != null || (fromHistory && close != null)
              ? SizedBox.square(
                  dimension: BullSizes.touchTarget,
                  child: onShare == null
                      ? null
                      : IconButton(
                          tooltip: context.loc.txDetailsShare,
                          onPressed: onShare,
                          color: context.bull.text,
                          icon: const Icon(Icons.ios_share),
                        ),
                )
              : null,
        ),
        if (fromHistory && close != null)
          PositionedDirectional(
            start: 8,
            bottom: 8,
            child: SizedBox.square(
              dimension: BullSizes.touchTarget,
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: close,
                color: context.bull.text,
                icon: const BullGlyph(BullGlyphShape.close),
              ),
            ),
          ),
      ],
    );
  }
}

class _DetailsHero extends StatefulWidget {
  final DetailsAmount amount;
  final Order? order;
  final String? Function(BuildContext, int)? watchFiat;

  const _DetailsHero({required this.amount, this.order, this.watchFiat});

  @override
  State<_DetailsHero> createState() => _DetailsHeroState();
}

class _DetailsHeroState extends State<_DetailsHero> {
  ({int generation, BitcoinUnit unit})? _override;

  @override
  Widget build(BuildContext context) {
    final amount = widget.amount;
    final order = widget.order;
    final scope = BullAmountScope.maybeOf(context);
    final hidden = detailsAmountsHidden(context);
    final sats = amount.currency == 'sats' ? amount.magnitude.toInt() : null;
    final unit = _override?.generation == scope?.generation
        ? _override?.unit ?? scope?.snapshot.unit ?? BitcoinUnit.sats
        : scope?.snapshot.unit ?? BitcoinUnit.sats;
    final magnitude = hidden
        ? BullUiLocalizations.of(context).amountHidden
        : sats == null
        ? detailsFiatAmount(context, amount.magnitude, amount.currency)
        : detailsSatsMagnitude(context, sats, unit: unit);
    final status = [
      if (amount.qualifier case final qualifier?)
        qualifier.displayName(context),
      if (order != null &&
          order.orderStatus != OrderStatus.unknown &&
          amount.qualifier != DetailsQualifier.notFundedExpired)
        order.orderStatus.toTranslated(context),
    ].join(' · ');
    final generation = scope?.generation;
    return BullAmountHero(
      amount: magnitude,
      unit: sats == null
          ? (hidden ? amount.currency : null)
          : unit.code.toUpperCase(),
      sign: hidden ? BullAmountSign.none : detailsAmountSign(amount.sign),
      muted: amount.qualifier == DetailsQualifier.notFundedExpired,
      fiat: hidden || sats == null
          ? null
          : widget.watchFiat?.call(context, sats),
      status: status.isEmpty ? null : status,
      statusTone: switch (order?.orderStatus) {
        OrderStatus.completed => BullStatusTone.success,
        OrderStatus.failed || OrderStatus.rejected => BullStatusTone.error,
        OrderStatus.inProgress ||
        OrderStatus.awaitingConfirmation ||
        OrderStatus.expired ||
        OrderStatus.orderExpired => BullStatusTone.warning,
        _ => BullStatusTone.neutral,
      },
      unitTooltip: sats == null
          ? null
          : (unit == BitcoinUnit.btc
                ? BitcoinUnit.sats.code
                : BitcoinUnit.btc.code),
      onUnitTap: sats == null || generation == null
          ? null
          : () => setState(() {
              _override = (
                generation: generation,
                unit: unit == BitcoinUnit.btc
                    ? BitcoinUnit.sats
                    : BitcoinUnit.btc,
              );
            }),
    );
  }
}
