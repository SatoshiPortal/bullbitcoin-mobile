import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Loads the brand font the frames name, once per test file.
void loadToolsFont() => setUpAll(() async {
  await (FontLoader(
    'Golos Text',
  )..addFont(rootBundle.load('assets/fonts/GolosText.ttf'))).load();
});

const _rtl = {'ar', 'fa'};

/// Pumps the atlas frame of [id] in [locale] and [theme], with the fixture
/// [variant] selected, and returns the page catalogue the frame resolved.
Future<BullUiLocalizations> pumpToolsFrame(
  WidgetTester tester,
  String id,
  Widget Function({required AtlasEntry entry}) frame, {
  required Locale locale,
  required AppThemeType theme,
  String? variant,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final entry = atlasEntries.singleWhere((entry) => entry.id == id);
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey('$id/$variant'),
      theme: AppTheme.themeData(theme),
      locale: locale,
      localizationsDelegates: bullUiLocalizationsDelegates,
      supportedLocales: BullUiLocalizations.supportedLocales,
      home: AtlasFixtureSelection(
        values: variant == null ? const {} : {id: variant},
        onSelected: (_, _) {},
        child: frame(entry: entry),
      ),
    ),
  );
  await tester.pump();
  final context = tester.element(find.byType(Scaffold).first);
  expect(Localizations.localeOf(context), locale, reason: id);
  expect(
    Directionality.of(context),
    _rtl.contains(locale.languageCode) ? TextDirection.rtl : TextDirection.ltr,
  );
  return BullUiLocalizations.of(context);
}

/// Runs [body] for every catalogue locale in both themes.
void eachToolsLocale(
  String description,
  Future<void> Function(WidgetTester tester, Locale locale, AppThemeType theme)
  body,
) {
  for (final locale in BullUiLocalizations.supportedLocales) {
    for (final theme in AppThemeType.values) {
      testWidgets('$locale $theme $description', (tester) async {
        await body(tester, locale, theme);
      });
    }
  }
}
