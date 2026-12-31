import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';

/// A named figure with an optional caption, such as one currency's volume
/// with its trade count, or one biller's total.
typedef ExchangeStatRow = ({
  String label,
  String? caption,
  String value,
  String? unit,
  ({String magnitude, String code})? average,
});

typedef ExchangeStatisticsData = ({
  String? asOf,
  String buySellRatio,
  List<ExchangeStatRow> buy,
  List<ExchangeStatRow> sell,
  List<ExchangeStatRow> total,
  List<ExchangeStatRow> billers,
});

class ExchangeStatisticsPage extends StatelessWidget {
  final ExchangeStatisticsData? data;
  final bool loading;
  final String? error;
  final VoidCallback onBack;
  final VoidCallback onRetry;

  const ExchangeStatisticsPage({
    this.data,
    this.loading = false,
    this.error,
    required this.onBack,
    required this.onRetry,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: ExchangeLocalizations.of(context).exchangeStatisticsTitle,
    onBack: onBack,
    progress: BullFadingLinearProgress(trigger: loading),
    body: _content(context),
  );

  Widget _content(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final colors = context.bull;
    final type = context.bullType;
    if (loading && data == null) return const SizedBox.shrink();
    if (error case final error?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.lg),
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              textAlign: TextAlign.center,
              style: type.body.copyWith(color: colors.error),
            ),
          ),
          const Gap(BullSpacing.md),
          BullButton.secondary(label: loc.retry, onPressed: onRetry),
        ],
      );
    }
    final state = data;
    if (state == null) {
      return Padding(
        padding: const EdgeInsets.only(top: BullSpacing.lg),
        child: Text(
          loc.exchangeStatisticsNoData,
          textAlign: TextAlign.center,
          style: type.body.copyWith(color: colors.textMuted),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.asOf case final asOf?)
          Text(asOf, style: type.caption.copyWith(color: colors.textMuted)),
        const Gap(BullSpacing.sm),
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                state.buySellRatio,
                style: type.bigAmount.copyWith(color: colors.text),
              ),
              Text(
                loc.exchangeStatisticsBuySellRatioDesc,
                style: type.body.copyWith(color: colors.textMuted),
              ),
            ],
          ),
        ),
        const Gap(BullSpacing.md),
        _OrderStats(state: state),
        if (state.total.isNotEmpty) ...[
          const Gap(BullSpacing.lg),
          BullSectionHeader(title: loc.exchangeStatisticsTotalVolume),
          _StatList(rows: state.total),
        ],
        if (state.billers.isNotEmpty) ...[
          const Gap(BullSpacing.lg),
          BullSectionHeader(title: loc.exchangeStatisticsBillerStats),
          _StatList(rows: state.billers),
        ],
        const Gap(BullSpacing.lg),
      ],
    );
  }
}

/// Buy and sell figures behind one switch, as the prototype's tabs.
final class _OrderStats extends StatefulWidget {
  final ExchangeStatisticsData state;
  const _OrderStats({required this.state});

  @override
  State<_OrderStats> createState() => _OrderStatsState();
}

final class _OrderStatsState extends State<_OrderStats> {
  bool _sell = false;

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final buy = loc.exchangeBuyTitle;
    final sell = loc.exchangeSellTitle;
    final rows = _sell ? widget.state.sell : widget.state.buy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullTabs(
          items: [buy, sell],
          selected: _sell ? sell : buy,
          onSelected: (value) => setState(() => _sell = value == sell),
        ),
        const Gap(BullSpacing.sm),
        if (rows.isNotEmpty) _StatList(rows: rows),
        const Gap(BullSpacing.xs),
        Text(
          _sell
              ? loc.exchangeStatisticsSellVolumeDesc
              : loc.exchangeStatisticsBuyVolumeDesc,
          style: context.bullType.caption.copyWith(
            color: context.bull.textMuted,
          ),
        ),
      ],
    );
  }
}

/// The prototype's compact list: label and caption on the left, the figure
/// on the right.
final class _StatList extends StatelessWidget {
  final List<ExchangeStatRow> rows;

  const _StatList({required this.rows});

  @override
  Widget build(BuildContext context) => BullListGroup(
    children: [
      for (final row in rows)
        BullListRow(
          title: row.label,
          subtitle: row.caption,
          subtitleWidget: switch (row.average) {
            (:final magnitude, :final code) => BullAmountText(
              amount: _averageCaption(context, row.caption, magnitude),
              unit: code,
              semanticsLabel: _averageCaption(
                context,
                row.caption,
                '$magnitude $code',
              ),
            ),
            null => null,
          },
          value: row.unit == null ? row.value : null,
          valueWidget: switch (row.unit) {
            final unit? => BullAmountText(amount: row.value, unit: unit),
            null => null,
          },
          density: BullListRowDensity.compact,
        ),
    ],
  );

  String _averageCaption(BuildContext context, String? count, String value) {
    final average = ExchangeLocalizations.of(context)
        .exchangeStatisticsAverage(value);
    return count == null ? average : '$count · $average';
  }
}
