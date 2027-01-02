import 'package:bull_exchange/src/exchange_bitcoin_units.dart';
import 'package:bull_exchange/src/exchange_payout_wallets.dart';
import 'package:bull_exchange/src/exchange_purchase_routes.dart';
import 'package:bull_exchange/src/payout_change/payout_change_router.dart';
import 'package:bull_exchange/src/payout_change/payout_change_shell.dart';
import 'package:bull_exchange/src/payout_change/presentation/payout_change_bloc.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

/// Sending the bitcoin of a bought order somewhere else, over the host's
/// wallets and exchange.
GoRoute mountPayoutChange(ExchangePurchaseHost host) => GoRoute(
  name: PayoutChangeNavigation.name,
  path: PayoutChangeNavigation.path,
  builder: (context, state) {
    final orderId = state.pathParameters['orderId'];
    if (orderId == null) return const SizedBox.shrink();
    return BlocProvider(
      create: (_) {
        final exchange = host.exchange();
        return PayoutChangeBloc(
          calls: (session) => payoutChangeCallsOf(
            exchange,
            session,
            ExchangePayoutWallets(host.inventory(), host.native()),
            orderId: orderId,
          ),
          session: exchange.currentSession,
          accessChanges: exchange.watchAccess(),
        );
      },
      child: PayoutChangeShell(
        unit: exchangeBitcoinUnits(host.displayPreferences()),
      ),
    );
  },
);
