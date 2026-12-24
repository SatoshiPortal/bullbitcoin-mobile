import 'package:bull_ui/bull_ui.dart' show BullAmountScope, BuildContext;
import 'package:primitives/primitives.dart' show FormatAmount;

extension ExchangeBalanceDisplay on BuildContext {
  bool get exchangeBalancesHidden {
    final preferences = BullAmountScope.maybeOf(this)?.snapshot;
    // Standalone views can omit the scope; the app provides it above navigation.
    return preferences != null &&
        (!preferences.isReady || preferences.hideAmounts);
  }

  String formatExchangeBalance(
    double balance,
    String currency, {
    bool simpleFormat = true,
  }) => exchangeBalancesHidden
      ? '**'
      : FormatAmount.fiat(balance, currency, simpleFormat: simpleFormat);
}
