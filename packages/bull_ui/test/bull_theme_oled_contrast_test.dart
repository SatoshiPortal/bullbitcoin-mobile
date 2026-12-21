import 'dart:ui' show CheckedState, Tristate;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        AppBar,
        Builder,
        Dialog,
        Icon,
        InkWell,
        Icons,
        LinearGradient,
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
  Widget wrapTheme(AppThemeType type, Widget child) => MaterialApp(
    theme: AppTheme.themeData(type),
    localizationsDelegates: bullUiLocalizationsDelegates,
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  for (final (type, colors) in [
    (AppThemeType.light, AppColors.light),
    (AppThemeType.dark, AppColors.dark),
  ]) {
    testWidgets(
      'BullNetworkBadge keeps the amber pill with a white label ($type)',
      (tester) async {
        await tester.pumpWidget(
          wrapTheme(type, const BullNetworkBadge(label: 'Testnet')),
        );
        final container = tester.widget<Container>(find.byType(Container));
        final decoration = container.decoration as BoxDecoration?;
        final text = tester.widget<Text>(find.text('TESTNET'));
        // The pill is the same amber in both themes; white on it is 4.9:1.
        expect(decoration?.color, AppColors.light.warning);
        expect(text.style?.color, colors.onPrimary);
        expect(
          _ratio(colors.onPrimary, AppColors.light.warning),
          greaterThan(4.5),
        );
      },
    );

    testWidgets('ExchangeSuccessIcon uses onSuccess ($type)', (tester) async {
      await tester.pumpWidget(
        wrapTheme(type, const ExchangeSuccessIcon(Icons.bolt)),
      );
      final icon = tester.widget<BullIcon>(find.byType(BullIcon));
      expect(icon.color, colors.onSuccess);
    });

    testWidgets('BullDialog uses sheetEdge border ($type)', (tester) async {
      await tester.pumpWidget(
        wrapTheme(type, const BullDialog(child: Text('Body'))),
      );
      final dialog = tester.widget<Dialog>(find.byType(Dialog));
      final shape = dialog.shape as RoundedRectangleBorder?;
      if (colors.sheetEdge.a == 0) {
        expect(shape?.side, BorderSide.none);
      } else {
        expect(shape?.side.color, colors.sheetEdge);
      }
    });
  }

  testWidgets(
    'BullHomeNotice is flat with cardBackground and cardBorder in dark',
    (tester) async {
      await tester.pumpWidget(
        wrapTheme(
          AppThemeType.dark,
          const BullHomeNotice(
            icon: Icons.swap_horiz,
            headline: Text('1000 sats'),
            status: 'In progress',
          ),
        ),
      );
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(BullHomeNotice),
              matching: find.byType(Material),
            )
            .first,
      );
      final shape = material.shape as RoundedRectangleBorder?;
      expect(material.elevation, 0);
      expect(material.color, AppColors.dark.cardBackground);
      expect(shape?.side.color, AppColors.dark.cardBorder);
    },
  );

  testWidgets('BullStackedPage fades into background in dark mode', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapTheme(
        AppThemeType.dark,
        const BullStackedPage(
          bottomChild: Text('Action'),
          child: SizedBox.expand(),
        ),
      ),
    );
    final container = tester.widget<Container>(find.byType(Container));
    final decoration = container.decoration as BoxDecoration?;
    final gradient = decoration?.gradient as LinearGradient?;
    expect(gradient?.colors, [
      AppColors.dark.background.withValues(alpha: 0.0),
      AppColors.dark.background,
    ]);
  });

  testWidgets('text and icons on ordinary dark surfaces use primaryText', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapTheme(
        AppThemeType.dark,
        Column(
          children: [
            BullFieldAction(label: 'Max', onPressed: () {}),
            BullPickerChip<String>(
              value: 'a',
              icon: Icons.language,
              onChanged: (_) {},
              items: const [BullPickerItem(value: 'a', label: 'EN')],
            ),
            BullFilterChip.selectable(
              label: 'KYC',
              selected: true,
              onSelected: (_) {},
            ),
            Builder(
              builder: (context) => BullButton.secondary(
                label: 'Open menu',
                onPressed: () => showBullDropdownMenu<String>(
                  anchor: context,
                  value: 'a',
                  items: const [
                    BullPickerItem(
                      value: 'a',
                      label: 'Option A',
                      checked: true,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    expect(
      tester.widget<Text>(find.text('MAX')).style?.color,
      AppColors.dark.primaryText,
    );
    expect(
      tester.widget<Text>(find.text('EN')).style?.color,
      AppColors.dark.primaryText,
    );
    expect(
      tester.widget<Text>(find.text('KYC')).style?.color,
      AppColors.dark.primaryText,
    );
    expect(
      tester.widget<Icon>(find.byIcon(Icons.language)).color,
      AppColors.dark.primaryText,
    );
    expect(
      tester.widget<Icon>(find.byIcon(Icons.expand_more)).color,
      AppColors.dark.primaryText,
    );

    await tester.tap(find.text('Open menu'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('Option A')).style?.color,
      AppColors.dark.primaryText,
    );
    expect(
      tester.widget<Icon>(find.byIcon(Icons.check)).color,
      AppColors.dark.primaryText,
    );
  });

  testWidgets('ReceiveScaffoldPage uses transparent progress track', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapTheme(
        AppThemeType.dark,
        ReceiveScaffoldPage(
          title: 'Receive',
          onBack: () {},
          loading: true,
          networkSelection: const SizedBox.shrink(),
          child: const SizedBox.shrink(),
        ),
      ),
    );
    final progress = tester.widget<BullFadingLinearProgress>(
      find.byType(BullFadingLinearProgress),
    );
    expect(progress.backgroundColor, AppColors.dark.transparent);
  });

  testWidgets('PhysicalBackupPage paints the themed background', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapTheme(
        AppThemeType.dark,
        PhysicalBackupPage(appBar: AppBar(), body: const Text('Words')),
      ),
    );
    final scaffold = tester.widget<Scaffold>(
      find.descendant(
        of: find.byType(PhysicalBackupPage),
        matching: find.byType(Scaffold),
      ),
    );
    expect(scaffold.backgroundColor, AppColors.dark.background);
  });

  for (final (type, colors) in [
    (AppThemeType.light, AppColors.light),
    (AppThemeType.dark, AppColors.dark),
  ]) {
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

  testWidgets('ScanWatchOnlyPage renders scanned label with onDark styling', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapTheme(
        AppThemeType.light,
        ScanWatchOnlyPage(
          scanner: const SizedBox.expand(),
          onBack: () {},
          scannedLabel: 'xpub1234',
          onCopy: () {},
        ),
      ),
    );
    final text = tester.widget<Text>(find.text('xpub1234'));
    expect(text.style?.color, AppColors.light.onPrimaryFixed);
  });
}
