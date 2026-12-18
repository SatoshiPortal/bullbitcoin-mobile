import 'dart:async';

import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transactions/src/presentation/blocs/export/export_transactions_cubit.dart';
import 'package:transactions/src/presentation/blocs/transactions_cubit.dart';
import 'package:transactions/src/presentation/transaction_failure_l10n.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:transactions/src/views/export_transactions_view.dart';
import 'package:transactions/src/widgets/exchange_orders_notice.dart';
import 'package:transactions/src/widgets/ongoing_swaps.dart';
import 'package:transactions/src/widgets/transaction_history_entry.dart';

class TransactionsView extends StatefulWidget {
  final Future<void> Function(BuildContext) refreshWallets;
  final void Function(BuildContext) openReceive;
  final void Function(BuildContext) openBuy;
  final ExportTransactionsCubit Function()? createExportCubit;
  final bool openExportOnMount;
  final bool loadOnReady;

  const TransactionsView({
    super.key,
    required this.refreshWallets,
    required this.openReceive,
    required this.openBuy,
    this.createExportCubit,
    this.openExportOnMount = false,
    this.loadOnReady = false,
  });

  @override
  State<TransactionsView> createState() => _TransactionsViewState();
}

class _TransactionsViewState extends State<TransactionsView> {
  Future<void> _showFilters(
    BuildContext context,
    TransactionsCubit cubit,
  ) async {
    final loc = context.loc;
    final state = cubit.state;
    String label(TransactionsFilter filter) => switch (filter) {
      .all => loc.transactionFilterAll,
      .send => loc.transactionFilterSend,
      .receive => loc.transactionFilterReceive,
      .swap => loc.transactionFilterTransfer,
      .payjoin => loc.transactionFilterPayjoin,
      .sell => loc.transactionFilterSell,
      .buy => loc.transactionFilterBuy,
      .withdraw => loc.transactionFilterWithdraw,
      .pay => loc.transactionFilterPay,
      .funding => loc.transactionFilterFunding,
      .reward => loc.transactionFilterReward,
      .refund => loc.transactionFilterRefund,
    };
    final result = await TransactionHistoryFilterSheet.show<TransactionsFilter>(
      context: context,
      selection: state.filter,
      all: TransactionsFilter.all,
      walletTypes: {
        if (!state.exchangeOnly)
          for (final filter in TransactionsFilter.walletTypes)
            filter: label(filter),
      },
      orderTypes: {
        if (state.exchangeOnly)
          TransactionsFilter.all: loc.transactionFilterAll,
        for (final filter in TransactionsFilter.orderTypes)
          filter: label(filter),
      },
      copy: (
        title: loc.activityFilters,
        walletActivity: loc.activityWallet,
        exchangeOrders: loc.activityOrders,
        reset: loc.activityReset,
        apply: loc.activityApply,
      ),
    );
    if (result != null && context.mounted) cubit.setFilter(result);
  }

  Animation<double>? _routeAnimation;
  Timer? _deferredLoadTimer;
  bool _readyDispatched = false;
  bool _loadStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attachRouteReady();
  }

  void _attachRouteReady() {
    if (!mounted ||
        _readyDispatched ||
        (!widget.loadOnReady && !widget.openExportOnMount)) {
      return;
    }
    final route = ModalRoute.of(context);
    // HeroController builds a newly pushed route offstage for its first frame
    // with kAlwaysCompleteAnimation; recheck after that frame once the real
    // transition animation is active.
    if (route?.offstage == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _attachRouteReady();
      });
      return;
    }
    final animation = route?.animation;
    if (animation == null || animation.isCompleted) {
      _readyDispatched = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onRouteReady();
      });
    } else if (_routeAnimation != animation) {
      _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
      _routeAnimation = animation;
      animation.addStatusListener(_onRouteAnimationStatus);
    }
  }

  void _onRouteAnimationStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _readyDispatched) return;
    _readyDispatched = true;
    _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
    _routeAnimation = null;
    if (mounted) _onRouteReady();
  }

  void _startLoad() {
    if (!widget.loadOnReady || _loadStarted || !mounted) return;
    _loadStarted = true;
    _deferredLoadTimer?.cancel();
    _deferredLoadTimer = null;
    unawaited(context.read<TransactionsCubit>().loadTxs());
  }

  void _onRouteReady() {
    final createExportCubit = widget.createExportCubit;
    if (widget.openExportOnMount && createExportCubit != null) {
      // Let the export sheet finish sliding up before running DB/FFI work so
      // neither the route push nor the sheet entrance drops frames.
      unawaited(
        showExportTransactionsSheet(
          context,
          createCubit: createExportCubit,
        ).whenComplete(_startLoad),
      );
      if (widget.loadOnReady) {
        _deferredLoadTimer = Timer(
          const Duration(milliseconds: 400),
          _startLoad,
        );
      }
      return;
    }
    _startLoad();
  }

  @override
  void dispose() {
    _deferredLoadTimer?.cancel();
    _deferredLoadTimer = null;
    _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
    _routeAnimation = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<TransactionsCubit>();
    final state = cubit.state;
    final loc = context.loc;
    final failure = state.failure?.toTranslated(context);
    final txsByDay = state.filteredTransactionsByDay;
    final ongoingSwaps = state.ongoingSwaps;
    // Transfers do not belong under unrelated filters such as Send or Buy.
    final showOngoingSwaps =
        state.filter == TransactionsFilter.all ||
        state.filter == TransactionsFilter.swap;

    return TransactionHistoryPage(
      title: loc.activityTitle,
      filterLabel: loc.activityFilters,
      loadingMessage: loc.transactionListLoadingTransactions,
      pendingLabel: loc.transactionListPending,
      todayLabel: loc.transactionListToday,
      yesterdayLabel: loc.transactionListYesterday,
      emptyMessage: state.filter == TransactionsFilter.all
          ? loc.transactionListNoTransactions
          : loc.activityNoMatches,
      empty: (
        title: loc.activityEmptyTitle,
        description: loc.activityEmptyBody,
        receiveLabel: loc.activityReceive,
        buyLabel: loc.buyTitle,
        onReceive: () => widget.openReceive(context),
        onBuy: () => widget.openBuy(context),
      ),
      errorMessage: failure,
      hasActivity:
          failure == null &&
          ((txsByDay?.isNotEmpty ?? false) ||
              (ongoingSwaps?.isNotEmpty ?? false) ||
              (state.filter != TransactionsFilter.all && state.hasActivity)),
      isFilterActive: state.filter != TransactionsFilter.all,
      itemsByDay: failure != null
          ? const {}
          : txsByDay?.map(
              (day, transactions) => MapEntry(day, [
                for (final (index, tx) in transactions.indexed)
                  (_) => TransactionHistoryEntry(
                    tx,
                    flat: true,
                    showDivider: index < transactions.length - 1,
                    onDetailsClosed: cubit.refreshLabels,
                    key: ValueKey((
                      tx.walletTransaction?.walletId,
                      tx.txId,
                      tx.swap?.id,
                      tx.orderSwap?.localId,
                      tx.payjoin?.id,
                      tx.order?.orderId,
                    )),
                  ),
              ]),
            ),
      isSyncing: state.isSyncing,
      notice: ExchangeOrdersNotice.shows(state.exchangeOrders)
          ? const ExchangeOrdersNotice()
          : null,
      listHeader:
          showOngoingSwaps && ongoingSwaps != null && ongoingSwaps.isNotEmpty
          ? OngoingSwapsWidget(
              ongoingSwaps: ongoingSwaps,
              onDetailsClosed: cubit.refreshLabels,
              flat: true,
            )
          : null,
      onBack: () => context.pop(),
      onFilter: () => _showFilters(context, cubit),
      // The history reloads from the sync coordinator's completion signal.
      onRefresh: () => widget.refreshWallets(context),
    );
  }
}
