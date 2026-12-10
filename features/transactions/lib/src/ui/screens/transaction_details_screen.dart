import 'dart:async';

import 'package:exchange/exchange.dart';
import 'package:secrets/secrets.dart' show WalletSigner;

import '../transaction_ui_actions.dart';
import '../transactions_navigation.dart';

import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:bull_payjoin/bull_payjoin.dart' show PayjoinSenderSession;
import 'package:transactions/src/domain/transaction_settlement.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:transactions/payment_status.dart' show directPaymentProgress;
import 'package:transactions/src/presentation/blocs/transaction_status/transaction_status_cubit.dart';
import 'package:transactions/src/presentation/transaction_payment_animation.dart';
import 'package:transactions/src/ui/widgets/settlement_sync_poller.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/domain/transaction_label_policy.dart';
import 'package:transactions/src/presentation/transaction_failure_l10n.dart';
import 'package:transactions/src/ui/widgets/broadcast_payjoin_original_tx_button.dart';
import 'package:transactions/src/ui/widgets/payjoin_sender_recovery.dart';
import 'package:transactions/src/ui/widgets/order_swap_status_description.dart';
import 'package:transactions/src/ui/widgets/retry_swap_button.dart';
import 'package:transactions/src/ui/widgets/swap_progress_indicator.dart';
import 'package:transactions/src/ui/widgets/swap_status_description.dart';
import 'package:swaps/swaps.dart' show SwapStatus;
import 'package:transactions/src/ui/widgets/swap_warning_notice.dart';
import 'package:transactions/src/ui/widgets/transaction_details_amount.dart';
import 'package:transactions/src/ui/widgets/transaction_details_status_label.dart';
import 'package:transactions/src/ui/widgets/transaction_details_table.dart';
import 'package:label_editor/label_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullErrorState,
        BullFadingLinearProgress,
        BullLoader,
        BullPaymentDirection,
        BullPaymentNetwork,
        BullPaymentPhase,
        BullPaymentTransition,
        BullAmount,
        BullPaymentViews,
        BullPaymentViewSwitch,
        BullShimmerLine,
        BullSnackBar,
        BullTopBar,
        BullTransactionDetailsPage,
        Gap;
import 'package:go_router/go_router.dart';

/// The transaction, as a payment status ([BullPaymentTransition]) or as its
/// details, switched by a fixed Status | Details bar at the bottom.
///
/// A transaction with no payment animation shows its details alone. The
/// details open first when the `view=details` query asks for it, when payment
/// animations are turned off, or while an action only the details offer (retry
/// or refund a swap, broadcast a Payjoin original) is pending. A transaction
/// with an animation keeps both views available once settled, the animation
/// then showing its final state.
class TransactionDetailsScreen extends StatefulWidget {
  final TransactionUiActions actions;
  final SettlementPoll pollSettlement;

  const TransactionDetailsScreen({
    super.key,
    required this.actions,
    required this.pollSettlement,
  });

  @override
  State<TransactionDetailsScreen> createState() =>
      _TransactionDetailsScreenState();
}

class _TransactionDetailsScreenState extends State<TransactionDetailsScreen> {
  /// Null until the transaction and the preference are known.
  TransactionDetailsView? _view;

  /// The status view is built once it is first shown, so that a user who keeps
  /// animations off never builds a scene.
  bool _statusBuilt = false;

  int _broadcastSyncAttempts = 0;
  static const _maxBroadcastSyncAttempts = 3;
  static const _progressBarHeight = 3.0;

  /// The send this screen was opened on before its broadcast returned.
  PendingBroadcast? _pending;

  /// The exchange order this screen was opened on before its confirmation.
  PendingOrder? _pendingOrder;

  /// Whether the confirmed [_pendingOrder] started its own load.
  bool _pendingOrderLoaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final extra = GoRouterState.of(context).extra;
    _listenPendingOrder(extra is PendingOrder ? extra : null);
    final pending = extra is PendingBroadcast ? extra : null;
    if (identical(pending, _pending)) return;
    _pending?.txId.removeListener(_onPendingBroadcast);
    _pending?.stage.removeListener(_onPendingStage);
    _pending = pending;
    pending?.txId.addListener(_onPendingBroadcast);
    pending?.stage.addListener(_onPendingStage);
    // The broadcast may have returned, or failed, before this screen built.
    if (pending?.stage.value == PendingBroadcastStage.failed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onPendingStage());
    } else if (pending?.txId.value != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _onPendingBroadcast(),
      );
    }
  }

  void _listenPendingOrder(PendingOrder? pending) {
    if (identical(pending, _pendingOrder)) return;
    _pendingOrder?.order.removeListener(_onPendingOrder);
    _pendingOrder?.stage.removeListener(_onPendingOrderStage);
    _pendingOrder?.payinTxId.removeListener(_onPendingPayin);
    _pendingOrder = pending;
    pending?.order.addListener(_onPendingOrder);
    pending?.stage.addListener(_onPendingOrderStage);
    pending?.payinTxId.addListener(_onPendingPayin);
    // The confirmation may have settled before this screen built.
    if (pending != null &&
        pending.stage.value != PendingOrderStage.confirming) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _onPendingOrder();
        _onPendingOrderStage();
      });
    }
  }

  @override
  void dispose() {
    _pending?.txId.removeListener(_onPendingBroadcast);
    _pending?.stage.removeListener(_onPendingStage);
    _pendingOrder?.order.removeListener(_onPendingOrder);
    _pendingOrder?.stage.removeListener(_onPendingOrderStage);
    _pendingOrder?.payinTxId.removeListener(_onPendingPayin);
    super.dispose();
  }

  /// The flow read the order again: confirmed, or its payout progressing.
  void _onPendingOrder() {
    final pending = _pendingOrder;
    if (!mounted || pending == null) return;
    context.read<TransactionDetailsCubit>().showOrder(pending.order.value);
  }

  /// The sent payin moves the status even when the order is unchanged.
  void _onPendingPayin() {
    if (mounted) setState(() {});
  }

  /// Once confirmed the order loads as any other, for what the flow does not
  /// carry and for pull-to-refresh; a confirmation that did not apply closes
  /// these details, back to the flow and its error.
  void _onPendingOrderStage() {
    final pending = _pendingOrder;
    if (!mounted || pending == null) return;
    switch (pending.stage.value) {
      case PendingOrderStage.confirming:
        break;
      case PendingOrderStage.confirmed:
        // Close comes back once the order or its payin went out.
        setState(() {});
        if (_pendingOrderLoaded) return;
        _pendingOrderLoaded = true;
        unawaited(
          context.read<TransactionDetailsCubit>().initByOrderId(
            pending.order.value.orderId,
          ),
        );
      case PendingOrderStage.failed:
        if (context.canPop()) context.pop();
    }
  }

  /// Leaving is safe once the request went out; a failed send closes these
  /// details, back to the sender and its error.
  void _onPendingStage() {
    if (!mounted) return;
    if (_pending?.stage.value == PendingBroadcastStage.failed) {
      if (context.canPop()) context.pop();
      return;
    }
    setState(() {});
  }

  /// The broadcast returned its transaction: load it, then wait for the
  /// wallet to see it as for any proven broadcast.
  void _onPendingBroadcast() {
    final pending = _pending;
    final txId = pending?.txId.value;
    if (!mounted || pending == null || txId == null) return;
    // Rebuild at broadcasted, and start looking for the transaction.
    setState(() {});
    unawaited(
      context.read<TransactionDetailsCubit>().initByWalletTxId(
        txId,
        walletId: pending.walletId,
      ),
    );
  }

  Future<void> _syncBroadcast(
    String walletId, {
    required bool Function() isActive,
  }) async {
    var passActive = true;
    try {
      await widget
          .pollSettlement(walletId, isActive: () => passActive && isActive())
          .timeout(const Duration(seconds: 30));
    } on Exception {
      // The poll implementation reports its own failures.
    } finally {
      passActive = false;
    }
    if (!mounted || !isActive()) return;
    final cubit = context.read<TransactionDetailsCubit>();
    if (cubit.state.transaction == null) {
      try {
        await cubit.refresh().timeout(const Duration(seconds: 30));
      } on Exception {
        // Count failed or timed-out reads too; a later lookup supersedes them.
      }
    }
    if (!mounted || !isActive() || cubit.state.transaction != null) return;
    setState(() => _broadcastSyncAttempts++);
  }

  @override
  void initState() {
    super.initState();
    // The details cubit may already hold a transaction when the screen opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = settlementTargetOf(
        context.read<TransactionDetailsCubit>().state.transaction,
      );
      if (target != null) {
        context.read<TransactionStatusCubit>().observeSettlement(target);
      }
    });
  }

  void _show(TransactionDetailsView view) {
    if (_view == view) return;
    setState(() => _view = view);
  }

  @override
  Widget build(BuildContext context) {
    final query = GoRouterState.of(context).uri.queryParameters;
    final returnHome = query['returnHome'] == 'true';
    final returnToExchange = query['returnToExchange'] == 'true';
    final actions = widget.actions;

    // Leaving while the phone still signs would abandon the payment unseen,
    // and leaving an order still confirming or paying in drops its flow: no
    // Close until the request went out, which then reaches its end anyway.
    final canClose =
        _pending?.stage.value != PendingBroadcastStage.signing &&
        _pendingOrder?.stage.value != PendingOrderStage.confirming;

    void closeScreen() {
      if (!canClose) return;
      if (returnToExchange) {
        actions.openExchange(context);
      } else if (returnHome) {
        actions.openWalletHome(context);
      } else if (context.canPop()) {
        context.pop();
      } else {
        actions.openWalletHome(context);
      }
    }

    // No Close is offered while leaving is refused.
    final onClose = canClose ? closeScreen : null;

    // Back always leaves the way closeScreen does when the flow asked for a
    // destination: popping would reveal the send or swap screen the payment
    // just finished on, which this screen replaced. Otherwise a flow that
    // `go`es here leaves this screen alone on the stack, so back had nothing
    // to pop and closed the app; veto the pop in that case too and let
    // closeScreen navigate. A route below still pops.
    final canPopBack = !returnHome && !returnToExchange && context.canPop();

    final detailsState = context.watch<TransactionDetailsCubit>().state;
    final statusState = context.watch<TransactionStatusCubit>().state;
    final route = GoRouterState.of(context);
    final extra = route.extra;
    final pending = _pending;
    // A pending broadcast waits like a proven one, at signing until the
    // broadcast returns its transaction.
    final notBroadcastYet = pending != null && pending.txId.value == null;
    final ({String txId, String walletId, bool isLiquid})? broadcast =
        extra is ({String txId, String walletId, bool isLiquid}) &&
            route.name == TransactionsRoute.transactionDetails.name &&
            route.pathParameters['txId'] == extra.txId &&
            route.uri.queryParameters['walletId'] == extra.walletId
        ? extra
        : pending == null
        ? null
        : (
            txId: pending.txId.value ?? '',
            walletId: pending.walletId,
            isLiquid: pending.isLiquid,
          );
    // An order opened with what its flow knows only waits for the animation
    // preference, a frame or two: no loader for that.
    final knownOrder =
        (extra is Order || extra is PendingOrder) &&
        route.name == TransactionsRoute.orderTransactionDetails.name;
    final failure = detailsState.loadFailure;
    final waiting =
        broadcast != null &&
        detailsState.transaction == null &&
        (failure == null || failure is TransactionNotFoundFailure);
    final expired = _broadcastSyncAttempts >= _maxBroadcastSyncAttempts;
    final waitingMessage = expired
        ? context.loc.transactionBroadcastWaitExpired
        : context.loc.transactionBroadcastWaiting;
    final retry = expired
        ? BullButton.secondary(
            label: context.loc.retry,
            onPressed: () => setState(() => _broadcastSyncAttempts = 0),
          )
        : null;
    final animation =
        transactionPaymentAnimation(
          detailsState,
          context.loc,
          settlement: statusState.settlement,
          payinSent: _pendingOrder?.payinTxId.value != null,
          payjoinRequested: _pendingOrder?.payjoinRequested ?? false,
        ) ??
        (waiting
            ? TransactionPaymentAnimation(
                network: broadcast.isLiquid
                    ? BullPaymentNetwork.liquid
                    : BullPaymentNetwork.bitcoin,
                direction: BullPaymentDirection.outgoing,
                phase: BullPaymentPhase.sending,
                // Each step in its own words: waiting until the broadcast
                // returns, then in the mempool until the wallet loads it.
                status: notBroadcastYet
                    ? context.loc.transactionBroadcastWaiting
                    : expired
                    ? context.loc.transactionBroadcastWaitExpired
                    : context.loc.paymentStatusPendingMempool,
                progress: directPaymentProgress(
                  steps: [
                    context.loc.paymentStatusSigning,
                    context.loc.paymentStatusBroadcasted,
                    context.loc.paymentStatusConfirmed,
                  ],
                  broadcast: !notBroadcastYet,
                  failed: false,
                ),
              )
            : null);

    final animationsEnabled =
        statusState.animationsEnabled ??
        (broadcast == null
            ? null
            : TransactionDetailsView.fromQuery(query) ==
                  TransactionDetailsView.status);
    final loaded =
        waiting ||
        detailsState.transaction != null ||
        detailsState.hasLoadError;
    // Every transaction carrying a payment animation offers both views, in
    // progress or already settled; the animation then shows its final state.
    // Reduced motion keeps the details alone, as the receive flows do.
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context);
    final switchable =
        animation != null && animationsEnabled == true && !reduced;
    final requestedView = TransactionDetailsView.fromQuery(query);
    final recoveryPending = transactionHasPendingRecovery(
      detailsState.transaction,
    );
    if (_view == null && loaded && animationsEnabled != null) {
      _view =
          requestedView == TransactionDetailsView.status &&
              switchable &&
              !recoveryPending
          ? TransactionDetailsView.status
          : TransactionDetailsView.details;
    }
    // A Status entry can still resolve to Details. Wait without mounting the
    // Details page until the transaction and its animation preference decide.
    final awaitingInitialStatus =
        _view == null &&
        requestedView == TransactionDetailsView.status &&
        animationsEnabled != false &&
        !reduced &&
        !recoveryPending &&
        (!loaded || animation != null);
    final view = switchable
        ? (_view ?? TransactionDetailsView.details)
        : TransactionDetailsView.details;
    if (view == TransactionDetailsView.status) _statusBuilt = true;
    final switcher = !switchable
        ? null
        : BullPaymentViewSwitch(
            showingStatus: view == TransactionDetailsView.status,
            statusLabel: context.loc.paymentStatusViewStatus,
            detailsLabel: context.loc.paymentStatusViewDetails,
            semanticsLabel: context.loc.paymentStatusViewsLabel,
            onStatus: () => _show(TransactionDetailsView.status),
            onDetails: () => _show(TransactionDetailsView.details),
          );
    final target = statusState.settlementTarget;
    final payjoin = detailsState.payjoin;
    // The recovery of a Payjoin this wallet sends: the paused reason and its
    // retry, and the imminent fallback countdown. The Send page owned them
    // before the handoff; without them a paused proposal could never be
    // retried from the only screen left. Kept in both views: the details open
    // first while an action is pending, the status bottom still states it.
    final payjoinRecovery =
        payjoin is PayjoinSenderSession && payjoinSenderRecoveryVisible(payjoin)
        ? PayjoinSenderRecovery(payjoin: payjoin)
        : null;
    final payjoinRecoveryBottom =
        payjoin is PayjoinSenderSession && payjoinSenderRecoveryVisible(payjoin)
        ? PayjoinSenderRecovery(payjoin: payjoin, showReason: false)
        : null;

    return BlocListener<TransactionDetailsCubit, TransactionDetailsState>(
      listenWhen: (previous, current) =>
          previous.transaction != current.transaction,
      listener: (context, state) => context
          .read<TransactionStatusCubit>()
          .observeSettlement(settlementTargetOf(state.transaction)),
      // The single route-level back handler for both views.
      child: SettlementSyncPoller(
        walletId: waiting ? broadcast.walletId : target?.walletId,
        // Settlement is observed while either view is shown: the details
        // display it too, and a user may stay there until it confirms.
        // Nothing to look for until the broadcast names the transaction.
        active: waiting
            ? !expired && !notBroadcastYet
            : statusState.settlementPending,
        isLiquid: waiting ? broadcast.isLiquid : (target?.isLiquid ?? false),
        poll: waiting ? _syncBroadcast : widget.pollSettlement,
        child: PopScope(
          canPop: canPopBack,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) closeScreen();
          },
          child: BullPaymentViews(
            showingStatus: view == TransactionDetailsView.status,
            switcher: switcher,
            views: IndexedStack(
              sizing: StackFit.expand,
              index: view == TransactionDetailsView.status ? 0 : 1,
              children: [
                // A hidden view must not tick: its scene stops animating.
                TickerMode(
                  enabled: view == TransactionDetailsView.status,
                  child: animation == null || !_statusBuilt
                      ? const SizedBox.shrink()
                      : BullPaymentTransition(
                          network: animation.network,
                          direction: animation.direction,
                          title: animation.title,
                          headerBuilder: (context, title) => PreferredSize(
                            preferredSize: Size.fromHeight(
                              (AppBarTheme.of(context).toolbarHeight ??
                                      kToolbarHeight) +
                                  _progressBarHeight,
                            ),
                            child: BullTopBar(
                              title: title,
                              onAction: onClose,
                              fullSizeAction: true,
                            ),
                          ),
                          phase: animation.phase,
                          progress: animation.progress,
                          status: animation.status,
                          statusTag: animation.status,
                          fallbackChipLabel: animation.fallbackChipLabel,
                          explanation: animation.explanation,
                          amount: switch ((
                            animation.amountSat,
                            animation.progress.refund,
                          )) {
                            (final sats?, null) => BullAmount.signedSats(
                              sats,
                              interactive: false,
                            ),
                            _ => null,
                          },
                          bottom: waiting ? retry : payjoinRecoveryBottom,
                          onDone: () {},
                        ),
                ),
                TickerMode(
                  enabled: view == TransactionDetailsView.details,
                  // A send announced before its broadcast shows the normal
                  // details from what its review proved, without an id yet.
                  child: awaitingInitialStatus
                      ? Scaffold(
                          appBar: AppBar(
                            forceMaterialTransparency: true,
                            automaticallyImplyLeading: false,
                            flexibleSpace: BullTopBar(
                              title: context.loc.transactionDetailTitle,
                              onAction: onClose,
                              fullSizeAction: true,
                            ),
                            bottom: const PreferredSize(
                              preferredSize: Size.fromHeight(
                                _progressBarHeight,
                              ),
                              child: SizedBox.shrink(),
                            ),
                          ),
                          body: knownOrder
                              ? null
                              : const Center(child: BullLoader.large()),
                        )
                      : waiting && pending != null
                      ? _details(
                          context,
                          closeScreen: onClose,
                          canPopBack: canPopBack,
                          pending: pending,
                          pendingRetry: retry,
                        )
                      : waiting
                      ? Scaffold(
                          appBar: AppBar(
                            forceMaterialTransparency: true,
                            automaticallyImplyLeading: false,
                            flexibleSpace: BullTopBar(
                              title: context.loc.transactionDetailTitle,
                              onAction: onClose,
                              fullSizeAction: true,
                            ),
                            bottom: PreferredSize(
                              preferredSize: const Size.fromHeight(
                                _progressBarHeight,
                              ),
                              child: BullFadingLinearProgress(
                                trigger: !expired,
                                backgroundColor: context.bull.onPrimary,
                                foregroundColor: context.bull.primary,
                              ),
                            ),
                          ),
                          body: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  waitingMessage,
                                  textAlign: TextAlign.center,
                                ),
                                if (retry != null) ...[const Gap(16), retry],
                              ],
                            ),
                          ),
                        )
                      : _details(
                          context,
                          closeScreen: onClose,
                          canPopBack: canPopBack,
                          payjoinRecovery: payjoinRecovery,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _details(
    BuildContext context, {
    required VoidCallback? closeScreen,
    required bool canPopBack,
    Widget? payjoinRecovery,
    PendingBroadcast? pending,
    Widget? pendingRetry,
  }) {
    final actions = widget.actions;
    final isLoading = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.isLoading,
    );
    final hasLoadError = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.hasLoadError,
    );
    final tx = context.select(
      (TransactionDetailsCubit bloc) => bloc.state.transaction,
    );
    final wallet = context.select(
      (TransactionDetailsCubit bloc) => bloc.state.wallet,
    );
    final isBroadcastingPayjoinOriginalTx = context.select(
      (TransactionDetailsCubit bloc) =>
          bloc.state.isBroadcastingPayjoinOriginalTx,
    );
    final retryingSwap = context.select(
      (TransactionDetailsCubit bloc) => bloc.state.retryingSwap,
    );

    final isOutgoing = tx?.isOutgoing;
    final isIncoming = tx?.isIncoming;
    final isOngoingSwap = tx?.isOngoingSwap;
    final order = tx?.order;
    final walletTransaction = tx?.walletTransaction;
    final payjoin = tx?.payjoin;
    final swap = tx?.swap;
    final orderSwap = tx?.orderSwap;
    final isChainSwap = tx?.isChainSwap ?? false;

    return BullTransactionDetailsPage(
      title: isOngoingSwap == true
          ? (isChainSwap
                ? context.loc.transactionDetailTransferProgress
                : context.loc.transactionDetailSwapProgress)
          : context.loc.transactionDetailTitle,
      // A pending send already has its reviewed facts to show.
      isLoading: isLoading && pending == null,
      isIncoming: isIncoming ?? false,
      isSwap: isChainSwap,
      canPopBack: canPopBack,
      handlesBack: false,
      onClose: closeScreen,
      fullSizeClose: true,
      onRefresh: () => context.read<TransactionDetailsCubit>().refresh(),
      // A send just broadcast is not found until the wallet syncs it: that is
      // the wait its status shows, not a load error.
      errorContent: hasLoadError && pending == null
          ? const _LoadErrorContent()
          : null,
      appBarBottom: PreferredSize(
        preferredSize: const Size.fromHeight(_progressBarHeight),
        child: BullFadingLinearProgress(
          trigger: isBroadcastingPayjoinOriginalTx || retryingSwap,
          backgroundColor: context.bull.onPrimary,
          foregroundColor: context.bull.primary,
        ),
      ),
      header: [
        if (isOngoingSwap == true &&
            swap != null &&
            swap.status != SwapStatus.completed &&
            swap.status != SwapStatus.refunded) ...[
          SwapWarningNotice(isChainSwap: swap.isChainSwap),
          const Gap(24),
        ] else if (isOngoingSwap == true && orderSwap != null) ...[
          SwapWarningNotice(isChainSwap: isChainSwap),
          const Gap(24),
        ],
      ],
      status: const TransactionDetailsStatusLabel(),
      afterStatus: [
        if (isOngoingSwap == true && swap != null) ...[
          const Gap(8),
          SwapProgressIndicator(swap: swap),
        ],
      ],
      amount: TransactionDetailsAmount(pending: pending),
      beforeDetails: [
        // Placed before the details rows so the paused reason and its retry
        // are the first thing read, not a row buried under amounts.
        if (payjoinRecovery != null) ...[payjoinRecovery, const Gap(16)],
        // The wallet did not see a pending send in time: say so and retry.
        if (pendingRetry != null) ...[
          Text(
            context.loc.transactionBroadcastWaitExpired,
            textAlign: TextAlign.center,
          ),
          const Gap(16),
          pendingRetry,
          const Gap(16),
        ],
        if (isOngoingSwap == true && swap != null) ...[
          SwapStatusDescription(swap: swap),
          if (swap.requiresAction) ...[
            const Gap(16),
            RetrySwapButton(swap: swap),
          ],
          const Gap(16),
        ],
        if (isOngoingSwap == true && orderSwap != null) ...[
          OrderSwapStatusDescription(
            orderSwap: orderSwap,
            orderSwapUnderReview: actions.orderSwapUnderReview,
          ),
          const Gap(16),
        ],
        if (order is BuyOrder &&
            order.bitcoinAddress != null &&
            order.sentAt == null) ...[
          actions.accelerateOrder(context, order.orderId),
          const Gap(16),
        ],
      ],
      details: TransactionDetailsTable(actions: actions, pending: pending),
      afterDetails: [
        if (order is FiatPaymentOrder &&
            order.payoutMethod == OrderPaymentMethod.sinpe &&
            order.payoutCurrency == 'CRC') ...[
          const Gap(16),
          BullButton.secondary(
            label: context.loc.payViewReceipt,
            onPressed: () {
              actions.showReceipt(context, order);
            },
          ),
        ],
      ],
      footer: [
        if (payjoin != null) BroadcastPayjoinOriginalTxButton(payjoin: payjoin),
        // A note belongs to a transaction: none until the wallet has it.
        if (pending != null)
          const SizedBox.shrink()
        else if (isLoading)
          const BullShimmerLine(height: 40)
        else
          BullButton.secondary(
            label: context.loc.transactionDetailAddNote,
            onPressed:
                (walletTransaction == null ||
                    !TransactionLabelPolicy.canAdd(
                      walletTransaction.labels.length,
                    ))
                ? null
                : () async {
                    final cubit = context.read<TransactionDetailsCubit>();
                    final saved = await LabelEditor.label(
                      context,
                      title: context.loc.transactionNoteAddTitle,
                      suggestionsFuture: cubit.fetchDistinctLabels(),
                      hint: context.loc.transactionNoteHint,
                    );
                    if (saved == null || !context.mounted) return;
                    final result = await cubit.saveTransactionLabel(saved);
                    if (result case Err(:final failure)) {
                      if (context.mounted) {
                        BullSnackBar.show(
                          context,
                          message: failure.toTranslated(context),
                        );
                      }
                    }
                  },
          ),
        const Gap(16),
        if (isOutgoing == true &&
            walletTransaction != null &&
            !walletTransaction.isConfirmed &&
            walletTransaction.isRbf &&
            walletTransaction.isBitcoin &&
            wallet?.signer == WalletSigner.local &&
            tx?.txId != null &&
            tx?.isSwap != true)
          BullButton.secondary(
            label: context.loc.transactionDetailAccelerate,
            onPressed: () {
              actions.accelerateWalletTransaction(context, walletTransaction);
            },
          ),
      ],
    );
  }
}

class _LoadErrorContent extends StatelessWidget {
  const _LoadErrorContent();

  @override
  Widget build(BuildContext context) {
    final failure = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.loadFailure,
    );

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: BullErrorState(
          message:
              failure?.toTranslated(context) ??
              context.loc.transactionDetailLoadError,
          retryLabel: context.loc.retry,
          onRetry: () => context.read<TransactionDetailsCubit>().refresh(),
        ),
      ),
    );
  }
}
