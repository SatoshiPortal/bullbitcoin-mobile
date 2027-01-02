import 'package:bull_exchange/src/buy/buy_navigation.dart';
import 'package:bull_exchange/src/buy/buy_router.dart';
import 'package:bull_exchange/src/exchange_landing_navigation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const payment = (
    destination: 'bc1qrecipient',
    amountSat: 20000,
    currencyCode: 'CAD',
  );

  for (final (bought, page) in [(false, 'caller'), (true, 'exchange')]) {
    testWidgets('Buy left with bought $bought shows the $page', (tester) async {
      Object? opened;
      final router = GoRouter(
        initialLocation: '/caller',
        routes: [
          GoRoute(
            path: '/caller',
            builder: (context, _) => TextButton(
              onPressed: () => BuyNavigation.openPayment(context, payment),
              child: const Text('caller'),
            ),
          ),
          GoRoute(
            path: '/buy',
            name: BuyRoute.buy.name,
            builder: (context, state) {
              opened = state.extra;
              return TextButton(
                onPressed: () => context.pop(bought),
                child: const Text('leave'),
              );
            },
          ),
          GoRoute(
            path: '/exchange',
            name: BullExchangeNavigation.dashboardName,
            builder: (_, _) => const Text('exchange'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.tap(find.text('caller'));
      await tester.pumpAndSettle();
      expect(opened, payment);

      await tester.tap(find.text('leave'));
      await tester.pumpAndSettle();
      expect(find.text(page), findsOneWidget);
      expect(router.canPop(), isFalse);
    });
  }
}
