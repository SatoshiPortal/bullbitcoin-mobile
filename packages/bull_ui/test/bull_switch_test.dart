import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  group('BullSwitch', () {
    const on = {WidgetState.selected};
    const off = <WidgetState>{};
    final theme = BullSwitch.themeData(testBullTheme);

    SwitchThemeData appliedTheme(WidgetTester tester) =>
        SwitchTheme.of(tester.element(find.byType(Switch)));

    for (final variant in AppThemeType.values) {
      test('off pill and thumb are distinguishable in $variant', () {
        final colors = AppTheme.themeData(variant).extension<BullTheme>();
        expect(colors, isNotNull);
        if (colors == null) return;
        final switchTheme = BullSwitch.themeData(colors);
        final track = switchTheme.trackColor?.resolve(off);
        final thumb = switchTheme.thumbColor?.resolve(off);
        expect(track, isNotNull);
        expect(thumb, isNotNull);
        if (track == null || thumb == null) return;

        double contrast(Color a, Color b) {
          final x = a.computeLuminance() + 0.05;
          final y = b.computeLuminance() + 0.05;
          return x > y ? x / y : y / x;
        }

        for (final background in [colors.background, colors.surface]) {
          expect(contrast(track, background), greaterThanOrEqualTo(3));
        }
        expect(contrast(track, thumb), greaterThanOrEqualTo(3));
      });
    }

    test('off is a solid grey pill with a plain white thumb', () {
      expect(theme.trackColor?.resolve(off), testBullTheme.textMuted);
      expect(theme.trackOutlineColor?.resolve(off), testBullTheme.transparent);
      expect(theme.trackOutlineWidth?.resolve(off), 0);
      expect(theme.thumbColor?.resolve(off), testBullTheme.onPrimaryFixed);
      expect(theme.thumbIcon?.resolve(off)?.icon, Icons.circle);
      expect(theme.thumbIcon?.resolve(off)?.color, testBullTheme.transparent);
    });

    test('on is a primary pill with a plain white thumb', () {
      expect(theme.trackColor?.resolve(on), testBullTheme.primary);
      expect(theme.trackOutlineColor?.resolve(on), testBullTheme.transparent);
      expect(theme.trackOutlineWidth?.resolve(on), 0);
      expect(theme.thumbColor?.resolve(on), testBullTheme.onPrimaryFixed);
      final icon = theme.thumbIcon?.resolve(on);
      expect(icon?.icon, Icons.circle);
      expect(icon?.color, testBullTheme.transparent);
    });

    test('a disabled switch keeps its look, faded', () {
      final disabled = {WidgetState.selected, WidgetState.disabled};
      expect(
        theme.trackColor?.resolve(disabled),
        testBullTheme.primary.withValues(alpha: 0.38),
      );
      expect(
        theme.thumbColor?.resolve(disabled),
        testBullTheme.onPrimaryFixed.withValues(alpha: 0.38),
      );
      expect(theme.thumbIcon?.resolve(disabled)?.icon, Icons.circle);
      expect(
        theme.thumbIcon?.resolve(disabled)?.color,
        testBullTheme.transparent,
      );
    });

    testWidgets('draws with its own theme whatever the app theme', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithTheme(
          SwitchTheme(
            data: SwitchThemeData(
              trackColor: WidgetStatePropertyAll(testBullTheme.info),
              thumbIcon: const WidgetStatePropertyAll(Icon(Icons.close)),
            ),
            child: BullSwitch(value: false, onChanged: (_) {}),
          ),
        ),
      );
      final applied = appliedTheme(tester);
      expect(applied.trackColor?.resolve(off), testBullTheme.textMuted);
      expect(applied.thumbIcon?.resolve(off)?.icon, Icons.circle);
      expect(applied.thumbIcon?.resolve(off)?.color, testBullTheme.transparent);
      expect(
        applied.trackOutlineColor?.resolve(off),
        testBullTheme.transparent,
      );
      expect(applied.trackOutlineWidth?.resolve(off), 0);
    });

    testWidgets('reports toggles via onChanged', (tester) async {
      final semantics = tester.ensureSemantics();
      bool? changed;
      await tester.pumpWidget(
        wrapWithTheme(
          BullSwitch(
            value: false,
            onChanged: (v) => changed = v,
            semanticLabel: 'Notifications',
          ),
        ),
      );

      final control = find.bySemanticsLabel('Notifications');
      expect(control, findsOneWidget);
      expect(
        tester.getSemantics(control).flagsCollection.isToggled.toBoolOrNull(),
        isFalse,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(control);
      await tester.pump();

      expect(changed, isTrue);
      semantics.dispose();
    });

    testWidgets('renders disabled when onChanged is null', (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(const BullSwitch(value: true, onChanged: null)),
      );

      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    });
  });
}
