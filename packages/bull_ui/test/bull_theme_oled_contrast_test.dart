import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Builder,
        Dialog,
        Icon,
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
}
