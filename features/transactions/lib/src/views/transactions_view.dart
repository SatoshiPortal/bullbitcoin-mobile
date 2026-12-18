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

import '../transactions_navigation.dart';

class TransactionsView extends StatefulWidget {
  final Future<void> Function(BuildContext) refreshWallets;
  final ExportTransactionsCubit Function()? createExportCubit;
  final bool openExportOnMount;
  final bool loadOnReady;

  const TransactionsView({
    super.key,
    required this.refreshWallets,
    this.createExportCubit,
    this.openExportOnMount = false,
    this.loadOnReady = false,
  });

  @override
  State<TransactionsView> createState() => _TransactionsViewState();
}

class _TransactionsViewState extends State<TransactionsView> {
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
    if (widget.openExportOnMount) {
      // Let the export sheet finish sliding up before running DB/FFI work so
      // neither the route push nor the sheet entrance drops frames.
      unawaited(_openExport().whenComplete(_startLoad));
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

  Future<void> _openExport() {
    final createCubit = widget.createExportCubit;
    if (createCubit != null) {
      return showExportTransactionsSheet(context, createCubit: createCubit);
    }
    return TransactionsNavigation.openExport(context);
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
      title: loc.transactionTitle,
      exportLabel: loc.exportTransactionsButton,
      loadingMessage: loc.transactionListLoadingTransactions,
      pendingLabel: loc.transactionListPending,
      todayLabel: loc.transactionListToday,
      yesterdayLabel: loc.transactionListYesterday,
      emptyMessage: loc.transactionListNoTransactions,
      errorMessage: failure,
      filters: [
        for (final filter in state.availableFilters)
          TransactionHistoryFilterData(
            title: switch (filter) {
              TransactionsFilter.all => loc.transactionFilterAll,
              TransactionsFilter.send => loc.transactionFilterSend,
              TransactionsFilter.receive => loc.transactionFilterReceive,
              TransactionsFilter.swap => loc.transactionFilterTransfer,
              TransactionsFilter.payjoin => loc.transactionFilterPayjoin,
              TransactionsFilter.sell => loc.transactionFilterSell,
              TransactionsFilter.buy => loc.transactionFilterBuy,
              TransactionsFilter.withdraw => loc.transactionFilterWithdraw,
              TransactionsFilter.pay => loc.transactionFilterPay,
              TransactionsFilter.funding => loc.transactionFilterFunding,
              TransactionsFilter.reward => loc.transactionFilterReward,
              TransactionsFilter.refund => loc.transactionFilterRefund,
            },
            isSelected: state.filter == filter,
            onTap: () => cubit.setFilter(filter),
          ),
      ],
      itemsByDay: failure != null
          ? const {}
          : txsByDay?.map(
              (day, transactions) => MapEntry(day, [
                for (final tx in transactions)
                  (rowContext) => TransactionHistoryEntry.data(
                    rowContext,
                    tx,
                    onDetailsClosed: cubit.refreshLabels,
                    rowKey: ValueKey((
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
      notice: const ExchangeOrdersNotice(),
      listHeader:
          showOngoingSwaps && ongoingSwaps != null && ongoingSwaps.isNotEmpty
          ? OngoingSwapsWidget(
              ongoingSwaps: ongoingSwaps,
              onDetailsClosed: cubit.refreshLabels,
            )
          : null,
      onBack: () => context.pop(),
      onExport: () => unawaited(_openExport()),
      // The history reloads from the sync coordinator's completion signal.
      onRefresh: () => widget.refreshWallets(context),
    );
  }
}
