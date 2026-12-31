import 'dart:io';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:receive_pages/receive_pages.dart' as receive;
import 'package:send_pages/send_pages.dart' as send;
import 'package:swap_pages/swap_pages.dart' as swap;

enum _Flow { swap, send, receive }

void main() {
  setUpAll(() async {
    for (final (family, file) in [
      (BullTypography.brandFamily, 'BebasNeue-Regular.ttf'),
      (BullTypography.fontFamily, 'GolosText.ttf'),
    ]) {
      final font = [
        File('assets/fonts/$file'),
        File('../../assets/fonts/$file'),
      ].firstWhere((candidate) => candidate.existsSync());
      await (FontLoader(
        family,
      )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
    }
  });

  for (final flow in _Flow.values) {
    for (final scale in [1.0, 1.3]) {
      testWidgets(
        '${flow.name} currency control at 320 dp, text scale $scale',
        (tester) async {
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = const Size(320, 720);
          addTearDown(tester.view.reset);
          final controller = TextEditingController(text: '25000');
          addTearDown(controller.dispose);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData(AppThemeType.light),
              localizationsDelegates: [
                ...bullUiLocalizationsDelegates,
                if (flow == _Flow.swap) swap.SwapLocalizations.delegate,
                if (flow == _Flow.send) send.SendLocalizations.delegate,
                if (flow == _Flow.receive)
                  receive.ReceiveLocalizations.delegate,
              ],
              supportedLocales: BullUiLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child ?? const SizedBox.shrink(),
              ),
              home: _page(flow, controller),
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
          await tester.tap(
            find.descendant(of: sheet, matching: find.text('CAD')),
          );
          await tester.pumpAndSettle();
          expect(sheet, findsNothing);
          expect(find.bySemanticsLabel('Currency: CAD'), findsOneWidget);
          final amount = tester.widget<BullAmountInput>(
            find.byType(BullAmountInput),
          );
          expect(amount.amountController.text, '25000');
          expect(
            tester
                .widget<EditableText>(find.byType(EditableText))
                .controller
                .text,
            '31.25',
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}

Widget _page(_Flow flow, TextEditingController controller) {
  const code = 'CAD';
  final quotedAt = DateTime.utc(2026, 11, 19);
  final quote = (code: code, decimals: 2, price: 125000.0, priceAt: quotedAt);
  return switch (flow) {
    _Flow.swap => swap.SwapPage(
      transferMode: (value: false, onChanged: (_) {}),
      wallets: const Text('Bitcoin wallet → Instant Payments Wallet'),
      amount: swap.SwapAmountField(
        canonicalUnit: BitcoinUnit.sats,
        inputText: controller.text,
        readOnly: false,
        defaultCurrencyCode: code,
        isLiquid: false,
        isMax: false,
        maxLoading: false,
        maxAmountSat: null,
        currencies: [quote],
        onEntryChanged: (_) {},
      ),
      balance: const Text('100,000 sats available'),
    ),
    _Flow.send => send.SendPaymentPage(
      recipient: const SizedBox.shrink(),
      recipientAddress: 'example-recipient-address',
      amount: (
        canonicalUnit: BitcoinUnit.sats,
        controller: controller,
        currencyCode: code,
        currencies: [
          BullAmountCurrency(
            code: code,
            decimals: quote.decimals,
            price: quote.price,
            priceAt: quote.priceAt,
          ),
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
        (
          id: 'bitcoin',
          label: 'Bitcoin wallet',
          badge: BullWalletBadgeKind.bitcoin,
        ),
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
    _Flow.receive => receive.ReceiveScaffoldPage(
      onBack: () {},
      loading: false,
      networkSelection: receive.ReceiveNetworkPage(
        methods: const {
          receive.ReceiveNetworkMethod.lightning,
          receive.ReceiveNetworkMethod.liquid,
        },
        selected: receive.ReceiveNetworkMethod.lightning,
        onSelected: (_) {},
      ),
      child: receive.ReceiveAmountPage(
        amountInput: receive.ReceiveAmountField(
          controller: controller,
          readOnly: false,
          isLiquid: false,
          defaultCurrencyCode: code,
          currencies: [quote],
          onEntryChanged: (_) {},
        ),
        advancedSettings: receive.ReceiveAdvancedSettingsTile(
          walletLabel: 'Instant Payments Wallet',
          link: false,
          onPressed: () {},
        ),
        action: receive.ReceiveAmountAction.createInvoice,
        onContinue: null,
      ),
    ),
  };
}
