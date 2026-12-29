import 'package:bull_exchange/src/exchange_bitcoin_units.dart';
import 'package:bull_exchange/src/payin/exchange_payin_host.dart';
import 'package:bull_exchange/src/payin/payin_spend_calls.dart';
import 'package:bull_exchange/src/reopen/presentation/reopen_flow_bloc.dart';
import 'package:bull_exchange/src/reopen/reopen_flow_shell.dart';
import 'package:bull_exchange/src/reopen/reopen_router.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

/// Confirming or paying an order that exists already, over the host's
/// wallets and exchange.
GoRoute mountReopen(ExchangePayinHost host) => GoRoute(
  name: ReopenOrderNavigation.name,
  path: ReopenOrderNavigation.path,
  builder: (context, state) {
    final orderId = state.pathParameters['orderId'];
    if (orderId == null) return const SizedBox.shrink();
    return BlocProvider(
      create: (_) {
        final exchange = host.exchange();
        final native = host.native();
        final wallets = (
          spend: host.spend(),
          fees: host.fees(),
          payjoinPolicy: host.payjoinPolicy(),
          payjoinSender: host.payjoinSender(),
          payjoinSessions: host.payjoinSessions(),
          labels: host.labels(),
          coins: walletCoinsOf(
            host.inventory(),
            openWallet: native.wallet,
            loadWallet: native.loadWallet,
          ),
        );
        return ReopenFlowBloc(
          calls: (session) =>
              reopenFlowCallsOf(exchange, session, wallets, orderId: orderId),
          session: exchange.currentSession,
          accessChanges: exchange.watchAccess(),
        );
      },
      child: ReopenFlowShell(
        ui: host.ui,
        unit: exchangeBitcoinUnits(host.preferences()),
      ),
    );
  },
);
