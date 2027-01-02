import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:transactions/setup.dart';

final transactionUiActions = TransactionUiActions(
  openExchange: (context) => context.goNamed('exchangeHome'),
  openWalletHome: (context) => context.goNamed('walletHome'),
  openReceive: (_) {},
  openBuy: (_) {},
  refreshWallets: (_) async {},
  accelerateOrder: (_, _) => const SizedBox.shrink(),
  withdrawInstantly: (_, _) {},
  showReceipt: (_, _) {},
  claimVoucher: (_, _) async {},
  changePayout: (_, _) async {},
  reviewOrder: (_, _) async {},
  accelerateWalletTransaction: (_, _) {},
  orderSwapUnderReview: (_) => const SizedBox.shrink(),
  addressViewer: (address, {required style, required color}) =>
      Text(address, style: style.copyWith(color: color)),
);
