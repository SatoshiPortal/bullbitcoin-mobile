import 'package:bull_ui/bull_ui.dart';

/// A named figure with an optional caption, such as one currency's volume
/// with its trade count, or one biller's total.
typedef ExchangeStatRow = ({String label, String? caption, String value});

typedef ExchangeStatisticsData = ({
  String? asOf,
  String buySellRatio,
  List<ExchangeStatRow> buy,
  List<ExchangeStatRow> sell,
  List<ExchangeStatRow> total,
  List<ExchangeStatRow> billers,
});

typedef ExchangeStatisticsCopy = ({
  String buySellRatioDesc,
  String buy,
  String sell,
  String buyVolumeDesc,
  String sellVolumeDesc,
  String totalVolume,
  String billerStats,
});

class ExchangeStatisticsPage extends StatelessWidget {
  final String title;
  final String retry;
  final String noData;
  final ExchangeStatisticsData? data;
  final ExchangeStatisticsCopy copy;
  final bool loading;
  final String? error;
  final VoidCallback onBack;
  final VoidCallback onRetry;

  const ExchangeStatisticsPage({
    required this.title,
    required this.retry,
    required this.noData,
    this.data,
    required this.copy,
    this.loading = false,
    this.error,
    required this.onBack,
    required this.onRetry,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack,
    progress: BullFadingLinearProgress(
      trigger: loading,
      backgroundColor: context.bull.surface,
      foregroundColor: context.bull.primary,
    ),
    body: _content(context),
  );

  Widget _content(BuildContext context) {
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
          BullButton.secondary(label: retry, onPressed: onRetry),
        ],
      );
    }
    final state = data;
    if (state == null) {
      return Padding(
        padding: const EdgeInsets.only(top: BullSpacing.lg),
        child: Text(
          noData,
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
                copy.buySellRatioDesc,
                style: type.body.copyWith(color: colors.textMuted),
              ),
            ],
          ),
        ),
        const Gap(BullSpacing.md),
        _OrderStats(state: state, copy: copy),
        if (state.total.isNotEmpty) ...[
          const Gap(BullSpacing.lg),
          BullSectionHeader(title: copy.totalVolume),
          _StatList(rows: state.total),
        ],
        if (state.billers.isNotEmpty) ...[
          const Gap(BullSpacing.lg),
          BullSectionHeader(title: copy.billerStats),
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
  final ExchangeStatisticsCopy copy;

  const _OrderStats({required this.state, required this.copy});

  @override
  State<_OrderStats> createState() => _OrderStatsState();
}

final class _OrderStatsState extends State<_OrderStats> {
  bool _sell = false;

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    final rows = _sell ? widget.state.sell : widget.state.buy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullTabs(
          items: [copy.buy, copy.sell],
          selected: _sell ? copy.sell : copy.buy,
          onSelected: (value) => setState(() => _sell = value == copy.sell),
        ),
        const Gap(BullSpacing.sm),
        if (rows.isNotEmpty) _StatList(rows: rows),
        const Gap(BullSpacing.xs),
        Text(
          _sell ? copy.sellVolumeDesc : copy.buyVolumeDesc,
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
          value: row.value,
          density: BullListRowDensity.compact,
        ),
    ],
  );
}
