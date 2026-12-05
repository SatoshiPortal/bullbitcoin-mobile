import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:custom_sliding_segmented_control/custom_sliding_segmented_control.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(ThemeData theme, Widget child, {bool scaled = false}) =>
    MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Center(
          child: scaled
              ? MediaQuery(
                  data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                  child: child,
                )
              : child,
        ),
      ),
    );

CustomSlidingSegmentedControl<String> _control(WidgetTester tester) =>
    tester.widget<CustomSlidingSegmentedControl<String>>(
      find.byWidgetPredicate(
        (widget) => widget is CustomSlidingSegmentedControl<String>,
      ),
    );

final _controlFinder = find.byWidgetPredicate(
  (widget) => widget is CustomSlidingSegmentedControl<String>,
);

/// Height of one segment; the control's own box adds the inset padding around it.
double _segmentHeight(WidgetTester tester) => tester
    .getSize(
      find.descendant(of: _controlFinder, matching: find.byType(InkWell)).first,
    )
    .height;

BullTheme _bull(WidgetTester tester) {
  final bull = Theme.of(tester.element(find.byType(BullSegmented)))
      .extension<BullTheme>();
  if (bull == null) fail('BullTheme is not registered');
  return bull;
}

TextStyle? _label(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style;

void main() {
  final standard = AppTheme.themeData(AppThemeType.light);
  final fieldManual = AppTheme.fieldManual(AppThemeType.light);

  group("the default theme keeps Bull's segmented control unchanged", () {
    testWidgets('geometry, thumb and selected foreground', (tester) async {
      await tester.pumpWidget(
        _app(
          standard,
          BullSegmented(items: const {'All', 'Frozen'}, onSelected: (_) {}),
        ),
      );
      final bull = _bull(tester);
      final control = _control(tester);

      expect(_segmentHeight(tester), 40);
      expect(_label(tester, 'All')?.fontSize, 14);
      expect(
        (control.thumbDecoration as BoxDecoration?)?.color,
        bull.background,
      );
      expect(_label(tester, 'All')?.color, bull.primary);
    });
  });

  group('the Field Manual preset restyles the same control', () {
    testWidgets('geometry, uppercase labels and weights', (tester) async {
      await tester.pumpWidget(
        _app(
          fieldManual,
          BullSegmented(items: const {'All', 'Frozen'}, onSelected: (_) {}),
        ),
      );

      expect(_segmentHeight(tester), 44);
      expect(find.text('ALL'), findsOneWidget);
      expect(find.text('FROZEN'), findsOneWidget);
      expect(find.text('All'), findsNothing);
      final selected = _label(tester, 'ALL');
      final unselected = _label(tester, 'FROZEN');
      expect(selected?.fontSize, 12);
      expect(unselected?.fontSize, 12);
      expect(selected?.fontWeight, FontWeight.w700);
      expect(unselected?.fontWeight, FontWeight.w700);
    });

    testWidgets('track, outline, thumb and label colours', (tester) async {
      await tester.pumpWidget(
        _app(
          fieldManual,
          BullSegmented(items: const {'All', 'Frozen'}, onSelected: (_) {}),
        ),
      );
      final bull = _bull(tester);
      final control = _control(tester);
      final track = control.decoration as BoxDecoration;
      final thumb = control.thumbDecoration as BoxDecoration;

      expect(track.color, bull.transparent);
      expect(track.border, Border.all(color: bull.border));
      expect(thumb.color, bull.text);
      expect(_label(tester, 'ALL')?.color, bull.background);
      expect(_label(tester, 'FROZEN')?.color, bull.textMuted);
    });

    testWidgets('a disabled segment keeps the disabled foreground', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          fieldManual,
          BullSegmented(
            items: const {'All', 'Frozen'},
            disabledItems: const {'Frozen'},
            onSelected: (_) {},
          ),
        ),
      );
      final bull = _bull(tester);

      expect(
        _label(tester, 'FROZEN')?.color,
        bull.outline.withValues(alpha: 0.5),
      );
    });
  });

  for (final (name, theme) in [
    ('default', standard),
    ('Field Manual', fieldManual),
  ]) {
    testWidgets('an explicit height wins in the $name theme', (tester) async {
      await tester.pumpWidget(
        _app(
          theme,
          BullSegmented(
            items: const {'All', 'Frozen'},
            height: 56,
            onSelected: (_) {},
          ),
        ),
      );

      expect(_segmentHeight(tester), 56);
    });
  }

  testWidgets('fitLabels still grows at 2.0x text scale', (tester) async {
    await tester.pumpWidget(
      _app(
        fieldManual,
        BullSegmented(
          items: const {'All', 'Confidential'},
          fitLabels: true,
          onSelected: (_) {},
        ),
        scaled: true,
      ),
    );

    expect(tester.takeException(), isNull);
    expect(_segmentHeight(tester), greaterThan(44));
  });

  test(
    'bullUiExtensions registers both styles and the standard segmented one',
    () {
      final extensions = bullUiExtensions(
        colors: testBullTheme,
        brightness: Brightness.light,
      );
      expect(
        extensions.whereType<BullButtonStyle>().single,
        same(BullButtonStyle.standard),
      );
      final registered = extensions.whereType<BullSegmentedStyle>().single;
      final expected = BullSegmentedStyle.standard(testBullTheme, dark: false);
      for (final (actual, wanted) in [
        (registered.height, expected.height),
        (registered.innerPadding, expected.innerPadding),
        (registered.labelRole, expected.labelRole),
        (registered.uppercase, expected.uppercase),
        (registered.labelTracking, expected.labelTracking),
        (registered.selectedWeight, expected.selectedWeight),
        (registered.foregroundWeight, expected.foregroundWeight),
        (registered.track, expected.track),
        (registered.trackBorder, expected.trackBorder),
        (registered.thumb, expected.thumb),
        (registered.selectedForeground, expected.selectedForeground),
        (registered.foreground, expected.foreground),
        (registered.disabledForeground, expected.disabledForeground),
      ]) {
        expect(actual, wanted);
      }

      final dark = bullUiExtensions(
        colors: testBullTheme,
        brightness: Brightness.dark,
      );
      expect(
        dark.whereType<BullSegmentedStyle>().single.track,
        BullSegmentedStyle.standard(testBullTheme, dark: true).track,
      );
    },
  );
}
