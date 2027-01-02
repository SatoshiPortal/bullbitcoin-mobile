import 'package:flutter/widgets.dart' show BuildContext, Builder, Widget;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show SendRouteArgs;
import 'package:send/src/send_localizations.dart';
import 'package:swaps/order_swaps.dart' show OrderSwapRecord;
import 'package:sync/sync.dart' show WalletKey;

import 'presentation/bloc/send_cubit.dart';
import 'presentation/send_ark_cubit.dart';
import 'public/send_psbt_handoff.dart';
import 'public/send_route.dart';
import 'views/send_view.dart';
import 'send_payment_ui.dart';

GoRoute paymentRoute({
  required SendCubit Function(SendRouteArgs<WalletKey>?, String?) createCubit,
  required SendArkCubit Function() createArkCubit,
  required OpenSignedTransactionReader openSignedTransactionReader,
  required void Function(BuildContext) openHome,
  required void Function(BuildContext, WalletKey) openCoins,
  required Widget Function(OrderSwapRecord) orderUnderReview,
  required List<SendFiatBalance> Function(BuildContext) watchBalances,
  required OpenBalancePayment openBalancePayment,
  String? Function()? silentRedirect,
}) => GoRoute(
  name: SendRoute.send.name,
  path: SendRoute.send.path,
  redirect: (_, state) => switch (state.extra) {
    SendRouteArgs(isSpMode: true) => silentRedirect?.call(),
    _ => null,
  },
  builder: (context, state) {
    final args = switch (state.extra) {
      final SendRouteArgs<WalletKey> args => args,
      _ => null,
    };
    return MultiBlocProvider(
      providers: [
        BlocProvider<SendArkCubit>(create: (_) => createArkCubit()),
        BlocProvider<SendCubit>(
          create: (_) => createCubit(
            args,
            args?.isSpMode == true ? context.loc.walletSpTitle : null,
          )..loadWalletWithRatesAndFees(),
        ),
      ],
      child: Builder(
        builder: (context) => SendPaymentUi(
          openHome: openHome,
          openCoins: openCoins,
          orderUnderReview: orderUnderReview,
          balances: watchBalances(context),
          openBalancePayment: openBalancePayment,
          child: SendPsbtHandoff(
            openReader: openSignedTransactionReader,
            child: const SendView(),
          ),
        ),
      ),
    );
  },
);
