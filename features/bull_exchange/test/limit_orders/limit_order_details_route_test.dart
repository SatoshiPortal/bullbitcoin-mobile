import 'package:bull_exchange/bull_exchange.dart';
import 'package:bull_exchange/src/bull_exchange_feature.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_order_details_flow.dart';
import 'package:bull_exchange/src/limit_orders/views/limit_order_details_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullCopyValue, BullThemeX, bullUiLocalizationsDelegate;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:exchange/steps.dart' show ReadProblemMissing;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

import 'limit_order_fixtures.dart';

class _Orders extends Mock implements ExchangeLimitOrders {}

Widget _app(Widget home) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: const [
    ...ExchangeLocalizations.localizationsDelegates,
    bullUiLocalizationsDelegate,
  ],
  home: home,
);

void main() {
  testWidgets('an order passed to the route shows before its read answers', (
    tester,
  ) async {
    final orders = _Orders();
    final read = Completer<Result<LimitOrder, ExchangeFailure>>();
    when(() => orders.get('selected')).thenAnswer((_) => read.future);
    final exchange = exchangeForTesting(
      limitOrders: orders,
      access: fixedAccessForTesting(const ExchangeAccessSignedIn(limitSession)),
    );
    final feature = mountBullExchange(
      networkUnavailable: () async => false,
      showWebsiteOnly: (_) => false,
      unavailableRedirectPath: '/wallet',
      onExit: (_) {},
      limitOrders: () => exchange,
    );
    final router = GoRouter(
      initialLocation: '/limit-orders/selected',
      initialExtra: limitOrder(id: 'selected'),
      routes: [?feature.limitOrderDetails],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
      ),
    );
    await tester.pump();
    expect(find.text('ASK ABOUT THIS ORDER'), findsOneWidget);
    expect(find.text('CANCEL ORDER'), findsNothing);
    verify(() => orders.get('selected')).called(1);
    read.complete(
      Ok(limitOrder(id: 'selected', status: LimitOrderStatus.executed)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Executed'), findsOneWidget);
  });

  group('the real font', () {
    setUpAll(() async {
      final font = [
        File('../../assets/fonts/GolosText.ttf'),
        File('assets/fonts/GolosText.ttf'),
      ].firstWhere((file) => file.existsSync());
      await (FontLoader(
        'Golos Text',
      )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
    });

    // 320: iPhone SE (1st gen); 375: iPhone 13 mini; 390, 430: iPhone 13
    // and Pro Max. The label wraps only when the text is enlarged.
    for (final (width, scale, lines) in [
      (320.0, 1.0, equals(1)),
      (375.0, 1.0, equals(1)),
      (390.0, 1.0, equals(1)),
      (430.0, 1.0, equals(1)),
      (375.0, 1.5, greaterThan(1)),
    ]) {
      testWidgets('Estimated buy price at $width dp, text x$scale', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          _app(LimitOrderTechnicalDetailsPage(order: limitOrder())),
        );
        final label = find.text('Estimated buy price');
        final painter = TextPainter(
          text: TextSpan(
            text: 'Estimated buy price',
            style: tester.widget<Text>(label).style,
          ),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(tester.element(label)),
        )..layout(maxWidth: tester.getSize(label).width);
        addTearDown(painter.dispose);
        expect(painter.computeLineMetrics().length, lines);
      });
    }
  });

  for (final (location, instant) in const [
    ('/limit-orders/selected?from=placed', true),
    ('/limit-orders/selected', false),
  ]) {
    testWidgets('details from the placed screen appear without a transition: '
        '$location', (tester) async {
      final orders = _Orders();
      when(() => orders.get('selected'))
          .thenAnswer((_) async => Ok(limitOrder(id: 'selected')));
      final exchange = exchangeForTesting(
        limitOrders: orders,
        access: fixedAccessForTesting(
          const ExchangeAccessSignedIn(limitSession),
        ),
      );
      final feature = mountBullExchange(
        networkUnavailable: () async => false,
        showWebsiteOnly: (_) => false,
        unavailableRedirectPath: '/wallet',
        onExit: (_) {},
        limitOrders: () => exchange,
      );
      final router = GoRouter(
        initialLocation: location,
        initialExtra: limitOrder(id: 'selected'),
        routes: [?feature.limitOrderDetails],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: const [
            ...ExchangeLocalizations.localizationsDelegates,
            bullUiLocalizationsDelegate,
          ],
          supportedLocales: ExchangeLocalizations.supportedLocales,
        ),
      );
      await tester.pumpAndSettle();
      final route = ModalRoute.of(
        tester.element(find.byType(LimitOrderDetailsView)),
      );
      expect(route?.transitionDuration == Duration.zero, instant);
      // Named as the router's own page is, for navigation observers.
      expect(route?.settings.name, LimitOrdersNavigation.detailsName);
    });
  }

  testWidgets('Technical details follow the refresh and close with the '
      'order', (tester) async {
    final orders = _Orders();
    final read = Completer<Result<LimitOrder, ExchangeFailure>>();
    when(() => orders.get('selected')).thenAnswer((_) => read.future);
    final exchange = exchangeForTesting(
      limitOrders: orders,
      access: fixedAccessForTesting(const ExchangeAccessSignedIn(limitSession)),
    );
    final feature = mountBullExchange(
      networkUnavailable: () async => false,
      showWebsiteOnly: (_) => false,
      unavailableRedirectPath: '/wallet',
      onExit: (_) {},
      limitOrders: () => exchange,
    );
    final router = GoRouter(
      initialLocation: '/limit-orders/selected',
      initialExtra: limitOrder(id: 'selected'),
      routes: [?feature.limitOrderDetails],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('TECHNICAL DETAILS'));
    await tester.tap(find.text('TECHNICAL DETAILS'));
    await tester.pumpAndSettle();
    expect(find.byType(LimitOrderTechnicalDetailsPage), findsOneWidget);
    expect(find.text('Waiting for the price'), findsOneWidget);

    // The order is gone: the page closes onto "not found" underneath.
    read.complete(
      const Err(ExchangeLimitOrderFailure(ExchangeLimitOrderProblem.notFound)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LimitOrderTechnicalDetailsPage), findsNothing);
    expect(find.text('This limit order could not be found.'), findsOneWidget);
  });

  testWidgets('leaving Technical details as the refresh ends the order '
      'closes nothing else', (tester) async {
    final orders = _Orders();
    final read = Completer<Result<LimitOrder, ExchangeFailure>>();
    when(() => orders.get('selected')).thenAnswer((_) => read.future);
    final exchange = exchangeForTesting(
      limitOrders: orders,
      access: fixedAccessForTesting(const ExchangeAccessSignedIn(limitSession)),
    );
    final feature = mountBullExchange(
      networkUnavailable: () async => false,
      showWebsiteOnly: (_) => false,
      unavailableRedirectPath: '/wallet',
      onExit: (_) {},
      limitOrders: () => exchange,
    );
    final router = GoRouter(
      initialLocation: '/limit-orders/selected',
      initialExtra: limitOrder(id: 'selected'),
      routes: [?feature.limitOrderDetails],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('TECHNICAL DETAILS'));
    await tester.tap(find.text('TECHNICAL DETAILS'));
    await tester.pumpAndSettle();

    // Back, and the refresh answers while the page is still sliding away.
    await tester.tap(find.byTooltip('Back').last);
    await tester.pump(const Duration(milliseconds: 50));
    read.complete(
      const Err(ExchangeLimitOrderFailure(ExchangeLimitOrderProblem.notFound)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('This limit order could not be found.'), findsOneWidget);
  });

  testWidgets('a long value opens in full and labels are never cut', (
    tester,
  ) async {
    const address = 'bc1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p';
    await tester.pumpWidget(
      _app(LimitOrderTechnicalDetailsPage(order: limitOrder(address: address))),
    );
    final label = tester.widget<Text>(find.text('Estimated buy price'));
    expect(label.maxLines, isNull);
    expect(label.overflow, isNull);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is BullCopyValue && widget.value == address,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SelectableText, address), findsOneWidget);
  });

  testWidgets('the mounted details route loads the selected active order', (
    tester,
  ) async {
    final orders = _Orders();
    when(() => orders.get('selected'))
        .thenAnswer((_) async => Ok(limitOrder(id: 'selected')));
    final exchange = exchangeForTesting(
      limitOrders: orders,
      access: fixedAccessForTesting(const ExchangeAccessSignedIn(limitSession)),
    );
    final feature = mountBullExchange(
      networkUnavailable: () async => false,
      showWebsiteOnly: (_) => false,
      unavailableRedirectPath: '/wallet',
      onExit: (_) {},
      limitOrders: () => exchange,
    );
    final router = GoRouter(
      initialLocation: '/limit-orders/selected',
      routes: [
        ?feature.limitOrderDetails,
        GoRoute(
          name: ExchangeSupportChatNavigation.routeName,
          path: ExchangeSupportChatNavigation.path,
          builder: (_, state) =>
              Text((state.extra as ExchangeSupportChatDraft).initialMessage),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
      ),
    );
    await tester.pumpAndSettle();
    verify(() => orders.get('selected')).called(1);
    // The order number is a technical detail (prototype `ex-limit-tech`).
    expect(find.text('LO-1'), findsNothing);
    await tester.tap(find.text('ASK ABOUT THIS ORDER'));
    await tester.pumpAndSettle();
    expect(find.text('Order number: LO-1'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('TECHNICAL DETAILS'));
    await tester.tap(find.text('TECHNICAL DETAILS'));
    await tester.pumpAndSettle();
    expect(find.text('LO-1'), findsOneWidget);
    // An active order waits for the price, in amber (prototype `.amber`).
    final status = find.text('Waiting for the price');
    final context = tester.element(status);
    expect(tester.widget<Text>(status).style?.color, context.bull.warning);
  });

  testWidgets('a missing limit order pins Retry without order facts', (
    tester,
  ) async {
    final events = <LimitDetailsEvent>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        home: Builder(
          builder: (context) => limitDetailsPageFor(
            context,
            const DetailsFailed(
              limitSession,
              'missing',
              1,
              ReadProblemMissing(),
            ),
            events.add,
          ),
        ),
      ),
    );
    expect(find.text('This limit order could not be found.'), findsOneWidget);
    expect(find.text('Order number'), findsNothing);
    expect(find.text('ASK ABOUT THIS ORDER'), findsNothing);
    final retry = find.text('RETRY');
    expect(tester.getBottomLeft(retry).dy, greaterThan(500));
    await tester.tap(retry);
    expect(events, [isA<DetailsRetryPressed>()]);
  });
}
