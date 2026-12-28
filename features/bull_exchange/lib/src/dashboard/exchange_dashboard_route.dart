import 'dart:async';

import 'package:exchange/exchange.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:preferences/preferences.dart';

import '../exchange_landing_navigation.dart';
import '../limit_orders/limit_orders_management.dart';
import '../session/exchange_session_scope.dart';
import '../settings/exchange_settings_route.dart';
import 'exchange_home_view.dart';

typedef ExchangeDashboardHost = ({
  Exchange Function() exchange,
  Preferences Function() preferences,
  ExchangeAccess Function() currentAccess,
  Stream<ExchangeAccess> Function() watchAccess,
  ExchangeDashboardState Function(BuildContext) watchDashboard,
  Future<void> Function(BuildContext) refreshAccount,
  Future<void> Function(BuildContext) stopDca,
  void Function(BuildContext) onOpenSettings,
  void Function(BuildContext) onOpenDca,
  void Function(BuildContext) onWithdraw,

  /// The host's shortcuts row for the Exchange home.
  Widget Function(BuildContext) shortcuts,

  /// The host's section for the announcements the Exchange sends.
  Widget Function(List<Announcement>) announcements,
  String Function(BuildContext, ExchangeFailure) failureMessage,
});

GoRoute exchangeDashboardRoute({
  required ExchangeDashboardHost host,
  required GoRoute? kycRoute,
  required Future<bool> Function() networkUnavailable,
  required bool Function(BuildContext) showWebsiteOnly,
  required String homePath,
  required void Function(BuildContext) onExit,
  required Exchange Function()? limitOrders,
}) => GoRoute(
  name: BullExchangeNavigation.dashboardName,
  path: BullExchangeNavigation.dashboardPath,
  redirect: (context, _) async {
    if (await networkUnavailable()) return homePath;
    if (!context.mounted) return null;
    if (!_signedIn(host.currentAccess()) || showWebsiteOnly(context)) {
      return BullExchangeNavigation.landingPath;
    }
    return null;
  },
  pageBuilder: (context, state) => NoTransitionPage(
    key: state.pageKey,
    child: _SessionReturn(
      host: host,
      onExit: onExit,
      child: _DashboardContent(
        host: host,
        onExit: onExit,
        limitOrders: limitOrders,
      ),
    ),
  ),
  routes: [?kycRoute],
);

bool _signedIn(ExchangeAccess access) => access.isSignedIn;

class _DashboardContent extends StatefulWidget {
  final ExchangeDashboardHost host;
  final void Function(BuildContext) onExit;
  final Exchange Function()? limitOrders;

  const _DashboardContent({
    required this.host,
    required this.onExit,
    required this.limitOrders,
  });

  @override
  State<_DashboardContent> createState() => _DashboardContentState();
}

class _DashboardContentState extends State<_DashboardContent> {
  final _refreshes = StreamController<void>.broadcast();

  @override
  void dispose() {
    unawaited(_refreshes.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.host;
    return ExchangeHomeView(
      watchDashboard: host.watchDashboard,
      exchange: host.exchange,
      preferences: host.preferences,
      refreshAccount: () => host.refreshAccount(context),
      stopDca: () => host.stopDca(context),
      homeCards: [
        if (widget.limitOrders case final exchange?)
          LimitOrdersManagementCard(
            exchange: exchange,
            refreshRequests: _refreshes.stream,
          ),
      ],
      onHomeRefresh: () => _refreshes.add(null),
      onOpenSettings: () => host.onOpenSettings(context),
      unreadSupportMessages: ExchangeSessionScope.watchUnreadSupportMessages(
        context,
      ),
      onOpenDca: () => host.onOpenDca(context),
      onWithdraw: () => host.onWithdraw(context),
      shortcuts: host.shortcuts,
      announcements: host.announcements,
      onExit: () => widget.onExit(context),
      failureMessage: host.failureMessage,
    );
  }
}

class _SessionReturn extends StatefulWidget {
  final ExchangeDashboardHost host;
  final void Function(BuildContext) onExit;
  final Widget child;

  const _SessionReturn({
    required this.host,
    required this.onExit,
    required this.child,
  });

  @override
  State<_SessionReturn> createState() => _SessionReturnState();
}

class _SessionReturnState extends State<_SessionReturn> {
  StreamSubscription<ExchangeAccess>? _subscription;

  @override
  void initState() {
    super.initState();
    var signedIn = _signedIn(widget.host.currentAccess());
    _subscription = widget.host.watchAccess().listen((access) {
      final current = _signedIn(access);
      final ended = signedIn && !current;
      signedIn = current;
      if (!mounted || !ended) return;
      // A settings push owns its session-loss navigation, including guarded
      // children it opened. The dashboard must not replace that stack first.
      final configuration = GoRouter.of(context)
          .routerDelegate
          .currentConfiguration;
      if (configuration.matches.any(
        (match) =>
            match is ImperativeRouteMatch &&
            match.route.name == ExchangeSettingsRoute.account.name,
      )) {
        return;
      }
      if (widget.host.currentAccess().isEnabled) {
        BullExchangeNavigation.goToLanding(context);
      } else {
        widget.onExit(context);
      }
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
