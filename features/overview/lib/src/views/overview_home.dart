import 'dart:async';

import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:overview_pages/overview_pages.dart' show WalletHomePage;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Adapts the shared layout to Overview's route and refresh lifecycle.
class OverviewHome extends StatefulWidget {
  final String homePath;
  final Widget? empty;
  final bool isRefreshing;
  final VoidCallback refreshVisibleWallets;
  final Future<void> Function() waitForRefresh;
  final Future<void> Function() refreshWallets;
  final double Function(BuildContext) headerBackgroundHeight;
  final Widget header;
  final Widget announcements;
  final Widget warnings;
  final Widget consolidation;
  final Widget wallets;
  final Widget Function(int refresh) ark;
  final Widget bottomActions;

  const OverviewHome({
    super.key,
    required this.homePath,
    required this.empty,
    required this.isRefreshing,
    required this.refreshVisibleWallets,
    required this.waitForRefresh,
    required this.refreshWallets,
    required this.headerBackgroundHeight,
    required this.header,
    required this.announcements,
    required this.warnings,
    required this.consolidation,
    required this.wallets,
    required this.ark,
    required this.bottomActions,
  });

  @override
  State<OverviewHome> createState() => _OverviewHomeState();
}

class _OverviewHomeState extends State<OverviewHome> {
  GoRouter? _router;
  bool _homeVisible = false;
  int _arkRefresh = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // #2222: a fresh mount triggers a sync — covers cold boot and switching
      // back to the wallet tab (the shell rebuilds its child on switch, so this
      // screen remounts). The pop-back-to-home path, where this screen stays
      // mounted, is handled by the router listener below. The coordinator
      // throttles, so a redundant trigger is cheap.
      _onRouteChanged();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // #2222: sync whenever navigation lands back on the wallet home — e.g.
    // popping a pushed full-screen route (send/receive/settings) where this
    // screen stayed mounted beneath it. A RouteObserver can't see those pops:
    // home lives inside the tab shell while those routes are pushed on the root
    // navigator, so the pop reveals the *shell*, not home. The router's own
    // current location is the reliable signal across that boundary.
    final router = GoRouter.of(context);
    if (!identical(router, _router)) {
      _router?.routerDelegate.removeListener(_onRouteChanged);
      _router = router;
      router.routerDelegate.addListener(_onRouteChanged);
    }
  }

  void _onRouteChanged() {
    if (!mounted) return;
    final configuration = _router?.routerDelegate.currentConfiguration;
    final top = configuration?.lastOrNull;
    // A push keeps the base URI (/wallet). Its imperative match owns the
    // visible location, including Receive on the root navigator.
    final location = top is ImperativeRouteMatch
        ? top.matches.uri.path
        : configuration?.uri.path;
    final visible = location == widget.homePath;
    final becameVisible = visible && !_homeVisible;
    _homeVisible = visible;
    if (becameVisible) _refreshOnVisible();
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_onRouteChanged);
    super.dispose();
  }

  void _refreshOnVisible() {
    if (!mounted) return;
    setState(() => ++_arkRefresh);
    widget.refreshVisibleWallets();
    unawaited(BitcoinPriceFeature.refresh(context, onlyIfUnavailable: true));
  }

  @override
  Widget build(BuildContext context) => WalletHomePage(
    empty: widget.empty,
    isRefreshing: widget.isRefreshing,
    waitForRefresh: widget.waitForRefresh,
    onRefresh: () {
      setState(() => ++_arkRefresh);
      unawaited(BitcoinPriceFeature.refresh(context));
      return widget.refreshWallets();
    },
    headerBackgroundHeight: widget.headerBackgroundHeight,
    header: widget.header,
    announcements: widget.announcements,
    warnings: widget.warnings,
    consolidation: widget.consolidation,
    wallets: widget.wallets,
    ark: widget.empty == null
        ? widget.ark(_arkRefresh)
        : const SizedBox.shrink(),
    bottomActions: widget.bottomActions,
  );
}
