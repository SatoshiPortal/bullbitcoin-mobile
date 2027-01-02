import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:swaps/order_swaps.dart';
import 'package:sync/sync.dart' show WalletKey;

/// A fiat balance that can pay instead of a wallet.
typedef SendFiatBalance = ({String currencyCode, double amount, String label});

/// Opens the purchase that pays a recipient from a balance.
typedef OpenBalancePayment = void Function(
  BuildContext context,
  ({String destination, int amountSat, String currencyCode}) payment,
);

class SendPaymentUi extends InheritedWidget {
  final void Function(BuildContext) openHome;
  final void Function(BuildContext, WalletKey) openCoins;
  final Widget Function(OrderSwapRecord) orderUnderReview;

  /// The account's funded balances; empty without a signed-in account.
  final List<SendFiatBalance> balances;
  final OpenBalancePayment openBalancePayment;

  const SendPaymentUi({
    super.key,
    required this.openHome,
    required this.openCoins,
    required this.orderUnderReview,
    required this.balances,
    required this.openBalancePayment,
    required super.child,
  });

  static SendPaymentUi? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SendPaymentUi>();

  static SendPaymentUi of(BuildContext context) {
    final ui = maybeOf(context);
    if (ui == null) throw StateError('Payment UI is not mounted');
    return ui;
  }

  @override
  bool updateShouldNotify(SendPaymentUi oldWidget) =>
      openHome != oldWidget.openHome ||
      openCoins != oldWidget.openCoins ||
      orderUnderReview != oldWidget.orderUnderReview ||
      !listEquals(balances, oldWidget.balances) ||
      openBalancePayment != oldWidget.openBalancePayment;
}
