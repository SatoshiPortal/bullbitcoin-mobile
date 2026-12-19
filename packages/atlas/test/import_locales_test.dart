import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/import_home_frame.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Golos Text',
    )..addFont(rootBundle.load('assets/fonts/GolosText.ttf'))).load();
  });
  final entry = atlasEntries.singleWhere((entry) => entry.id == 'import-home');

  for (final locale in BullUiLocalizations.supportedLocales) {
    for (final theme in AppThemeType.values) {
      testWidgets('$locale $theme renders the Import home variants', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final variant in ['ios', 'android', 'no-hardware']) {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey(variant),
              theme: AppTheme.themeData(theme),
              locale: locale,
              localizationsDelegates: bullUiLocalizationsDelegates,
              supportedLocales: BullUiLocalizations.supportedLocales,
              home: AtlasFixtureSelection(
                values: {entry.id: variant},
                onSelected: (_, _) {},
                child: ImportHomeFrame(entry: entry),
              ),
            ),
          );
          await tester.pump();
          final finder = find.byType(ImportHomePage);
          final context = tester.element(finder);
          final loc = BullUiLocalizations.of(context);
          expect(Localizations.localeOf(context), locale);
          expect(
            Directionality.of(context),
            {'ar', 'fa'}.contains(locale.languageCode)
                ? TextDirection.rtl
                : TextDirection.ltr,
          );
          expect(find.text(loc.importWalletTitle), findsOneWidget);
          expect(find.text(loc.importWalletImportMnemonic), findsOneWidget);
          expect(find.text(loc.importWalletImportWatchOnly), findsOneWidget);
          expect(
            find.text(loc.importWalletSectionHardware),
            variant == 'no-hardware' ? findsNothing : findsOneWidget,
          );
          if (variant != 'no-hardware') {
            await tester.scrollUntilVisible(
              find.text(
                variant == 'android'
                    ? loc.importWalletBitBox
                    : loc.importWalletBitBoxNova,
              ),
              150,
            );
          }
          expect(tester.takeException(), isNull, reason: variant);
        }
      });
    }
  }
}
