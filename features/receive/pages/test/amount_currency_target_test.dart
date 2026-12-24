import 'dart:io';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart' show testBullThemeData;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receive_pages/receive_pages.dart';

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
    testWidgets('receive currency control at 320 dp, text scale $scale', (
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
            ReceiveLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          supportedLocales: ReceiveLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child ?? const SizedBox.shrink(),
          ),
          home: ReceiveScaffoldPage(
            onBack: () {},
            loading: false,
            networkSelection: ReceiveNetworkPage(
              methods: const {
                ReceiveNetworkMethod.lightning,
                ReceiveNetworkMethod.liquid,
              },
              selected: ReceiveNetworkMethod.lightning,
              onSelected: (_) {},
            ),
            child: ReceiveAmountPage(
              amountInput: ReceiveAmountField(
                controller: controller,
                readOnly: false,
                isLiquid: false,
                framed: false,
                defaultCurrencyCode: 'CAD',
                currencies: [
                  (
                    code: 'CAD',
                    decimals: 2,
                    price: 125000.0,
                    priceAt: DateTime.utc(2026, 11, 19),
                  ),
                  (code: 'EUR', decimals: 2, price: null, priceAt: null),
                ],
                onEntryChanged: (_) {},
                hero: true,
              ),
              advancedSettings: ReceiveAdvancedSettingsTile(
                walletLabel: 'Instant Payments Wallet',
                link: false,
                onPressed: () {},
              ),
              action: ReceiveAmountAction.createInvoice,
              onContinue: null,
            ),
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
