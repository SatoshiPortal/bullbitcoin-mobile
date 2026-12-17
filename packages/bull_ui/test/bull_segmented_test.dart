import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  group('BullSegmented', () {
    testWidgets('reports the tapped segment via onSelected', (tester) async {
      String? selected;
      await tester.pumpWidget(
        wrapWithTheme(
          BullSegmented(
            items: const {'All', 'Frozen'},
            onSelected: (v) => selected = v,
          ),
        ),
      );

      await tester.tap(find.text('Frozen'));
      await tester.pumpAndSettle();

      expect(selected, 'Frozen');
    });

    testWidgets('displays translated labels and selects by value', (
      tester,
    ) async {
      String? selected;
      await tester.pumpWidget(
        wrapWithTheme(
          BullSegmented(
            items: const {'regular', 'confidential'},
            labelBuilder: (value) =>
                value == 'confidential' ? 'Virement confidentiel' : value,
            height: BullSpacing.xxl,
            onSelected: (value) => selected = value,
          ),
        ),
      );

      expect(find.text('regular'), findsOneWidget);
      expect(find.text('confidential'), findsNothing);
      final translated = find.text('Virement confidentiel');
      final segment = find.ancestor(
        of: translated,
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.button == true,
        ),
      );
      expect(segment, findsOneWidget);
      final input = find.ancestor(
        of: translated,
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(input).shortestSide, greaterThanOrEqualTo(48));

      await tester.tap(translated);
      await tester.pumpAndSettle();
      expect(selected, 'confidential');
    });

    testWidgets('does not select a disabled segment', (tester) async {
      String? selected;
      await tester.pumpWidget(
        wrapWithTheme(
          BullSegmented(
            items: const {'All', 'Frozen'},
            disabledItems: const {'Frozen'},
            onSelected: (v) => selected = v,
          ),
        ),
      );

      await tester.tap(find.text('Frozen'));
      await tester.pumpAndSettle();

      expect(selected, isNull);
    });

    testWidgets('every segment reads at the label role size', (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(
          BullSegmented(
            items: const {'All', 'Frozen', 'Spent'},
            initialValue: 'All',
            disabledItems: const {'Spent'},
            onSelected: (_) {},
          ),
        ),
      );

      final label = BullTypography.standard.label.fontSize;
      for (final item in ['All', 'Frozen', 'Spent']) {
        final text = tester.widget<Text>(find.text(item));
        expect(text.style?.fontSize, label, reason: item);
      }
    });

    // Regression: the copy rounded every corner to 4px, doubling the
    // radius of the original and making the control visibly rounder than the
    // rest of the design system.
    testWidgets('clips to the design-system corner radius', (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(
          BullSegmented(items: const {'All', 'Frozen'}, onSelected: (_) {}),
        ),
      );

      final clip = tester.widget<ClipRRect>(find.byType(ClipRRect).first);
      expect(
        clip.borderRadius,
        BorderRadius.circular(BullShapes.standard.button),
      );
    });

    // Regression: the copy greyed disabled labels with textMuted instead of
    // outline, rendering them darker than the original in light mode.
    testWidgets('greys a disabled label with the outline token', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithTheme(
          BullSegmented(
            items: const {'All', 'Frozen'},
            disabledItems: const {'Frozen'},
            onSelected: (_) {},
          ),
        ),
      );

      final label = tester.widget<Text>(find.text('Frozen'));
      expect(label.style?.color, testBullTheme.outline.withValues(alpha: 0.5));
    });

    testWidgets('restyles the selected label when initialValue changes', (
      tester,
    ) async {
      Widget build(String initialValue) => wrapWithTheme(
        BullSegmented(
          items: const {'All', 'Frozen'},
          initialValue: initialValue,
          onSelected: (_) {},
        ),
      );
      Color? colorOf(String label) =>
          tester.widget<Text>(find.text(label)).style?.color;

      await tester.pumpWidget(build('All'));
      expect(colorOf('All'), testBullTheme.primary);

      await tester.pumpWidget(build('Frozen'));
      await tester.pumpAndSettle();

      expect(colorOf('Frozen'), testBullTheme.primaryText);
      expect(colorOf('All'), isNot(testBullTheme.primaryText));
    });

    // Regression: the selected label used primary, whose #C50909 on the dark
    // #000000 page reads at roughly 3.4:1. The design system reserves primary
    // for fills that carry white text and primaryText for brand text, which in
    // the light palette is the same colour.
    for (final (type, colors) in [
      (AppThemeType.light, AppColors.light),
      (AppThemeType.dark, AppColors.dark),
    ]) {
      testWidgets('colours the selected label with primaryText ($type)', (
        tester,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(type),
            localizationsDelegates: bullUiLocalizationsDelegates,
            supportedLocales: BullUiLocalizations.supportedLocales,
            home: Scaffold(
              body: BullSegmented(
                items: const {'All', 'Frozen'},
                onSelected: (_) {},
              ),
            ),
          ),
        );

        final selected = tester.widget<Text>(find.text('All'));
        expect(selected.style?.color, colors.primaryText, reason: '$type');
      });
    }

    testWidgets('compact variant renders a 34 dp track inside a 48 dp target', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        String? selected;
        for (final (type, colors) in [
          (AppThemeType.light, AppColors.light),
          (AppThemeType.dark, AppColors.dark),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData(type),
              localizationsDelegates: bullUiLocalizationsDelegates,
              supportedLocales: BullUiLocalizations.supportedLocales,
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 120,
                    child: BullSegmented(
                      compact: true,
                      items: const {'BTC', 'sats'},
                      initialValue: 'sats',
                      onSelected: (value) => selected = value,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final control = find.byType(BullSegmented);
          expect(tester.getSize(control), const Size(120, 48), reason: '$type');
          final satsText = tester.widget<Text>(find.text('sats'));
          expect(satsText.style?.color, colors.primaryText, reason: '$type');
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        }

        await tester.tap(find.text('BTC'));
        await tester.pumpAndSettle();
        expect(selected, 'BTC');
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('compact variant ignores taps on disabled segments', (
      tester,
    ) async {
      String? selected;
      await tester.pumpWidget(
        wrapWithTheme(
          SizedBox(
            width: 120,
            child: BullSegmented(
              compact: true,
              items: const {'BTC', 'sats'},
              disabledItems: const {'sats'},
              onSelected: (value) => selected = value,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('sats'));
      await tester.pumpAndSettle();
      expect(selected, isNull);
    });
  });
}
