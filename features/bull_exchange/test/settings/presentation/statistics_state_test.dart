import 'package:bull_exchange/src/settings/presentation/statistics_state.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';

AmountByCurrencyCode _a(String currency, double value) =>
    AmountByCurrencyCode(currency: currency, value: value);

StatisticsState _state() => StatisticsState(
  stats: OrderStatistics(
    asOf: DateTime.utc(2026, 12, 2),
    orderStats: OrderStats(
      bitcoinBuyVolume: [_a('CAD', 8479.42), _a('USD', 5444.16)],
      bitcoinBuyTradeCount: [_a('USD', 18), _a('CAD', 108)],
      averageBitcoinBuyPrice: [_a('CAD', 134067)],
      bitcoinSellVolume: const [],
      bitcoinSellTradeCount: const [],
      averageBitcoinSellPrice: const [],
      totalBitcoinTradingVolume: [_a('CAD', 12903.1)],
      buySellRatio: '66.4%',
    ),
    billerStats: const BillerStats(currency: 'CAD', stats: []),
  ),
);

void main() {
  test('buy figures are grouped per currency, in volume order', () {
    final buy = _state().buyByCurrency;

    expect(buy.map((s) => s.currency), ['CAD', 'USD']);
    expect(buy.first.volume, '8,479.42');
    expect(buy.first.tradeCount, 108);
    expect(buy.first.averagePrice, (magnitude: '134,067.00', code: 'CAD'));
    expect(buy.last.tradeCount, 18);
    expect(buy.last.averagePrice, isNull);
  });

  test('no sell volume gives no sell rows', () {
    expect(_state().sellByCurrency, isEmpty);
  });

  test('total volume has one row per currency without trade details', () {
    final total = _state().totalByCurrency.single;

    expect(total.currency, 'CAD');
    expect(total.volume, '12,903.10');
    expect(total.tradeCount, isNull);
    expect(total.averagePrice, isNull);
  });
}
