import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullIdentifierSheet;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets(
    'receive displays a labelled QR, opens its address and copies it',
    (tester) async {
      final copied = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text']);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await mountArk(
        tester,
        ArkReceivePage(
          data: const ArkReceiveData(
            lightning: false,
            loading: false,
            destination: 'atlas-demo-address',
            destinationKind: ArkReceiveDestinationKind.ark,
            failure: null,
            hidden: false,
          ),
          amountInput: null,
          onBack: () {},
          onSelect: (_) {},
          onGenerate: null,
        ),
      );
      expect(find.bySemanticsLabel('Ark address'), findsOneWidget);
      final address = find.bySemanticsLabel('Address: atlas-demo-address');
      expect(address, findsOneWidget);
      await tester.longPress(address);
      expect(copied, ['atlas-demo-address']);
      await tester.pump(const Duration(seconds: 5));
      await tester.tap(address);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<BullIdentifierSheet>(find.byType(BullIdentifierSheet))
            .value,
        'atlas-demo-address',
      );
    },
  );

  testWidgets('receive formats the invoice facts from raw values', (
    tester,
  ) async {
    final expiry = DateTime.utc(2026, 12, 20, 19, 8);
    await mountArk(
      tester,
      ArkReceivePage(
        data: ArkReceiveData(
          lightning: true,
          loading: false,
          destination: 'lnbcrt-demo-invoice',
          destinationKind: ArkReceiveDestinationKind.lightning,
          failure: null,
          hidden: false,
          feeSats: 40,
          netSats: 124960,
          netFiat: const ArkFiat(value: 124.96, currencyCode: 'USD'),
          expiresAt: expiry,
        ),
        amountInput: null,
        onBack: () {},
        onSelect: (_) {},
        onGenerate: null,
      ),
    );
    expect(
      find.bySemanticsLabel('Invoice: lnbcrt-demo-invoice'),
      findsOneWidget,
    );
    expect(find.text('40'), findsOneWidget);
    expect(find.text('124960'), findsOneWidget);
    expect(find.text('~124.96 USD'), findsOneWidget);
    expect(find.text(expiry.toLocal().toString()), findsOneWidget);
  });

  testWidgets('hidden amounts mask the fee, the net amount and its fiat', (
    tester,
  ) async {
    await mountArk(
      tester,
      ArkReceivePage(
        data: const ArkReceiveData(
          lightning: true,
          loading: false,
          destination: 'lnbcrt-demo-invoice',
          destinationKind: ArkReceiveDestinationKind.lightning,
          failure: null,
          hidden: true,
          feeSats: 40,
          netSats: 124960,
          netFiat: ArkFiat(value: 124.96, currencyCode: 'USD'),
        ),
        amountInput: null,
        onBack: () {},
        onSelect: (_) {},
        onGenerate: null,
      ),
    );
    expect(
      find.bySemanticsLabel('Invoice: lnbcrt-demo-invoice'),
      findsOneWidget,
    );
    expect(find.text('40'), findsNothing);
    expect(find.textContaining('124960'), findsNothing);
    expect(find.textContaining('124.96'), findsNothing);
    expect(find.text('••••'), findsNWidgets(2));
  });
}
