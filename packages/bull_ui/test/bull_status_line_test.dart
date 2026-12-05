import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('renders the message, its detail and a named action', (
    tester,
  ) async {
    var taps = 0;
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        wrapWithTheme(
          BullStatusLine(
            message: 'Synced just now',
            detail: '3 peers',
            action: TextButton(
              onPressed: () => taps++,
              child: const Text('Refresh'),
            ),
          ),
        ),
      );
      expect(find.text('Synced just now 3 peers'), findsOneWidget);
      expect(find.bySemanticsLabel('Synced just now 3 peers'), findsOneWidget);
      expect(find.bySemanticsLabel('Refresh'), findsOneWidget);
      await tester.tap(find.text('Refresh'));
      expect(taps, 1);
    } finally {
      semantics.dispose();
    }
  });

  for (final tone in BullStatusTone.values) {
    testWidgets('${tone.name} maps to its token colour', (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(BullStatusLine(message: 'Status', tone: tone)),
      );
      final context = tester.element(find.byType(BullStatusLine));
      final colors = context.bull;
      final expected = switch (tone) {
        BullStatusTone.neutral => colors.textMuted,
        BullStatusTone.warning => colors.warning,
        BullStatusTone.success => colors.success,
        BullStatusTone.error => colors.error,
      };
      final dot = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(BullStatusLine),
              matching: find.byType(Container),
            )
            .first,
      );
      expect((dot.decoration as BoxDecoration).color, expected);
    });
  }

  testWidgets('resolves its tokens under the Field Manual preset', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.fieldManual(AppThemeType.dark),
        home: const Scaffold(
          body: BullStatusLine(message: 'Waiting for the network'),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final context = tester.element(find.byType(BullStatusLine));
    final dot = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(BullStatusLine),
            matching: find.byType(Container),
          )
          .first,
    );
    expect((dot.decoration as BoxDecoration).color, context.bull.textMuted);
  });

  for (final surface in BullSurfaceTone.values) {
    testWidgets(
      '${surface.name} surface resolves its tokens on paper and ink',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.fieldManual(AppThemeType.dark),
            home: Scaffold(
              body: BullStatusLine(
                message: 'Synced just now',
                detail: '3 peers',
                tone: BullStatusTone.warning,
                surface: surface,
              ),
            ),
          ),
        );
        final context = tester.element(find.byType(BullStatusLine));
        final ink = surface == BullSurfaceTone.ink;
        final dot = tester.widget<Container>(
          find
              .descendant(
                of: find.byType(BullStatusLine),
                matching: find.byType(Container),
              )
              .first,
        );
        expect(
          (dot.decoration as BoxDecoration).color,
          ink ? BullPatternInk.warning : context.bull.warning,
        );
        final text = tester.widget<Text>(
          find.descendant(
            of: find.byType(BullStatusLine),
            matching: find.byType(Text),
          ),
        );
        final children =
            (text.textSpan as TextSpan).children ?? const <InlineSpan>[];
        final spans = children.cast<TextSpan>();
        expect(
          spans.first.style?.color,
          ink ? BullPatternInk.text : context.bull.text,
        );
        expect(
          spans.last.style?.color,
          ink ? BullPatternInk.muted : context.bull.textMuted,
        );
      },
    );
  }

  testWidgets('wraps without overflow at 3x text scale', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(3)),
          child: Center(
            child: SizedBox(
              width: 320,
              child: BullStatusLine(
                message: 'The last backup is older than you think',
                detail: 'Back up again before moving funds',
                action: TextButton(
                  onPressed: () {},
                  child: const Text('Back up'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
