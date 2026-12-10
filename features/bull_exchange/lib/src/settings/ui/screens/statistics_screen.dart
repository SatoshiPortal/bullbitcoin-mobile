import 'package:bull_ui/pages.dart';
import 'package:exchange/exchange.dart';

import '../../../exchange_l10n.dart';
import '../../presentation/statistics_cubit.dart';
import '../../presentation/exchange_settings_failure_l10n.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class StatisticsScreen extends StatefulWidget {
  const StatisticsScreen({super.key});

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  @override
  void initState() {
    super.initState();
    context.read<StatisticsCubit>().loadStatistics();
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<StatisticsCubit>();
    final state = cubit.state;
    final loc = context.loc;
    final biller = state.billerStats;
    final asOf = state.asOf;
    List<String> tradeCounts(List<AmountByCurrencyCode> counts) =>
        counts.isEmpty
        ? [loc.exchangeStatisticsTradeCountValue(0)]
        : counts
              .map(
                (c) => loc.exchangeStatisticsTradeCountByCurrency(
                  c.value.toInt(),
                  c.currency,
                ),
              )
              .toList();
    return ExchangeStatisticsPage(
      title: context.loc.exchangeStatisticsTitle,
      retry: context.loc.retry,
      noData: context.loc.exchangeStatisticsNoData,
      onBack: () => context.pop(),
      onRetry: cubit.loadStatistics,
      loading: state.isLoading,
      error: state.failure?.toTranslated(context),
      data: !state.hasStats
          ? null
          : (
              asOf: asOf == null
                  ? null
                  : loc.exchangeStatisticsAsOf(
                      DateFormat('MMM d, yyyy HH:mm').format(asOf),
                    ),
              buySellRatio: state.orderStats?.buySellRatio ?? '',
              formattedBuyVolume: state.formattedBuyVolume,
              buyTradeCounts: tradeCounts(state.buyTradeCounts),
              formattedAvgBuyPrice: state.formattedAvgBuyPrice,
              formattedSellVolume: state.formattedSellVolume,
              sellTradeCounts: tradeCounts(state.sellTradeCounts),
              formattedAvgSellPrice: state.formattedAvgSellPrice,
              formattedTotalVolume: state.formattedTotalVolume,
              billerCurrency: biller == null || biller.currency.isEmpty
                  ? null
                  : loc.exchangeStatisticsCurrency(biller.currency),
              billerStats: [
                if (biller != null && biller.hasStats)
                  for (final stat in state.formattedBillerStats)
                    (
                      displayName: stat.displayName,
                      formattedAmount: stat.formattedAmount,
                      tradeCount: stat.tradeCount,
                    ),
              ],
            ),
      copy: (
        orderStats: context.loc.exchangeStatisticsOrderStats,
        buySellRatio: context.loc.exchangeStatisticsBuySellRatio,
        buySellRatioDesc: context.loc.exchangeStatisticsBuySellRatioDesc,
        buyStats: context.loc.exchangeStatisticsBuyStats,
        volume: context.loc.exchangeStatisticsVolume,
        buyVolumeDesc: context.loc.exchangeStatisticsBuyVolumeDesc,
        tradeCount: context.loc.exchangeStatisticsTradeCount,
        buyTradeCountDesc: context.loc.exchangeStatisticsBuyTradeCountDesc,
        averagePrice: context.loc.exchangeStatisticsAveragePrice,
        buyAvgPriceDesc: context.loc.exchangeStatisticsBuyAvgPriceDesc,
        sellStats: context.loc.exchangeStatisticsSellStats,
        sellVolumeDesc: context.loc.exchangeStatisticsSellVolumeDesc,
        sellTradeCountDesc: context.loc.exchangeStatisticsSellTradeCountDesc,
        sellAvgPriceDesc: context.loc.exchangeStatisticsSellAvgPriceDesc,
        totalVolume: context.loc.exchangeStatisticsTotalVolume,
        totalVolumeDesc: context.loc.exchangeStatisticsTotalVolumeDesc,
        billerStats: context.loc.exchangeStatisticsBillerStats,
        totalAmount: context.loc.exchangeStatisticsTotalAmount,
      ),
    );
  }
}
