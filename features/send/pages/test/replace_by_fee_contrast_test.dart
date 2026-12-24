import 'package:send_pages/send_pages.dart'
    show ReplaceByFeePage, SendLocalizations;

import 'dart:ui' show CheckedState, Tristate;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Brightness,
        Icon,
        Icons,
        InkWell,
        Material,
        MaterialApp,
        RoundedRectangleBorder,
        Scaffold;

double _ratio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  Widget wrapTheme(Brightness brightness, Widget child) => MaterialApp(
    theme: testBullThemeData(brightness),
    localizationsDelegates: const [
      SendLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  for (final type in Brightness.values) {
    final colors = testBullThemeData(type).extension<BullTheme>();
    if (colors == null) fail('Expected the themed palette');
    ReplaceByFeePage rbfPage({
      required bool fastestSelected,
      bool customSelected = false,
    }) => ReplaceByFeePage(
      originalSatPerVbyte: 2,
      loading: false,
      onBack: () {},
      options: (
        fastestSatPerVbyte: 10,
        fastestSelected: fastestSelected,
        onSelectFastest: () {},
        customFee: (
          initialValue: '',
          selected: customSelected,
          focusNode: null,
          previewFor: (_) => null,
          onChanged: (_) {},
        ),
      ),
    );

    testWidgets('ReplaceByFee idle choices show an empty radio with 3:1 '
        'contrast ($type)', (tester) async {
      await tester.pumpWidget(wrapTheme(type, rbfPage(fastestSelected: false)));
      expect(find.byIcon(Icons.radio_button_checked_outlined), findsNothing);
      final icons = tester.widgetList<Icon>(
        find.byIcon(Icons.radio_button_unchecked),
      );
      expect(icons, hasLength(2));
      for (final icon in icons) {
        final color = icon.color;
        expect(color, colors.textMuted);
        expect(
          color == null ? 0 : _ratio(color, colors.cardBackground),
          greaterThan(3),
        );
      }
    });

    testWidgets('ReplaceByFee selected choice shows a filled radio and '
        'exposes checked state ($type)', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(wrapTheme(type, rbfPage(fastestSelected: true)));
      final checked = tester.widget<Icon>(
        find.byIcon(Icons.radio_button_checked_outlined),
      );
      expect(checked.color, colors.primaryText);
      expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
      final data = tester
          .getSemantics(find.byType(InkWell).first)
          .getSemanticsData();
      expect(data.flagsCollection.isSelected, Tristate.none);
      expect(data.flagsCollection.isChecked, CheckedState.isTrue);
      expect(data.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
      semantics.dispose();
    });

    testWidgets('ReplaceByFee custom tile exposes its state on the tile '
        '($type)', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        wrapTheme(type, rbfPage(fastestSelected: false, customSelected: true)),
      );
      final tile = tester.getSemantics(find.bySemanticsLabel(RegExp('Custom')));
      final data = tile.getSemanticsData();
      expect(data.flagsCollection.isChecked, CheckedState.isTrue);
      expect(data.flagsCollection.isSelected, Tristate.none);
      expect(data.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
      expect(data.flagsCollection.isButton, isTrue);
      semantics.dispose();
    });

    testWidgets('ReplaceByFee selected tiles are outlined in the text colour '
        '($type)', (tester) async {
      for (final (fastest, custom) in [(true, false), (false, true)]) {
        await tester.pumpWidget(
          wrapTheme(
            type,
            rbfPage(fastestSelected: fastest, customSelected: custom),
          ),
        );
        final sides = [
          for (final m in tester.widgetList<Material>(
            find.descendant(
              of: find.byType(ReplaceByFeePage),
              matching: find.byType(Material),
            ),
          ))
            if (m.color == colors.cardBackground)
              (m.shape as RoundedRectangleBorder).side,
        ];
        expect(sides, hasLength(3));
        expect(
          sides.where((side) => side.color == colors.primaryText),
          hasLength(1),
        );
      }
    });

    testWidgets('ReplaceByFeePage uses flat cards ($type)', (tester) async {
      await tester.pumpWidget(wrapTheme(type, rbfPage(fastestSelected: false)));
      final materials = tester.widgetList<Material>(
        find.descendant(
          of: find.byType(ReplaceByFeePage),
          matching: find.byType(Material),
        ),
      );
      final cards = materials
          .where((m) => m.color == colors.cardBackground)
          .toList();
      expect(cards, hasLength(3));
      for (final card in cards) {
        expect(card.elevation, 0);
        expect(
          (card.shape as RoundedRectangleBorder).side.color,
          colors.cardBorder,
        );
      }
    });
  }
}
