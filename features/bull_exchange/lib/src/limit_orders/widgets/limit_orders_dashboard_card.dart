import 'dart:async';

import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/limit_orders/limit_orders_navigation.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_orders_list.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_orders_list_bloc.dart';
import 'package:bull_exchange/src/limit_orders/views/limit_order_details_view.dart'
    show limitOrderStatusText;
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange_pages/exchange_pages.dart' show ExchangeLimitOrdersRow;
import 'package:exchange/exchange.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart' show EdgeInsetsDirectional;
import 'package:primitives/primitives.dart' show FormatAmount;

/// Prototype `ex-dash`: the Limit orders row, with how many are open. With
/// none it starts a new one; otherwise it opens their list.
final class LimitOrdersDashboardCard extends StatelessWidget {
  const LimitOrdersDashboardCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LimitOrdersListBloc>().state;
    final bloc = context.read<LimitOrdersListBloc>();
    final count = switch (state) {
      ListShown(:final orders) ||
      ListRefreshing(:final orders) ||
      ListCancellingAll(:final orders) => orders.length,
      ListLoading() || ListFailed() || ListSignedOut() => null,
    };
    final failure = switch (state) {
      ListFailed() => context.loc.limitOrdersLoadError,
      ListSignedOut() => context.loc.limitOrdersAccountUnavailableError,
      _ => null,
    };
    return ExchangeLimitOrdersRow(
      title: context.loc.limitOrdersTitle,
      caption:
          failure ??
          switch (count) {
            null => null,
            0 => context.loc.limitOrdersNoneOpen,
            final n => context.loc.limitOrdersOpenCount(n),
          },
      trailing: failure == null
          ? null
          : BullButton.secondary(
              size: BullButtonSize.small,
              compact: true,
              label: context.loc.retry,
              onPressed: () => bloc.add(const ListRetryPressed()),
            ),
      onTap: switch (state) {
        ListLoading() || ListFailed() || ListSignedOut() => null,
        ListShown(orders: [], canCreate: true) => () => _openCreate(context),
        _ => () => _openList(context),
      },
    );
  }

  void _openList(BuildContext context) {
    final bloc = context.read<LimitOrdersListBloc>();
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BlocProvider.value(
            value: bloc,
            child: const _LimitOrdersListPage(),
          ),
        ),
      ),
    );
  }
}

/// Prototype `ex-limit-list`: the open orders, Cancel all and New limit order.
final class _LimitOrdersListPage extends StatelessWidget {
  const _LimitOrdersListPage();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LimitOrdersListBloc>().state;
    return BullPageShell(
      title: context.loc.limitOrdersTitle,
      onBack: () => Navigator.of(context).pop(),
      progress: BullFadingLinearProgress(trigger: state is ListRefreshing),
      body: _content(context, state),
      footer: _footer(context, state),
    );
  }

  Widget? _footer(BuildContext context, LimitOrdersListState state) =>
      switch (state) {
        ListLoading() ||
        ListRefreshing(orders: [], created: true) ||
        ListFailed() ||
        ListShown(orders: [], problem: ListRefreshFailed()) ||
        ListSignedOut() => null,
        ListShown(
          :final orders,
          :final canCreate,
          :final canCancelAll,
          :final authorizationUnavailable,
        ) =>
          _actions(
            context,
            showCancelAll: orders.isNotEmpty || authorizationUnavailable,
            canCancelAll: canCancelAll,
            canCreate: canCreate,
          ),
        ListRefreshing(:final orders) ||
        ListCancellingAll(:final orders) => _actions(
          context,
          showCancelAll: orders.isNotEmpty,
          canCancelAll: false,
          canCreate: false,
        ),
      };

  Widget _actions(
    BuildContext context, {
    required bool showCancelAll,
    required bool canCancelAll,
    required bool canCreate,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (showCancelAll) ...[
        BullButton.secondary(
          label: context.loc.limitOrdersCancelAll,
          onPressed: canCancelAll ? () => _confirmCancelAll(context) : null,
        ),
        const Gap(BullSpacing.sm),
      ],
      BullButton.primary(
        label: context.loc.limitOrdersCreateNew,
        iconData: BullIcons.add,
        iconFirst: true,
        uppercase: true,
        onPressed: canCreate ? () => _openCreate(context) : null,
      ),
    ],
  );

  Widget _content(BuildContext context, LimitOrdersListState state) {
    final bloc = context.read<LimitOrdersListBloc>();
    Widget failed(String message) => Column(
      key: const ValueKey('error'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(message, style: TextStyle(color: context.bull.error)),
        const Gap(12),
        BullButton.secondary(
          size: BullButtonSize.small,
          label: context.loc.retry,
          onPressed: () => bloc.add(const ListRetryPressed()),
        ),
      ],
    );
    return switch (state) {
      // An empty list read again after an order was placed is known to miss
      // it, so it loads; "none open" there would be wrong.
      ListLoading() ||
      ListRefreshing(orders: [], created: true) => const Column(
        key: ValueKey('loading'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullShimmerLine(
            height: 16,
            padding: EdgeInsets.symmetric(vertical: 6),
          ),
          BullShimmerLine(
            height: 16,
            width: 180,
            padding: EdgeInsets.symmetric(vertical: 6),
          ),
        ],
      ),
      // An empty list whose read failed does not know it is empty.
      ListFailed() || ListShown(orders: [], problem: ListRefreshFailed()) =>
        failed(context.loc.limitOrdersLoadError),
      ListSignedOut() => failed(context.loc.limitOrdersAccountUnavailableError),
      ListShown(
        :final orders,
        :final problem,
        :final authorizationUnavailable,
      ) =>
        _active(
          context,
          orders,
          problem: problem,
          authorizationUnavailable: authorizationUnavailable,
        ),
      ListRefreshing(:final orders) ||
      ListCancellingAll(:final orders) => _active(context, orders),
    };
  }

  Widget _active(
    BuildContext context,
    List<LimitOrder> orders, {
    LimitListProblem? problem,
    bool authorizationUnavailable = false,
  }) {
    final message = switch (problem) {
      ListRefreshFailed() => null,
      ListCancelAllRefused(:final refusal) => refusal.toTranslated(context),
      ListCancelAllNotApplied() => context.loc.limitOrderCancellationError,
      null => null,
    };
    // Prototype `ex-limit-list`: each order as a row with its state, the
    // limit, Cancel all, then New limit order.
    return Column(
      key: const ValueKey('active'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (orders.isEmpty && !authorizationUnavailable)
          BullText(
            context.loc.limitOrdersNoneOpen,
            style: context.bullType.body,
            color: context.bull.textMuted,
          )
        else if (orders.isNotEmpty) ...[
          BullListGroup(
            children: [
              for (final order in orders)
                BullListRow(
                  title: context.loc.limitOrdersBuyAt(
                    FormatAmount.fiat(order.limitPrice, order.currencyCode),
                  ),
                  subtitleWidget: BullAmountText(
                    amount: FormatAmount.fiatMagnitude(
                      order.fiatAmount,
                      currencyCode: order.currencyCode,
                    ),
                    unit: order.currencyCode,
                  ),
                  trailing: BullBadge(
                    label: limitOrderStatusText(context, order.status),
                    background: context.bull.successContainer,
                    foreground: context.bull.success,
                  ),
                  showChevron: true,
                  onTap: () => _openDetails(context, order),
                ),
            ],
          ),
          const Gap(BullSpacing.sm),
          Text(
            context.loc.limitOrdersMaximumActiveHint,
            style: context.bullType.caption.copyWith(
              color: context.bull.textMuted,
            ),
          ),
        ],
        if (authorizationUnavailable) ...[
          const Gap(BullSpacing.sm),
          Container(
            decoration: BoxDecoration(
              color: context.bull.surfaceContainer,
              borderRadius: BorderRadius.circular(context.bullShapes.card),
            ),
            padding: const EdgeInsetsDirectional.fromSTEB(
              BullSpacing.sm,
              0,
              0,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: BullText(
                    context.loc.limitOrdersAuthorizationUnavailable,
                    style: context.bullType.body,
                    color: context.bull.textMuted,
                  ),
                ),
                BullInlineTextButton(
                  onPressed: () => context.read<LimitOrdersListBloc>().add(
                    const ListRetryPressed(),
                  ),
                  child: BullText(
                    context.loc.retry,
                    style: context.bullType.label,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (message != null) ...[
          const Gap(BullSpacing.sm),
          Text(message, style: TextStyle(color: context.bull.error)),
        ],
      ],
    );
  }
}

Future<void> _openDetails(BuildContext context, LimitOrder order) async {
  final bloc = context.read<LimitOrdersListBloc>();
  final changed = await LimitOrdersNavigation.openDetails(context, order);
  if (changed == true) bloc.add(const ListRefreshRequested());
}

Future<void> _openCreate(BuildContext context) async {
  final bloc = context.read<LimitOrdersListBloc>();
  final state = bloc.state;
  if (state is! ListShown || !state.canCreate) return;
  final created = await LimitOrdersNavigation.openCreate(context);
  if (created == null || !context.mounted) return;
  // Opened from here, so a cancel there reloads this list (LIM-5).
  if (created.openDetails) {
    await LimitOrdersNavigation.openDetails(
      context,
      created.order,
      fromPlaced: true,
    );
  }
  bloc.add(const ListRefreshRequested(created: true));
}

Future<void> _confirmCancelAll(BuildContext context) async {
  final bloc = context.read<LimitOrdersListBloc>();
  // Prototype `ex-limit-cancel-all`.
  final confirmed = await BullConfirmDialog.show(
    context,
    title: context.loc.limitOrdersCancelAllTitle,
    message: context.loc.limitOrdersCancelAllMessage,
    confirmLabel: context.loc.limitOrdersCancelAll,
    cancelLabel: context.loc.limitOrdersKeepThem,
  );
  if (confirmed) bloc.add(const ListCancelAllPressed());
}
