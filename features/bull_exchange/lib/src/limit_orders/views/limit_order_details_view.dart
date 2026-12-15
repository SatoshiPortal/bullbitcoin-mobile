import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_order_cancel.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_order_details_bloc.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_order_details_flow.dart';
import 'package:bull_exchange/src/limit_orders/widgets/limit_orders_loading_bar.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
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
  final busy = switch (state) {
    DetailsLoading() => true,
    DetailsShown(:final cancel) => limitCancelRunning(cancel),
    DetailsFailed() || DetailsSessionEnded() || DetailsClosed() => false,
  };
  final (Widget body, Widget? bottom) = switch (state) {
    DetailsLoading() => (
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
        child: BullDetailsSkeleton(
          loadingLabel: context.loc.detailsLoading,
          actionCount: 0,
        ),
      ),
      null,
    ),
    DetailsClosed() => (const SizedBox.shrink(), null),
    DetailsFailed(:final problem) => (
      _FailureNotice(
        message: switch (problem) {
          ReadProblemMissing() => context.loc.limitOrderNotFoundError,
          ReadProblemUnreachable() ||
          ReadProblemMalformed() => context.loc.limitOrdersLoadError,
        },
      ),
      BullActionStack(
        primary: BullStackAction(
          label: context.loc.retry,
          onPressed: () => onEvent(const DetailsRetryPressed()),
        ),
      ),
    ),
    DetailsSessionEnded() => (
      _FailureNotice(message: context.loc.exchangeFlowSessionEnded),
      BullActionStack(
        primary: BullStackAction(
          label: context.loc.closeDialogButton,
          onPressed: () => onEvent(const DetailsBackPressed()),
        ),
      ),
    ),
    DetailsShown(:final cancel) => (
      _Details(cancel: cancel),
      _bottom(context, cancel, onEvent),
    ),
  };
  return BullPageShell(
    title: context.loc.detailsLimitOrder,
    onBack: () => onEvent(const DetailsBackPressed()),
    progress: SizedBox(
      height: 3,
      child: busy ? const LimitOrdersLoadingBar() : null,
    ),
    scrollable: false,
    applyHorizontalPadding: false,
    body: body,
    footer: bottom,
  );
}

Widget _bottom(
  BuildContext context,
  LimitCancelState cancel,
  void Function(LimitDetailsEvent event) onEvent,
) {
  final done = BullStackAction(
    label: context.loc.limitOrdersDone,
    onPressed: () => onEvent(const DetailsBackPressed()),
  );
  final primary = switch (cancel) {
    CancelIdle(:final order) when order.isActive => BullStackAction(
      label: context.loc.limitOrderCancel,
      onPressed: () => _confirmCancel(context, onEvent),
    ),
    CancelSending() || CancelChecking() => BullStackAction(
      label: context.loc.limitOrderCancel,
      onPressed: null,
    ),
    CancelUnverified() => BullStackAction(
      label: context.loc.exchangeStepCheckAgain,
      onPressed: () => onEvent(const DetailsRetryPressed()),
    ),
    CancelIdle() || CancelDone() || CancelSessionEnded() => null,
  };
  final order = cancel.order;
  final support = BullStackAction(
    label: context.loc.detailsAskAboutOrder,
    onPressed: () => ExchangeSupportChatNavigation.open(
      context,
      initialMessage: '${context.loc.limitOrderDetailsNumber}: ${order.number}',
    ),
  );
  return BullActionStack(
    primary: primary ?? support,
    secondary: [if (primary != null) support else done],
  );
}

Future<void> _confirmCancel(
  BuildContext context,
  void Function(LimitDetailsEvent event) onEvent,
) async {
  final confirmed = await BullDialog.show<bool>(
    context: context,
    builder: (dialogContext) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.loc.limitOrderCancelTitle, style: context.bullType.title),
        const Gap(BullSpacing.sm),
        Text(context.loc.limitOrderCancelMessage),
        const Gap(BullSpacing.lg),
        BullButton.primary(
          label: context.loc.limitOrdersDialogConfirm,
          onPressed: () => Navigator.pop(dialogContext, true),
        ),
        const Gap(BullSpacing.sm),
        BullButton.secondary(
          label: context.loc.cancel,
          onPressed: () => Navigator.pop(dialogContext, false),
        ),
      ],
    ),
  );
  if (confirmed == true) onEvent(const DetailsCancelChanged(CancelPressed()));
}

final class _FailureNotice extends StatelessWidget {
  const _FailureNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(BullSpacing.page),
    child: BullNotice(body: message, tone: BullNoticeTone.error, tinted: true),
  );
}

final class _Details extends StatelessWidget {
  const _Details({required this.cancel});

  final LimitCancelState cancel;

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
      CancelUnverified(:final problem) =>
        '${context.loc.exchangeStepUnverified}\n'
            '${problem.toTranslated(context)}',
      CancelIdle() ||
      CancelSending() ||
      CancelChecking() ||
      CancelDone() ||
      CancelSessionEnded() => null,
    };
    final loc = context.loc;
    final showAmounts = exchangeDetailsAmountsVisible(context);
    final hidden = BullUiLocalizations.of(context).amountHidden;
    BullDetailsTableItem row(String label, String value) =>
        BullDetailsTableItem(
          label: label,
          displayValue: value,
          mutedLabel: true,
          singleLineLabel: true,
        );
    BullDetailsTableItem copy(String label, String value) =>
        BullDetailsTableItem(
          label: label,
          mutedLabel: true,
          singleLineLabel: true,
          displayWidget: BullCopyValue(
            value: value,
            text: bullShortIdentifier(value),
            copiedMessage: loc.copiedToClipboard,
            textAlign: TextAlign.end,
          ),
        );
    return BullScrollableColumn(
      padding: const EdgeInsets.all(BullSpacing.page),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BullAmountHero(
          amount: showAmounts
              ? exchangeDetailsFiat(
                  context,
                  order.fiatAmount,
                  order.currencyCode,
                )
              : hidden,
          sign: showAmounts ? BullAmountSign.debit : BullAmountSign.none,
          unit: null,
          status: loc.detailsRequestedAmount,
        ),
        const Gap(BullSpacing.lg),
        BullDetailsTable(
          framed: false,
          items: [
            row(loc.detailsDate, dateFormat.format(order.createdAt.toLocal())),
            copy(loc.limitOrderDetailsNumber, order.number),
            if (order.status != LimitOrderStatus.unknown)
              row(
                loc.limitOrderDetailsStatus,
                limitOrderStatusText(context, order.status),
              ),
            row(
              loc.limitOrdersTargetPrice,
              FormatAmount.fiat(order.limitPrice, order.currencyCode),
            ),
            if (order.estimatedBtcAmount > 0) ...[
              row(
                loc.limitOrdersEstimatedBuyPrice,
                FormatAmount.fiat(
                  order.fiatAmount / order.estimatedBtcAmount,
                  order.currencyCode,
                ),
              ),
              row(
                loc.limitOrderDetailsEstimatedBitcoin,
                showAmounts
                    ? FormatAmount.btc(order.estimatedBtcAmount)
                    : hidden,
              ),
            ],
            if (order.address.trim().isNotEmpty)
              copy(loc.limitOrderDetailsAddress, order.address),
            row(
              loc.limitOrderDetailsExpires,
              dateFormat.format(order.expiresAt.toLocal()),
            ),
          ],
        ),
        if (problem != null) ...[
          const Gap(12),
          BullNotice(body: problem, tone: BullNoticeTone.error, tinted: true),
        ],
      ],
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
