import 'dart:io';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart' show testBullThemeData;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:send_pages/send_pages.dart';

void main() {
  setUpAll(() async {
    for (final (family, file) in [
      (BullTypography.brandFamily, 'BebasNeue-Regular.ttf'),
      (BullTypography.fontFamily, 'GolosText.ttf'),
    ]) {
      final font = [
        File('assets/fonts/$file'),
        File('../../../assets/fonts/$file'),
      ].firstWhere((candidate) => candidate.existsSync());
      await (FontLoader(
        family,
      )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
    }
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('send currency control at 320 dp, text scale $scale', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 720);
      addTearDown(tester.view.reset);
      final controller = TextEditingController(text: '25000');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(Brightness.light),
          localizationsDelegates: const [
            SendLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          supportedLocales: SendLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child ?? const SizedBox.shrink(),
          ),
          home: SendPaymentPage(
            recipient: const SizedBox.shrink(),
            recipientAddress: 'example-recipient-address',
            amount: (
              canonicalUnit: BitcoinUnit.sats,
              controller: controller,
              currencyCode: 'CAD',
              currencies: [
                BullAmountCurrency(
                  code: 'CAD',
                  decimals: 2,
                  price: 125000,
                  priceAt: DateTime.utc(2026, 11, 19),
                ),
                const BullAmountCurrency(code: 'EUR', decimals: 2),
              ],
              isLiquid: false,
              fixedByRequest: false,
              issue: null,
              focusNode: null,
              onEntryChanged: null,
              isMax: false,
              maxLoading: false,
              maxAmountSat: null,
            ),
            balanceSat: 100000,
            walletId: 'bitcoin',
            wallets: const [
              (id: 'bitcoin', label: 'Bitcoin wallet', liquid: false),
            ],
            unit: BitcoinUnit.sats,
            onUnitChanged: (_) {},
            onWalletChanged: null,
            onBack: () {},
            onSettings: () {},
            onMax: null,
            onContinue: null,
            recipientReady: true,
            isBusy: false,
            showMax: false,
            showSettings: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final control = find.bySemanticsLabel('Currency: Bitcoin');
      expect(control, findsOneWidget);
      final rect = tester.getRect(control);
      expect(rect.width, greaterThanOrEqualTo(48));
      expect(rect.height, greaterThanOrEqualTo(48));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
      expect(tester.takeException(), isNull);

      await tester.tap(control);
      await tester.pumpAndSettle();
      final sheet = find.byType(BullPickerSheet<BullPickerItem<String>>);
      expect(sheet, findsOneWidget);
      final eur = find.descendant(of: sheet, matching: find.text('EUR'));
      expect(
        tester.getSemantics(eur),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      await tester.tap(eur);
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
      expect(controller.text, '25000');

      await tester.tap(find.descendant(of: sheet, matching: find.text('CAD')));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.bySemanticsLabel('Currency: CAD'), findsOneWidget);
      expect(controller.text, '25000');
      expect(tester.takeException(), isNull);
    });
  }
}
