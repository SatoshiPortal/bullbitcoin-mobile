import 'package:address_view/address_view.dart' show AddressViewer;
import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/payin/exchange_payin_ui.dart';
import 'package:bull_exchange/src/payin/payin_runner.dart';
import 'package:bull_exchange/src/payin/views/payin_view.dart';
import 'package:bull_exchange/src/payin/views/quote_review_view.dart';
import 'package:bull_exchange/src/payout/payout_requirement_view.dart'
    show InteracSubmittingView;
import 'package:bull_exchange/src/payin/payin_funds.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow.dart';
import 'package:bull_exchange/src/sell/views/sell_amount_view.dart';
import 'package:bull_exchange/src/sell/views/sell_payout_view.dart';
import 'package:bull_exchange/src/sell/sell_flow_shell.dart';
import 'package:bull_exchange/src/widgets/flow_busy.dart';
import 'package:bull_exchange/src/widgets/flow_status_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullActionStack,
        BullAmountHero,
        BullAmountScope,
        BullAmountSign,
        BullAmountSnapshot,
        BullButton,
        BullCopyValue,
        BullDetailsTable,
        BullDetailsTableItem,
        BullFadingLinearProgress,
        BullInputText,
        BullQrCard,
        BullQrCode,
        BullSheetContent,
        BullTextLink,
        BullValueSheet,
        bullUiLocalizationsDelegate;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/button_finder.dart';

import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, LiquidNetwork;
import 'package:sync/sync.dart' show WalletKey;

import 'sell_fixtures.dart';

final ExchangePayinUi _ui = (
  walletCards: (_, onSelected, _, {rail}) => TextButton(
    onPressed: () => onSelected?.call((
      key: WalletKey(id: 'liquid:regtest', network: LiquidNetwork.regtest),
      label: 'Savings',
      isDefault: false,
    )),
    child: const Text('Pick Liquid wallet'),
  ),
  openWalletHome: (context) {},
);

Future<ExchangeLocalizations> _pump(
  WidgetTester tester,
  SellFlowState state, {
  List<SellFlowEvent>? events,
  bool topOnly = false,
  List<String>? opened,
  bool showAmounts = false,
}) async {
  final unit = showAmounts ? BitcoinUnit.sats : BitcoinUnit.btc;
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: const [
        ...ExchangeLocalizations.localizationsDelegates,
        bullUiLocalizationsDelegate,
      ],
      supportedLocales: ExchangeLocalizations.supportedLocales,
      builder: (_, child) => BullAmountScope(
        snapshot: BullAmountSnapshot(
          unit: unit,
          hideAmounts: !showAmounts,
          isReady: true,
        ),
        writeUnit: (_) async => false,
        child: child ?? const SizedBox.shrink(),
      ),
      home: Navigator(
        pages: [
          ...sellPagesFor(
            state,
            ui: _ui,
            unit: unit,
            openOrder: (_, order) => opened?.add(order.orderId),
            onEvent: (event) => events?.add(event),
            now: () => sellNow,
          ),
        ].skipWhileNotTop(topOnly),
        onDidRemovePage: (_) {},
      ),
    ),
  );
  await tester.pump();
  return ExchangeLocalizations.of(tester.element(find.byType(Navigator).last));
}

extension on List<Page<Object?>> {
  /// Only the page on top: the recipient pages below need their scope.
  List<Page<Object?>> skipWhileNotTop(bool topOnly) =>
      topOnly && this.isNotEmpty ? [last] : this;
}

SellFlowState _reviewWith(QuoteStatus status) {
  final review = sellReviewState as SellOrdering;
  return SellOrdering(
    review.open,
    review.request,
    OrderQuoted(QuotedOrder<Order>('s-1', sellOrder()), status),
    review.spend,
  );
}

void main() {
  testWidgets('the payout choices are named buttons that pick', (tester) async {
    final handle = tester.ensureSemantics();
    final events = <SellFlowEvent>[];
    final labels = await _pump(tester, sellPayoutState, events: events);
    final balance = find.bySemanticsLabel(
      RegExp('^${RegExp.escape(labels.sellPayoutBalance)}'),
    );
    expect(
      tester.getSemantics(balance),
      isSemantics(isButton: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(balance).label,
      contains(labels.sellBalanceWillBeCredited),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(find.text(labels.sellPayoutRecipient));
    expect(events, [isA<SellPayoutPicked>()]);
    handle.dispose();
  });

  testWidgets('creating the order keeps the payout page, held busy', (
    tester,
  ) async {
    final events = <SellFlowEvent>[];
    final labels = await _pump(tester, sellOrderingState, events: events);
    expect(find.byType(FlowStatusView), findsNothing);
    expect(find.byType(SellPayoutView), findsOneWidget);
    expect(tester.widget<FlowBusy>(find.byType(FlowBusy).last).busy, isTrue);
    // The order is on its way: a second choice waits.
    await tester.tap(find.text(labels.sellPayoutBalance), warnIfMissed: false);
    expect(events, isEmpty);
  });

  testWidgets('creating the order keeps the Interac page, locked and loading', (
    tester,
  ) async {
    final ordering = applySell(sellRequirementsState, const [
      SellRequirementsChanged(
        RequirementInteracEvent(InteracContinuePressed()),
      ),
    ]);
    expect(ordering, isA<SellOrdering>());
    final pages = sellPagesFor(
      ordering,
      ui: _ui,
      unit: BitcoinUnit.sats,
      openOrder: (_, _) {},
      onEvent: (_) {},
      now: () => sellNow,
    );
    // Same key as the requirement step: the page stays put, no new push.
    expect(pages.last.key, const ValueKey('sell-requirement'));
    final labels = await _pump(tester, ordering, topOnly: true);
    // The answered question stays on top, not the recipient list.
    expect(find.byType(InteracSubmittingView), findsOneWidget);
    expect(find.text('Pet name?'), findsOneWidget);
    expect(
      tester
          .widgetList<BullFadingLinearProgress>(
            find.byType(BullFadingLinearProgress),
          )
          .map((bar) => bar.trigger),
      contains(isTrue),
    );
    for (final field in tester.widgetList<BullInputText>(
      find.byType(BullInputText),
    )) {
      expect(field.disabled, isTrue);
    }
    expect(
      tester
          .widget<BullButton>(buttonLabeled(labels.recipientsContinue))
          .disabled,
      isTrue,
    );
  });

  testWidgets('the amount page picks the source beside the amount', (
    tester,
  ) async {
    final events = <SellFlowEvent>[];
    final labels = await _pump(tester, sellAmountState, events: events);
    await tester.tap(find.text(labels.sellBitcoinOnChain).first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(labels.sellFromExternalWallet(labels.sellLiquidNetwork)).last,
    );
    await tester.pumpAndSettle();
    expect(
      (events.single as SellSourcePicked).source,
      const PayinFromExternal(BtcNetwork.liquid),
    );
  });

  testWidgets('Get paid in shows the balance of the account', (tester) async {
    await _pump(tester, sellFundedAmountState, showAmounts: true);
    expect(find.textContaining(r'$950.00'), findsOneWidget);
    expect(find.textContaining(r'$0.00'), findsNothing);
  });

  testWidgets('the flip button switches the amount unit', (tester) async {
    final handle = tester.ensureSemantics();
    final events = <SellFlowEvent>[];
    final labels = await _pump(tester, sellAmountState, events: events);
    final name = labels.exchangeAmountSwitchUnit('BTC');
    expect(
      tester.getSemantics(find.bySemanticsLabel(name)),
      isSemantics(label: name, isButton: true, hasTapAction: true),
    );
    await tester.tap(find.bySemanticsLabel(name));
    expect(
      (events.single as SellAmountChanged).event,
      isA<AmountUnitToggled>(),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('Max reads the picked app wallet', (tester) async {
    final events = <SellFlowEvent>[];
    final labels = await _pump(tester, sellAmountState, events: events);
    await tester.tap(find.text(labels.buyMax.toUpperCase()));
    expect(events.single, isA<SellMaxPressed>());
  });

  testWidgets('a wallet whose max is unknown says so', (tester) async {
    final amount = sellAmountState as SellAmount;
    final labels = await _pump(
      tester,
      SellAmount(amount.open, amount.amount, amount.source, true),
    );
    expect(find.text(labels.sellMaxUnavailable), findsOneWidget);
  });

  testWidgets('Continue waits while the wallet funds are read', (tester) async {
    await _pump(tester, sellCheckingFundsState);
    final buttons = tester.widgetList<BullButton>(find.byType(BullButton));
    expect(buttons.where((button) => button.loading), hasLength(1));
  });

  testWidgets('a wallet short of funds says how much it can sell', (
    tester,
  ) async {
    final amount = sellAmountState as SellAmount;
    final labels = await _pump(
      tester,
      SellAmount(
        amount.open,
        amount.amount,
        amount.source,
        false,
        const PayinFundsShort(12345),
      ),
      showAmounts: true,
    );
    final error = find.text(labels.sellNotEnoughFunds('12,345 sats'));
    expect(error, findsOneWidget);
    // With the amount, not with the choices under it.
    expect(
      tester.getBottomLeft(error).dy,
      lessThan(tester.getTopLeft(find.text(labels.sellBitcoinOnChain)).dy),
    );
  });

  testWidgets('with no max to name it never says "up to 0"', (tester) async {
    final amount = sellAmountState as SellAmount;
    final labels = await _pump(
      tester,
      SellAmount(
        amount.open,
        amount.amount,
        amount.source,
        false,
        const PayinFundsShort(null),
      ),
      showAmounts: true,
    );
    expect(find.text(labels.sellNotEnoughFundsForFee), findsOneWidget);
    expect(find.text(labels.sellNotEnoughFunds('0 sats')), findsNothing);
  });

  testWidgets('each step shows its page on top', (tester) async {
    await _pump(tester, sellAmountState);
    expect(find.byType(SellAmountView), findsOneWidget);
    await _pump(tester, sellPayoutState);
    expect(find.byType(SellPayoutView), findsOneWidget);
    await _pump(tester, sellReviewState);
    expect(find.byType(QuoteReviewView), findsOneWidget);
    await _pump(tester, sellPayingState);
    expect(find.byType(PayinView), findsOneWidget);
  });

  testWidgets('Confirm only on a live quote', (tester) async {
    final events = <SellFlowEvent>[];
    final labels = await _pump(
      tester,
      _reviewWith(const QuoteLive()),
      events: events,
    );
    await tester.tap(find.text(labels.exchangeSendAndSell.toUpperCase()));
    expect(
      events.single,
      isA<SellConfirmPressed>().having((e) => e.at, 'at', sellNow),
    );
    events.clear();
    await _pump(tester, _reviewWith(const QuoteRefreshing(0)), events: events);
    await tester.tap(find.text(labels.exchangeSendAndSell.toUpperCase()));
    expect(events, isEmpty);
    await _pump(tester, _reviewWith(const QuoteUnavailable()), events: events);
    await tester.tap(find.text(labels.retry.toUpperCase()));
    expect(events.single, isA<SellRetryPressed>());
  });

  testWidgets('the review shows the deposit, payout and spend options', (
    tester,
  ) async {
    final labels = await _pump(tester, sellReviewState);
    expect(find.text(labels.exchangePriceHeldFor), findsOneWidget);
    expect(find.text(labels.sellDepositAddress), findsOneWidget);
    final deposit = find.ancestor(
      of: find.text('bc1qdeposit'),
      matching: find.byType(BullTextLink),
    );
    expect(tester.widget<BullTextLink>(deposit).textAlign, TextAlign.end);
    expect(find.text(labels.sellPayoutRecipient), findsOneWidget);
    expect(find.text(labels.sellCadBalance), findsOneWidget);
    // The fee, RBF and the coins are behind one link under the summary, not
    // rows of it (prototype `ex-sell-pay`).
    expect(find.text(labels.sellFeePriority), findsNothing);
    expect(find.text(labels.sellSendPaymentNetworkFees), findsNothing);
    final advanced = find.text(labels.sellAdvancedSettings.toUpperCase());
    expect(advanced, findsOneWidget);
    final lastRow = tester.getBottomLeft(
      find.byType(BullDetailsTableItem).last,
    );
    expect(tester.getTopLeft(advanced).dy, greaterThan(lastRow.dy));
    // No payjoin on this order: nothing, and no divider, under the total.
    final table = tester.widget<BullDetailsTable>(
      find.byType(BullDetailsTable),
    );
    expect(table.items.last, isA<BullDetailsTableItem>());
    await tester.ensureVisible(deposit);
    await tester.tap(deposit);
    await tester.pumpAndSettle();
    expect(
      tester.widget<BullValueSheet>(find.byType(BullValueSheet)).value,
      'bc1qdeposit',
    );
  });

  testWidgets('payjoin sits under You send, above Advanced settings', (
    tester,
  ) async {
    final state = applySell(sellOrderingState, [
      SellOrderChanged(
        OrderCreateAnswered(
          1,
          GateAdmitted(
            WriteDone<Order>(
              sellOrder(bip21URI: 'bitcoin:bc1qdeposit?pj=https://pj.example'),
            ),
          ),
        ),
      ),
      const SellSpendChanged(SpendFeesLoaded(1, sellFees)),
    ]);
    final labels = await _pump(tester, state);
    final payjoin = find.text(labels.payjoinUseToggle);
    expect(payjoin, findsOneWidget);
    // "You send", the total, is the last summary row.
    final total = find.byType(BullDetailsTableItem).last;
    expect(
      find.descendant(of: total, matching: find.text(labels.exchangeYouSend)),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(payjoin).dy,
      greaterThan(tester.getBottomLeft(total).dy),
    );
    expect(
      tester.getTopLeft(payjoin).dy,
      lessThan(
        tester
            .getTopLeft(find.text(labels.sellAdvancedSettings.toUpperCase()))
            .dy,
      ),
    );
  });

  testWidgets('the review names the wallet the payin comes from', (
    tester,
  ) async {
    final review = sellReviewState as SellOrdering;
    final labels = await _pump(
      tester,
      SellOrdering(
        review.open,
        SellRequest(
          review.request.amount,
          const PayinFromAppWallet('w-1', BtcNetwork.bitcoin, label: 'Savings'),
          review.request.payout,
        ),
        review.order,
        review.spend,
      ),
    );
    expect(find.text(labels.sellPayFromWallet), findsOneWidget);
    expect(find.text('Savings'), findsOneWidget);
    final labelsInReview = tester.widgetList<BullDetailsTableItem>(
      find.descendant(
        of: find.byType(QuoteReviewView),
        matching: find.byType(BullDetailsTableItem),
      ),
    );
    expect(
      labelsInReview.map((row) => row.label),
      contains(labels.sellPayoutRecipient),
    );
    expect(
      labelsInReview
          .where((row) => !row.emphasized)
          .every((row) => row.mutedLabel),
      isTrue,
    );
  });

  testWidgets('Confirm waits for the fee estimates; a failure offers Retry', (
    tester,
  ) async {
    final review = sellReviewState as SellOrdering;
    final events = <SellFlowEvent>[];
    final labels = await _pump(
      tester,
      SellOrdering(
        review.open,
        review.request,
        review.order,
        const SpendFeesUnavailable('w-1', 1),
      ),
      events: events,
    );
    expect(find.text(labels.sellErrorFeesUnavailable), findsOneWidget);
    await tester.tap(find.text(labels.exchangeSendAndSell.toUpperCase()));
    expect(events, isEmpty);
    await tester.ensureVisible(buttonLabeled(labels.retry));
    await tester.tap(buttonLabeled(labels.retry));
    expect(
      events.single,
      isA<SellSpendChanged>().having(
        (e) => e.event,
        'event',
        isA<SpendRetryPressed>(),
      ),
    );
  });

  testWidgets('an external payin offers the countdown, copy and the QR code', (
    tester,
  ) async {
    final paying = sellPayingState as SellPaying;
    final labels = await _pump(
      tester,
      SellPaying(
        paying.open,
        paying.request,
        paying.quoted,
        PayinExternal<PayinSpend>(
          sellOrder(),
          const OnchainDeposit('bc1qdeposit'),
          WatchWatching<Order>(sellOrder(), 0, 0, 1),
        ),
        paying.spend,
      ),
    );
    expect(find.text(labels.exchangePriceHeldFor), findsOneWidget);
    // What the bitcoin buys, formatted as the review shows it.
    expect(find.text(labels.exchangeReviewFor(r'C$10.00')), findsOneWidget);
    // The address is a single-line link to the complete value.
    final address = find.byWidgetPredicate(
      (w) => w is BullCopyValue && w.value == 'bc1qdeposit',
    );
    expect(address, findsOneWidget);
    expect(find.byType(AddressViewer), findsNothing);
    // The QR code is on the page, no longer behind a button.
    expect(find.byType(BullQrCode), findsOneWidget);
    // On its white card with the mark, as Receive draws it.
    expect(find.byType(BullQrCard), findsOneWidget);
    // The price hold sits right above the buttons, on the amount's left edge.
    expect(
      tester.getTopLeft(find.text(labels.exchangePriceHeldFor)).dx,
      tester.getTopLeft(find.byType(BullAmountHero)).dx,
    );
    double top(Finder finder) => tester.getTopLeft(finder).dy;
    final held = top(find.text(labels.exchangePriceHeldFor));
    expect(held, greaterThan(top(find.byType(BullQrCard))));
    expect(held, lessThan(top(find.byType(BullActionStack))));
    // Edge to edge, as on Receive: as wide as the amount above it.
    expect(
      tester.getSize(find.byType(BullQrCard)).width,
      tester.getSize(find.byType(BullAmountHero)).width,
    );

    // The address copies from itself; the exact amount has its own copy, so
    // it is never retyped in the other wallet.
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    expect(buttonLabeled(labels.sellCopyInvoice), findsNothing);
    final stack = tester.widget<BullActionStack>(find.byType(BullActionStack));
    // Ink, not red: copying commits nothing.
    expect(stack.ink, isTrue);
    expect(stack.primary.label, labels.exchangeCopyAmount);
    expect(stack.secondary.map((a) => a.label), [
      labels.exchangePaymentSentLeave,
    ]);
    expect(
      tester
          .widget<BullTextLink>(
            find.descendant(of: address, matching: find.byType(BullTextLink)),
          )
          .oneLine,
      isTrue,
    );
    await tester.ensureVisible(address);
    await tester.pumpAndSettle();
    await tester.tap(address);
    await tester.pumpAndSettle();
    expect(copied, isEmpty);
    final sheet = find.byType(BullSheetContent);
    expect(sheet, findsOneWidget);
    expect(find.widgetWithText(SelectableText, 'bc1qdeposit'), findsOneWidget);
    Navigator.of(tester.element(sheet)).pop();
    await tester.pumpAndSettle();
    await tester.longPress(address);
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(buttonLabeled(labels.exchangeCopyAmount));
    await tester.pump();
    // The amount exactly as the hero shows it.
    expect(copied, ['bc1qdeposit', '${sellOrder().payinAmount}']);
    expect(
      find.descendant(
        of: find.byType(BullAmountHero),
        matching: find.text('${sellOrder().payinAmount}', findRichText: true),
      ),
      findsWidgets,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Copy amount never copies exponent form', (tester) async {
    final paying = sellPayingState as SellPaying;
    // 10 sats: Dart prints this double as 1e-7.
    final order = sellOrder(payinAmount: 0.0000001);
    final labels = await _pump(
      tester,
      SellPaying(
        paying.open,
        paying.request,
        paying.quoted,
        PayinExternal<PayinSpend>(
          order,
          const OnchainDeposit('bc1qdeposit'),
          WatchWatching<Order>(order, 0, 0, 1),
        ),
        paying.spend,
      ),
    );
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    expect(
      tester.widget<BullAmountHero>(find.byType(BullAmountHero)).amount,
      '0.0000001',
    );
    await tester.tap(buttonLabeled(labels.exchangeCopyAmount));
    await tester.pump();
    expect(copied, ['0.0000001']);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('leaving an external payin asks first, Stay in ink', (
    tester,
  ) async {
    final paying = sellPayingState as SellPaying;
    final labels = await _pump(
      tester,
      SellPaying(
        paying.open,
        paying.request,
        paying.quoted,
        PayinExternalLeaving<PayinSpend>(
          sellOrder(),
          const OnchainDeposit('bc1qdeposit'),
          WatchWatching<Order>(sellOrder(), 0, 0, 1),
        ),
        paying.spend,
      ),
    );
    expect(find.text(labels.exchangePayinLeaveTitle), findsOneWidget);
    final stack = tester.widget<BullActionStack>(find.byType(BullActionStack));
    // Prototype `ex-sell-leave`: Stay commits nothing, so ink, not red.
    expect(stack.ink, isTrue);
    expect(stack.primary.label, labels.exchangePayinStay);
    expect(stack.secondary.map((a) => a.label), [
      labels.exchangePaymentSentLeave,
    ]);
  });

  testWidgets('a refused payin shows Leave, never a send', (tester) async {
    final paying = sellPayingState as SellPaying;
    final events = <SellFlowEvent>[];
    final labels = await _pump(
      tester,
      SellPaying(
        paying.open,
        paying.request,
        paying.quoted,
        PayinRefusedByExchange<PayinSpend>(sellOrder(), 'tx-1'),
        paying.spend,
      ),
      events: events,
    );
    expect(find.text(labels.exchangePayinRefusedByExchange), findsOneWidget);
    expect(buttonLabeled(labels.exchangeSendAndSell), findsNothing);
    // A dead end: its one way out is outlined, never red.
    final leave = tester.widget<BullButton>(
      buttonLabeled(labels.exchangePaymentSentLeave),
    );
    expect(leave.outlined, isTrue);
    expect(leave.uppercase, isTrue);
    expect(find.byType(BullActionStack), findsNothing);
    await tester.tap(buttonLabeled(labels.exchangePaymentSentLeave));
    expect(events.single, isA<SellDonePressed>());
  });

  testWidgets('done hands the payment to its transaction details', (
    tester,
  ) async {
    final opened = <String>[];
    final labels = await _pump(tester, sellDoneState, opened: opened);
    expect(opened, ['s-1']);
    // The success content stays in place under the details.
    expect(find.text(labels.exchangePayinReceived), findsOneWidget);
  });

  testWidgets('done says the payment was received', (tester) async {
    final labels = await _pump(tester, sellDoneState, showAmounts: true);
    final hero = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
    expect(hero.status, labels.exchangePayinReceived);
    // The received page is terminal: no status or details detour.
    expect(find.text('View details'), findsNothing);
    expect(find.text('View status'), findsNothing);
    expect(hero.sign, BullAmountSign.debit);
    expect(hero.amount, '20,000');
    expect(hero.fiat, r'C$10.00');
    expect(find.text(labels.sellBalanceWillBeCredited), findsOneWidget);
  });

  for (final (name, state) in [
    ('loading', sellLoadingState),
    ('amount', sellAmountState),
  ]) {
    testWidgets('the $name page has a back that sends SellBackPressed', (
      tester,
    ) async {
      final events = <SellFlowEvent>[];
      await _pump(tester, state, events: events);
      await tester.tap(find.byTooltip('Back').last);
      expect(events.single, isA<SellBackPressed>());
    });
  }
}
