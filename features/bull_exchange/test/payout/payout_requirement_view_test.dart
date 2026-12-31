import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/payout/payout_requirement_view.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow.dart';
import 'package:bull_ui/bull_ui.dart' show BullCheckbox;
import 'package:bull_ui/testing.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../sell/sell_fixtures.dart';
import '../support/button_finder.dart';

void main() {
  final running = switch (sellRequirementsState) {
    SellRequirements(:final requirements) => requirements,
    _ => throw StateError('not at the requirements step'),
  };

  Future<ExchangeLocalizations> pump(
    WidgetTester tester,
    List<RequirementsEvent> events,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: PayoutRequirementView(
          title: 'Sell',
          running: running,
          onEvent: events.add,
          onBack: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ExchangeLocalizations.of(
      tester.element(find.byType(PayoutRequirementView)),
    );
  }

  testWidgets(
    'the Interac step: labelled fields, 40-character counters, a save row',
    (tester) async {
      final events = <RequirementsEvent>[];
      final labels = await pump(tester, events);
      expect(find.text(labels.withdrawInteracSecurityIntro), findsOneWidget);
      expect(
        find.text(labels.recipientsFieldSecurityQuestion.toUpperCase()),
        findsOneWidget,
      );
      expect(
        find.text(labels.recipientsFieldSecurityAnswer.toUpperCase()),
        findsOneWidget,
      );
      expect(find.text('Pet name?'), findsOneWidget);
      expect(find.text('Rex'), findsOneWidget);
      // Each field shows how much of its 40 characters is used.
      expect(find.text('9/40'), findsOneWidget);
      expect(find.text('3/40'), findsOneWidget);

      // The row's text toggles the box, as the box does.
      final saved = tester
          .widget<BullCheckbox>(find.byType(BullCheckbox))
          .checked;
      await tester.tap(find.text(labels.withdrawInteracSaveAsDefault));
      expect(
        events.last,
        isA<RequirementInteracEvent>().having(
          (e) => e.event,
          'event',
          isA<InteracSaveAsDefaultSet>().having((e) => e.save, 'save', !saved),
        ),
      );
    },
  );

  testWidgets('Continue sends the answer to be checked', (tester) async {
    final events = <RequirementsEvent>[];
    final labels = await pump(tester, events);
    // Buttons are uppercase, as in the prototype.
    expect(find.text(labels.recipientsContinue.toUpperCase()), findsOneWidget);
    await tester.tap(buttonLabeled(labels.recipientsContinue));
    expect(
      events.last,
      isA<RequirementInteracEvent>().having(
        (e) => e.event,
        'event',
        isA<InteracContinuePressed>(),
      ),
    );
  });
}
