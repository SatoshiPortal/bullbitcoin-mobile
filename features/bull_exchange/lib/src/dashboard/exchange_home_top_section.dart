import 'package:bull_ui/pages.dart';

import 'package:exchange/exchange.dart' show UserBalance;

import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeHomeTopSection extends StatelessWidget {
  const ExchangeHomeTopSection({
    required this.actions,
    required this.balances,
    super.key,
  });

  /// The quick action card, straddling the bottom edge of the dark area.
  final Widget actions;
  final List<UserBalance> balances;

  @override
  Widget build(BuildContext context) => ExchangeDashboardTopView(
    actions: actions,
    balances: [
      for (final balance in balances)
        '${balance.amount} ${balance.currencyCode}',
    ],
    showChart: BitcoinPriceFeature.watchChartVisible(context),
    chart: const PriceChartWidget(),
  );
}
