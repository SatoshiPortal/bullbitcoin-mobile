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
import 'package:send_pages/send_pages.dart'
    show
        BroadcastScanNfcPage,
        BroadcastScanQrPage,
        BroadcastSignedTxPage,
        BroadcastTransactionReview,
        ConsolidationPage,
        PaymentReviewPage,
        ReplaceByFeePage,
        SendLocalizations,
        SendPaymentPage;
import 'package:silent_pages/silent_pages.dart' show SilentLocalizations;
import 'package:swap_pages/swap_pages.dart' show SwapLocalizations;
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionsLocalizations;
import 'package:views_pages/views_pages.dart' show ViewsLocalizations;
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportLocalizations;
import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const fixtures = [
    ('send-payment', 'address', SendPaymentPage),
    ('send-payment', 'amount', SendPaymentPage),
    ('send-payment', 'invoice-amount', SendPaymentPage),
    ('send-payment', 'amount-liquid', SendPaymentPage),
    ('send-payment', 'confirm', PaymentReviewPage),
    ('send-payment', 'confirm-liquid', PaymentReviewPage),
    ('send-payment', 'confirm-invoice', PaymentReviewPage),
    ('send-broadcast', 'input', BroadcastSignedTxPage),
    ('send-broadcast', 'review', BroadcastTransactionReview),
    ('send-broadcast-scan-qr', '', BroadcastScanQrPage),
    ('send-broadcast-scan-nfc', '', BroadcastScanNfcPage),
    ('send-replace-by-fee', 'below-floor', ReplaceByFeePage),
    ('send-consolidation', 'review', ConsolidationPage),
  ];

  for (final locale in BullUiLocalizations.supportedLocales) {
    for (final theme in AppThemeType.values) {
      testWidgets('$locale $theme renders the Send atlas at 390×844', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final (id, variant, page) in fixtures) {
          final entry = atlasEntries.singleWhere((entry) => entry.id == id);
          final frame = atlasPageFrames[id];
          if (frame == null) fail('No Atlas frame for $id');
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey((id, variant)),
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
                values: {id: variant},
                onSelected: (_, _) {},
                child: frame(entry),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          final finder = find.byType(page);
          expect(finder, findsOneWidget, reason: '$id/$variant');
          final context = tester.element(finder);
          expect(Localizations.localeOf(context), locale);
          expect(
            Directionality.of(context),
            {'ar', 'fa'}.contains(locale.languageCode)
                ? TextDirection.rtl
                : TextDirection.ltr,
          );
          expect(tester.takeException(), isNull, reason: '$id/$variant');
        }
      });
    }
  }
}
