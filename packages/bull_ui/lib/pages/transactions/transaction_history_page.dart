import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'transaction_filter_chip.dart';

enum TransactionHistoryDirection { incoming, outgoing, transfer, exchange }

typedef TransactionHistoryRowBuilder = TransactionHistoryRowData Function(
  BuildContext context,
);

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

  /// Localized state when the visible label only gives the time.
  final String? stateLabel;

  const TransactionHistoryStatusData(
    this.label, {
    this.icon,
    this.mutedIcon = false,
    this.stateLabel,
  });
}

class TransactionHistoryFilterData {
  final String title;
  final bool isSelected;
  final VoidCallback onTap;

  const TransactionHistoryFilterData({
    required this.title,
    required this.isSelected,
    required this.onTap,
  });
}

class TransactionHistoryRow extends StatelessWidget {
  final TransactionHistoryRowData data;
  final String? flatTitle;
  final String? flatSubtitle;
  final Color? flatStatusColor;
  final VoidCallback? onFlatStatusTap;

  const TransactionHistoryRow(
    this.data, {
    super.key,
    this.flatTitle,
    this.flatSubtitle,
    this.flatStatusColor,
    this.onFlatStatusTap,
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
    final hidden =
        BullAmountScope.maybeOf(context)?.snapshot.hideAmounts ?? true;
    final style = context.bullType.body.copyWith(fontWeight: FontWeight.w700);
    final direction = data.direction;
    final incoming = direction == TransactionHistoryDirection.incoming;
    final outgoing = direction == TransactionHistoryDirection.outgoing;
    final amount = switch ((data.amount, data.signedSats, data.amountLabel)) {
      (final child?, _, _) => child,
      (_, final sats?, _) => BullAmount.signedSats(
        // Wallet-backed rows can carry a positive magnitude for either leg.
        incoming
            ? sats.abs()
            : outgoing
            ? -sats.abs()
            : sats,
        interactive: false,
        showPositiveSign: incoming || outgoing,
        textAlign: TextAlign.end,
        style: style.copyWith(
          color: incoming && sats != 0 && !hidden
              ? colors.success
              : colors.text,
        ),
      ),
      (_, _, final label?) => BullText(
        hidden
            ? _maskFiatLabel(
                label,
                BullUiLocalizations.of(context).amountHidden,
              )
            : label,
        style: style,
      ),
      _ => const SizedBox.shrink(),
    };
    final statusAction = onFlatStatusTap;
    final row = MergeSemantics(
      key: data.key,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: data.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final description = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: style),
                      if (statusAction == null)
                        Semantics(
                          label: data.status.stateLabel,
                          child: Text(
                            flatSubtitle ?? data.status.label,
                            style: context.bullType.caption.copyWith(
                              color: flatStatusColor ?? colors.textMuted,
                            ),
                          ),
                        ),
                      ...data.labels,
                    ],
                  );
                  final total = Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: amount,
                  );
                  return constraints.maxWidth <
                          MediaQuery.textScalerOf(context).scale(300)
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [description, const Gap(4), total],
                        )
                      : Row(
                          children: [
                            Expanded(child: description),
                            const Gap(8),
                            Expanded(child: total),
                          ],
                        );
                },
              ),
            ),
          ),
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: statusAction == null
          ? row
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row,
                TextButton(
                  onPressed: statusAction,
                  style: TextButton.styleFrom(
                    minimumSize: const Size.square(48),
                    tapTargetSize: MaterialTapTargetSize.padded,
                    padding: EdgeInsets.zero,
                    foregroundColor: flatStatusColor ?? colors.primaryText,
                    textStyle: context.bullType.caption.copyWith(
                      decoration: TextDecoration.underline,
                    ),
                  ),
                  child: Text(flatSubtitle ?? data.status.label),
                ),
              ],
            ),
    );
  }
}

class TransactionHistoryPage extends StatelessWidget {
  final String title;
  final String exportLabel;
  final String loadingMessage;
  final String pendingLabel;
  final String todayLabel;
  final String yesterdayLabel;
  final String emptyMessage;
  final String? errorMessage;
  final List<TransactionHistoryFilterData> filters;

  /// Null means loading. Keys are the day buckets (epoch milliseconds).
  /// Resolve a day's rows only when that sliver child is built.
  final Map<int, List<TransactionHistoryRowBuilder>>? itemsByDay;
  final bool isSyncing;
  final Widget? notice;
  final Widget? listHeader;
  final VoidCallback onBack;
  final VoidCallback onExport;
  final Future<void> Function() onRefresh;

  const TransactionHistoryPage({
    super.key,
    required this.title,
    required this.exportLabel,
    required this.loadingMessage,
    required this.pendingLabel,
    required this.todayLabel,
    required this.yesterdayLabel,
    required this.emptyMessage,
    required this.filters,
    required this.itemsByDay,
    required this.onBack,
    required this.onExport,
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
    final body = BullPullableBody(
      onRefresh: onRefresh,
      slowPlane: SingleChildScrollView(
        scrollDirection: .horizontal,
        // 3 + the 48 dp chip targets keep the 8 dp around each 38 dp chip.
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 3.0),
        child: Row(
          children: [
            for (final filter in filters)
              Padding(
                padding: const EdgeInsets.only(right: 8.0),
                child: TransactionFilterChip(
                  title: filter.title,
                  isSelected: filter.isSelected,
                  onTap: filter.onTap,
                ),
              ),
          ],
        ),
      ),
      slivers: [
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
        if (notice != null) SliverToBoxAdapter(child: notice),
        const SliverToBoxAdapter(child: Gap(16.0)),
        BullTransactionsByDayList<TransactionHistoryRowBuilder>(
          itemsByDay: itemsByDay,
          itemBuilder: (context, buildRow) {
            final data = buildRow(context);
            return TransactionHistoryRow(data, key: data.key);
          },
          loadingMessage: loadingMessage,
          pendingLabel: pendingLabel,
          todayLabel: todayLabel,
          yesterdayLabel: yesterdayLabel,
          emptyMessage: emptyMessage,
          errorMessage: failure,
          header: failure == null ? listHeader : null,
          sliver: true,
        ),
      ],
    );
    return BullRefreshIndicator.shareProgress(
      child: Scaffold(
        appBar: AppBar(
          forceMaterialTransparency: true,
          automaticallyImplyLeading: false,
          titleSpacing: 0,
          title: BullTopBar(
            title: title,
            onBack: onBack,
            actionIcon: Icons.file_download,
            actionTooltip: exportLabel,
            onAction: onExport,
          ),
          backgroundColor: context.bull.onPrimary,
          elevation: 0,
        ),
        body: Stack(
          children: [
            body,
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: BullFadingLinearProgress(trigger: isSyncing),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
