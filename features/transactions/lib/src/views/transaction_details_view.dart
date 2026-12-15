import 'dart:async';

import 'package:bull_ui/pages.dart';

import '../transaction_ui_actions.dart';
import '../transactions_navigation.dart';

import 'package:bull_payjoin/bull_payjoin.dart' show PayjoinSenderSession;
import 'package:transactions/src/domain/transaction_settlement.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:transactions/payment_status.dart' show directPaymentProgress;
import 'package:transactions/src/presentation/blocs/transaction_status/transaction_status_cubit.dart';
import 'package:transactions/src/presentation/transaction_payment_animation.dart';
import 'package:transactions/src/presentation/transaction_details_model.dart';
import 'package:transactions/src/widgets/transaction_details_body.dart';
import 'package:transactions/src/widgets/settlement_sync_poller.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/widgets/payjoin_sender_recovery.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullActionBarSurface,
        BullActionStack,
        BullPaymentDirection,
        BullPaymentNetwork,
        BullPaymentPhase,
        BullStackAction,
        BullSpacing,
        BullTopBar,
        BullStatusSkeleton;
import 'package:go_router/go_router.dart';

/// The transaction facts and (when available) its animated status scene.
///
/// A transaction with no payment animation shows its details alone. The
/// details open first when the `view=details` query asks for it, when payment
/// animations are turned off, or while an action only the details offer (retry
/// or refund a swap, broadcast a Payjoin original) is pending. A transaction
/// with an animation keeps both views available once settled, the animation
/// then showing its final state.
class TransactionDetailsView extends StatefulWidget {
  final TransactionUiActions actions;
  final SettlementPoll pollSettlement;
  final TransactionPaymentStatusData Function(
    BuildContext context,
    TransactionPaymentAnimation animation,
  )?
  projectStatus;

  const TransactionDetailsView({
    super.key,
    required this.actions,
    required this.pollSettlement,
    this.projectStatus,
  });

  @override
  State<TransactionDetailsView> createState() => _TransactionDetailsViewState();
}

class _TransactionDetailsViewState extends State<TransactionDetailsView> {
  /// Null until the transaction and the preference are known.
  bool? _statusSelected;
  bool _statusHasOpened = false;

  int _broadcastSyncAttempts = 0;
  static const _maxBroadcastSyncAttempts = 3;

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

  void _showStatus(bool show) {
    if (_statusSelected == show) return;
    setState(() => _statusSelected = show);
  }

  @override
  Widget build(BuildContext context) {
    final query = GoRouterState.of(context).uri.queryParameters;
    final returnHome = query['returnHome'] == 'true';
    final returnToExchange = query['returnToExchange'] == 'true';
    final fromHistory = query['fromHistory'] == 'true';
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
    final canPopBack =
        canClose && !returnHome && !returnToExchange && context.canPop();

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
    final failure = detailsState.loadFailure;
    final waiting =
        broadcast != null &&
        detailsState.transaction == null &&
        (failure == null || failure is TransactionNotFoundFailure);
    final expired = _broadcastSyncAttempts >= _maxBroadcastSyncAttempts;
    final waitingMessage = expired
        ? context.loc.transactionBroadcastWaitExpired
        : context.loc.transactionBroadcastWaiting;
    void retryBroadcastSync() => setState(() => _broadcastSyncAttempts = 0);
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
            : TransactionDetailsTab.fromQuery(query) ==
                  TransactionDetailsTab.status);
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
    final requestedView = TransactionDetailsTab.fromQuery(query);
    final recoveryPending = transactionHasPendingRecovery(
      detailsState.transaction,
    );
    if (_statusSelected == null && loaded && animationsEnabled != null) {
      _statusSelected =
          requestedView == TransactionDetailsTab.status &&
          switchable &&
          !recoveryPending;
    }
    // A Status entry can still resolve to Details. Wait without mounting the
    // Details page until the transaction and its animation preference decide.
    final awaitingInitialStatus =
        _statusSelected == null &&
        requestedView == TransactionDetailsTab.status &&
        animationsEnabled != false &&
        !reduced &&
        !recoveryPending &&
        (!loaded || animation != null);
    final showingStatus = switchable && _statusSelected == true;
    if (showingStatus) _statusHasOpened = true;
    final target = statusState.settlementTarget;
    final payjoin = detailsState.payjoin;
    // The recovery of a Payjoin this wallet sends: the paused reason and its
    // retry, and the imminent fallback countdown. The Send page owned them
    // before the handoff; without them a paused proposal could never be
    // retried from the only screen left. Kept in both views: the details open
    // first while an action is pending, the status bottom still states it.
    final payjoinRecoveryBottom =
        payjoin is PayjoinSenderSession && payjoinSenderRecoveryVisible(payjoin)
        ? PayjoinSenderRecovery(
            payjoin: payjoin,
            showReason: false,
            showRetry: false,
          )
        : null;
    final statusActions = [
      if (waiting && expired)
        BullStackAction(label: context.loc.retry, onPressed: retryBroadcastSync)
      else if (payjoin is PayjoinSenderSession && payjoin.canRetryProposal)
        BullStackAction(
          label: context.loc.retry,
          onPressed: detailsState.isRetryingPayjoinProposal
              ? null
              : context.read<TransactionDetailsCubit>().retryPayjoinProposal,
        ),
      BullStackAction(
        label: context.loc.paymentStatusViewDetails,
        onPressed: () => _showStatus(false),
      ),
    ];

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
          child: IndexedStack(
            sizing: StackFit.expand,
            index: showingStatus || awaitingInitialStatus ? 0 : 1,
            children: [
              TickerMode(
                enabled: showingStatus || awaitingInitialStatus,
                child: awaitingInitialStatus
                    ? Scaffold(
                        body: SafeArea(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                height:
                                    (AppBarTheme.of(context).toolbarHeight ??
                                        kToolbarHeight) +
                                    3,
                                child: BullTopBar(
                                  title: context.loc.txDetailsStatusTitle,
                                  onAction: onClose,
                                ),
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: BullSpacing.page,
                                  ),
                                  child: BullStatusSkeleton(
                                    loadingLabel: context.loc.txDetailsLoading,
                                    stepCount: 3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : animation != null && _statusHasOpened
                    ? Column(
                        children: [
                          Expanded(
                            child: MediaQuery.removePadding(
                              context: context,
                              removeBottom: true,
                              child: TransactionPaymentStatus(
                                data:
                                    widget.projectStatus?.call(
                                      context,
                                      animation,
                                    ) ??
                                    TransactionPaymentStatusData(
                                      network: animation.network,
                                      direction: animation.direction,
                                      title: animation.title,
                                      phase: animation.phase,
                                      progress: animation.progress,
                                      status: animation.status,
                                      fallbackChipLabel:
                                          animation.fallbackChipLabel,
                                      explanation: animation.explanation,
                                      amountSat: animation.amountSat,
                                    ),
                                onClose: onClose,
                                bottom: payjoinRecoveryBottom,
                              ),
                            ),
                          ),
                          BullActionBarSurface(
                            onScene: true,
                            child: BullActionStack(
                              primary: statusActions.first,
                              secondary: statusActions.skip(1).toList(),
                            ),
                          ),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
              TickerMode(
                enabled: !showingStatus && !awaitingInitialStatus,
                child: TransactionDetailsBody(
                  model: TransactionDetailsModel(
                    waiting
                        ? detailsState.copyWith(failure: null)
                        : detailsState,
                    settlement: statusState.settlement,
                  ),
                  pending: waiting ? pending : null,
                  actions: actions,
                  fromHistory: fromHistory,
                  onClose: onClose,
                  onStatus: switchable ? () => _showStatus(true) : null,
                  waitingMessage: waiting ? waitingMessage : null,
                  retryWaiting: waiting && expired ? retryBroadcastSync : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
