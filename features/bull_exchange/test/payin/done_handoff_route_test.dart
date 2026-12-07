import 'dart:async';

import 'package:bull_exchange/src/buy/ui/buy_flow_shell.dart';
import 'package:bull_exchange/src/pay/ui/pay_flow_shell.dart';
import 'package:bull_exchange/src/payin/exchange_payin_ui.dart';
import 'package:bull_exchange/src/payin/open_order_details.dart';
import 'package:bull_exchange/src/sell/ui/sell_flow_shell.dart';
import 'package:bull_exchange/src/ui/widgets/flow_status_page.dart';
import 'package:bull_ui/bull_ui.dart' show BullSuccessScreen;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart' show BtcNetwork;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:transactions/routes.dart';

import '../buy/buy_fixtures.dart';
import '../pay/pay_fixtures.dart';
import '../sell/sell_fixtures.dart';

class _RouteLog extends NavigatorObserver {
  final events = <String>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      events.add('push:${route.settings.name}');

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      events.add('remove:${route.settings.name}');

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      events.add(
        'replace:${oldRoute?.settings.name}->${newRoute?.settings.name}',
      );
}

Widget _field({
  required BtcNetwork type,
  required String value,
  required String label,
  required String hint,
  required bool enabled,
  required ValueChanged<String> onChanged,
  required ValueChanged<String?> onValidated,
}) => const SizedBox.shrink();

final ExchangePayinUi _payinUi = (
  walletCards: (_, _) => const SizedBox.shrink(),
  openWalletHome: (context) {},
  brandAsset: 'assets/none.png',
  successAsset: 'assets/none.png',
);

typedef _Pages = List<Page<void>> Function();

void main() {
  /// Opens `/flow` from `/` the way a user does, so back has somewhere to go.
  Future<_RouteLog> pumpFlow(WidgetTester tester, _Pages pages) async {
    final log = _RouteLog();
    final router = GoRouter(
      observers: [log],
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('Opened from')),
        GoRoute(
          path: '/flow',
          builder: (_, _) => Navigator(pages: pages(), onDidRemovePage: (_) {}),
        ),
        GoRoute(
          name: TransactionsRoute.orderTransactionDetails.name,
          path: TransactionsRoute.orderTransactionDetails.path,
          builder: (_, state) =>
              Text('Details ${state.pathParameters['orderId']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: ThemeData(extensions: testBullExtensions),
        routerConfig: router,
      ),
    );
    unawaited(router.push('/flow'));
    await tester.pumpAndSettle();
    return log;
  }

  void expectHandedOff(WidgetTester tester, _RouteLog log, String orderId) {
    // The flow is replaced, not covered: the details push as the flow leaves.
    final details = TransactionsRoute.orderTransactionDetails.name;
    expect(log.events.take(3), ['push:/', 'push:/flow', 'push:$details']);
    expect(
      log.events.skip(3),
      anyOf(equals(['remove:/flow']), equals(['replace:/flow->$details'])),
    );
    expect(find.text('Details $orderId'), findsOneWidget);
    // None of the former loading or success pages is left on the stack.
    expect(find.byType(BullSuccessScreen, skipOffstage: false), findsNothing);
    expect(find.byType(FlowStatusPage, skipOffstage: false), findsNothing);
  }

  void expectBackLeavesTheFlow(WidgetTester tester) {
    // Back from the details returns to where the flow was opened from.
    final context = tester.element(find.textContaining('Details '));
    GoRouter.of(context).pop();
  }

  testWidgets('a confirmed buy replaces its flow with the order details', (
    tester,
  ) async {
    final log = await pumpFlow(
      tester,
      () => buyPagesFor(
        buyDoneState,
        ui: (
          payoutField: _field,
          bitcoinAsset: '',
          openOrder: openOrderDetails,
        ),
        unit: BitcoinUnit.sats,
        onEvent: (_) {},
        now: () => buyBeforeDeadline,
      ),
    );
    expectHandedOff(tester, log, buyOrder().orderId);
    expectBackLeavesTheFlow(tester);
    await tester.pumpAndSettle();
    expect(find.text('Opened from'), findsOneWidget);
  });

  testWidgets('a finished sell replaces its flow with the order details', (
    tester,
  ) async {
    final log = await pumpFlow(
      tester,
      () => sellPagesFor(
        sellDoneState,
        ui: _payinUi,
        openOrder: (context, id) => openOrderDetails(context, id),
        onEvent: (_) {},
        now: () => sellNow,
      ),
    );
    expectHandedOff(tester, log, 's-1');
    expectBackLeavesTheFlow(tester);
    await tester.pumpAndSettle();
    expect(find.text('Opened from'), findsOneWidget);
  });

  for (final (name, state) in [
    ('a finished pay', payDoneState),
    ('a SINPE receipt', payReceiptState),
  ]) {
    testWidgets('$name replaces its flow with the order details', (
      tester,
    ) async {
      final log = await pumpFlow(
        tester,
        () => payPagesFor(
          state,
          ui: _payinUi,
          openOrder: (context, id) => openOrderDetails(context, id),
          onEvent: (_) {},
          now: () => payNow,
        ),
      );
      expectHandedOff(tester, log, 'p-1');
      expectBackLeavesTheFlow(tester);
      await tester.pumpAndSettle();
      expect(find.text('Opened from'), findsOneWidget);
    });
  }
}
