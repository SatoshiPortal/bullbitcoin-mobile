import 'package:bitcoin_price/src/l10n/bitcoin_price_localizations_x.dart';
import 'package:bitcoin_price/src/ui/price_chart_widget.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class PriceHistoryScreen extends StatelessWidget {
  const PriceHistoryScreen({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return PriceHistoryView(
      title: context.loc.priceHistoryTitle,
      onBack: onBack,
      chart: PriceChartWidget(
        foregroundColor: context.bull.text,
        selectionColor: context.bull.text,
      ),
    );
  }
}
