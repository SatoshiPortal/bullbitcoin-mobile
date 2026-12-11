import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
    theme: ThemeData(
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    home: child,
  );

  group('BullPageShell', () {
    testWidgets(
      'renders top bar with trailing widget, scrollable body, and pinned footer actions',
      (tester) async {
        final handle = tester.ensureSemantics();
        var backTapped = 0;
        var skipTapped = 0;
        var primaryTapped = 0;
        var secondaryTapped = 0;

        await tester.pumpWidget(
          wrap(
            BullPageShell(
              title: 'Before you start',
              onBack: () => backTapped++,
              trailing: BullButton.ghost(
                label: 'Skip',
                compact: true,
                uppercase: true,
                onPressed: () => skipTapped++,
              ),
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < 30; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('Item $i'),
                    ),
                ],
              ),
              showFooterDivider: true,
              footerActions: [
                BullButton.primary(
                  label: 'Continue',
                  uppercase: true,
                  onPressed: () => primaryTapped++,
                ),
                BullButton.secondary(
                  label: 'Import wallet',
                  uppercase: true,
                  onPressed: () => secondaryTapped++,
                ),
              ],
            ),
          ),
        );

        expect(find.text('Before you start'), findsOneWidget);
        expect(find.byType(SingleChildScrollView), findsOneWidget);
        expect(find.bySemanticsLabel('Continue'), findsOneWidget);
        expect(find.bySemanticsLabel('Import wallet'), findsOneWidget);

        await tester.tap(find.byTooltip('Back'));
        await tester.tap(find.bySemanticsLabel('Skip'));
        await tester.tap(find.bySemanticsLabel('Continue'));
        await tester.tap(find.bySemanticsLabel('Import wallet'));
        expect(backTapped, 1);
        expect(skipTapped, 1);
        expect(primaryTapped, 1);
        expect(secondaryTapped, 1);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        handle.dispose();
      },
    );

    testWidgets(
      'does not double-wrap scroll when caller owns ListView (scrollable: false)',
      (tester) async {
        await tester.pumpWidget(
          wrap(
            BullPageShell(
              title: 'Accounts',
              scrollable: false,
              body: ListView.builder(
                itemCount: 5,
                itemBuilder: (_, i) => Text('Row $i'),
              ),
            ),
          ),
        );
        expect(find.byType(SingleChildScrollView), findsNothing);
        expect(find.byType(ListView), findsOneWidget);
        expect(find.text('Row 0'), findsOneWidget);
      },
    );

    testWidgets('hides footer when keyboard is visible if requested', (
      tester,
    ) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(viewInsets: EdgeInsets.only(bottom: 300)),
          child: wrap(
            BullPageShell(
              title: 'Search',
              hideFooterWhenKeyboardVisible: true,
              body: const Text('Field'),
              footerActions: [
                BullButton.primary(label: 'Done', onPressed: () {}),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Done'), findsNothing);
    });

    testWidgets('supports full-bleed BullPatternBackground behind content', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(
          BullPageShell(
            background: const BullPatternBackground(
              tone: BullPatternTone.launch,
            ),
            body: const Text('OWN YOUR MONEY'),
            footerActions: [
              BullButton.onDark(
                label: 'Import wallet',
                uppercase: true,
                onPressed: () {},
              ),
            ],
          ),
        ),
      );
      expect(find.byType(BullPatternBackground), findsOneWidget);
      expect(find.text('OWN YOUR MONEY'), findsOneWidget);
    });
  });
}
