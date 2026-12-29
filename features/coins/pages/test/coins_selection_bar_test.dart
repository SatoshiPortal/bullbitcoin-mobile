import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullUiLocalizations, bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:coins_pages/coins_pages.dart' show CoinsLocalizations;
import 'package:coins_pages/src/coins_selection_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'shows Label and Freeze above Sweep and Send, spending only spendable coins',
    (tester) async {
      var labelTaps = 0;
      var sends = 0;
      var sweeps = 0;
      var freezes = 0;
      var unfreezes = 0;
      Widget buildApp({
        required bool anyFrozen,
        bool canFreeze = true,
        bool canUnfreeze = false,
      }) => MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: [
          CoinsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: Scaffold(
          bottomNavigationBar: CoinsSelectionBar(
            data: (
              canLabel: true,
              canSpend: !anyFrozen,
              canFreeze: canFreeze,
              canUnfreeze: canUnfreeze,
            ),
            onLabel: () => labelTaps++,
            onSend: () => sends++,
            onSweep: () => sweeps++,
            onFreeze: () => freezes++,
            onUnfreeze: () => unfreezes++,
          ),
        ),
      );
      BullButton button(String label) =>
          tester.widget<BullButton>(find.widgetWithText(BullButton, label));

      await tester.pumpWidget(buildApp(anyFrozen: false));

      expect(find.text('LABEL'), findsOneWidget);
      expect(find.text('FREEZE'), findsOneWidget);
      expect(find.text('SWEEP'), findsOneWidget);
      expect(find.text('SEND'), findsOneWidget);
      expect(find.text('UNFREEZE'), findsNothing);
      expect(
        tester.getTopLeft(find.text('SWEEP')).dx,
        lessThan(tester.getTopLeft(find.text('SEND')).dx),
      );
      expect(
        tester.getTopLeft(find.text('LABEL')).dx,
        lessThan(tester.getTopLeft(find.text('FREEZE')).dx),
      );
      expect(
        tester.getTopLeft(find.text('FREEZE')).dy,
        lessThan(tester.getTopLeft(find.text('SEND')).dy),
      );
      expect(
        tester.getTopLeft(find.text('SWEEP')).dy,
        tester.getTopLeft(find.text('SEND')).dy,
      );

      await tester.tap(find.text('FREEZE'));
      await tester.tap(find.text('SWEEP'));
      await tester.tap(find.text('SEND'));
      await tester.tap(find.text('LABEL'));
      expect((labelTaps, freezes, sweeps, sends), (1, 1, 1, 1));

      // A mixed selection keeps the buttons but disables spending.
      await tester.pumpWidget(buildApp(anyFrozen: true, canFreeze: false));
      expect(find.text('SEND'), findsOneWidget);
      expect(button('SEND').disabled, isTrue);
      expect(button('SWEEP').disabled, isTrue);
      expect(button('FREEZE').disabled, isTrue);

      // Only frozen coins selected: Freeze becomes Unfreeze.
      await tester.pumpWidget(
        buildApp(anyFrozen: true, canFreeze: false, canUnfreeze: true),
      );
      expect(find.text('FREEZE'), findsNothing);
      await tester.tap(find.text('UNFREEZE'));
      expect(unfreezes, 1);
      expect(button('SEND').disabled, isTrue);
    },
  );
}
