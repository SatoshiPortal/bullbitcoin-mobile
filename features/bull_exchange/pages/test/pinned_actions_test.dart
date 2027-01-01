import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:exchange_pages/exchange_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pumpPage(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: page,
      ),
    );
  }

  testWidgets('ExchangeAuthPage.unavailable pins retry button at bottom', (
    tester,
  ) async {
    await pumpPage(
      tester,
      ExchangeAuthPage.unavailable(onExit: () {}, onRetry: () {}),
    );

    final button = find.byType(BullButton);
    expect(button, findsOneWidget);
    expect(tester.getBottomLeft(button).dy, greaterThan(540));
  });

  testWidgets('ExchangeFundMethodsPage pins retry button at bottom on error', (
    tester,
  ) async {
    await pumpPage(
      tester,
      ExchangeFundMethodsPage<String>(
        jurisdiction: null,
        jurisdictions: const [],
        methods: const [],
        picking: false,
        problem: const Text('Failed to load'),
        onJurisdiction: (_) {},
        onRetry: () {},
        onBack: () {},
      ),
    );

    final button = find.byType(BullButton);
    expect(button, findsOneWidget);
    expect(tester.getBottomLeft(button).dy, greaterThan(540));
  });

  testWidgets('ExchangeLimitIntroPage without balance pins fund button', (
    tester,
  ) async {
    await pumpPage(
      tester,
      ExchangeLimitIntroPage(hasBalance: false, onBack: () {}, onAction: () {}),
    );

    final button = find.byType(BullButton);
    expect(button, findsOneWidget);
    expect(tester.getBottomLeft(button).dy, greaterThan(540));
  });
}
