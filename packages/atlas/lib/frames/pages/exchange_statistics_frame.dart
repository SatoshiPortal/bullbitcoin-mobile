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
    builder: (context) => ExchangeStatisticsView(
      title: 'Statistics',
      noData: 'No statistics available',
      retry: 'Retry',
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'exchange-settings'),

      onRetry: () {},
      data: const (
        asOf: 'As of Dec 1, 2026 14:20',
        buySellRatio: '3:1',
        formattedBuyVolume: ['450.00 CAD'],
        buyTradeCounts: ['6 trades (CAD)'],
        formattedAvgBuyPrice: ['125,000.00 CAD'],
        formattedSellVolume: ['150.00 CAD'],
        sellTradeCounts: ['2 trades (CAD)'],
        formattedAvgSellPrice: ['129,000.00 CAD'],
        formattedTotalVolume: ['600.00 CAD'],
        billerCurrency: 'Currency: CAD',
        billerStats: [
          (
            displayName: 'Demo biller',
            formattedAmount: '75.00 CAD',
            tradeCount: 2,
          ),
        ],
      ),
      copy: (
        orderStats: 'Order Statistics',
        buySellRatio: 'Buy/Sell Ratio',
        buySellRatioDesc: 'Percentage of total volume from buying vs selling',
        buyStats: 'Buy Statistics',
        volume: 'Volume',
        buyVolumeDesc: 'Total amount spent buying bitcoin',
        tradeCount: 'Trade Count',
        buyTradeCountDesc: 'Number of bitcoin purchase transactions',
        averagePrice: 'Average Price',
        buyAvgPriceDesc: 'Average price paid per bitcoin when buying',
        sellStats: 'Sell Statistics',
        sellVolumeDesc: 'Total amount received from selling bitcoin',
        sellTradeCountDesc: 'Number of bitcoin sell transactions',
        sellAvgPriceDesc: 'Average price received per bitcoin when selling',
        totalVolume: 'Total Trading Volume',
        totalVolumeDesc: 'Combined buy and sell volumes in fiat currencies',
        billerStats: 'Biller Statistics',
        totalAmount: 'Total Amount',
      ),
    ),
  );
}
