import 'dart:async';

import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/limit_orders/presentation/limit_orders_list.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_orders_list_bloc.dart';
import 'package:bull_exchange/src/limit_orders/widgets/limit_orders_dashboard_card.dart';
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

import '../limit_order_fixtures.dart';

class _Orders extends Mock implements ExchangeLimitOrders {}

void main() {
  testWidgets('the row counts open orders and opens them as rows with Cancel '
      'all behind a confirm (prototype ex-dash, ex-limit-list, '
      'ex-limit-cancel-all)', (tester) async {
    final orders = _Orders();
    when(() => orders.listActive()).thenAnswer((_) async => Ok([limitOrder()]));
    final exchange = exchangeForTesting(
      limitOrders: orders,
      access: fixedAccessForTesting(const ExchangeAccessSignedIn(limitSession)),
    );
    final notifications =
        StreamController<
          Result<NotificationMessage, ExchangeFailure>
        >.broadcast();
    addTearDown(notifications.close);
    final bloc = LimitOrdersListBloc(
      calls: limitOrdersListCallsOf(exchange, limitSession),
      notifications: notifications.stream,
    );
    addTearDown(bloc.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: BlocProvider.value(
              value: bloc,
              child: const LimitOrdersDashboardCard(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final labels = ExchangeLocalizations.of(
      tester.element(find.byType(LimitOrdersDashboardCard)),
    );
    expect(bloc.state, isA<ListShown>());
    expect(find.text(labels.limitOrdersOpenCount(1)), findsOneWidget);
    expect(find.text(labels.limitOrderStatusActive), findsNothing);

    await tester.tap(find.text(labels.limitOrdersTitle));
    await tester.pumpAndSettle();
    expect(find.text(labels.limitOrderStatusActive), findsOneWidget);
    expect(find.text(labels.limitOrdersMaximumActiveHint), findsOneWidget);

    await tester.tap(find.text(labels.limitOrdersCancelAll));
    await tester.pumpAndSettle();
    expect(find.text(labels.limitOrdersCancelAllTitle), findsOneWidget);
    expect(find.text(labels.limitOrdersCancelAllMessage), findsOneWidget);
    await tester.tap(
      find.bySemanticsLabel(
        RegExp('^${labels.limitOrdersKeepThem}\$', caseSensitive: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(labels.limitOrdersCancelAllTitle), findsNothing);
    verifyNever(() => orders.cancelAll());
  });
}
