import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../activity/pending_transaction_page.dart';

typedef TransactionDetailsAction = ({String label, VoidCallback? onPressed});

typedef TransactionDetailsHeroData = ({
  String magnitude,
  String? unit,
  BullAmountSign sign,
  bool muted,
  String? fiat,
  String? status,
  BullStatusTone statusTone,
  String? unitTooltip,
  VoidCallback? onToggleUnit,
});

sealed class TransactionDetailsRowItem {
  final String label;
  final bool wideLabel;

  const TransactionDetailsRowItem({
    required this.label,
    this.wideLabel = false,
  });
}

final class TransactionDetailsTextRow extends TransactionDetailsRowItem {
  final String value;
  final BullStatusTone? tone;
  final bool singleLine;

  const TransactionDetailsTextRow({
    required super.label,
    required this.value,
    this.tone,
    this.singleLine = false,
    super.wideLabel = false,
  });
}

final class TransactionDetailsWidgetRow extends TransactionDetailsRowItem {
  final Widget value;

  const TransactionDetailsWidgetRow({
    required super.label,
    required this.value,
    super.wideLabel = false,
  });
}

/// Shared row layout used by both app transaction details and atlas frames.
class TransactionDetailsViewRow extends StatelessWidget {
  final String label;
  final Widget value;
  final bool wideLabel;

  const TransactionDetailsViewRow({
    super.key,
    required this.label,
    required this.value,
    this.wideLabel = false,
  });

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.bull.border)),
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BullSizes.touchTarget),
      child: Row(
        children: [
          Flexible(
            flex: wideLabel ? 3 : 2,
            fit: FlexFit.tight,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.bullType.body.copyWith(
                  color: context.bull.textMuted,
                ),
              ),
            ),
          ),
          const Gap(BullSpacing.sm),
          Flexible(
            flex: wideLabel ? 2 : 3,
            fit: FlexFit.tight,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: value,
            ),
          ),
        ],
      ),
    ),
  );
}

class TransactionDetailsRowsList extends StatelessWidget {
  final List<TransactionDetailsRowItem> items;

  const TransactionDetailsRowsList({super.key, required this.items});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final item in items)
        switch (item) {
          TransactionDetailsTextRow(
            :final label,
            :final value,
            :final tone,
            :final singleLine,
            :final wideLabel,
          ) =>
            TransactionDetailsViewRow(
              label: label,
              wideLabel: wideLabel,
              value: Text(
                value,
                textAlign: TextAlign.end,
                maxLines: singleLine ? 1 : null,
                overflow: singleLine ? TextOverflow.ellipsis : null,
                style: context.bullType.body.copyWith(
                  color: tone?.textColor(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          TransactionDetailsWidgetRow(
            :final label,
            :final value,
            :final wideLabel,
          ) =>
            TransactionDetailsViewRow(
              label: label,
              wideLabel: wideLabel,
              value: value,
            ),
        },
    ],
  );
}

/// Shared IndexedStack switcher between payment status and transaction details,
/// preserving scroll state and ticker mode across both app and atlas.
class TransactionDetailsStatusSwitcher extends StatelessWidget {
  final bool showingStatus;
  final bool awaitingInitialStatus;
  final String statusTitle;
  final String loadingLabel;
  final VoidCallback? onClose;
  final TransactionPaymentStatusData? statusData;
  final Widget? statusBottom;
  final TransactionDetailsAction? detailsAction;
  final Widget details;

  const TransactionDetailsStatusSwitcher({
    super.key,
    required this.showingStatus,
    required this.statusTitle,
    required this.loadingLabel,
    required this.details,
    this.awaitingInitialStatus = false,
    this.onClose,
    this.statusData,
    this.statusBottom,
    this.detailsAction,
  });

  @override
  Widget build(BuildContext context) {
    final showStatusTab = showingStatus || awaitingInitialStatus;
    return IndexedStack(
      sizing: StackFit.expand,
      index: showStatusTab ? 0 : 1,
      children: [
        TickerMode(
          enabled: showStatusTab,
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
                            title: statusTitle,
                            onAction: onClose,
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: BullSpacing.page,
                            ),
                            child: BullStatusSkeleton(
                              loadingLabel: loadingLabel,
                              stepCount: 3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : switch (statusData) {
                  final data? => Column(
                    children: [
                      Expanded(
                        child: MediaQuery.removePadding(
                          context: context,
                          removeBottom: true,
                          child: TransactionPaymentStatus(
                            data: data,
                            onClose: onClose,
                            bottom: statusBottom,
                          ),
                        ),
                      ),
                      if (detailsAction case final action?)
                        BullActionBarSurface(
                          onScene: true,
                          child: BullActionStack(
                            primary: BullStackAction(
                              label: action.label,
                              onPressed: action.onPressed,
                            ),
                          ),
                        ),
                    ],
                  ),
                  null => const SizedBox.shrink(),
                },
        ),
        TickerMode(enabled: !showStatusTab, child: details),
      ],
    );
  }
}

/// Shared presentation shell for transaction details, orders, order swaps,
/// Payjoin sessions, and pending broadcasts.
class TransactionDetailsViewPage extends StatelessWidget {
  final String title;
  final VoidCallback? onClose;
  final bool fromHistory;
  final bool busy;
  final bool loading;
  final String loadingLabel;
  final String? errorMessage;
  final String? retryLabel;
  final VoidCallback? onRetry;
  final Future<void> Function() onRefresh;
  final TransactionDetailsHeroData? hero;
  final List<TransactionDetailsRowItem> rows;
  final List<Widget> extras;
  final List<TransactionDetailsAction> actions;

  const TransactionDetailsViewPage({
    super.key,
    required this.title,
    required this.onClose,
    required this.fromHistory,
    required this.onRefresh,
    this.busy = false,
    this.loading = false,
    this.loadingLabel = '',
    this.errorMessage,
    this.retryLabel,
    this.onRetry,
    this.hero,
    this.rows = const [],
    this.extras = const [],
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final heroWidget = switch (hero) {
      final data? => BullAmountHero(
        amount: data.magnitude,
        unit: data.unit,
        sign: data.sign,
        muted: data.muted,
        fiat: data.fiat,
        status: data.status,
        statusTone: data.statusTone,
        unitTooltip: data.unitTooltip,
        onUnitTap: data.onToggleUnit,
      ),
      null => null,
    };
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        forceMaterialTransparency: true,
        flexibleSpace: TransactionDetailsTopBar(
          title: title,
          onClose: onClose,
          fromHistory: fromHistory,
        ),
        bottom: busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: SafeArea(
        bottom: actions.isEmpty,
        child: switch ((loading, errorMessage)) {
          (true, _) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
            child: BullDetailsSkeleton(loadingLabel: loadingLabel),
          ),
          (_, final error?) => Padding(
            padding: const EdgeInsets.all(BullSpacing.lg),
            child: Center(
              child: BullErrorState(
                message: error,
                retryLabel: retryLabel ?? '',
                onRetry: onRetry,
              ),
            ),
          ),
          _ => BullRefreshIndicator(
            onRefresh: onRefresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                BullSpacing.md,
                BullSpacing.page,
                BullSpacing.lg,
              ),
              children: [
                if (heroWidget != null) ...[
                  heroWidget,
                  const Gap(BullSpacing.lg),
                ],
                TransactionDetailsRowsList(items: rows),
                ...extras,
              ],
            ),
          ),
        },
      ),
      bottomNavigationBar: actions.isEmpty
          ? null
          : BullActionBarSurface(
              onScene: false,
              child: BullActionStack(
                primary: BullStackAction(
                  label: actions.first.label,
                  onPressed: actions.first.onPressed,
                ),
                secondary: [
                  for (final action in actions.skip(1))
                    BullStackAction(
                      label: action.label,
                      onPressed: action.onPressed,
                    ),
                ],
              ),
            ),
    );
  }
}

class TransactionDetailsTopBar extends StatelessWidget {
  final String title;
  final bool fromHistory;
  final VoidCallback? onClose;

  const TransactionDetailsTopBar({
    super.key,
    required this.title,
    required this.fromHistory,
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final close = onClose;
    return Stack(
      fit: StackFit.expand,
      children: [
        BullTopBar(
          title: title,
          onBack: fromHistory ? null : close,
          trailing: fromHistory && close != null
              ? const SizedBox.square(dimension: BullSizes.touchTarget)
              : null,
        ),
        if (fromHistory && close != null)
          PositionedDirectional(
            start: 8,
            bottom: 8,
            child: SizedBox.square(
              dimension: BullSizes.touchTarget,
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: close,
                color: context.bull.text,
                icon: const BullGlyph(BullGlyphShape.close),
              ),
            ),
          ),
      ],
    );
  }
}
