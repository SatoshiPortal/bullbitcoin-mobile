import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeStatRow, ExchangeStatisticsPage;

import '../../exchange_l10n.dart';
import '../presentation/statistics_cubit.dart';
import '../presentation/statistics_state.dart';
import '../presentation/exchange_settings_failure_l10n.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class StatisticsView extends StatefulWidget {
  const StatisticsView({super.key});

  @override
  State<StatisticsView> createState() => _StatisticsViewState();
}

class _StatisticsViewState extends State<StatisticsView> {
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
    final asOf = state.asOf;
    List<ExchangeStatRow> rows(List<CurrencyTradeStat> stats) => [
      for (final stat in stats)
        (
          label: stat.currency,
          caption: switch ([
            if (stat.tradeCount case final count?)
              loc.exchangeStatisticsTradeCountValue(count),
            if (stat.averagePrice case final price?)
              loc.exchangeStatisticsAverage(price),
          ]) {
            [] => null,
            final parts => parts.join(' · '),
          },
          value: stat.volume,
        ),
    ];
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
              buy: rows(state.buyByCurrency),
              sell: rows(state.sellByCurrency),
              total: rows(state.totalByCurrency),
              billers: [
                for (final stat in state.formattedBillerStats)
                  (
                    label: stat.displayName,
                    caption: loc.exchangeStatisticsTradeCountValue(
                      stat.tradeCount,
                    ),
                    value: stat.formattedAmount,
                  ),
              ],
            ),
      copy: (
        buySellRatioDesc: loc.exchangeStatisticsBuySellRatioDesc,
        buy: loc.exchangeBuyTitle,
        sell: loc.exchangeSellTitle,
        buyVolumeDesc: loc.exchangeStatisticsBuyVolumeDesc,
        sellVolumeDesc: loc.exchangeStatisticsSellVolumeDesc,
        totalVolume: loc.exchangeStatisticsTotalVolume,
        billerStats: loc.exchangeStatisticsBillerStats,
      ),
    );
  }
}
