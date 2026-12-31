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
          caption: switch (stat.tradeCount) {
            final count? => loc.exchangeStatisticsTradeCountValue(count),
            null => null,
          },
          average: stat.averagePrice,
          value: stat.volume,
          unit: null,
        ),
    ];
    return ExchangeStatisticsPage(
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
                    value: stat.magnitude,
                    unit: stat.currency,
                    average: null,
                  ),
              ],
            ),
    );
  }
}
