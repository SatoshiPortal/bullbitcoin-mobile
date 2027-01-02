import 'package:bull_exchange/src/buy/buy_router.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show BuyPayment;
import 'package:bull_exchange/src/exchange_landing_navigation.dart';
import 'package:bull_exchange/src/session/exchange_session_scope.dart';
import 'package:bull_exchange/src/session/exchange_state.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart'
    show exchangeBalanceLabel;
import 'package:exchange/exchange.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

abstract final class BuyNavigation {
  /// The signed-in account's funded balances, as another feature offers them to
  /// pay from; none where the platform does not allow trading.
  static List<({String currencyCode, double amount, String label})>
  watchBalances(BuildContext context, {required bool isSuperuser}) {
    final account = ExchangeSessionScope.watchDashboard(context);
    if (account is! ExchangeLoaded ||
        ExchangePlatform.current.websiteOnly(isSuperuser: isSuperuser)) {
      return const [];
    }
    return [
      for (final UserBalance(:amount, :currencyCode)
          in account.summary.balances)
        if (amount > 0 && ExchangeCatalog.parse(currencyCode) is KnownCurrency)
          (
            currencyCode: currencyCode,
            amount: amount,
            label: exchangeBalanceLabel(context, currencyCode, amount),
          ),
    ];
  }

  /// Opens Buy filled in with [payment]. Back returns to the caller, but never
  /// once the order may be paid: the caller could pay the recipient again.
  static Future<void> openPayment(
    BuildContext context,
    BuyPayment payment,
  ) async {
    final bought = await context.pushNamed<bool>(
      BuyRoute.buy.name,
      extra: payment,
    );
    if ((bought ?? false) && context.mounted) {
      BullExchangeNavigation.goToDashboard(context);
    }
  }
}
