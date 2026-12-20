import 'package:bitcoin_price/src/presentation/cubit/price_chart_cubit.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

/// Closes the embedded chart once the user leaves the screen showing it:
/// switching between the wallet and exchange homes, or opening any other
/// screen, brings the balance back.
final class EmbeddedChartScope extends StatefulWidget {
  final Widget child;

  const EmbeddedChartScope({super.key, required this.child});

  @override
  State<EmbeddedChartScope> createState() => _EmbeddedChartScopeState();
}

final class _EmbeddedChartScopeState extends State<EmbeddedChartScope> {
  GoRouterDelegate? _router;
  Object? _location;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context)?.routerDelegate;
    if (identical(router, _router)) return;
    _router?.removeListener(_onRouteChanged);
    _router = router;
    _location = _locationOf(router);
    router?.addListener(_onRouteChanged);
  }

  /// The page on top. A screen pushed inside the shell keeps the shell's
  /// URI and top-level matches, so only its own page key tells it apart.
  static Object? _locationOf(GoRouterDelegate? router) {
    if (router == null) return null;
    return router.currentConfiguration.lastOrNull?.pageKey;
  }

  void _onRouteChanged() {
    final location = _locationOf(_router);
    if (location == _location) return;
    _location = location;
    final chart = context.read<PriceChartCubit>();
    if (chart.state.showChart) chart.hideChart();
  }

  @override
  void dispose() {
    _router?.removeListener(_onRouteChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
