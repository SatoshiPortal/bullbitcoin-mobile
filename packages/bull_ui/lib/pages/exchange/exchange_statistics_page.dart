import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ExchangeBillerStat = ({
  String displayName,
  String formattedAmount,
  int tradeCount,
});

typedef ExchangeStatisticsData = ({
  String? asOf,
  String buySellRatio,
  List<String> formattedBuyVolume,
  List<String> buyTradeCounts,
  List<String> formattedAvgBuyPrice,
  List<String> formattedSellVolume,
  List<String> sellTradeCounts,
  List<String> formattedAvgSellPrice,
  List<String> formattedTotalVolume,
  String? billerCurrency,
  List<ExchangeBillerStat> billerStats,
});

typedef ExchangeStatisticsCopy = ({
  String orderStats,
  String buySellRatio,
  String buySellRatioDesc,
  String buyStats,
  String volume,
  String buyVolumeDesc,
  String tradeCount,
  String buyTradeCountDesc,
  String averagePrice,
  String buyAvgPriceDesc,
  String sellStats,
  String sellVolumeDesc,
  String sellTradeCountDesc,
  String sellAvgPriceDesc,
  String totalVolume,
  String totalVolumeDesc,
  String billerStats,
  String totalAmount,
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
  Widget build(BuildContext context) {
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(title: title, onBack: onBack),
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    return Column(
      children: [
        BullFadingLinearProgress(
          trigger: loading,
          backgroundColor: context.bull.surface,
          foregroundColor: context.bull.primary,
        ),
        Expanded(child: _buildContent(context)),
      ],
    );
  }

  Widget _buildContent(BuildContext context) {
    if (loading && data == null) {
      return const SizedBox.shrink();
    }

    if (error case final error?) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            BullText(
              error,
              style: context.bullType.body.copyWith(color: context.bull.error),
            ),
            const Gap(BullSpacing.md),
            BullButton.secondary(label: retry, onPressed: onRetry),
          ],
        ),
      );
    }

    final state = data;
    if (state == null) {
      return Center(
        child: BullText(
          noData,
          style: context.bullType.body.copyWith(color: context.bull.outline),
        ),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(BullSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (state.asOf case final asOf?) ...[
                BullText(
                  asOf,
                  style: context.bullType.label
                      .copyWith(fontWeight: FontWeight.w400)
                      .copyWith(color: context.bull.outline),
                ),
                const Gap(BullSpacing.md),
              ],
              _OrderStatsSection(state: state, copy: copy),
              const Gap(BullSpacing.lg),
              if (state.billerStats.isNotEmpty)
                _BillerStatsSection(state: state, copy: copy),
            ],
          ),
        ),
      ),
    );
  }
}

class _OrderStatsSection extends StatelessWidget {
  const _OrderStatsSection({required this.state, required this.copy});

  final ExchangeStatisticsData state;
  final ExchangeStatisticsCopy copy;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(copy.orderStats),
        const Gap(BullSpacing.md),
        _MultiValueStatCard(
          title: copy.buySellRatio,
          description: copy.buySellRatioDesc,
          values: [state.buySellRatio],
          icon: Icons.compare_arrows,
        ),
        const Gap(BullSpacing.sm),
        _StatSectionCard(
          title: copy.buyStats,
          icon: Icons.arrow_downward,
          iconColor: context.bull.success,
          stats: [
            _StatRow(
              label: copy.volume,
              values: state.formattedBuyVolume,
              description: copy.buyVolumeDesc,
            ),
            _StatRow(
              label: copy.tradeCount,
              values: state.buyTradeCounts,
              description: copy.buyTradeCountDesc,
            ),
            _StatRow(
              label: copy.averagePrice,
              values: state.formattedAvgBuyPrice,
              description: copy.buyAvgPriceDesc,
            ),
          ],
        ),
        const Gap(BullSpacing.sm),
        _StatSectionCard(
          title: copy.sellStats,
          icon: Icons.arrow_upward,
          iconColor: context.bull.error,
          stats: [
            _StatRow(
              label: copy.volume,
              values: state.formattedSellVolume,
              description: copy.sellVolumeDesc,
            ),
            _StatRow(
              label: copy.tradeCount,
              values: state.sellTradeCounts,
              description: copy.sellTradeCountDesc,
            ),
            _StatRow(
              label: copy.averagePrice,
              values: state.formattedAvgSellPrice,
              description: copy.sellAvgPriceDesc,
            ),
          ],
        ),
        const Gap(BullSpacing.sm),
        _MultiValueStatCard(
          title: copy.totalVolume,
          description: copy.totalVolumeDesc,
          values: state.formattedTotalVolume,
          icon: Icons.trending_up,
        ),
      ],
    );
  }
}

class _StatisticsCard extends StatelessWidget {
  const _StatisticsCard({required this.child, this.margin});

  final Widget child;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: margin,
      padding: const EdgeInsets.all(BullSpacing.md),
      decoration: BoxDecoration(
        color: context.bull.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
        boxShadow: [
          BoxShadow(
            color: context.bull.overlay.withValues(alpha: 0.05),
            spreadRadius: 1,
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.values, this.description});

  final String label;
  final List<String> values;
  final String? description;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BullText(
                  label,
                  style: context.bullType.body.copyWith(
                    color: context.bull.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (description case final description?) ...[
                  const Gap(2),
                  BullText(
                    description,
                    style: context.bullType.caption.copyWith(
                      color: context.bull.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Gap(BullSpacing.md),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: values
                .map(
                  (value) => BullText(
                    value,
                    style: context.bullType.body.copyWith(
                      color: context.bull.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}

class _MultiValueStatCard extends StatelessWidget {
  const _MultiValueStatCard({
    required this.title,
    required this.values,
    required this.icon,
    this.description,
  });

  final String title;
  final List<String> values;
  final IconData icon;
  final String? description;

  @override
  Widget build(BuildContext context) {
    return _StatisticsCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.bull.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(context.bullShapes.card),
            ),
            child: Icon(icon, color: context.bull.primary, size: 24),
          ),
          const Gap(BullSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BullText(
                  title,
                  style: context.bullType.label
                      .copyWith(fontWeight: FontWeight.w400)
                      .copyWith(color: context.bull.textMuted),
                ),
                const Gap(BullSpacing.xxs),
                ...values.map(
                  (value) => BullText(
                    value,
                    style: context.bullType.subtitle
                        .copyWith(fontWeight: FontWeight.w400)
                        .copyWith(
                          color: context.bull.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                if (description case final description?) ...[
                  const Gap(6),
                  BullText(
                    description,
                    style: context.bullType.caption.copyWith(
                      color: context.bull.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatSectionCard extends StatelessWidget {
  const _StatSectionCard({
    required this.title,
    required this.icon,
    required this.iconColor,
    required this.stats,
  });

  final String title;
  final IconData icon;
  final Color iconColor;
  final List<Widget> stats;

  @override
  Widget build(BuildContext context) {
    return _StatisticsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 20),
              const Gap(BullSpacing.xs),
              Semantics(
                header: true,
                child: BullText(
                  title,
                  style: context.bullType.label.copyWith(
                    color: context.bull.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const Gap(BullSpacing.sm),
          const Divider(height: 1),
          const Gap(BullSpacing.sm),
          ...stats,
        ],
      ),
    );
  }
}

class _BillerStatsSection extends StatelessWidget {
  const _BillerStatsSection({required this.state, required this.copy});

  final ExchangeStatisticsData state;
  final ExchangeStatisticsCopy copy;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(copy.billerStats),
        if (state.billerCurrency case final currency?)
          BullText(
            currency,
            style: context.bullType.label
                .copyWith(fontWeight: FontWeight.w400)
                .copyWith(color: context.bull.textMuted),
          ),
        const Gap(BullSpacing.md),
        ...state.billerStats.map(
          (stat) => _BillerStatCard(stat: stat, copy: copy),
        ),
      ],
    );
  }
}

class _BillerStatCard extends StatelessWidget {
  const _BillerStatCard({required this.stat, required this.copy});

  final ExchangeBillerStat stat;
  final ExchangeStatisticsCopy copy;

  @override
  Widget build(BuildContext context) {
    return _StatisticsCard(
      margin: const EdgeInsets.only(bottom: BullSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BullText(
            stat.displayName,
            style: context.bullType.label.copyWith(
              color: context.bull.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Gap(BullSpacing.sm),
          Row(
            children: [
              Expanded(
                child: _buildStatItem(
                  context,
                  copy.totalAmount,
                  stat.formattedAmount,
                ),
              ),
              Expanded(
                child: _buildStatItem(
                  context,
                  copy.tradeCount,
                  stat.tradeCount.toString(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(BuildContext context, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BullText(
          label,
          style: context.bullType.label
              .copyWith(fontWeight: FontWeight.w400)
              .copyWith(color: context.bull.textMuted),
        ),
        const Gap(BullSpacing.xxs),
        BullText(
          value,
          style: context.bullType.body.copyWith(
            color: context.bull.onSurface,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  final String text;

  const _SectionHeading(this.text);

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: BullText(
      text,
      style: context.bullType.subtitle.copyWith(
        color: context.bull.onSurface,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
