import 'dart:async';

import 'package:transactions_pages/transactions_pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/other_activity.dart';
import 'package:transactions/src/presentation/blocs/export/export_transactions_cubit.dart';
import 'package:transactions/src/presentation/blocs/transactions_cubit.dart';
import 'package:transactions/src/presentation/transaction_failure_l10n.dart';
import 'package:transactions/src/views/export_transactions_view.dart';
import 'package:transactions/src/widgets/exchange_orders_notice.dart';
import 'package:transactions/src/widgets/ongoing_swaps.dart';
import 'package:transactions/src/widgets/transaction_history_entry.dart';

class TransactionsView extends StatefulWidget {
  final Future<void> Function(BuildContext) refreshWallets;
  final void Function(BuildContext) openReceive;
  final void Function(BuildContext) openBuy;
  final ExportTransactionsCubit Function()? createExportCubit;
  final OtherActivityScope? otherActivity;
  final bool openExportOnMount;
  final bool loadOnReady;

  const TransactionsView({
    super.key,
    required this.refreshWallets,
    required this.openReceive,
    required this.openBuy,
    this.createExportCubit,
    this.otherActivity,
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

  Future<void> _showFilters(
    BuildContext context,
    TransactionsCubit cubit,
  ) async {
    final state = cubit.state;
    TransactionHistoryFilterKind kind(TransactionsFilter filter) =>
        switch (filter) {
          .all => .all,
          .send => .send,
          .receive => .receive,
          .swap => .transfer,
          .payjoin => .payjoin,
          .sell => .sell,
          .buy => .buy,
          .withdraw => .withdraw,
          .pay => .pay,
          .funding => .funding,
          .reward => .reward,
          .refund => .refund,
        };
    await TransactionHistoryFilterSheet.show<TransactionsFilter>(
      context: context,
      selected: state.filters,
      all: TransactionsFilter.all,
      walletTypes: {
        if (!state.exchangeOnly)
          for (final filter in TransactionsFilter.walletTypes)
            filter: kind(filter),
      },
      orderTypes: {
        if (state.exchangeOnly) TransactionsFilter.all: .all,
        for (final filter in TransactionsFilter.orderTypes)
          filter: kind(filter),
      },
      onChanged: cubit.setFilters,
    );
  }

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
    return widget.otherActivity?.call(
          (context, other) => _page(context, cubit, other),
        ) ??
        _page(context, cubit, const []);
  }

  /// The rows by day: the wallets' own, then [other] placed among them by time.
  Map<int, List<WidgetBuilder>>? _rowsByDay(
    TransactionsCubit cubit,
    List<OtherActivity> other,
  ) {
    final state = cubit.state;
    final txsByDay = state.filteredTransactionsByDay;
    if (txsByDay == null) return null;
    final known = {
      for (final tx in state.transactions ?? const <Transaction>[])
        if (tx.walletTransaction case final wallet? when !tx.isOrder)
          wallet.txId: wallet,
    };
    final replaced = {
      for (final entry in other)
        if (known.containsKey(entry.transactionId)) entry.transactionId,
    };
    final rows =
        <int, List<(DateTime?, Widget Function(BuildContext, bool divider))>>{};
    for (final MapEntry(key: day, value: txs) in txsByDay.entries) {
      for (final tx in txs) {
        if (!tx.isOrder && replaced.contains(tx.walletTransaction?.txId)) {
          continue;
        }
        (rows[day] ??= []).add((
          tx.timestamp,
          (_, divider) => TransactionHistoryEntry(
            tx,
            showDivider: divider,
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
        ));
      }
    }
    var pending = 0;
    for (final entry in other) {
      final wallet = known[entry.transactionId];
      final flow = wallet == null ? entry.flow : OtherActivityFlow.own;
      final filter = switch (flow) {
        OtherActivityFlow.incoming => TransactionsFilter.receive,
        OtherActivityFlow.outgoing => TransactionsFilter.send,
        OtherActivityFlow.own => TransactionsFilter.swap,
      };
      if (!state.isAll && !state.filters.contains(filter)) continue;
      final day = rows[TransactionsState.dayOf(entry.at)] ??= [];
      final at = entry.at;
      final older = at == null
          ? pending++
          : day.indexWhere((row) => row.$1?.isBefore(at) ?? false);
      day.insert(older < 0 ? day.length : older, (
        entry.at,
        (context, divider) => KeyedSubtree(
          key: ValueKey(entry.id),
          child: entry.row(
            context,
            flow: flow,
            labels: activityLabels(context, wallet?.labels ?? const []),
            showDivider: divider,
          ),
        ),
      ));
    }
    final days = rows.keys.toList()..sort((a, b) => b.compareTo(a));
    return {
      for (final day in days)
        day: [
          for (final (index, (_, row)) in rows[day]!.indexed)
            (context) => row(context, index < rows[day]!.length - 1),
        ],
    };
  }

  Widget _page(
    BuildContext context,
    TransactionsCubit cubit,
    List<OtherActivity> other,
  ) {
    final state = cubit.state;
    final failure = state.failure?.toTranslated(context);
    final rowsByDay = _rowsByDay(cubit, other);
    final ongoingSwaps = state.ongoingSwaps;
    // Transfers do not belong under unrelated filters such as Send or Buy.
    final showOngoingSwaps =
        state.isAll || state.filters.contains(TransactionsFilter.swap);

    return TransactionHistoryPage(
      empty: (
        onReceive: () => widget.openReceive(context),
        onBuy: () => widget.openBuy(context),
      ),
      errorMessage: failure,
      hasActivity:
          failure == null &&
          ((rowsByDay?.isNotEmpty ?? false) ||
              (ongoingSwaps?.isNotEmpty ?? false) ||
              (state.isFilterActive &&
                  (state.hasActivity || other.isNotEmpty))),
      isFilterActive: state.isFilterActive,
      itemsByDay: failure != null ? const {} : rowsByDay,
      isSyncing: state.isSyncing,
      notice: ExchangeOrdersNotice.shows(state.exchangeOrders)
          ? const ExchangeOrdersNotice()
          : null,
      listHeader:
          showOngoingSwaps && ongoingSwaps != null && ongoingSwaps.isNotEmpty
          ? OngoingSwapsWidget(
              ongoingSwaps: ongoingSwaps,
              onDetailsClosed: cubit.refreshLabels,
            )
          : null,
      onBack: () => context.pop(),
      onFilter: () => _showFilters(context, cubit),
      // The history reloads from the sync coordinator's completion signal.
      onRefresh: () => widget.refreshWallets(context),
    );
  }
}
