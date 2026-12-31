import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_order_cancel.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_order_details_bloc.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_order_details_flow.dart';
import 'package:bull_exchange/src/limit_orders/widgets/limit_order_full_value_row.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeLimitCancelAction,
        ExchangeLimitDetailsActions,
        ExchangeLimitOrderDetailsPage;
import 'package:exchange/steps.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' show ModalRoute;
import 'package:primitives/primitives.dart' show FormatAmount;

import '../../payin/views/exchange_order_result.dart';
import '../../support_chat/exchange_support_chat_navigation.dart';

/// The details of one limit order, built from [LimitDetailsState]; Back is
/// an event, and leaving answers whether the order changed.
final class LimitOrderDetailsView extends StatelessWidget {
  const LimitOrderDetailsView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<LimitDetailsBloc, LimitDetailsState>(
      listenWhen: (previous, current) =>
          current is DetailsClosed && previous is! DetailsClosed,
      listener: (context, state) {
        if (state case DetailsClosed(:final changed)) {
          if (context.canPop()) context.pop(changed);
        }
      },
      builder: (context, state) {
        final bloc = context.read<LimitDetailsBloc>();
        return PopScope(
          canPop: state is DetailsClosed,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) bloc.add(const DetailsBackPressed());
          },
          child: limitDetailsPageFor(context, state, bloc.add),
        );
      },
    );
  }
}

/// The page of [state].
Widget limitDetailsPageFor(
  BuildContext context,
  LimitDetailsState state,
  void Function(LimitDetailsEvent event) onEvent,
) {
  void back() => onEvent(const DetailsBackPressed());
  return switch (state) {
    DetailsLoading() => ExchangeLimitOrderDetailsPage(
      onBack: back,
      loading: true,
    ),
    DetailsClosed() => ExchangeLimitOrderDetailsPage(onBack: back),
    DetailsFailed(:final problem) => ExchangeLimitOrderDetailsPage(
      onBack: back,
      failure: switch (problem) {
        ReadProblemMissing() => context.loc.limitOrderNotFoundError,
        ReadProblemUnreachable() ||
        ReadProblemMalformed() => context.loc.limitOrdersLoadError,
      },
      onRetry: () => onEvent(const DetailsRetryPressed()),
    ),
    DetailsSessionEnded() => ExchangeLimitOrderDetailsPage(
      onBack: back,
      failure: context.loc.exchangeFlowSessionEnded,
      footer: BullActionStack(
        primary: BullStackAction(
          label: context.loc.closeDialogButton,
          onPressed: back,
        ),
      ),
    ),
    DetailsShown(:final cancel) => _Details(
      cancel: cancel,
      onBack: back,
      footer: _bottom(context, cancel, onEvent),
    ),
  };
}

Widget _bottom(
  BuildContext context,
  LimitCancelState cancel,
  void Function(LimitDetailsEvent event) onEvent,
) {
  return ExchangeLimitDetailsActions(
    cancelAction: switch (cancel) {
      CancelIdle(:final order) when order.isActive =>
        ExchangeLimitCancelAction.cancel,
      CancelSending() || CancelChecking() => ExchangeLimitCancelAction.pending,
      CancelAwaitingRead(problem: ReadProblem()) ||
      CancelUnverified() => ExchangeLimitCancelAction.recheck,
      CancelAwaitingRead() ||
      CancelIdle() ||
      CancelDone() ||
      CancelSessionEnded() => ExchangeLimitCancelAction.unavailable,
    },
    onSupport: () => ExchangeSupportChatNavigation.open(
      context,
      initialMessage:
          '${context.loc.limitOrderDetailsNumber}: ${cancel.order.number}',
    ),
    onCancel: () => _confirmCancel(context, onEvent),
    onRetry: () => onEvent(const DetailsRetryPressed()),
    onDone: () => onEvent(const DetailsBackPressed()),
  );
}

Future<void> _confirmCancel(
  BuildContext context,
  void Function(LimitDetailsEvent event) onEvent,
) async {
  final confirmed = await ExchangeLimitDetailsActions.confirmCancellation(
    context,
  );
  if (confirmed) onEvent(const DetailsCancelChanged(CancelPressed()));
}

final class _Details extends StatelessWidget {
  final LimitCancelState cancel;
  final VoidCallback onBack;
  final Widget footer;

  const _Details({
    required this.cancel,
    required this.onBack,
    required this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final order = cancel.order;
    final dateFormat = DateFormat.yMMMd(
      Localizations.localeOf(context).toString(),
    ).add_jm();
    final problem = switch (cancel) {
      CancelIdle(problem: CancelGateProblem(:final refusal)) =>
        refusal.toTranslated(context),
      CancelIdle(problem: CancelNotApplied()) =>
        context.loc.limitOrderCancellationError,
      CancelAwaitingRead(problem: final problem?) => problem.toTranslated(
        context,
      ),
      CancelUnverified(:final problem) =>
        '${context.loc.exchangeStepUnverified}\n'
            '${problem.toTranslated(context)}',
      CancelAwaitingRead() ||
      CancelIdle() ||
      CancelSending() ||
      CancelChecking() ||
      CancelDone() ||
      CancelSessionEnded() => null,
    };
    final showAmounts = exchangeDetailsAmountsVisible(context);
    final hidden = BullUiLocalizations.of(context).amountHidden;
    final amount = showAmounts
        ? exchangeDetailsFiat(context, order.fiatAmount, order.currencyCode)
        : hidden;
    return ExchangeLimitOrderDetailsPage(
      busy: limitCancelRunning(cancel),
      onBack: onBack,
      footer: footer,
      summary: (
        waiting: order.isActive,
        status: order.status == LimitOrderStatus.unknown
            ? null
            : limitOrderStatusText(context, order.status),
        statusTone: limitOrderStatusTone(order.status),
        targetPrice: FormatAmount.fiatMagnitude(order.limitPrice),
        amount: amount,
        currency: order.currencyCode,
        address: order.address,
        created: dateFormat.format(order.createdAt.toLocal()),
        problem: problem,
      ),
      onTechnical: () {
        final bloc = context.read<LimitDetailsBloc>();
        Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => BlocProvider.value(
              value: bloc,
              child: _LiveTechnicalDetails(order: order),
            ),
          ),
        );
      },
    );
  }
}

/// Technical details of the order the details show: it follows their
/// refresh, and closes once they no longer show an order (it is gone, or the
/// session ended), so it never outlives what it describes.
final class _LiveTechnicalDetails extends StatelessWidget {
  const _LiveTechnicalDetails({required this.order});

  /// The order when it was opened, kept on screen while it closes.
  final LimitOrder order;

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<LimitDetailsBloc, LimitDetailsState>(
        listenWhen: (previous, current) =>
            previous is DetailsShown && current is! DetailsShown,
        listener: (context, _) {
          // Close this page only, and only while it is still open: it may
          // already be leaving (Back), and the page under it is not ours.
          final route = ModalRoute.of(context);
          if (route == null || !route.isActive) return;
          final navigator = Navigator.of(context);
          if (route.isCurrent) {
            navigator.pop();
          } else {
            navigator.removeRoute(route);
          }
        },
        builder: (context, state) => LimitOrderTechnicalDetailsPage(
          order: switch (state) {
            DetailsShown(order: final shown) => shown,
            _ => order,
          },
        ),
      );
}

/// Prototype `ex-limit-tech`: every field of the order.
final class LimitOrderTechnicalDetailsPage extends StatelessWidget {
  const LimitOrderTechnicalDetailsPage({super.key, required this.order});

  final LimitOrder order;

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final dateFormat = DateFormat.yMMMd(
      Localizations.localeOf(context).toString(),
    ).add_jm();
    final showAmounts = exchangeDetailsAmountsVisible(context);
    final hidden = BullUiLocalizations.of(context).amountHidden;
    BullDetailsTableItem row(String label, String value) =>
        BullDetailsTableItem(
          label: label,
          displayValue: value,
          mutedLabel: true,
        );
    // An amount is short, so its label takes the wider column: it stays on
    // one line on every phone and wraps only when the text is enlarged.
    BullDetailsTableItem amount(String label, String value, {String? unit}) =>
        BullDetailsTableItem(
          label: label,
          displayValue: unit == null ? value : null,
          displayWidget: unit == null
              ? null
              : BullAmountText(
                  amount: value,
                  unit: unit,
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w500,
                    color: context.bull.onSurface,
                  ),
                  textAlign: TextAlign.end,
                ),
          mutedLabel: true,
          wideLabel: true,
        );
    BullDetailsTableItem copy(String label, String value) =>
        limitOrderFullValueRow(context, label, value);
    return BullPageShell(
      title: loc.limitOrderTechnicalDetails,
      onBack: () => Navigator.of(context).pop(),
      body: BullDetailsTable(
        framed: false,
        items: [
          // Prototype `ex-limit-tech`: the status in its colour, amber
          // while it waits for the price.
          if (order.status != LimitOrderStatus.unknown)
            BullDetailsTableItem(
              label: loc.limitOrderDetailsStatus,
              mutedLabel: true,
              displayWidget: Text(
                order.isActive
                    ? loc.limitOrdersWaiting
                    : limitOrderStatusText(context, order.status),
                textAlign: TextAlign.end,
                style: context.bullType.body.copyWith(
                  color: limitOrderStatusTone(order.status).textColor(context),
                ),
              ),
            ),
          copy(loc.limitOrderDetailsNumber, order.number),
          amount(
            loc.limitOrdersFiatAmount,
            showAmounts
                ? exchangeDetailsFiat(
                    context,
                    order.fiatAmount,
                    order.currencyCode,
                  )
                : hidden,
          ),
          amount(
            loc.limitOrdersTargetPrice,
            FormatAmount.fiatMagnitude(
              order.limitPrice,
              currencyCode: order.currencyCode,
            ),
            unit: order.currencyCode,
          ),
          if (order.estimatedBtcAmount > 0) ...[
            amount(
              loc.limitOrdersEstimatedBuyPrice,
              FormatAmount.fiatMagnitude(
                order.fiatAmount / order.estimatedBtcAmount,
                currencyCode: order.currencyCode,
              ),
              unit: order.currencyCode,
            ),
            amount(
              loc.limitOrderDetailsEstimatedBitcoin,
              showAmounts
                  ? FormatAmount.btcMagnitude(order.estimatedBtcAmount)
                  : hidden,
              unit: showAmounts ? 'BTC' : null,
            ),
          ],
          if (order.address.trim().isNotEmpty)
            copy(loc.limitOrderDetailsAddress, order.address),
          row(
            loc.limitOrderDetailsCreated,
            dateFormat.format(order.createdAt.toLocal()),
          ),
          row(
            loc.limitOrderDetailsExpires,
            dateFormat.format(order.expiresAt.toLocal()),
          ),
        ],
      ),
    );
  }
}

String limitOrderStatusText(BuildContext context, LimitOrderStatus status) =>
    switch (status) {
      LimitOrderStatus.active => context.loc.limitOrderStatusActive,
      LimitOrderStatus.executed => context.loc.limitOrderStatusExecuted,
      LimitOrderStatus.cancelled => context.loc.limitOrderStatusCancelled,
      LimitOrderStatus.expired => context.loc.limitOrderStatusExpired,
      LimitOrderStatus.failed => context.loc.limitOrderStatusFailed,
      LimitOrderStatus.unknown => context.loc.limitOrderStatusUnknown,
    };

/// The colour of a limit order's status: amber while it waits for the price
/// (prototype `.amber`), green once executed, red when it failed.
BullStatusTone limitOrderStatusTone(LimitOrderStatus status) =>
    switch (status) {
      LimitOrderStatus.active => BullStatusTone.warning,
      LimitOrderStatus.executed => BullStatusTone.success,
      LimitOrderStatus.failed => BullStatusTone.error,
      LimitOrderStatus.cancelled ||
      LimitOrderStatus.expired ||
      LimitOrderStatus.unknown => BullStatusTone.neutral,
    };
