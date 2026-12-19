import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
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
              localizationsDelegates: bullUiLocalizationsDelegates,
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
