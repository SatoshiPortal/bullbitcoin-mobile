import 'package:backups/src/views/show_mnemonic_view.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _fake24Words = [
  'alpha01',
  'bravo02',
  'charlie03',
  'delta04',
  'echo05',
  'foxtrot06',
  'golf07',
  'hotel08',
  'india09',
  'juliet10',
  'kilo11',
  'lima12',
  'mike13',
  'november14',
  'oscar15',
  'papa16',
  'quebec17',
  'romeo18',
  'sierra19',
  'tango20',
  'uniform21',
  'victor22',
  'whiskey23',
  'counterrevolutionary',
];

void main() {
  testWidgets(
    'production RecoveryPhraseWord handles 24 words, long word, and textScaler 2.0 without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(402 * 2, 874 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(402, 874),
              textScaler: TextScaler.linear(2.0),
            ),
            child: Scaffold(
              body: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: 12,
                itemBuilder: (context, row) {
                  return Row(
                    children: [
                      RecoveryPhraseWord(
                        number: row + 1,
                        word: BullText(
                          _fake24Words[row],
                          style: context.bullType.body,
                        ),
                      ),
                      RecoveryPhraseWord(
                        number: row + 13,
                        word: BullText(
                          _fake24Words[row + 12],
                          style: context.bullType.body,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('counterrevolutionary'),
        200,
        scrollable: find.byType(Scrollable),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('24'), findsOneWidget);
      expect(find.text('counterrevolutionary'), findsOneWidget);

      final indexBoxes = tester.widgetList<SizedBox>(
        find.descendant(
          of: find.byType(RecoveryPhraseWord),
          matching: find.byWidgetPredicate(
            (widget) => widget is SizedBox && widget.width == 28,
          ),
        ),
      );
      expect(indexBoxes, isNotEmpty);
    },
  );
}
