import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';
import 'exchange_full_value_row.dart';

typedef ExchangeLimitOrderSummary = ({
  String? status,
  BullStatusTone statusTone,
  bool waiting,
  String targetPrice,
  String amount,
  String currency,
  String address,
  String created,
  String? problem,
});

/// The details, loading skeleton or read failure of a limit order.
final class ExchangeLimitOrderDetailsPage extends StatelessWidget {
  final bool loading;
  final bool busy;
  final ExchangeLimitOrderSummary? summary;
  final String? failure;
  final Widget? footer;
  final VoidCallback onBack;
  final VoidCallback? onRetry;
  final VoidCallback? onTechnical;

  const ExchangeLimitOrderDetailsPage({
    this.loading = false,
    this.busy = false,
    this.summary,
    this.failure,
    this.footer,
    this.onRetry,
    this.onTechnical,
    required this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final retry = onRetry;
    return BullPageShell(
      title: loc.detailsLimitOrder,
      onBack: onBack,
      progress: BullFadingLinearProgress(trigger: loading || busy),
      scrollable: false,
      applyHorizontalPadding: false,
      body: switch ((loading, failure, summary)) {
        (true, _, _) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
          child: BullDetailsSkeleton(
            loadingLabel: loc.detailsLoading,
            actionCount: 0,
          ),
        ),
        (_, final message?, _) => SingleChildScrollView(
          padding: const EdgeInsets.all(BullSpacing.page),
          child: BullNotice(body: message, tone: BullNoticeTone.error),
        ),
        (_, _, final order?) => _order(context, loc, order),
        _ => const SizedBox.shrink(),
      },
      footer: retry == null
          ? footer
          : BullActionStack(
              primary: BullStackAction(label: loc.retry, onPressed: retry),
            ),
    );
  }

  Widget _order(
    BuildContext context,
    ExchangeLocalizations loc,
    ExchangeLimitOrderSummary order,
  ) {
    final type = context.bullType;
    final status = order.status;
    final technical = onTechnical;
    BullDetailsTableItem row(String label, String value) =>
        BullDetailsTableItem(
          label: label,
          displayValue: value,
          mutedLabel: true,
        );
    return BullScrollableColumn(
      padding: const EdgeInsets.all(BullSpacing.page),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (order.waiting)
          const ExchangeLimitWaitingStatus()
        else if (status != null)
          Text(
            status,
            style: type.label.copyWith(
              fontWeight: FontWeight.w600,
              color: order.statusTone.textColor(context),
            ),
          ),
        const Gap(BullSpacing.sm),
        Text(order.targetPrice, style: type.bigAmount),
        const Gap(BullSpacing.lg),
        BullDetailsTable(
          framed: false,
          items: [
            row(loc.limitOrdersFiatAmount, order.amount),
            row(loc.exchangePayWith, loc.exchangeBalanceOf(order.currency)),
            if (order.address.trim().isNotEmpty)
              exchangeFullValueRow(
                context,
                loc.exchangeSendTo,
                order.address,
                showLongPressHint: false,
              ),
            row(loc.limitOrderDetailsCreated, order.created),
          ],
        ),
        if (order.problem case final message?) ...[
          const Gap(12),
          BullNotice(body: message, tone: BullNoticeTone.error),
        ],
        const Gap(BullSpacing.lg),
        if (technical != null)
          Center(
            child: BullTextLink(
              text: loc.limitOrderTechnicalDetails,
              bold: true,
              uppercase: true,
              textAlign: TextAlign.center,
              onTap: technical,
            ),
          ),
      ],
    );
  }
}

final class ExchangeLimitWaitingStatus extends StatelessWidget {
  const ExchangeLimitWaitingStatus({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const BullStatusDot(tone: BullStatusTone.warning),
      const Gap(BullSpacing.xs),
      Flexible(
        child: Text(
          ExchangeLocalizations.of(context).limitOrdersWaiting,
          style: context.bullType.label.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );
}

enum ExchangeLimitCancelAction { cancel, pending, recheck, unavailable }

final class ExchangeLimitDetailsActions extends StatelessWidget {
  final ExchangeLimitCancelAction cancelAction;
  final VoidCallback onCancel;
  final VoidCallback onRetry;
  final VoidCallback onSupport;
  final VoidCallback onDone;

  const ExchangeLimitDetailsActions({
    required this.cancelAction,
    required this.onCancel,
    required this.onRetry,
    required this.onSupport,
    required this.onDone,
    super.key,
  });

  static Future<bool> confirmCancellation(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return BullConfirmDialog.show(
      context,
      title: loc.limitOrderCancelTitle,
      message: loc.limitOrderCancelMessage,
      confirmLabel: loc.limitOrderCancel,
      cancelLabel: loc.limitOrderKeepIt,
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final cancel = switch (cancelAction) {
      ExchangeLimitCancelAction.cancel => BullStackAction(
        label: loc.limitOrderCancel,
        onPressed: onCancel,
      ),
      ExchangeLimitCancelAction.pending => BullStackAction(
        label: loc.limitOrderCancel,
        onPressed: null,
      ),
      ExchangeLimitCancelAction.recheck => BullStackAction(
        label: loc.exchangeStepCheckAgain,
        onPressed: onRetry,
      ),
      ExchangeLimitCancelAction.unavailable => null,
    };
    final support = BullStackAction(
      label: loc.detailsAskAboutOrder,
      onPressed: onSupport,
    );
    return BullActionStack(
      primary: cancel ?? support,
      secondary: [
        if (cancel != null)
          support
        else
          BullStackAction(label: loc.limitOrdersDone, onPressed: onDone),
      ],
    );
  }
}
