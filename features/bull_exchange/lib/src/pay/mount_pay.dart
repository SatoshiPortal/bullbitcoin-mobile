import 'package:bull_exchange/src/payin/app_wallets.dart';
import 'package:bull_exchange/src/payin/open_order_details.dart';
import 'package:bull_exchange/src/payin/payin_spend_calls.dart';
import 'package:bull_exchange/src/pay/presentation/pay_flow_bloc.dart';
import 'package:bull_exchange/src/pay/pay_flow_shell.dart';
import 'package:bull_exchange/src/pay/pay_router.dart';
import 'package:bull_exchange/src/payin/exchange_payin_host.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

/// The pay flow's one route over the host's wallets and exchange.
GoRoute mountPay(ExchangePayinHost host) => GoRoute(
  name: PayRoute.pay.name,
  path: PayRoute.pay.path,
  builder: (context, state) => BlocProvider(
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
      return PayFlowBloc(
        calls: (session) => payFlowCallsOf(
          exchange,
          session,
          wallets,
          payWallets: appWalletsOf(
            inventory: host.inventory(),
            environment: session.environment,
            coins: wallets.coins,
          ),
          payFunds: appWalletFundsOf(
            inventory: host.inventory(),
            coins: wallets.coins,
            fees: wallets.fees,
          ),
        ),
        session: exchange.currentSession,
        accessChanges: exchange.watchAccess(),
      );
    },
    // The SINPE receipt card reads the payin UI for its assets.
    child: RepositoryProvider.value(
      value: host.ui,
      child: PayFlowShell(openOrder: openOrderDetails),
    ),
  ),
);
