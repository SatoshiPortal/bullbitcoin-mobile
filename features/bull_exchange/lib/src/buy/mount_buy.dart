import 'package:bull_exchange/src/buy/presentation/buy_accelerate_bloc.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow_bloc.dart';
import 'package:bull_exchange/src/buy/buy_accelerate_shell.dart';
import 'package:bull_exchange/src/buy/buy_flow_shell.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show BuyPayment;
import 'package:bull_exchange/src/buy/buy_router.dart';
import 'package:bull_exchange/src/exchange_bitcoin_units.dart';
import 'package:bull_exchange/src/exchange_payout_wallets.dart';
import 'package:bull_exchange/src/exchange_purchase_routes.dart';
import 'package:bull_exchange/src/payout_change/mount_payout_change.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

/// The buy flow's route and the accelerate route, over the host.
List<RouteBase> mountBuy(ExchangePurchaseHost host) => [
  mountPayoutChange(host),
  GoRoute(
    name: BuyRoute.buy.name,
    path: BuyRoute.buy.path,
    builder: (context, state) => BlocProvider(
      create: (_) {
        final exchange = host.exchange();
        final services = (
          payouts: ExchangePayoutWallets(host.inventory(), host.native()),
          payjoinSessions: host.payjoinSessions(),
          payjoinReceiver: host.payjoinReceiver(),
          payjoinPolicy: host.payjoinPolicy(),
          pollWallet: host.pollWallet,
          labelOrders: host.labelOrders,
          validateDestination: host.validateDestination,
        );
        return BuyFlowBloc(
          calls: (session) => buyFlowCallsOf(exchange, session, services),
          session: exchange.currentSession,
          accessChanges: exchange.watchAccess(),
          payment: switch (state.extra) {
            final BuyPayment payment => payment,
            _ => null,
          },
        );
      },
      child: BuyFlowShell(
        unit: exchangeBitcoinUnits(host.displayPreferences()),
        ui: (bitcoinAsset: host.bitcoinAsset, openOrder: host.openOrder),
      ),
    ),
  ),
  GoRoute(
    name: BuyRoute.buyAccelerate.name,
    path: BuyRoute.buyAccelerate.path,
    builder: (context, state) {
      final orderId = state.pathParameters['orderId'];
      if (orderId == null) return const SizedBox.shrink();
      return BlocProvider(
        create: (_) {
          final exchange = host.exchange();
          final fees = host.fees();
          return AccelerateFlowBloc(
            calls: (session) => accelerateFlowCallsOf(exchange, session, fees),
            session: exchange.currentSession,
            orderId: orderId,
            accessChanges: exchange.watchAccess(),
          );
        },
        child: AccelerateFlowShell(
          unit: exchangeBitcoinUnits(host.displayPreferences()),
        ),
      );
    },
  ),
];
