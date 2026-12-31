import 'package:bull_exchange/src/buy/views/voucher_claim_view.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange_pages/exchange_pages.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'buy_fixtures.dart';

void main() {
  testWidgets('a voucher opens on its own page with its code to copy', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    final loc = ExchangeLocalizationsEn();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => openVoucherClaim(
              context,
              buyOrder(payout: OrderPayoutStatus.awaitingClaim).copyWith(
                payoutMethod: OrderPaymentMethod.lnUrl,
                lnUrl: 'LNURL1VOUCHER',
                lightningVoucherExpiresAt: DateTime(2026, 12, 1, 9, 30),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<BullQrCode>(find.byType(BullQrCode)).data,
      'LNURL1VOUCHER',
    );
    expect(find.text(loc.buyClaimScan), findsOneWidget);
    expect(find.textContaining('Dec 1, 2026'), findsOneWidget);

    await tester.tap(find.text(loc.buyClaimCopy.toUpperCase()));
    await tester.pump();
    expect(copied, 'LNURL1VOUCHER');

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(VoucherClaimView), findsNothing);
  });
}
