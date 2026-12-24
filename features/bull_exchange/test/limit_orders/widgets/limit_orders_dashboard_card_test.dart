import 'dart:async';

import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/limit_orders/presentation/limit_orders_list.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_orders_list_bloc.dart';
import 'package:bull_exchange/src/limit_orders/widgets/limit_orders_dashboard_card.dart';
import 'package:bull_ui/bull_ui.dart' show BullShimmerLine;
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

  testWidgets('Cancel all goes from the orders to the empty list without a '
      'loading skeleton in between', (tester) async {
    final reread = Completer<ExchangeRead<List<LimitOrder>>>();
    var reads = 0;
    final notifications =
        StreamController<
          Result<NotificationMessage, ExchangeFailure>
        >.broadcast();
    addTearDown(notifications.close);
    final bloc = LimitOrdersListBloc(
      calls: (
        list: () => reads++ == 0
            ? Future.value(ReadGot([limitOrder()]))
            : reread.future,
        cancelAll: () async => const CancelAllDone(),
      ),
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
    await tester.tap(find.text(labels.limitOrdersTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.text(labels.limitOrdersCancelAll));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .bySemanticsLabel(
            RegExp('^${labels.limitOrdersCancelAll}\$', caseSensitive: false),
          )
          .last,
    );
    await tester.pumpAndSettle();

    // The cancel answered and the list is being read again.
    expect(bloc.state, isA<ListRefreshing>());
    expect(find.byType(BullShimmerLine), findsNothing);
    expect(find.text(labels.limitOrdersNoneOpen), findsWidgets);

    // The exchange's notification for the cancelled order reads it again.
    bloc.add(const ListRefreshRequested());
    await tester.pump();
    await tester.pump();
    expect(find.byType(BullShimmerLine), findsNothing);

    reread.complete(const ReadGot([]));
    await tester.pumpAndSettle();
    expect(bloc.state, isA<ListShown>());
    expect(find.text(labels.limitOrdersNoneOpen), findsWidgets);
  });

  testWidgets('after Cancel all, a new order makes the empty page load '
      'again instead of saying none are open', (tester) async {
    final third = Completer<ExchangeRead<List<LimitOrder>>>();
    final answers = <Future<ExchangeRead<List<LimitOrder>>>>[
      Future.value(ReadGot([limitOrder()])),
      Future.value(const ReadGot(<LimitOrder>[])),
      third.future,
    ];
    final notifications =
        StreamController<
          Result<NotificationMessage, ExchangeFailure>
        >.broadcast();
    addTearDown(notifications.close);
    final bloc = LimitOrdersListBloc(
      calls: (
        list: () => answers.removeAt(0),
        cancelAll: () async => const CancelAllDone(),
      ),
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
    await tester.tap(find.text(labels.limitOrdersTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.text(labels.limitOrdersCancelAll));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .bySemanticsLabel(
            RegExp('^${labels.limitOrdersCancelAll}\$', caseSensitive: false),
          )
          .last,
    );
    await tester.pumpAndSettle();
    expect(bloc.state, isA<ListShown>());

    // A new order was placed from the empty page: the list is read again.
    bloc.add(const ListRefreshRequested(created: true));
    await tester.pump();
    await tester.pump();
    expect(bloc.state, isA<ListRefreshing>());
    expect(find.byType(BullShimmerLine), findsWidgets);
    expect(find.text(labels.limitOrdersNoneOpen), findsNothing);
    expect(find.text(labels.limitOrdersCreateNew.toUpperCase()), findsNothing);

    third.complete(ReadGot([limitOrder()]));
    await tester.pumpAndSettle();
    expect(find.text(labels.limitOrderStatusActive), findsOneWidget);
  });
}
