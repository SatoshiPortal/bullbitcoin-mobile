import 'package:bull_ui/bull_ui.dart' show BullShareIdentifier;
import 'package:swaps/order_swaps.dart';
import 'package:exchange/exchange.dart';
import 'package:material_ui/material_ui.dart';

import 'domain/entities/wallet_transaction.dart';
import 'other_activity.dart';

/// Callbacks to flows and widgets owned by the host application.
final class TransactionUiActions {
  final void Function(BuildContext) openExchange;
  final void Function(BuildContext) openWalletHome;
  final void Function(BuildContext) openReceive;
  final void Function(BuildContext) openBuy;
  final Future<void> Function(BuildContext) refreshWallets;
  final Widget Function(BuildContext, String orderId) accelerateOrder;
  final void Function(BuildContext, String orderId) withdrawInstantly;
  final void Function(BuildContext, FiatPaymentOrder) showReceipt;

  /// Opens the page an order that is not paid for is confirmed or paid from,
  /// and completes once the user is back.
  final Future<void> Function(BuildContext, Order) reviewOrder;

  /// Opens the page a Lightning voucher is claimed from, and completes once the
  /// user is back.
  final Future<void> Function(BuildContext, BuyOrder) claimVoucher;
  final void Function(BuildContext, String draft)? askAboutOrder;
  final BullShareIdentifier? shareIdentifier;
  final String? Function(BuildContext, int)? watchFiatAmount;
  final void Function(BuildContext, WalletTransaction)
  accelerateWalletTransaction;

  /// Shows [address] in [style] and [color].
  final Widget Function(
    String address, {
    required TextStyle style,
    required Color color,
  })
  addressViewer;
  final Widget Function(OrderSwapRecord orderSwap) orderSwapUnderReview;

  /// Rows of Activity that come from outside the app's wallets.
  final OtherActivityScope? otherActivity;

  const TransactionUiActions({
    required this.openExchange,
    required this.openWalletHome,
    required this.openReceive,
    required this.openBuy,
    required this.refreshWallets,
    required this.accelerateOrder,
    required this.withdrawInstantly,
    required this.showReceipt,
    required this.reviewOrder,
    required this.claimVoucher,
    this.askAboutOrder,
    this.shareIdentifier,
    this.watchFiatAmount,
    required this.accelerateWalletTransaction,
    required this.addressViewer,
    required this.orderSwapUnderReview,
    this.otherActivity,
  });
}
