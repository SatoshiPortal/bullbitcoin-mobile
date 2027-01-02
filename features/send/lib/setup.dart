import 'package:bull_ark/bull_ark.dart' show ArkAccountsFacade;
import 'package:electrum/electrum.dart';
import 'package:fees/fees.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:go_router/go_router.dart';
import 'package:preferences/preferences.dart';
import 'package:spend/spend.dart';
import 'package:swaps/order_swaps.dart' show OrderSwapRecord;
import 'package:sync/sync.dart' show WalletKey;

import 'src/broadcast_signed_tx/router.dart';
import 'src/payment/send_payment_dependencies.dart';
import 'src/payment/payment_composition.dart';
import 'src/payment/send_payment_ui.dart'
    show OpenBalancePayment, SendFiatBalance;
import 'src/payment/send_router.dart';
import 'src/replace_by_fee/router.dart';
import 'src/consolidation/consolidation_router.dart';

export 'package:send_pages/send_pages.dart' show SendLocalizations;

export 'src/payment/send_payment_dependencies.dart'
    show SendPaymentDependencies;

typedef SendRoutes = ({
  RouteBase payment,
  RouteBase broadcastSignedTx,
  RouteBase consolidation,
  RouteBase replaceByFee,
});

abstract final class SendFeature {
  static SendRoutes mount({
    required Spend spend,
    required Fees fees,
    required Electrum electrum,
    required ActiveEnvironmentReader environment,
    required void Function(BuildContext) goToWalletHome,
    required String missingWalletRedirect,
    required int? Function(BuildContext, String) selectBalanceSat,
    required SendPaymentDependencies Function() payment,
    required void Function(BuildContext, WalletKey) openCoins,
    required Widget Function(OrderSwapRecord) orderUnderReview,
    required List<SendFiatBalance> Function(BuildContext) watchBalances,
    required OpenBalancePayment openBalancePayment,
    ArkAccountsFacade? Function()? arkAccounts,
    ValueListenable<bool>? Function()? arkAvailability,
    bool Function()? allowSilentPayments,
  }) => (
    payment: paymentRoute(
      createCubit: (args, spWalletLabel) => createPaymentCubit(
        dependencies: payment(),
        args: args,
        spWalletLabel: spWalletLabel,
        spend: spend,
        fees: fees,
        environment: environment,
      ),
      createArkCubit: () => createPaymentArkCubit(
        arkAccounts?.call(),
        availability: arkAvailability?.call(),
      ),
      silentRedirect: allowSilentPayments == null
          ? null
          : () => allowSilentPayments() ? null : missingWalletRedirect,
      openSignedTransactionReader: (context, prepared, network) =>
          GoRouter.of(context).pushNamed<String>(
            BroadcastSignedTxRoute.broadcastHome.name,
            extra: (prepared: prepared, network: network),
          ),
      openHome: goToWalletHome,
      openCoins: openCoins,
      orderUnderReview: orderUnderReview,
      watchBalances: watchBalances,
      openBalancePayment: openBalancePayment,
    ),
    broadcastSignedTx: broadcastSignedTxRoute(
      spend: spend,
      electrum: electrum,
      environment: environment,
      goToWalletHome: goToWalletHome,
    ),
    consolidation: consolidationRoute(
      spend: spend,
      missingWalletRedirect: missingWalletRedirect,
      selectBalanceSat: selectBalanceSat,
    ),
    replaceByFee: replaceByFeeRoute(
      spend: spend,
      fees: fees,
      goToWalletHome: goToWalletHome,
    ),
  );
}
