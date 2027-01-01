import 'package:exchange/exchange.dart' show Order;
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/presentation/blocs/export/export_transactions_cubit.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/blocs/transaction_status/transaction_status_cubit.dart';
import 'package:transactions/src/presentation/blocs/transactions_cubit.dart';
import 'package:transactions/src/presentation/transaction_payment_status_data.dart';
import 'package:transactions/src/widgets/settlement_sync_poller.dart';
import 'package:transactions/src/views/transaction_details_view.dart';
import 'package:transactions/src/views/transactions_view.dart';
import 'package:get_it/get_it.dart';

import 'transaction_ui_actions.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/widgets.dart' show Widget, SizedBox;
import 'package:go_router/go_router.dart';

import 'transactions_navigation.dart';

/// The router for the transactions feature.
class TransactionsRouter {
  final GetIt locator;
  final TransactionUiActions actions;
  final SettlementPoll pollSettlement;

  const TransactionsRouter(this.locator, this.actions, this.pollSettlement);

  /// The details screen with its own status cubit, next to the details cubit
  /// [create] starts.
  Widget _details(TransactionDetailsCubit Function() create) =>
      MultiBlocProvider(
        providers: [
          BlocProvider(create: (context) => create()),
          BlocProvider(
            create: (context) =>
                locator<TransactionStatusCubit>()..loadPreference(),
          ),
        ],
        child: TransactionDetailsView(
          actions: actions,
          pollSettlement: pollSettlement,
          projectStatus: transactionPaymentStatusData,
        ),
      );

  /// A details cubit that shows at once the transaction its caller passed,
  /// when it is the one the route names; a stale or foreign extra never stands
  /// in for it. The load the route starts then completes it. [walletId] is
  /// the wallet that load resolves, shown at once too.
  TransactionDetailsCubit _cubit(
    GoRouterState state,
    bool Function(Transaction known) isNamed, {
    required String? Function(Transaction known) walletId,
  }) {
    final cubit = locator<TransactionDetailsCubit>();
    if (state.extra case final Transaction known when isNamed(known)) {
      cubit.showTransaction(known, walletId: walletId(known));
    }
    return cubit;
  }

  GoRoute transactionsRoute({required Widget Function(Widget) scope}) =>
      GoRoute(
        name: TransactionsRoute.transactions.name,
        path: TransactionsRoute.transactions.path,
        builder: (context, state) {
          return scope(
            BlocProvider(
              create: (context) => locator<TransactionsCubit>(),
              child: _history(),
            ),
          );
        },
      );

  GoRoute get exchangeTransactionsRoute => GoRoute(
    name: TransactionsRoute.exchangeTransactions.name,
    path: TransactionsRoute.exchangeTransactions.path,
    builder: (context, state) => BlocProvider(
      create: (context) => locator<TransactionsCubit>(param2: true),
      child: _history(exchangeOnly: true),
    ),
  );

  TransactionsView _history({
    bool openExport = false,
    bool exchangeOnly = false,
  }) => TransactionsView(
    otherActivity: exchangeOnly ? null : actions.otherActivity,
    refreshWallets: actions.refreshWallets,
    openReceive: actions.openReceive,
    openBuy: actions.openBuy,
    loadOnReady: true,
    openExportOnMount: openExport,
    createExportCubit: openExport
        ? () => locator<ExportTransactionsCubit>()
        : null,
  );

  GoRoute exportTransactionsRoute({required Widget Function(Widget) scope}) =>
      GoRoute(
        name: TransactionsRoute.exportTransactions.name,
        path: TransactionsRoute.exportTransactions.path,
        builder: (context, state) => scope(
          BlocProvider(
            create: (context) => locator<TransactionsCubit>(),
            child: _history(openExport: true),
          ),
        ),
      );

  List<GoRoute> get transactionDetailsRoutes => [
    GoRoute(
      name: TransactionsRoute.transactionDetails.name,
      path: TransactionsRoute.transactionDetails.path,
      builder: (context, state) {
        final txId = state.pathParameters['txId'];
        final walletId = state.uri.queryParameters['walletId'];
        if (txId == null || walletId == null) return const SizedBox.shrink();
        return _details(
          () => _cubit(
            state,
            (known) =>
                known.walletTransaction?.txId == txId &&
                known.walletTransaction?.walletId == walletId,
            walletId: (_) => walletId,
          )..initByWalletTxId(txId, walletId: walletId),
        );
      },
    ),
    GoRoute(
      name: TransactionsRoute.pendingTransactionDetails.name,
      path: TransactionsRoute.pendingTransactionDetails.path,
      // The announcement lives in memory only: without it there is no
      // payment to wait for, so the history is the place to look.
      redirect: (context, state) => state.extra is PendingBroadcast
          ? null
          : TransactionsRoute.transactions.path,
      // The details cubit starts empty: the screen gives it the transaction
      // once the broadcast names it.
      builder: (context, state) =>
          _details(() => locator<TransactionDetailsCubit>()),
    ),
    GoRoute(
      name: TransactionsRoute.payjoinTransactionDetailsByTxId.name,
      path: TransactionsRoute.payjoinTransactionDetailsByTxId.path,
      builder: (context, state) {
        final txId = state.pathParameters['txId'];
        final walletId = state.uri.queryParameters['walletId'];
        if (txId == null || walletId == null) return const SizedBox.shrink();
        return _details(
          () =>
              locator<TransactionDetailsCubit>()
                ..initByPayjoinTxId(txId, walletId: walletId),
        );
      },
    ),
    GoRoute(
      name: TransactionsRoute.swapTransactionDetails.name,
      path: TransactionsRoute.swapTransactionDetails.path,
      builder: (context, state) {
        final swapId = state.pathParameters['swapId'];
        final walletId = state.uri.queryParameters['walletId'];
        if (swapId == null || walletId == null) return const SizedBox.shrink();
        return _details(
          () => _cubit(
            state,
            (known) => known.swap?.id == swapId,
            walletId: (_) => walletId,
          )..initBySwapId(swapId, walletId: walletId),
        );
      },
    ),
    GoRoute(
      name: TransactionsRoute.payjoinTransactionDetails.name,
      path: TransactionsRoute.payjoinTransactionDetails.path,
      builder: (context, state) {
        final payjoinId = state.pathParameters['payjoinId'];
        if (payjoinId == null) return const SizedBox.shrink();
        return _details(
          () => _cubit(
            state,
            (known) => known.payjoin?.id == payjoinId,
            walletId: (known) => known.payjoin?.walletId,
          )..initByPayjoinId(payjoinId),
        );
      },
    ),
    GoRoute(
      name: TransactionsRoute.orderSwapTransactionDetails.name,
      path: TransactionsRoute.orderSwapTransactionDetails.path,
      builder: (context, state) {
        final localId = state.pathParameters['localId'];
        if (localId == null) return const SizedBox.shrink();
        return _details(
          () => _cubit(
            state,
            (known) => known.orderSwap?.localId == localId,
            walletId: (known) => known.orderSwap?.canonicalWalletId,
          )..initByOrderSwapLocalId(localId),
        );
      },
    ),
    GoRoute(
      name: TransactionsRoute.orderTransactionDetails.name,
      path: TransactionsRoute.orderTransactionDetails.path,
      builder: (context, state) {
        final orderId = state.pathParameters['orderId'];
        if (orderId == null) return const SizedBox.shrink();
        final extra = state.extra;
        // An order the caller knows renders at once. One still confirming
        // loads once confirmed: an earlier read would show it unconfirmed.
        return switch (extra) {
          PendingOrder(:final order) when order.value.orderId == orderId =>
            _details(
              () => locator<TransactionDetailsCubit>()..showOrder(order.value),
            ),
          final Transaction known when known.order?.orderId == orderId =>
            _details(
              () => locator<TransactionDetailsCubit>()..showTransaction(known),
            ),
          Order(orderId: final id) when id == orderId => _details(
            () => locator<TransactionDetailsCubit>()
              ..showOrder(extra)
              ..initByOrderId(orderId),
          ),
          _ => _details(
            () => locator<TransactionDetailsCubit>()..initByOrderId(orderId),
          ),
        };
      },
    ),
  ];
}
