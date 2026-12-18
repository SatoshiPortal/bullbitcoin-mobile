import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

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
      data: const (
        asOf: 'As of Dec 1, 2026 14:20',
        buySellRatio: '66.4%',
        buy: [
          (
            label: 'CAD',
            caption: '108 trades · avg 134,067.00 CAD',
            value: '8,479.42',
          ),
          (
            label: 'EUR',
            caption: '43 trades · avg 70,765.00 EUR',
            value: '2,831.85',
          ),
        ],
        sell: [
          (
            label: 'CAD',
            caption: '2 trades · avg 129,000.00 CAD',
            value: '150.00',
          ),
        ],
        total: [
          (label: 'CAD', caption: null, value: '12,903.10'),
          (label: 'EUR', caption: null, value: '3,112.40'),
        ],
        billers: [
          (label: 'Demo biller', caption: '3 trades', value: '45.00 CAD'),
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
