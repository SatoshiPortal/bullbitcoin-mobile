import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:exchange_pages/exchange_pages.dart' show ExchangeStatisticsPage;
import 'package:material_ui/material_ui.dart';

const _sampleBiller = (name: 'Demo biller', trades: 3, volume: '45.00 CAD');

class ExchangeStatisticsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeStatisticsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeStatisticsPage(
      title: 'Statistics',
      noData: 'No statistics available',
      retry: 'Retry',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'exchange-access'),

      onRetry: () {},
      data: (
        asOf: 'As of Dec 1, 2026 14:20',
        buySellRatio: '66.4%',
        buy: [
          for (final (currencyCode, tradeSummary, volume) in const [
            ('CAD', '108 trades · avg 134,067.00 CAD', '8,479.42'),
            ('EUR', '43 trades · avg 70,765.00 EUR', '2,831.85'),
          ])
            (label: currencyCode, caption: tradeSummary, value: volume),
        ],
        sell: [
          for (final (currencyCode, tradeSummary, volume) in const [
            ('CAD', '2 trades · avg 129,000.00 CAD', '150.00'),
          ])
            (label: currencyCode, caption: tradeSummary, value: volume),
        ],
        total: [
          for (final (currencyCode, volume) in const [
            ('CAD', '12,903.10'),
            ('EUR', '3,112.40'),
          ])
            (label: currencyCode, caption: null, value: volume),
        ],
        billers: [
          (
            label: _sampleBiller.name,
            caption: '${_sampleBiller.trades} trades',
            value: _sampleBiller.volume,
          ),
        ],
      ),
      copy: (
        buySellRatioDesc: 'Percentage of total volume from buying vs selling',
        buy: 'Buy',
        sell: 'Sell',
        buyVolumeDesc: 'Total amount spent buying bitcoin',
        sellVolumeDesc: 'Total amount received from selling bitcoin',
        totalVolume: 'Total Trading Volume',
        billerStats: 'Biller Statistics',
      ),
    ),
  );
}
