import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:meta/meta.dart' show internal;
import 'package:primitives/primitives.dart' show Network;
import 'package:swaps/order_swaps.dart' show OrderSwapRecord;
import 'package:receive/src/domain/usecases/poll_receive_wallet_usecase.dart';
import 'package:receive/src/domain/receive_wallet.dart';
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/presentation/receive_navigation.dart';
import 'package:receive/src/views/receive_amount_view.dart';
import 'package:receive/src/views/receive_qr_container.dart';
import 'package:receive/src/views/receive_scaffold.dart';
import 'package:transactions/routes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

enum ReceiveRoute {
  receiveBitcoin('/receive/bitcoin'),
  receiveLightning('/receive/lightning'),
  receiveLiquid('/receive/liquid'),
  lightningAmount('amount'),
  lightningQr('qr');

  final String path;

  const ReceiveRoute(this.path);
}

/// A paying Payjoin session owns the receive UX from its first post-`started`
/// status: a fast sender or a resume can surface it already past `requested`.
bool _payjoinOwnsNavigation(ReceiveState state) =>
    state.type == ReceiveType.bitcoin && state.isPayjoinFlowOwningNavigation;

/// A Lightning payment that started (paid, claimable, payout in progress) or
/// is complete: the swap is its target, no matter the preference.
bool _lightningPaymentStarted(ReceiveState state) =>
    state.type == ReceiveType.lightning &&
    (state.isPaymentInProgress || state.isPaymentReceived);

/// The details open on their payment status, or on the details alone when
/// animations are off or reduced motion applies.
TransactionDetailsTab _detailsView(ReceiveState state, bool reduced) =>
    state.showPaymentAnimations == false || reduced
    ? TransactionDetailsTab.details
    : TransactionDetailsTab.status;

TransactionDetailsTarget? _lightningDetailsTarget(ReceiveState state) {
  final target = receiveDetailsTarget(state);
  if (target == null) return null;
  final walletId = target.walletId;
  return switch (target.kind) {
    ReceiveDetailsTargetKind.walletTransaction when walletId != null =>
      TransactionDetailsTarget.wallet(target.id, walletId: walletId),
    ReceiveDetailsTargetKind.swap when walletId != null =>
      TransactionDetailsTarget.swap(target.id, walletId: walletId),
    ReceiveDetailsTargetKind.orderSwap => TransactionDetailsTarget.orderSwap(
      target.id,
    ),
    ReceiveDetailsTargetKind.payjoin => TransactionDetailsTarget.payjoin(
      target.id,
    ),
    _ => null,
  };
}

/// Hosts the receive navigation listeners. Whether the Lightning details were
/// already opened (animations off) is navigation state of this shell, not of
/// the bloc.
class _ReceiveNavigationListeners extends StatefulWidget {
  final Widget child;

  const _ReceiveNavigationListeners({required this.child});

  @override
  State<_ReceiveNavigationListeners> createState() =>
      _ReceiveNavigationListenersState();
}

class _ReceiveNavigationListenersState
    extends State<_ReceiveNavigationListeners> {
  bool _lightningDetailsOpened = false;

  void _openLightningDetails(
    BuildContext context,
    ReceiveState state,
    bool reduced,
  ) {
    if (_lightningDetailsOpened) return;
    final details = _lightningDetailsTarget(state);
    if (details == null) return;
    _lightningDetailsOpened = true;
    TransactionsNavigation.goToDetails(
      context,
      details,
      returnHome: true,
      view: _detailsView(state, reduced),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<ReceiveBloc, ReceiveState>(
          listenWhen: (previous, current) =>
              // makes sure it doesn't go from payment received to payment in progress again
              previous.isPaymentReceived != true &&
              ((!_payjoinOwnsNavigation(previous) &&
                      _payjoinOwnsNavigation(current)) ||
                  (!_lightningPaymentStarted(previous) &&
                      _lightningPaymentStarted(current))),
          listener: (context, state) {
            final reduced =
                MediaQuery.disableAnimationsOf(context) ||
                MediaQuery.reduceMotionOf(context);

            // Every payment hands off to the transaction details, whose fixed
            // Status | Details bar owns both views. A terminal Payjoin is a
            // transaction with no broadcast yet: the details render the
            // session itself (amount, status, explanation) and its fallback
            // recovery action, so it needs no page of its own.
            if (_payjoinOwnsNavigation(state)) {
              final payjoin = state.payjoin;
              if (payjoin == null) return;
              TransactionsNavigation.goToDetails(
                context,
                TransactionDetailsTarget.payjoin(payjoin.id),
                returnHome: true,
                view: _detailsView(state, reduced),
              );
              return;
            }
            _openLightningDetails(context, state, reduced);
          },
        ),
        BlocListener<ReceiveBloc, ReceiveState>(
          listenWhen: (previous, current) =>
              previous.hasTerminalLightningSwapFailure != true &&
              current.hasTerminalLightningSwapFailure,
          listener: (context, state) {
            // The details are open (or just opened) for this payment: they
            // show the swap outcome and its recovery actions, so a later swap
            // failure must not pull the user back here.
            if (_lightningDetailsOpened) return;
            context.goNamed(ReceiveRoute.receiveLightning.name);
          },
        ),
      ],
      child: widget.child,
    );
  }
}

typedef _OpeningPolicy = ({
  ValueListenable<bool>? off,
  void Function(BuildContext)? onOff,
  Future<Network?> Function()? readNetwork,
});

final _openingPolicies = Expando<_OpeningPolicy>();

extension on ShellRoute {
  ShellRoute _withPolicy(
    ValueListenable<bool>? off,
    void Function(BuildContext)? onOff,
    Future<Network?> Function()? readNetwork,
  ) {
    if (off != null || onOff != null || readNetwork != null) {
      _openingPolicies[this] = (
        off: off,
        onOff: onOff,
        readNetwork: readNetwork,
      );
    }
    return this;
  }
}

class ReceiveRouter {
  @internal
  static ({
    ValueListenable<bool>? off,
    void Function(BuildContext)? onOff,
    Future<Network?> Function()? readNetwork,
  })?
  openingPolicy(BuildContext context) {
    final routes = GoRouter.maybeOf(context)?.configuration.routes;
    if (routes == null) return null;
    return RouteBase.routesRecursively(routes)
        .map((r) => _openingPolicies[r])
        .nonNulls
        .firstOrNull;
  }

  static ShellRoute mount({
    required GlobalKey<NavigatorState> rootNavigatorKey,
    required ReceiveBloc Function(ReceiveWallet?) createBloc,
    required PollReceiveWalletUsecase poll,
    required void Function(BuildContext) openHome,
    required void Function(BuildContext) openPayjoinSettings,
    Widget Function(OrderSwapRecord)? orderSwapUnderReview,
    ValueListenable<bool>? bitcoinReceiveOff,
    void Function(BuildContext)? onBitcoinReceiveOff,
    Future<Network?> Function()? readActiveNetwork,
  }) => ShellRoute(
    navigatorKey: GlobalKey<NavigatorState>(),
    builder: (context, state, child) {
      // Pass a preselected wallet to the receive bloc if one is set in the URI
      //  of the incoming route
      final wallet = switch (state.extra) {
        final ReceiveWallet value => value,
        _ => null,
      };

      // Wrap the whole scaffold so its TopBar can host a bloc-aware payjoin toggle.
      // The scaffold selects only the displayed wallet and chain for its local polling timer.
      return BlocProvider<ReceiveBloc>(
        create: (_) => createBloc(wallet),
        child: ReceiveScaffold(
          poll: poll,
          openHome: openHome,
          wallet: wallet,
          bitcoinReceiveOff: bitcoinReceiveOff,
          onBitcoinReceiveOff: onBitcoinReceiveOff,
          child: _ReceiveNavigationListeners(child: child),
        ),
      );
    },
    routes: [
      // Bitcoin Receive
      GoRoute(
        name: ReceiveRoute.receiveBitcoin.name,
        path: ReceiveRoute.receiveBitcoin.path,
        pageBuilder: (context, state) {
          // This is the entry route for the bitcoin receive flow when coming from
          // another receive network (lightning or liquid) or from a different flow.
          // So we should start the bitcoin flow here if the state is not already
          //  in the bitcoin flow.
          final bloc = context.read<ReceiveBloc>();
          final wallet = switch (state.extra) {
            final ReceiveWallet value => value,
            _ => null,
          };
          // Same guard as the lightning and liquid routes: this pageBuilder
          // re-runs when popping back from the child amount route, and an
          // unconditional restart wipes the confirmed amount and message the
          // user just entered there. Type mismatch only — comparing the
          // route-extra wallet would revert an in-flow dropdown switch on
          // pop-back (the extra still holds the wallet the flow was entered
          // with), and a fresh entry always has a null type anyway.
          if (bloc.state.type != ReceiveType.bitcoin) {
            bloc.add(ReceiveBitcoinStarted(wallet));
          }
          return NoTransitionPage(
            child: ReceiveQrContainer(
              orderSwapUnderReview: orderSwapUnderReview,
              openPayjoinSettings: openPayjoinSettings,
            ),
          );
        },
      ),
      // Lightning receive
      GoRoute(
        name: ReceiveRoute.receiveLightning.name,
        path: ReceiveRoute.receiveLightning.path,
        pageBuilder: (context, state) {
          // This is the entry route for the lightning receive flow.
          // We need to check if the state is already in the lightning flow,
          //  otherwise, when coming from another receive network or flow,
          //  we need to start it here.
          final bloc = context.read<ReceiveBloc>();
          if (bloc.state.type != ReceiveType.lightning) {
            bloc.add(const ReceiveLightningStarted());
          }
          return NoTransitionPage(
            child: ReceiveAmountView(
              openPayjoinSettings: openPayjoinSettings,
              onContinueNavigation: () => context.pushNamed(
                ReceiveRoute.lightningQr.name,
                extra: state.extra,
              ),
            ),
          );
        },
        routes: [
          GoRoute(
            name: ReceiveRoute.lightningQr.name,
            path: ReceiveRoute.lightningQr.path,
            pageBuilder: (context, state) => NoTransitionPage(
              child: ReceiveQrContainer(
                orderSwapUnderReview: orderSwapUnderReview,
                openPayjoinSettings: openPayjoinSettings,
              ),
            ),
            routes: [
              GoRoute(
                name: ReceiveRoute.lightningAmount.name,
                path: ReceiveRoute.lightningAmount.path,
                pageBuilder: (context, state) => NoTransitionPage(
                  child: ReceiveAmountView(
                    openPayjoinSettings: openPayjoinSettings,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      // Liquid receive
      GoRoute(
        name: ReceiveRoute.receiveLiquid.name,
        path: ReceiveRoute.receiveLiquid.path,
        pageBuilder: (context, state) {
          // This is the entry route for the liquid receive flow when coming from
          // another receive network (lightning or bitcoin) or from a different flow.
          // So if the state is already in the liquid flow, we don't have to do
          //  anything, else we need to start it here.
          final bloc = context.read<ReceiveBloc>();
          if (bloc.state.type != ReceiveType.liquid) {
            bloc.add(const ReceiveLiquidStarted());
          }

          return NoTransitionPage(
            child: ReceiveQrContainer(
              orderSwapUnderReview: orderSwapUnderReview,
              openPayjoinSettings: openPayjoinSettings,
            ),
          );
        },
        routes: [],
      ),
    ],
  ).._withPolicy(bitcoinReceiveOff, onBitcoinReceiveOff, readActiveNetwork);
}
