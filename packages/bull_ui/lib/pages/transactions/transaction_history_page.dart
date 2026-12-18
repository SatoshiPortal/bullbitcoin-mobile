import 'dart:ui' show SemanticsRole;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../src/animations/bull_refresh_mark.dart';
import '../overview/wallet_refresh_body.dart';

enum TransactionHistoryDirection { incoming, outgoing, transfer, exchange }

/// Resolved labels and presentation for a row. The amount and notes are slots
/// so the app can retain its amount preferences and label rendering.
class TransactionHistoryRowData {
  final Key key;
  final TransactionHistoryDirection direction;
  final bool isOngoing;
  final Color networkColor;
  final String networkLabel;
  final Widget? amount;
  final int? signedSats;
  final String? amountLabel;
  final List<Widget> labels;
  final TransactionHistoryStatusData status;
  final VoidCallback onTap;

  const TransactionHistoryRowData({
    required this.key,
    required this.direction,
    required this.networkColor,
    required this.networkLabel,
    this.amount,
    this.signedSats,
    this.amountLabel,
    required this.status,
    required this.onTap,
    this.labels = const [],
    this.isOngoing = false,
  }) : assert(amount != null || signedSats != null || amountLabel != null);
}

class TransactionHistoryStatusData {
  final String label;
  final IconData? icon;
  final bool mutedIcon;
  final bool isFailed;

  /// Localized state when the visible label only gives the time.
  final String? stateLabel;

  const TransactionHistoryStatusData(
    this.label, {
    this.icon,
    this.mutedIcon = false,
    this.stateLabel,
    this.isFailed = false,
  });
}

typedef TransactionHistoryEmptyData = ({
  String title,
  String description,
  String receiveLabel,
  String buyLabel,
  VoidCallback onReceive,
  VoidCallback onBuy,
});

class TransactionHistoryRow extends StatelessWidget {
  final TransactionHistoryRowData data;
  final String? flatTitle;
  final String? flatSubtitle;
  final TransactionHistoryDirection? flatAmountDirection;
  final bool highlightPendingIncoming;
  final bool showFailedAmountSign;
  final bool showDivider;

  const TransactionHistoryRow(
    this.data, {
    super.key,
    this.flatTitle,
    this.flatSubtitle,
    this.flatAmountDirection,
    this.highlightPendingIncoming = false,
    this.showFailedAmountSign = false,
    this.showDivider = true,
  });

  static String _maskFiatLabel(String label, String hidden) {
    final space = label.lastIndexOf(' ');
    if (space <= 0 || space >= label.length - 1) return hidden;
    return '$hidden ${label.substring(space + 1)}';
  }

  @override
  Widget build(BuildContext context) {
    if (flatTitle case final title?) return _buildFlat(context, title);
    final status = BullTransactionStatusRow(
      label: data.status.label,
      icon: data.status.icon,
      iconColor: data.status.mutedIcon ? context.bull.textMuted : null,
    );
    final stateLabel = data.status.stateLabel;
    final row = BullTransactionListItem(
      BullTransactionListItemData(
        icon: switch (data.direction) {
          TransactionHistoryDirection.incoming => Icons.arrow_downward,
          TransactionHistoryDirection.outgoing => Icons.arrow_upward,
          TransactionHistoryDirection.transfer => Icons.swap_vert_rounded,
          TransactionHistoryDirection.exchange => Icons.payments,
        },
        iconBackgroundColor: data.isOngoing
            ? context.bull.border.withValues(alpha: 0.3)
            : context.bull.surface,
        iconBorderColor: data.isOngoing
            ? context.bull.border.withValues(alpha: 0.5)
            : context.bull.border,
        amount: switch ((data.amount, data.signedSats, data.amountLabel)) {
          (final widget?, _, _) => widget,
          (_, final sats?, _) => BullAmount.signedSats(
            sats,
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
          ),
          (_, _, final label?) => BullText(
            BullAmountScope.maybeOf(context)?.snapshot.hideAmounts ?? true
                ? _maskFiatLabel(
                    label,
                    BullUiLocalizations.of(context).amountHidden,
                  )
                : label,
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
          ),
          _ => const SizedBox.shrink(),
        },
        labels: data.labels,
        networkLabel: data.networkLabel,
        networkColor: data.networkColor,
        status: stateLabel == null
            ? status
            : Semantics(label: stateLabel, child: status),
        onTap: data.onTap,
      ),
      key: data.key,
    );
    // Keep each action separate from the shared day heading and other rows.
    return Semantics(container: true, child: row);
  }

  Widget _buildFlat(BuildContext context, String title) {
    final colors = context.bull;
    final snapshot = BullAmountScope.maybeOf(context)?.snapshot;
    final hidden =
        snapshot == null || !snapshot.isReady || snapshot.hideAmounts;
    final failed = data.status.isFailed;
    final direction = flatAmountDirection ?? data.direction;
    final showDirection = !failed || showFailedAmountSign;
    final incoming =
        showDirection && direction == TransactionHistoryDirection.incoming;
    final outgoing =
        showDirection && direction == TransactionHistoryDirection.outgoing;
    final style = context.bullType.body.copyWith(fontWeight: FontWeight.w700);
    final amountColor = failed
        ? colors.textMuted
        : incoming &&
              !hidden &&
              (highlightPendingIncoming || data.status.stateLabel != null)
        ? colors.success
        : colors.text;
    final amount = switch ((data.amount, data.signedSats, data.amountLabel)) {
      (final child?, _, _) => child,
      (_, final sats?, _) => BullAmount.signedSats(
        outgoing
            ? -sats.abs()
            : direction == TransactionHistoryDirection.transfer
            ? sats
            : sats.abs(),
        interactive: false,
        showPositiveSign: incoming || outgoing,
        style: style,
        color: sats == 0 && !failed ? colors.text : amountColor,
        textAlign: TextAlign.end,
      ),
      (_, _, final label?) => Text(
        hidden
            ? _maskFiatLabel(
                label,
                BullUiLocalizations.of(context).amountHidden,
              )
            : '${incoming
                  ? '+'
                  : outgoing
                  ? '−'
                  : ''}$label',
        style: style.copyWith(color: amountColor),
        textAlign: TextAlign.end,
      ),
      _ => const SizedBox.shrink(),
    };
    final fittedAmount = data.amount != null
        ? amount
        : FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerEnd,
            child: amount,
          );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: style),
        Semantics(
          label: data.status.stateLabel,
          child: Text(
            flatSubtitle ?? data.status.label,
            style: context.bullType.caption.copyWith(
              color: failed ? colors.error : colors.textMuted,
            ),
          ),
        ),
        ...data.labels,
      ],
    );
    final large = MediaQuery.textScalerOf(context).scale(15) >= 24;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: data.onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: showDivider
                  ? Border(bottom: BorderSide(color: colors.outlineVariant))
                  : null,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: LayoutBuilder(
                  builder: (context, constraints) => large
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [details, const Gap(4), fittedAmount],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: details),
                            const Gap(12),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: constraints.maxWidth * .48,
                              ),
                              child: fittedAmount,
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class TransactionHistoryPage extends StatelessWidget {
  final String title;
  final String filterLabel;
  final String loadingMessage;
  final String pendingLabel;
  final String todayLabel;
  final String yesterdayLabel;
  final String emptyMessage;
  final TransactionHistoryEmptyData empty;
  final String? errorMessage;
  final bool hasActivity;
  final bool isFilterActive;

  /// Null means loading. Keys are the day buckets (epoch milliseconds).
  /// Resolve a day's rows only when that sliver child is built.
  final Map<int, List<WidgetBuilder>>? itemsByDay;
  final bool isSyncing;
  final Widget? notice;
  final Widget? listHeader;
  final VoidCallback onBack;
  final VoidCallback onFilter;
  final Future<void> Function() onRefresh;

  const TransactionHistoryPage({
    super.key,
    required this.title,
    required this.filterLabel,
    required this.loadingMessage,
    required this.pendingLabel,
    required this.todayLabel,
    required this.yesterdayLabel,
    required this.emptyMessage,
    required this.empty,
    required this.hasActivity,
    required this.isFilterActive,
    required this.itemsByDay,
    required this.onBack,
    required this.onFilter,
    required this.onRefresh,
    this.errorMessage,
    this.isSyncing = false,
    this.notice,
    this.listHeader,
  });

  @override
  Widget build(BuildContext context) {
    final failure = errorMessage;
    final notice = this.notice;
    final loading = itemsByDay == null && failure == null;
    final showEmpty =
        !loading && !hasActivity && failure == null && notice == null;
    final filter = hasActivity ? onFilter : null;
    final colors = context.bull;
    final body = WalletRefreshBody.pullOnly(
      onRefresh: onRefresh,
      slivers: [
        SliverToBoxAdapter(
          child: Semantics(
            label: loading ? loadingMessage : null,
            liveRegion: loading,
            role: loading ? SemanticsRole.loadingSpinner : null,
            excludeSemantics: true,
            child: BullFadingLinearProgress(
              trigger: loading || isSyncing,
              height: 3,
              backgroundColor: colors.surfaceContainer,
              foregroundColor: Theme.of(context).brightness == Brightness.dark
                  ? colors.primaryText
                  : colors.primary,
            ),
          ),
        ),
        if (failure != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: BullText(
                failure,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w500,
                ),
                color: context.bull.error,
              ),
            ),
          ),
        if (notice != null && failure == null)
          SliverToBoxAdapter(child: notice),
        if (loading)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: ExcludeSemantics(
                child: CustomPaint(
                  size: const Size(42, 42 / BullRefreshMark.aspectRatio),
                  painter: BullRefreshMark(
                    color: colors.onSurface,
                    ink: BullRefreshMark.solid,
                  ),
                ),
              ),
            ),
          )
        else if (showEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _EmptyActivity(empty),
          )
        else if (!loading && failure == null)
          BullTransactionsByDayList<WidgetBuilder>(
            itemsByDay: itemsByDay,
            itemBuilder: (context, buildRow) => buildRow(context),
            loadingMessage: loadingMessage,
            pendingLabel: pendingLabel,
            todayLabel: todayLabel,
            yesterdayLabel: yesterdayLabel,
            emptyMessage: emptyMessage,
            header: listHeader,
            sliver: true,
            flat: true,
            horizontalPadding: 16,
            groupGap: 0,
          ),
        if (!showEmpty && !loading)
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ),
      ],
    );
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        titleSpacing: 0,
        title: BullTopBar(
          title: title,
          onBack: onBack,
          trailing: _FilterAction(
            label: filterLabel,
            active: isFilterActive,
            onPressed: filter,
          ),
        ),
        backgroundColor: context.bull.onPrimary,
        elevation: 0,
      ),
      body: body,
      bottomNavigationBar: showEmpty ? _EmptyActivityActions(empty) : null,
    );
  }
}

class _FilterAction extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback? onPressed;

  const _FilterAction({
    required this.label,
    required this.active,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Semantics(
      button: true,
      label: label,
      enabled: onPressed != null,
      selected: active,
      onTap: onPressed,
      excludeSemantics: true,
      child: Stack(
        children: [
          IconButton(
            icon: const BullIcon(BullIcons.tune),
            color: colors.text,
            tooltip: label,
            onPressed: onPressed,
            style: IconButton.styleFrom(
              minimumSize: const Size.square(48),
              padding: const EdgeInsets.all(12),
              disabledForegroundColor: colors.outline,
            ),
          ),
          if (active)
            PositionedDirectional(
              end: 6,
              top: 6,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: const SizedBox.square(dimension: 8),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyActivity extends StatelessWidget {
  final TransactionHistoryEmptyData data;

  const _EmptyActivity(this.data);

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: context.bull.outline, width: 1.5),
                borderRadius: BorderRadius.circular(context.bullShapes.button),
              ),
              child: BullIcon(
                BullIcons.schedule,
                size: 24,
                color: context.bull.textMuted,
              ),
            ),
          ),
          const Gap(18),
          Semantics(
            header: true,
            child: Text(
              data.title,
              style: context.bullType.sheetTitle,
              textAlign: TextAlign.center,
            ),
          ),
          const Gap(10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Text(
              data.description,
              style: context.bullType.label.copyWith(
                fontWeight: FontWeight.w400,
                color: context.bull.textMuted,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    ),
  );
}

class _EmptyActivityActions extends StatelessWidget {
  final TransactionHistoryEmptyData data;

  const _EmptyActivityActions(this.data);

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.fromLTRB(20, 12, 20, 30),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullButton.primary(
          label: data.receiveLabel,
          onPressed: data.onReceive,
          iconData: BullIcons.arrowDownward,
          iconFirst: true,
          height: 54,
          uppercase: true,
          wrapLabel: true,
        ),
        const Gap(10),
        BullButton.secondary(
          label: data.buyLabel,
          onPressed: data.onBuy,
          height: 54,
          uppercase: true,
          wrapLabel: true,
        ),
      ],
    ),
  );
}
