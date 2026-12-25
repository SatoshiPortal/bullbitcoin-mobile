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
    show ImportHardwareListPage, ImportHomePage, ImportLocalizations;
import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/import_hardware_frame.dart';
import 'package:atlas/frames/pages/import_hardware_list_frame.dart';
import 'package:atlas/frames/pages/import_home_frame.dart';
import 'package:atlas/frames/pages/import_mnemonic_frame.dart';
import 'package:atlas/frames/pages/import_script_type_frame.dart';
import 'package:atlas/frames/pages/import_watch_only_frame.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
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
  final hardwareEntry = atlasEntries.singleWhere(
    (entry) => entry.id == 'import-hardware',
  );

  for (final locale in BullUiLocalizations.supportedLocales) {
    for (final theme in AppThemeType.values) {
      testWidgets('$locale $theme renders the Import home variants', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final variant in ['with-hardware', 'no-hardware']) {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey(variant),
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
          expect(
            find.text(loc.importWalletTitle.toUpperCase()),
            findsOneWidget,
          );
          expect(find.text(loc.importWalletRecoveryPhrase), findsOneWidget);
          expect(find.text(loc.importWalletWatchOnly), findsOneWidget);
          expect(
            find.text(loc.importWalletHardware),
            variant == 'no-hardware' ? findsNothing : findsOneWidget,
          );
          expect(tester.takeException(), isNull, reason: variant);
        }
      });

      testWidgets('$locale $theme renders the Import hardware list variants', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final variant in ['ios', 'android']) {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey(variant),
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
                values: {hardwareEntry.id: variant},
                onSelected: (_, _) {},
                child: ImportHardwareListFrame(entry: hardwareEntry),
              ),
            ),
          );
          await tester.pump();
          final finder = find.byType(ImportHardwareListPage);
          final context = tester.element(finder);
          final loc = BullUiLocalizations.of(context);
          expect(find.text(loc.importHardwareDescription), findsOneWidget);
          await tester.scrollUntilVisible(
            find.text(
              variant == 'android'
                  ? loc.importWalletBitBox
                  : loc.importWalletBitBoxNova,
            ),
            150,
          );
          expect(tester.takeException(), isNull, reason: variant);
        }
      });
    }
  }

  final others = {
    'import-mnemonic': ImportMnemonicFrame.new,
    'import-script-type': ImportScriptTypeFrame.new,
    'import-watch-only': ImportWatchOnlyFrame.new,
    'import-coldcard-q': ImportHardwareFrame.new,
    'import-coldcard-mk4': ImportHardwareFrame.new,
    'import-jade': ImportHardwareFrame.new,
    'import-seedsigner': ImportHardwareFrame.new,
  };
  for (final locale in BullUiLocalizations.supportedLocales) {
    testWidgets('$locale renders the other Import frames at 390 dp', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final MapEntry(:key, :value) in others.entries) {
        final other = atlasEntries.singleWhere((entry) => entry.id == key);
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(key),
            theme: AppTheme.themeData(AppThemeType.light),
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
            home: value(entry: other),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$locale $key');
      }
    });
  }

  testWidgets('the mnemonic frame holds no recovery phrase material', (
    tester,
  ) async {
    final other = atlasEntries.singleWhere(
      (entry) => entry.id == 'import-mnemonic',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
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
        home: ImportMnemonicFrame(entry: other),
      ),
    );
    await tester.pump();
    expect(find.byType(EditableText), findsNothing);
    final texts = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data ?? '')
        .where((text) => text.isNotEmpty);
    final loc = BullUiLocalizations.of(tester.element(find.byType(Scaffold)));
    for (final text in texts) {
      expect(
        RegExp(r'^\d{1,2}$').hasMatch(text) ||
            text == loc.importWalletRecoveryPhrase.toUpperCase() ||
            text == loc.importWatchOnlyImport.toUpperCase() ||
            text == loc.importWatchOnlyImport,
        isTrue,
        reason: text,
      );
    }
  });
}
