import 'package:ark_pages/ark_pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets(
    'receive displays a labelled QR and reports copying its address',
    (tester) async {
      final copied = <String>[];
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
          onCopy: copied.add,
          onGenerate: null,
        ),
      );
      expect(find.bySemanticsLabel('Ark address'), findsOneWidget);
      expect(find.bySemanticsLabel('atlas-demo-address'), findsOneWidget);
      await tester.tap(find.text('atlas-demo-address'));
      expect(copied, ['atlas-demo-address']);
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
        onCopy: (_) {},
        onGenerate: null,
      ),
    );
    expect(find.text('Invoice'), findsOneWidget);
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
        onCopy: (_) {},
        onGenerate: null,
      ),
    );
    expect(find.text('Invoice'), findsOneWidget);
    expect(find.text('40'), findsNothing);
    expect(find.textContaining('124960'), findsNothing);
    expect(find.textContaining('124.96'), findsNothing);
    expect(find.text('••••'), findsNWidgets(2));
  });
}
