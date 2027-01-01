import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    for (final withTitle in [true, false]) {
      testWidgets('note text starts at the content edge without an icon '
          '(scale $scale, title $withTitle)', (tester) async {
        await tester.pumpWidget(
          wrapWithTheme(
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: SizedBox(
                height: 320,
                child: BullInfoCard(
                  title: withTitle ? 'Unable to connect to Boltz' : null,
                  description: 'Tap to configure',
                  tagColor: testBullTheme.error,
                  bgColor: testBullTheme.errorContainer,
                ),
              ),
            ),
          ),
        );
        expect(find.byIcon(Icons.info_outline_rounded), findsNothing);
        final card = find.byType(BullInfoCard);
        final left = tester.getTopLeft(card).dx + 4 + 8; // Accent and padding.
        expect(tester.getTopLeft(find.text('Tap to configure')).dx, left);
        if (withTitle) {
          final title = find.text('Unable to connect to Boltz');
          expect(tester.getTopLeft(title).dx, left);
          expect(
            tester.getTopLeft(find.text('Tap to configure')).dy -
                tester.getBottomLeft(title).dy,
            4,
          );
        }
      });
    }
  }

  testWidgets('a card action has a name and a 48 dp target', (tester) async {
    final semantics = tester.ensureSemantics();
    var opened = false;
    await tester.pumpWidget(
      wrapWithTheme(
        BullInfoCard(
          description: 'Try again',
          tagColor: testBullTheme.error,
          bgColor: testBullTheme.errorContainer,
          onTap: () => opened = true,
        ),
      ),
    );

    final action = find.byType(InkWell);
    expect(tester.getSize(action).shortestSide, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel(RegExp('Try again')), findsOneWidget);
    expect(find.bySemanticsLabel('Try again'), findsOneWidget);
    await tester.tap(action);
    expect(opened, isTrue);
    semantics.dispose();
  });

  testWidgets('announces the title and description once', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        wrapWithTheme(
          BullInfoCard(
            title: 'Payment instructions',
            description: 'Keep the reference',
            tagColor: testBullTheme.info,
            bgColor: testBullTheme.surfaceContainer,
            onTap: () {},
          ),
        ),
      );

      expect(
        find.bySemanticsLabel('Payment instructions\nKeep the reference'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('Payment instructions')),
        findsOneWidget,
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('an informational card has no tap target', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        BullInfoCard(
          title: '',
          description: 'Keep the payment reference',
          tagColor: testBullTheme.info,
          bgColor: testBullTheme.surfaceContainer,
        ),
      ),
    );

    expect(find.byType(InkWell), findsNothing);
    expect(find.text('Keep the payment reference'), findsOneWidget);
  });

  testWidgets('a tile is outlined, with a tinted title and no icon', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        BullInfoCard(
          title: 'Bank holiday',
          description: 'Banks are closed.',
          tagColor: testBullTheme.warning,
          bgColor: testBullTheme.cardBackground,
          tile: true,
        ),
      ),
    );
    final title = tester.widget<Text>(find.text('Bank holiday'));
    expect(title.style?.color, testBullTheme.warning);
    expect(find.byType(Icon), findsNothing);
    final description = tester.widget<Text>(find.text('Banks are closed.'));
    expect(description.style?.fontSize, 14);
    final fill = tester.widget<Container>(find.byType(Container));
    expect(
      fill.decoration,
      isA<BoxDecoration>()
          .having((d) => d.border, 'border', isNotNull)
          .having((d) => d.color, 'fill', testBullTheme.cardBackground),
    );
  });
}
