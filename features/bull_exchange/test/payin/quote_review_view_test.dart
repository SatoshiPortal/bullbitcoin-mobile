import 'package:address_view/address_view.dart' show AddressViewer;
import 'package:bull_exchange/src/payin/review_details.dart';
import 'package:bull_exchange/src/payin/views/quote_review_view.dart';
import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_ui/bull_ui.dart'
    show BullCopyValue, BullValueLink, BullValueSheet;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a deposit address that measures itself lays out on the review', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => QuoteReviewView(
            title: 'Sell',
            rows: const [(label: 'You pay', value: '10', unit: 'EUR')],
            deadline: DateTime.now().add(const Duration(minutes: 5)),
            refreshLabel: 'Price refreshes in ',
            details: const [AddressViewer('tb1qdeposit')],
            status: const QuoteLive(),
            onConfirm: () {},
            onRetry: () {},
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(
      tester.widget<AddressViewer>(find.byType(AddressViewer)).data,
      'tb1qdeposit',
    );
  });

  testWidgets('address links open and copy distinct full values', (
    tester,
  ) async {
    const bitcoin = 'address1234567890bitcoinEndings';
    const liquid = 'address9876543210liquid-Endings';
    final copied = <String>[];
    _captureClipboard(tester, copied);
    for (final (rail, address) in [
      (BtcNetwork.bitcoin, bitcoin),
      (BtcNetwork.liquid, liquid),
    ]) {
      await tester.pumpWidget(_deposit(rail, address));
      await tester.tap(
        find.byWidgetPredicate(
          (widget) => widget is BullValueLink && widget.value == address,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(SelectableText, address), findsOneWidget);
      final sheet = tester.widget<BullValueSheet>(find.byType(BullValueSheet));
      expect(sheet.value, address);
      expect(
        sheet.actions.map((action) => action.label),
        unorderedEquals(['Share', 'View in explorer']),
      );
      await tester.tap(find.text(sheet.copyLabel));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      expect(copied.last, address);
      expect(find.byType(BullValueSheet), findsNothing);
    }
    expect(copied, [bitcoin, liquid]);
  });

  testWidgets('the full invoice is copied without an identifier sheet', (
    tester,
  ) async {
    const invoice = 'lnbc1234567890exampleInvoice';
    final copied = <String>[];
    _captureClipboard(tester, copied);
    await tester.pumpWidget(_deposit(BtcNetwork.lightning, invoice));
    await tester.longPress(find.byType(BullCopyValue));
    await tester.pumpAndSettle();
    expect(find.byType(BullValueSheet), findsNothing);
    expect(copied, [invoice]);
    await tester.pump(const Duration(seconds: 4));
  });
}

Widget _deposit(BtcNetwork rail, String value) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
  supportedLocales: ExchangeLocalizations.supportedLocales,
  home: Scaffold(
    body: Builder(
      builder: (context) =>
          payinDepositRow(
            context,
            label: 'Deposit',
            source: PayinFromAppWallet('source', rail),
            order: Order.sell(
              orderId: 'order',
              orderType: OrderType.sell,
              message: OrderMessage(code: '', message: ''),
              orderNumber: 1,
              payinAmount: 0.001,
              payinCurrency: 'BTC',
              payoutAmount: 100,
              payoutCurrency: 'CAD',
              payinMethod: switch (rail) {
                BtcNetwork.bitcoin => OrderPaymentMethod.bitcoin,
                BtcNetwork.liquid => OrderPaymentMethod.liquid,
                BtcNetwork.lightning => OrderPaymentMethod.lnInvoice,
              },
              payoutMethod: OrderPaymentMethod.cadBalance,
              orderStatus: OrderStatus.inProgress,
              payinStatus: OrderPayinStatus.awaitingPayment,
              payoutStatus: OrderPayoutStatus.notStarted,
              createdAt: DateTime.utc(2026),
              environment: ExchangeEnvironment.testnet,
              bitcoinAddress: rail == BtcNetwork.bitcoin ? value : null,
              liquidAddress: rail == BtcNetwork.liquid ? value : null,
              lightningInvoice: rail == BtcNetwork.lightning ? value : null,
            ),
          ) ??
          const SizedBox.shrink(),
    ),
  ),
);

void _captureClipboard(WidgetTester tester, List<String> copied) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.arguments case {'text': final String text}
        when call.method == 'Clipboard.setData') {
      copied.add(text);
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
}
