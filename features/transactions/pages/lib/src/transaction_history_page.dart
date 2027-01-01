import '../generated/l10n/transactions_localizations.dart';

import 'dart:ui' show SemanticsRole;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

enum TransactionHistoryDirection { incoming, outgoing, transfer, exchange }

/// The host provides a fiat quote styled for the line under a Bitcoin amount,
/// without linking this page package to the price feature.
typedef TransactionHistoryFiatBuilder = Widget Function(
  BuildContext context,
  TextStyle style,
);

/// Resolved labels and presentation for a row. The amount and notes are slots
/// so the app can retain its amount preferences and label rendering.
class TransactionHistoryRowData {
  final Key key;
  final TransactionHistoryDirection direction;
  final String networkLabel;
  final Widget? amount;
  final int? signedSats;
  final ({String magnitude, String code})? currencyAmount;

  /// Shows [signedSats] as Home does: the number without its unit, with this
  /// fiat quote under it.
  final TransactionHistoryFiatBuilder? fiat;
  final List<Widget> labels;
  final TransactionHistoryStatusData status;
  final VoidCallback onTap;

  const TransactionHistoryRowData({
    required this.key,
    required this.direction,
    required this.networkLabel,
    this.amount,
    this.signedSats,
    this.currencyAmount,
    this.fiat,
    required this.status,
    required this.onTap,
    this.labels = const [],
  }) : assert(amount != null || signedSats != null || currencyAmount != null);
}

class TransactionHistoryStatusData {
  final String label;
  final bool isFailed;

  /// Localized state when the visible label only gives the time.
  final String? stateLabel;

  const TransactionHistoryStatusData(
    this.label, {
    this.stateLabel,
    this.isFailed = false,
  });
}

typedef TransactionHistoryEmptyData = ({
  VoidCallback onReceive,
  VoidCallback onBuy,
});

class TransactionHistoryRow extends StatelessWidget {
  final TransactionHistoryRowData data;
  final String title;
  final String? subtitle;
  final TransactionHistoryDirection? amountDirection;
  final bool highlightPendingIncoming;
  final bool showFailedAmountSign;
  final bool showDivider;
  final VoidCallback? onStatusTap;

  const TransactionHistoryRow(
    this.data, {
    super.key,
    required this.title,
    this.subtitle,
    this.amountDirection,
    this.highlightPendingIncoming = false,
    this.showFailedAmountSign = false,
    this.showDivider = true,
    this.onStatusTap,
  });

  static Widget _bitcoinAmount(
    BuildContext context,
    int sats, {
    required bool showPositiveSign,
    required TextStyle style,
    required TransactionHistoryFiatBuilder? fiat,
  }) {
    if (fiat == null) {
      return BullAmount.signedSats(
        sats,
        interactive: false,
        showPositiveSign: showPositiveSign,
        style: style,
        textAlign: TextAlign.end,
      );
    }
    return BullAmount.signedSats(
      sats,
      interactive: false,
      contentBuilder: (context, unit, hidden) {
        final locale = bullDateLocale(context);
        final magnitude = bullSatsMagnitude(sats.abs(), unit, locale);
        final sign = hidden || sats == 0
            ? BullAmountSign.none
            : sats.isNegative
            ? BullAmountSign.debit
            : showPositiveSign
            ? BullAmountSign.credit
            : BullAmountSign.none;
        final text = bullSignedAmount(magnitude, sign, locale: locale);
        return Text(
          hidden ? TransactionsLocalizations.of(context).amountHidden : text,
          semanticsLabel: hidden
              ? BullUiLocalizations.of(context).amountHiddenSemantics
              : '$text ${unit.code}',
          style: style.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          textAlign: TextAlign.end,
          maxLines: 1,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final snapshot = BullAmountScope.maybeOf(context)?.snapshot;
    final hidden =
        snapshot == null || !snapshot.isReady || snapshot.hideAmounts;
    final failed = data.status.isFailed;
    final direction = amountDirection ?? data.direction;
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
    final fiat = data.fiat;
    final amount = switch ((
      data.amount,
      data.signedSats,
      data.currencyAmount,
    )) {
      (final child?, _, _) => child,
      (_, final sats?, _) => _bitcoinAmount(
        context,
        outgoing
            ? -sats.abs()
            : direction == TransactionHistoryDirection.transfer
            ? sats
            : sats.abs(),
        showPositiveSign: incoming || outgoing,
        style: style.copyWith(
          color: sats == 0 && !failed ? colors.text : amountColor,
        ),
        fiat: fiat,
      ),
      (_, _, (:final magnitude, :final code)) =>
        hidden
            ? Text(
                '${TransactionsLocalizations.of(context).amountHidden} $code',
                style: style.copyWith(color: amountColor),
                textAlign: TextAlign.end,
              )
            : BullAmountText(
                amount: bullSignedAmount(
                  magnitude,
                  incoming
                      ? BullAmountSign.credit
                      : outgoing
                      ? BullAmountSign.debit
                      : BullAmountSign.none,
                  locale: Localizations.localeOf(context).toString(),
                ),
                unit: code,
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
    final amountColumn =
        data.amount != null || fiat == null || data.signedSats == null
        ? fittedAmount
        : Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              fittedAmount,
              const Gap(2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: fiat(
                  context,
                  context.bullType.caption.copyWith(
                    color: colors.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          );
    final statusAction = onStatusTap;
    final statusLabel = subtitle ?? data.status.label;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: style),
        if (statusAction == null)
          Semantics(
            label: data.status.stateLabel,
            child: Text(
              statusLabel,
              style: context.bullType.caption.copyWith(
                color: failed ? colors.error : colors.textMuted,
              ),
            ),
          ),
        ...data.labels,
      ],
    );
    final large = MediaQuery.textScalerOf(context).scale(15) >= 24;
    final row = MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: data.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: LayoutBuilder(
                builder: (context, constraints) => large
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [details, const Gap(4), amountColumn],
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
                            child: amountColumn,
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: showDivider
            ? Border(bottom: BorderSide(color: colors.outlineVariant))
            : null,
      ),
      child: statusAction == null
          ? row
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                row,
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: statusAction,
                    style: TextButton.styleFrom(
                      minimumSize: const Size.square(48),
                      tapTargetSize: MaterialTapTargetSize.padded,
                      padding: EdgeInsets.zero,
                      foregroundColor: failed
                          ? colors.error
                          : colors.primaryText,
                      textStyle: context.bullType.caption.copyWith(
                        decoration: TextDecoration.underline,
                      ),
                    ),
                    child: Semantics(
                      label: data.status.stateLabel,
                      child: Text(statusLabel),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class TransactionHistoryPage extends StatelessWidget {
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
    final loc = TransactionsLocalizations.of(context);
    final failure = errorMessage;
    final notice = this.notice;
    final loading = itemsByDay == null && failure == null;
    final showEmpty =
        !loading && !hasActivity && failure == null && notice == null;
    final filter = hasActivity ? onFilter : null;
    final body = BullRefreshBody.pullOnly(
      onRefresh: onRefresh,
      slivers: [
        SliverToBoxAdapter(
          child: Semantics(
            label: loading ? loc.transactionListLoadingTransactions : null,
            liveRegion: loading,
            role: loading ? SemanticsRole.loadingSpinner : null,
            excludeSemantics: true,
            child: BullFadingLinearProgress(trigger: loading || isSyncing),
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
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: BullSpacing.md),
              child: ExcludeSemantics(child: BullTransactionListShimmer()),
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
            loadingMessage: loc.transactionListLoadingTransactions,
            pendingLabel: loc.transactionListPending,
            todayLabel: loc.transactionListToday,
            yesterdayLabel: loc.transactionListYesterday,
            emptyMessage: isFilterActive
                ? loc.activityNoMatches
                : loc.transactionListNoTransactions,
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
          title: loc.activityTitle,
          onBack: onBack,
          trailing: BullFilterButton(active: isFilterActive, onPressed: filter),
        ),
        backgroundColor: context.bull.onPrimary,
        elevation: 0,
      ),
      body: body,
      bottomNavigationBar: showEmpty ? _EmptyActivityActions(empty) : null,
    );
  }
}

class _EmptyActivity extends StatelessWidget {
  final TransactionHistoryEmptyData data;

  const _EmptyActivity(this.data);

  @override
  Widget build(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return Center(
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
                  borderRadius: BorderRadius.circular(
                    context.bullShapes.button,
                  ),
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
                loc.activityEmptyTitle,
                style: context.bullType.sheetTitle,
                textAlign: TextAlign.center,
              ),
            ),
            const Gap(10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Text(
                loc.activityEmptyBody,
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
}

class _EmptyActivityActions extends StatelessWidget {
  final TransactionHistoryEmptyData data;

  const _EmptyActivityActions(this.data);

  @override
  Widget build(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 12, 20, 30),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullButton.primary(
            label: loc.activityReceive,
            onPressed: data.onReceive,
            iconData: BullIcons.arrowDownward,
            iconFirst: true,
            height: 54,
            uppercase: true,
            wrapLabel: true,
          ),
          const Gap(10),
          BullButton.secondary(
            label: loc.activityEmptyBuy,
            onPressed: data.onBuy,
            height: 54,
            uppercase: true,
            wrapLabel: true,
          ),
        ],
      ),
    );
  }
}
