import 'package:exchange/exchange.dart';

import '../domain/exchange_settings_failure.dart';

import 'package:primitives/primitives.dart' show FormatAmount;
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:intl/intl.dart';

part 'statistics_state.freezed.dart';

@freezed
abstract class StatisticsState with _$StatisticsState {
  const factory StatisticsState({
    OrderStatistics? stats,
    @Default(false) bool isLoading,
    ExchangeSettingsFailure? failure,
  }) = _StatisticsState;

  const StatisticsState._();

  bool get hasStats => stats != null;

  OrderStats? get orderStats => stats?.orderStats;
  BillerStats? get billerStats => stats?.billerStats;
  DateTime? get asOf => stats?.asOf;

  /// Buy volume, trade count and average price, one entry per currency.
  List<CurrencyTradeStat> get buyByCurrency => _byCurrency(
    orderStats?.bitcoinBuyVolume,
    orderStats?.bitcoinBuyTradeCount,
    orderStats?.averageBitcoinBuyPrice,
  );

  /// Sell volume, trade count and average price, one entry per currency.
  List<CurrencyTradeStat> get sellByCurrency => _byCurrency(
    orderStats?.bitcoinSellVolume,
    orderStats?.bitcoinSellTradeCount,
    orderStats?.averageBitcoinSellPrice,
  );

  /// Combined buy and sell volume, one entry per currency.
  List<CurrencyTradeStat> get totalByCurrency => [
    for (final volume in orderStats?.totalBitcoinTradingVolume ?? const [])
      CurrencyTradeStat(
        currency: volume.currency,
        volume: _number.format(volume.value),
      ),
  ];

  // Formatted biller stats
  List<FormattedBillerStat> get formattedBillerStats {
    final stats = billerStats;
    if (stats == null || !stats.hasStats) return [];

    return stats.stats
        .map(
          (stat) => FormattedBillerStat(
            displayName: stat.displayName,
            magnitude: FormatAmount.fiatMagnitude(
              stat.totalAmount,
              currencyCode: stats.currency,
            ),
            currency: stats.currency,
            tradeCount: stat.tradeCount,
          ),
        )
        .toList();
  }

  static final _number = NumberFormat('#,##0.00');

  static List<CurrencyTradeStat> _byCurrency(
    List<AmountByCurrencyCode>? volumes,
    List<AmountByCurrencyCode>? counts,
    List<AmountByCurrencyCode>? averages,
  ) {
    AmountByCurrencyCode? find(List<AmountByCurrencyCode>? list, String code) {
      for (final entry in list ?? const <AmountByCurrencyCode>[]) {
        if (entry.currency == code) return entry;
      }
      return null;
    }

    return [
      for (final volume in volumes ?? const <AmountByCurrencyCode>[])
        CurrencyTradeStat(
          currency: volume.currency,
          volume: _number.format(volume.value),
          tradeCount: find(counts, volume.currency)?.value.toInt(),
          averagePrice: switch (find(averages, volume.currency)) {
            final average? when average.value > 0 => (
              magnitude: FormatAmount.fiatMagnitude(
                average.value,
                currencyCode: average.currency,
              ),
              code: average.currency,
            ),
            _ => null,
          },
        ),
    ];
  }
}

/// One currency's trading figures, formatted for display.
class CurrencyTradeStat {
  final String currency;
  final String volume;
  final int? tradeCount;
  final ({String magnitude, String code})? averagePrice;

  const CurrencyTradeStat({
    required this.currency,
    required this.volume,
    this.tradeCount,
    this.averagePrice,
  });
}

/// Formatted biller stat for display
class FormattedBillerStat {
  final String displayName;
  final String magnitude;
  final String currency;
  final int tradeCount;

  const FormattedBillerStat({
    required this.displayName,
    required this.magnitude,
    required this.currency,
    required this.tradeCount,
  });
}
