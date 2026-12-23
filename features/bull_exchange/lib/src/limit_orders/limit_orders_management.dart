import 'package:exchange/exchange.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show MaterialPage;

import 'limit_orders_navigation.dart';
import 'presentation/limit_order_details_bloc.dart';
import 'presentation/limit_orders_list_bloc.dart';
import 'views/limit_order_details_view.dart';
import 'widgets/limit_orders_dashboard_card.dart';

GoRoute limitOrderDetailsRoute(Exchange Function() exchange) => GoRoute(
  name: LimitOrdersNavigation.detailsName,
  path: LimitOrdersNavigation.detailsPath,
  pageBuilder: (context, state) {
    final id = state.pathParameters['orderId'];
    final child = id == null
        ? const SizedBox.shrink()
        : _details(exchange, state, id);
    // Opened from the placed screen, the details appear at once, in the
    // frame the create flow closes in, so what lies under it never shows.
    // Named as the router's own page is, for what observes navigation.
    final name = state.name ?? state.path;
    return state.uri.queryParameters['from'] == LimitOrdersNavigation.fromPlaced
        ? NoTransitionPage<void>(key: state.pageKey, name: name, child: child)
        : MaterialPage<void>(key: state.pageKey, name: name, child: child);
  },
);

Widget _details(Exchange Function() exchange, GoRouterState state, String id) =>
    BlocProvider(
      create: (_) {
        final capability = exchange();
        return LimitDetailsBloc(
          calls: (session) => limitDetailsCallsOf(capability, session),
          session: capability.currentSession,
          orderId: id,
          accessChanges: capability.watchAccess(),
          known: switch (state.extra) {
            final LimitOrder order => order,
            _ => null,
          },
        );
      },
      child: const LimitOrderDetailsView(),
    );

class LimitOrdersManagementCard extends StatelessWidget {
  final Exchange Function() exchange;
  final Stream<void> refreshRequests;

  const LimitOrdersManagementCard({
    required this.exchange,
    required this.refreshRequests,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) {
      final capability = exchange();
      return LimitOrdersListBloc(
        calls: limitOrdersListCallsOf(capability, capability.currentSession),
        notifications: capability.notifications,
        refreshRequests: refreshRequests,
      );
    },
    child: const LimitOrdersDashboardCard(),
  );
}
