import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/buy/views/buy_review_view.dart';
import 'package:bull_exchange/src/pay/pay_review_view.dart';
import 'package:bull_exchange/src/payin/exchange_payin_ui.dart';
import 'package:bull_exchange/src/payin/views/payin_view.dart';
import 'package:bull_exchange/src/reopen/presentation/reopen_flow.dart';
import 'package:bull_exchange/src/reopen/reopen_flow_shell.dart';
import 'package:bull_exchange/src/sell/views/sell_review_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountScope, BullAmountSnapshot, bullUiLocalizationsDelegate;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import '../sell/sell_fixtures.dart';
import '../support/button_finder.dart';
import 'reopen_fixtures.dart';

void main() {
  late List<BtcNetwork?> asked;
  late List<ReopenFlowEvent> events;
  late ExchangeLocalizations loc;
  setUp(() {
    asked = [];
    events = [];
  });

  Future<void> pump(WidgetTester tester, ReopenFlowState state) async {
    final ExchangePayinUi ui = (
      walletCards: (_, _, _, {rail}) {
        asked.add(rail);
        return const Text('wallets');
      },
      openWalletHome: (_) {},
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        builder: (_, child) => BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.btc,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => false,
          child: child ?? const SizedBox.shrink(),
        ),
        home: Navigator(
          pages: reopenPagesFor(
            state,
            ui: ui,
            unit: BitcoinUnit.btc,
            onEvent: events.add,
            now: () => sellNow,
          ),
          onDidRemovePage: (_) {},
        ),
      ),
    );
    await tester.pump();
    loc = ExchangeLocalizations.of(tester.element(find.byType(Navigator).last));
  }

  testWidgets('a purchase shows the buy confirm page', (tester) async {
    await pump(tester, reopenLoaded(reopenBuy()));
    expect(find.byType(BuyReviewView), findsOneWidget);
    // The order does not say whose address it is: never called external.
    expect(find.textContaining(loc.buyConfirmExternalWallet), findsNothing);
    expect(find.text(loc.buyPayoutMethodBitcoin), findsOneWidget);
    await tester.tap(buttonLabeled(loc.exchangeBuyTitle));
    expect(events.single, isA<ReopenConfirmPressed>());
  });

  testWidgets('the wallet question lists only the order’s network', (
    tester,
  ) async {
    await pump(tester, reopenLoaded(sellOrder()));
    expect(asked, everyElement(BtcNetwork.bitcoin));
    await tester.tap(find.text(loc.exchangeAnotherWallet.toUpperCase()));
    await tester.pumpAndSettle();
    expect(find.text(loc.sellLiquidNetwork), findsNothing);
    expect(find.text(loc.sellLightningNetwork), findsNothing);
    await tester.tap(find.text(loc.sellBitcoinOnChain));
    expect(
      (events.single as ReopenSourcePicked).source,
      const PayinFromExternal(BtcNetwork.bitcoin),
    );
  });

  testWidgets('a sale and a payment show their own confirm page', (
    tester,
  ) async {
    await pump(tester, reopenReview(sellOrder()));
    expect(find.byType(SellReviewView), findsOneWidget);
    expect(find.text(loc.sellCadBalance), findsOneWidget);
    expect(buttonLabeled(loc.exchangeSendAndSell), findsOneWidget);

    await pump(tester, reopenReview(reopenPay()));
    expect(find.byType(PayReviewView), findsOneWidget);
    expect(find.text('Marie Curie'), findsOneWidget);
    expect(find.text(loc.recipientsTypeSepa), findsOneWidget);
  });

  testWidgets('a Lightning order shows its invoice', (tester) async {
    await pump(tester, reopenLoaded(reopenLightning));
    expect(find.byType(PayinView), findsOneWidget);
    expect(buttonLabeled(loc.sellCopyInvoice), findsOneWidget);
  });
}
