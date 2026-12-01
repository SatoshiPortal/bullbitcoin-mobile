import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview/src/ui/screens/overview_home.dart';

void main() {
  testWidgets('the empty network view starts below the home app bar', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            appBar: AppBar(title: const Text('bar')),
            extendBodyBehindAppBar: true,
            body: OverviewHome(
              homePath: '/wallet',
              empty: const Align(
                alignment: Alignment.topLeft,
                child: Text('empty'),
              ),
              isRefreshing: false,
              refreshVisibleWallets: () {},
              waitForRefresh: () async {},
              refreshWallets: () async {},
              headerBackgroundHeight: (_) => 0,
              header: const SizedBox.shrink(),
              announcements: const SizedBox.shrink(),
              warnings: const SizedBox.shrink(),
              consolidation: const SizedBox.shrink(),
              wallets: const SizedBox.shrink(),
              ark: (_) => const SizedBox.shrink(),
              bottomActions: const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();

    expect(
      tester.getTopLeft(find.text('empty')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.byType(AppBar)).dy),
    );
  });
}
