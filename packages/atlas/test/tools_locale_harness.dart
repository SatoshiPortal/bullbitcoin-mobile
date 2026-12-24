import 'package:address_view_pages/address_view_pages.dart'
    show AddressViewLocalizations;
import 'package:bip85_pages/bip85_pages.dart' show Bip85Localizations;
import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show BitcoinPriceLocalizations;
import 'package:btc_map_pages/btc_map_pages.dart' show BtcMapLocalizations;
import 'package:exchange_pages/exchange_pages.dart' show ExchangeLocalizations;
import 'package:fees_pages/fees_pages.dart' show FeesLocalizations;
import 'package:label_editor_pages/label_editor_pages.dart'
    show LabelEditorLocalizations;
import 'package:overview_pages/overview_pages.dart' show OverviewLocalizations;
import 'package:receive_pages/receive_pages.dart' show ReceiveLocalizations;
import 'package:scanning_pages/scanning_pages.dart' show ScanningLocalizations;
import 'package:send_pages/send_pages.dart' show SendLocalizations;
import 'package:silent_pages/silent_pages.dart' show SilentLocalizations;
import 'package:swap_pages/swap_pages.dart' show SwapLocalizations;
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionsLocalizations;
import 'package:views_pages/views_pages.dart' show ViewsLocalizations;
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportLocalizations;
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
      localizationsDelegates: const [
        AddressViewLocalizations.delegate,
        Bip85Localizations.delegate,
        BitcoinPriceLocalizations.delegate,
        BtcMapLocalizations.delegate,
        ExchangeLocalizations.delegate,
        FeesLocalizations.delegate,
        LabelEditorLocalizations.delegate,
        OverviewLocalizations.delegate,
        ReceiveLocalizations.delegate,
        ScanningLocalizations.delegate,
        SendLocalizations.delegate,
        SilentLocalizations.delegate,
        SwapLocalizations.delegate,
        TransactionsLocalizations.delegate,
        ViewsLocalizations.delegate,
        ImportLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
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
