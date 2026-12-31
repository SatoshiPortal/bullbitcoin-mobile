import 'package:bull_exchange/src/pay/widgets/sinpe_receipt_card.dart';
import 'package:bull_exchange/src/pay/widgets/sinpe_receipt_view.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange_pages/exchange_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'pay_fixtures.dart';

void main() {
  testWidgets('the receipt opens on its own page and closes both ways', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => openSinpeReceipt(
              context,
              payOrder(
                payoutMethod: OrderPaymentMethod.sinpe,
                payoutStatus: OrderPayoutStatus.completed,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    final loc = ExchangeLocalizationsEn();
    for (final close in [
      find.byTooltip('Close'),
      find.text(loc.payDone.toUpperCase()),
    ]) {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsNothing);
      expect(find.text(loc.paySinpeEnviado), findsOneWidget);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.byType(SinpeReceiptCard), findsNothing);
    }
  });
}
