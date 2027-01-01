import 'dart:async';

import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/limit_orders/presentation/limit_orders_list.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_orders_list_bloc.dart';
import 'package:bull_exchange/src/limit_orders/widgets/limit_orders_dashboard_card.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullFadingLinearProgress, BullShimmerLine;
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
  testWidgets(
    'cached rows never authorize writes; Retry recovers authorization',
    (tester) async {
      final initial = Completer<ExchangeRead<LimitOrderActiveSnapshot>>();
      final cached = [limitOrder(id: 'cached')];
      final live = [limitOrder(id: 'live'), limitOrder(id: 'second')];
      var authorizations = 0;
      final bloc = LimitOrdersListBloc(
        calls: (
          listCached: () async => Ok(cached),
          listAuthorized: () => authorizations++ == 0
              ? initial.future
              : Future.value(ReadGot(limitSnapshot(live))),
          cancelAll: () async => throw StateError('Unexpected cancel all'),
        ),
        notifications: const Stream.empty(),
      );
      addTearDown(bloc.close);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
          supportedLocales: ExchangeLocalizations.supportedLocales,
          home: Scaffold(
            body: BlocProvider.value(
              value: bloc,
              child: const LimitOrdersDashboardCard(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final labels = ExchangeLocalizations.of(
        tester.element(find.byType(LimitOrdersDashboardCard)),
      );
      expect(find.text(labels.limitOrdersOpenCount(1)), findsOneWidget);
      await tester.tap(find.text(labels.limitOrdersTitle));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(BullShimmerLine), findsNothing);
      expect(
        tester
            .widget<BullFadingLinearProgress>(
              find.byType(BullFadingLinearProgress),
            )
            .trigger,
        isTrue,
      );
      expect(find.text(labels.limitOrderStatusActive), findsOneWidget);
      BullButton button(String label) => tester.widget<BullButton>(
        find.byWidgetPredicate(
          (widget) => widget is BullButton && widget.label == label,
        ),
      );
      expect(button(labels.limitOrdersCreateNew).disabled, isTrue);
      expect(button(labels.limitOrdersCancelAll).disabled, isTrue);

      initial.complete(ReadGot(limitSnapshot(live, contradiction: true)));
      await tester.pumpAndSettle();
      expect(find.text(labels.limitOrderStatusActive), findsNWidgets(2));
      expect(
        find.text(labels.limitOrdersAuthorizationUnavailable),
        findsOneWidget,
      );
      expect(button(labels.limitOrdersCreateNew).disabled, isTrue);
      expect(button(labels.limitOrdersCancelAll).disabled, isTrue);

      await tester.tap(find.text(labels.retry));
      await tester.pumpAndSettle();
      expect(authorizations, 2);
      expect(
        find.text(labels.limitOrdersAuthorizationUnavailable),
        findsNothing,
      );
      expect(button(labels.limitOrdersCreateNew).disabled, isFalse);
      expect(button(labels.limitOrdersCancelAll).disabled, isFalse);
    },
  );

  testWidgets('the row counts open orders and opens them as rows with Cancel '
      'all behind a confirm (prototype ex-dash, ex-limit-list, '
      'ex-limit-cancel-all)', (tester) async {
    final orders = _Orders();
    when(() => orders.listActiveCached()).thenAnswer((_) async => const Ok([]));
    when(() => orders.listActiveAuthorized())
        .thenAnswer((_) async => Ok(limitSnapshot([limitOrder()])));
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

    await tester.tap(
      find.bySemanticsLabel(
        RegExp('^${labels.limitOrdersCancelAll}\$', caseSensitive: false),
      ),
    );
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
    final reread = Completer<ExchangeRead<LimitOrderActiveSnapshot>>();
    var reads = 0;
    final notifications =
        StreamController<
          Result<NotificationMessage, ExchangeFailure>
        >.broadcast();
    addTearDown(notifications.close);
    final bloc = LimitOrdersListBloc(
      calls: (
        listCached: () async => const Ok([]),
        listAuthorized: () => reads++ == 0
            ? Future.value(ReadGot(limitSnapshot([limitOrder()])))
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
    await tester.tap(
      find.bySemanticsLabel(
        RegExp('^${labels.limitOrdersCancelAll}\$', caseSensitive: false),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .bySemanticsLabel(
            RegExp('^${labels.limitOrdersCancelAll}\$', caseSensitive: false),
          )
          .last,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // The cancel answered and the list is being read again.
    expect(bloc.state, isA<ListRefreshing>());
    expect(find.byType(BullShimmerLine), findsNothing);
    expect(find.text(labels.limitOrdersNoneOpen), findsWidgets);

    // The exchange's notification for the cancelled order reads it again.
    bloc.add(const ListRefreshRequested());
    await tester.pump();
    await tester.pump();
    expect(find.byType(BullShimmerLine), findsNothing);

    reread.complete(ReadGot(limitSnapshot([])));
    await tester.pumpAndSettle();
    expect(bloc.state, isA<ListShown>());
    expect(find.text(labels.limitOrdersNoneOpen), findsWidgets);
  });

  testWidgets('after Cancel all, a new order makes the empty page load '
      'again instead of saying none are open', (tester) async {
    final third = Completer<ExchangeRead<LimitOrderActiveSnapshot>>();
    final answers = <Future<ExchangeRead<LimitOrderActiveSnapshot>>>[
      Future.value(ReadGot(limitSnapshot([limitOrder()]))),
      Future.value(ReadGot(limitSnapshot([]))),
      third.future,
    ];
    final notifications =
        StreamController<
          Result<NotificationMessage, ExchangeFailure>
        >.broadcast();
    addTearDown(notifications.close);
    final bloc = LimitOrdersListBloc(
      calls: (
        listCached: () async => const Ok([]),
        listAuthorized: () => answers.removeAt(0),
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
    await tester.tap(
      find.bySemanticsLabel(
        RegExp('^${labels.limitOrdersCancelAll}\$', caseSensitive: false),
      ),
    );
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

    third.complete(ReadGot(limitSnapshot([limitOrder()])));
    await tester.pumpAndSettle();
    expect(find.text(labels.limitOrderStatusActive), findsOneWidget);
  });

  testWidgets('list page pins Create New and Cancel All in the shell footer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final bloc = LimitOrdersListBloc(
      calls: (
        listCached: () async => Ok([limitOrder()]),
        listAuthorized: () async => ReadGot(limitSnapshot([limitOrder()])),
        cancelAll: () async => throw StateError('Unexpected cancel all'),
      ),
      notifications: const Stream.empty(),
    );
    addTearDown(bloc.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: bloc,
        child: MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
          supportedLocales: ExchangeLocalizations.supportedLocales,
          home: const Scaffold(body: LimitOrdersDashboardCard()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final labels = ExchangeLocalizations.of(
      tester.element(find.byType(LimitOrdersDashboardCard)),
    );
    await tester.tap(find.text(labels.limitOrdersTitle));
    await tester.pumpAndSettle();

    final createNew = find.text(labels.limitOrdersCreateNew.toUpperCase());
    final cancelAll = find.bySemanticsLabel(
      RegExp('^${labels.limitOrdersCancelAll}\$', caseSensitive: false),
    );
    expect(createNew, findsOneWidget);
    expect(cancelAll, findsOneWidget);
    expect(tester.getBottomLeft(createNew).dy, greaterThan(540));
    expect(
      tester.getBottomLeft(cancelAll).dy,
      lessThan(tester.getTopLeft(createNew).dy),
    );
  });
}
