import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  group('BullSegmented', () {
    for (final compact in [false, true]) {
      testWidgets(
        'a controlled ${compact ? 'compact ' : ''}track can leave every segment unselected',
        (tester) async {
          final semantics = tester.ensureSemantics();
          String? tapped;
          Widget build(String? selected) => wrapWithTheme(
            BullSegmented(
              items: const {'All', 'Frozen'},
              controlled: true,
              compact: compact,
              allowEmptySelection: true,
              initialValue: selected,
              onSelected: (value) => tapped = value,
            ),
          );
          bool? isSelected(String label) => tester
              .getSemantics(find.bySemanticsLabel(label))
              .flagsCollection
              .isSelected
              .toBoolOrNull();

          await tester.pumpWidget(build(null));
          expect(isSelected('All'), isFalse);
          expect(isSelected('Frozen'), isFalse);
          await tester.tap(find.text('Frozen'));
          expect(tapped, 'Frozen');
          expect(isSelected('Frozen'), isFalse);
          await tester.pumpWidget(build('Frozen'));
          await tester.pumpAndSettle();
          expect(isSelected('Frozen'), isTrue);
          await tester.pumpWidget(build(null));
          await tester.pumpAndSettle();
          expect(isSelected('All'), isFalse);
          expect(isSelected('Frozen'), isFalse);
          semantics.dispose();
        },
      );
    }

    testWidgets('uses the label style without losing state colors', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithTheme(
          BullSegmented(
            items: const {'All', 'Frozen'},
            labelStyle: BullTypography.standard.caption,
            onSelected: (_) {},
          ),
        ),
      );
      final selected = tester.widget<Text>(find.text('All')).style;
      final unselected = tester.widget<Text>(find.text('Frozen')).style;
      expect(selected?.fontSize, BullTypography.standard.caption.fontSize);
      expect(unselected?.fontSize, selected?.fontSize);
      expect(selected?.color, testBullTheme.primaryText);
      expect(unselected?.color, testBullTheme.secondary);
    });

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

    for (final compact in [false, true]) {
      testWidgets(
        'controlled mode holds selection on initialValue until rebuilt (compact=$compact)',
        (tester) async {
          final semantics = tester.ensureSemantics();
          try {
            String? reported;
            Widget build(String initialValue) => wrapWithTheme(
              SizedBox(
                width: 240,
                child: BullSegmented(
                  compact: compact,
                  controlled: true,
                  items: const {'All', 'Frozen'},
                  initialValue: initialValue,
                  onSelected: (value) => reported = value,
                ),
              ),
            );

            await tester.pumpWidget(build('All'));
            await tester.pumpAndSettle();

            await tester.tap(find.text('Frozen'));
            await tester.pumpAndSettle();

            expect(reported, 'Frozen');
            expect(
              tester.widget<Text>(find.text('All')).style?.color,
              testBullTheme.primaryText,
            );
            expect(
              tester.getSemantics(find.text('All')),
              isSemantics(hasSelectedState: true, isSelected: true),
            );
            expect(
              tester.getSemantics(find.text('Frozen')),
              isSemantics(hasSelectedState: true, isSelected: false),
            );

            await tester.pumpWidget(build('Frozen'));
            await tester.pumpAndSettle();

            expect(
              tester.widget<Text>(find.text('Frozen')).style?.color,
              testBullTheme.primaryText,
            );
            expect(
              tester.getSemantics(find.text('Frozen')),
              isSemantics(hasSelectedState: true, isSelected: true),
            );
            expect(
              tester.getSemantics(find.text('All')),
              isSemantics(hasSelectedState: true, isSelected: false),
            );
          } finally {
            semantics.dispose();
          }
        },
      );

      testWidgets(
        'semanticLabelBuilder sets accessible segment labels without altering text (compact=$compact)',
        (tester) async {
          final semantics = tester.ensureSemantics();
          try {
            await tester.pumpWidget(
              wrapWithTheme(
                SizedBox(
                  width: 240,
                  child: BullSegmented(
                    compact: compact,
                    items: const {'BTC', 'sats'},
                    initialValue: 'BTC',
                    semanticLabelBuilder: (value) => 'Unit, $value',
                    onSelected: (_) {},
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(find.text('BTC'), findsOneWidget);
            expect(find.bySemanticsLabel('Unit, BTC'), findsOneWidget);
            expect(find.bySemanticsLabel('Unit, sats'), findsOneWidget);
            expect(find.bySemanticsLabel('BTC'), findsNothing);
            expect(
              tester.getSemantics(find.bySemanticsLabel('Unit, BTC')),
              isSemantics(
                label: 'Unit, BTC',
                isButton: true,
                hasSelectedState: true,
                isSelected: true,
                isInMutuallyExclusiveGroup: true,
                hasEnabledState: true,
                isEnabled: true,
                hasTapAction: true,
              ),
            );
          } finally {
            semantics.dispose();
          }
        },
      );
    }
  });

  group('BullMultiSegmented', () {
    testWidgets(
      'selects multiple segments simultaneously without mutually exclusive semantics',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final toggled = <String>[];
          await tester.pumpWidget(
            wrapWithTheme(
              BullMultiSegmented(
                items: const {'Send', 'Receive', 'Transfer', 'Payjoin'},
                selectedValues: const {'Send', 'Transfer'},
                onToggled: toggled.add,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            tester.widget<Text>(find.text('Send')).style?.color,
            testBullTheme.primaryText,
          );
          expect(
            tester.widget<Text>(find.text('Transfer')).style?.color,
            testBullTheme.primaryText,
          );
          expect(
            tester.widget<Text>(find.text('Receive')).style?.color,
            testBullTheme.secondary,
          );

          expect(
            tester.getSemantics(find.bySemanticsLabel('Send')),
            isSemantics(
              label: 'Send',
              isButton: true,
              hasSelectedState: true,
              isSelected: true,
              isInMutuallyExclusiveGroup: false,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true,
            ),
          );
          expect(
            tester.getSemantics(find.bySemanticsLabel('Transfer')),
            isSemantics(
              label: 'Transfer',
              isButton: true,
              hasSelectedState: true,
              isSelected: true,
              isInMutuallyExclusiveGroup: false,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true,
            ),
          );
          expect(
            tester.getSemantics(find.bySemanticsLabel('Receive')),
            isSemantics(
              label: 'Receive',
              isButton: true,
              hasSelectedState: true,
              isSelected: false,
              isInMutuallyExclusiveGroup: false,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true,
            ),
          );

          await tester.tap(find.text('Receive'));
          await tester.tap(find.text('Send'));
          expect(toggled, ['Receive', 'Send']);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets('ignores taps on disabled segments and dims their label', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        String? toggled;
        await tester.pumpWidget(
          wrapWithTheme(
            BullMultiSegmented(
              items: const {'Send', 'Receive'},
              selectedValues: const {},
              disabledItems: const {'Receive'},
              onToggled: (value) => toggled = value,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<Text>(find.text('Receive')).style?.color,
          testBullTheme.outline.withValues(alpha: 0.5),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel('Receive')),
          isSemantics(
            label: 'Receive',
            isButton: true,
            hasSelectedState: true,
            isSelected: false,
            isInMutuallyExclusiveGroup: false,
            hasEnabledState: true,
            isEnabled: false,
          ),
        );

        await tester.tap(find.text('Receive'));
        expect(toggled, isNull);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets(
      'meets tap target and label guidelines in light and dark themes',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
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
                  body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: BullMultiSegmented(
                      items: const {'sell', 'buy', 'withdraw', 'pay'},
                      selectedValues: const {'sell', 'buy'},
                      labelBuilder: (value) => switch (value) {
                        'sell' => 'Sell',
                        'buy' => 'Buy',
                        'withdraw' => 'Withdraw',
                        'pay' => 'Pay',
                        _ => value,
                      },
                      fitLabels: true,
                      onToggled: (_) {},
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(
              tester.widget<Text>(find.text('Sell')).style?.color,
              colors.primaryText,
              reason: '$type',
            );
            expect(
              tester.widget<Text>(find.text('Buy')).style?.color,
              colors.primaryText,
              reason: '$type',
            );
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
          }
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'outlined mode uppercases visible text while preserving semantics',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            wrapWithTheme(
              BullMultiSegmented(
                outlined: true,
                items: const {'send', 'buy'},
                selectedValues: const {'send'},
                labelBuilder: (value) => value == 'send' ? 'Send' : 'Buy',
                onToggled: (_) {},
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('SEND'), findsOneWidget);
          expect(find.text('BUY'), findsOneWidget);
          expect(find.bySemanticsLabel('Send'), findsOneWidget);
          expect(find.bySemanticsLabel('Buy'), findsOneWidget);
          expect(
            tester.getSemantics(find.bySemanticsLabel('Send')),
            isSemantics(
              label: 'Send',
              isButton: true,
              hasSelectedState: true,
              isSelected: true,
              isInMutuallyExclusiveGroup: false,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true,
            ),
          );
        } finally {
          semantics.dispose();
        }
      },
    );
  });
}
