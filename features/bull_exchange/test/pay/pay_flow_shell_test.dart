import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/pay/presentation/pay_flow.dart';
import 'package:bull_exchange/src/pay/pay_flow_shell.dart';
import 'package:bull_exchange/src/pay/pay_amount_view.dart';
import 'package:bull_exchange/src/pay/widgets/sinpe_receipt_card.dart';
import 'package:bull_exchange/src/payin/exchange_payin_ui.dart';
import 'package:bull_exchange/src/payin/payin_runner.dart';
import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/src/payin/views/payin_source_view.dart';
import 'package:bull_exchange/src/payin/views/payin_view.dart';
import 'package:bull_exchange/src/payin/views/quote_review_view.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_bloc.dart';
import 'package:bull_exchange/src/recipients/public/recipient_filter_criteria.dart';
import 'package:bull_exchange/src/recipients/public/recipient_pick_view.dart';
import 'package:bull_exchange/src/recipients/recipients_scope.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullActionStack,
        BullBottomSheet,
        BullButton,
        BullCopyValue,
        BullDetailsTableItem,
        BullValueSheet,
        bullUiLocalizationsDelegate;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, FormatAmount;

import '../support/button_finder.dart';

import 'package:sync/sync.dart' show WalletKey;

import 'pay_fixtures.dart';

class _MockRecipientsBloc extends MockBloc<RecipientsEvent, RecipientsState>
    implements RecipientsBloc {}

/// The recipient page under every later pay page builds a recipients list.
RecipientsServices _recipients() {
  final bloc = _MockRecipientsBloc();
  when(() => bloc.state).thenReturn(
    RecipientsState(allowedRecipientFilters: RecipientFilterCriteria()),
  );
  return (
    createRecipientsBloc: (_, _) => bloc,
    createVirtualIbanCubit: () => throw StateError('not in this test'),
    createActivationCubit: (_) => throw StateError('not in this test'),
  );
}

/// The sats the last wallet cards were asked to cover.
int? _cardsAmountSats;

final ExchangePayinUi _ui = (
  walletCards: (_, onSelected, amountSats, {rail}) => _recordAmount(
    amountSats,
    TextButton(
      onPressed: () => onSelected?.call((
        key: WalletKey(id: 'btc:regtest', network: BitcoinNetwork.regtest),
        label: null,
        isDefault: true,
      )),
      child: const Text('Pick Bitcoin wallet'),
    ),
  ),
  openWalletHome: (context) {},
);

Widget _recordAmount(int amountSats, Widget cards) {
  _cardsAmountSats = amountSats;
  return cards;
}

Future<ExchangeLocalizations> _pump(
  WidgetTester tester,
  PayFlowState state, {
  List<PayFlowEvent>? events,
  List<String>? opened,
}) async {
  await tester.pumpWidget(
    RepositoryProvider.value(
      value: _ui,
      child: MaterialApp(
        builder: (context, child) => RecipientsScope.withServices(
          services: _recipients(),
          child: child ?? const SizedBox.shrink(),
        ),
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: Navigator(
          pages: payPagesFor(
            state,
            ui: _ui,
            openOrder: (_, order) => opened?.add(order.orderId),
            onEvent: (event) => events?.add(event),
            now: () => payNow,
          ),
          onDidRemovePage: (_) {},
        ),
      ),
    ),
  );
  await tester.pump();
  return ExchangeLocalizations.of(tester.element(find.byType(Navigator).last));
}

void main() {
  testWidgets('Pay preserves the selected wallet ID and default marker', (
    tester,
  ) async {
    final events = <PayFlowEvent>[];
    await _pump(tester, paySourceState, events: events);
    await tester.tap(find.text('Pick Bitcoin wallet'));
    expect(
      (events.single as PaySourcePicked).source,
      const PayinFromAppWallet(
        'btc:regtest',
        BtcNetwork.bitcoin,
        isDefault: true,
      ),
    );
  });

  testWidgets('another wallet stays folded until asked for', (tester) async {
    final events = <PayFlowEvent>[];
    final loc = await _pump(tester, paySourceState, events: events);
    final link = find.bySemanticsLabel(loc.exchangeAnotherWallet);
    expect(link, findsOneWidget);
    expect(find.text(loc.sellLiquidNetwork), findsNothing);

    await tester.tap(link);
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.sellLiquidNetwork));
    expect(
      (events.single as PaySourcePicked).source,
      const PayinFromExternal(BtcNetwork.liquid),
    );
  });

  testWidgets('the wallet cards are asked to cover the order amount', (
    tester,
  ) async {
    _cardsAmountSats = null;
    await _pump(tester, paySourceState);
    final source = paySourceState as PaySource;
    expect(_cardsAmountSats, source.amount.sats);
    expect(_cardsAmountSats, greaterThan(0));
  });

  testWidgets('back cancels Pay source selection without picking a wallet', (
    tester,
  ) async {
    final events = <PayFlowEvent>[];
    await _pump(tester, paySourceState, events: events);
    await tester.tap(find.byTooltip('Back').last);
    expect(events.single, isA<PayBackPressed>());
  });

  testWidgets('each step shows its page on top', (tester) async {
    await _pump(tester, payAmountState);
    expect(find.byType(PayAmountView), findsOneWidget);
    await _pump(tester, paySourceState);
    expect(find.byType(PayinSourceView), findsOneWidget);
    await _pump(tester, payReviewState);
    expect(find.byType(QuoteReviewView), findsOneWidget);
    await _pump(tester, payPayingState);
    expect(find.byType(PayinView), findsOneWidget);
  });

  testWidgets('only the amount step titles its bar with who is paid', (
    tester,
  ) async {
    final name =
        payBankRecipient.onRail.displayName ?? fail('the fixture has a name');
    var loc = await _pump(tester, payAmountState);
    expect(find.text(loc.payToRecipient(name).toUpperCase()), findsOneWidget);
    expect(find.text(loc.payMessageOptional), findsOneWidget);
    expect(find.text(loc.payMessageOptional.toUpperCase()), findsOneWidget);
    expect(buttonLabeled(loc.payNext), findsOneWidget);

    loc = await _pump(tester, paySourceState);
    // The amount step stays under the source step, out of sight.
    expect(
      find.text(loc.payToRecipient(name).toUpperCase()).hitTestable(),
      findsNothing,
    );
    expect(find.text(loc.payTitle.toUpperCase()), findsNothing);
    expect(find.text(loc.exchangePayWith), findsOneWidget);
    expect(
      find.text(
        loc.exchangePayWithSummary(
          FormatAmount.fiat(10, 'CAD', simpleFormat: true),
          FormatAmount.sats(20000),
        ),
      ),
      findsOneWidget,
    );

    for (final state in [payReviewState, payPayingState]) {
      loc = await _pump(tester, state);
      expect(find.text(loc.payTitle.toUpperCase()), findsNothing);
    }
  });

  testWidgets('loading the recipients still names the flow', (tester) async {
    final loc = await _pump(tester, payLoadingState);
    expect(find.text(loc.payTitle.toUpperCase()), findsOneWidget);
  });

  testWidgets('the recipient comes first', (tester) async {
    await _pump(tester, payRecipientState);
    expect(find.byType(RecipientPickView), findsOneWidget);
  });

  testWidgets('the review names who is paid, with muted labels', (
    tester,
  ) async {
    final labels = await _pump(tester, payReviewState);
    // Neither the source wallet nor the deposit address is a row.
    expect(find.text(labels.sellBitcoinOnChain), findsNothing);
    expect(find.text(labels.payDepositAddress), findsNothing);
    final labelsInReview = tester.widgetList<BullDetailsTableItem>(
      find.descendant(
        of: find.byType(QuoteReviewView),
        matching: find.byType(BullDetailsTableItem),
      ),
    );
    expect(
      labelsInReview.map((row) => row.label),
      contains(labels.payRecipientName),
    );
    expect(
      labelsInReview
          .where((row) => !row.emphasized)
          .every((row) => row.mutedLabel),
      isTrue,
    );
  });

  testWidgets('the review ends on You send; trade details fold', (
    tester,
  ) async {
    final labels = await _pump(tester, payReviewState);
    double top(Finder finder) => tester.getTopLeft(finder).dy;
    expect(
      top(find.text(labels.payRecipientName)),
      lessThan(top(find.text(labels.payPaymentMethod))),
    );
    final rows = find.descendant(
      of: find.byType(QuoteReviewView),
      matching: find.byType(BullDetailsTableItem),
    );
    final last = rows
        .evaluate()
        .map((element) => element.widget as BullDetailsTableItem)
        .reduce(
          (a, b) => top(find.byWidget(a)) > top(find.byWidget(b)) ? a : b,
        );
    expect(last.label, labels.exchangeYouSend);
    expect(last.emphasized, isTrue);
    expect(find.text(labels.sellOrderNumber), findsNothing);

    final fold = find.bySemanticsLabel(labels.exchangeSeeTradeDetails);
    // How long the price holds comes before the fold.
    expect(top(find.text(labels.exchangePriceHeldFor)), lessThan(top(fold)));
    // Advanced settings sits on the confirm button and stays put.
    final advanced = find.text(labels.payAdvancedSettings.toUpperCase());
    final advancedTop = top(advanced);
    expect(
      advancedTop,
      lessThan(
        top(
          find.descendant(
            of: find.byType(BullActionStack),
            matching: find.byType(BullButton),
          ),
        ),
      ),
    );
    await tester.ensureVisible(fold);
    await tester.tap(fold);
    await tester.pumpAndSettle();
    expect(top(advanced), advancedTop);
    expect(find.text(labels.sellOrderNumber), findsOneWidget);
    expect(find.text(labels.payDepositAddress), findsNothing);
  });

  testWidgets('the review shows a payout email whole; a tap copies it', (
    tester,
  ) async {
    final review = applyPay(payRequirementsState, [
      const PayRequirementsChanged(
        RequirementInteracEvent(InteracContinuePressed()),
      ),
      const PayAmountChanged(
        AmountRateArrived(ExchangeCatalog.cad, ReadGot(50000.0)),
      ),
      const PayAmountChanged(AmountTyped('10')),
      const PayAmountChanged(AmountContinuePressed()),
      const PaySourcePicked(payAppWallet),
      PayOrderChanged(
        OrderCreateAnswered(1, GateAdmitted(WriteDone<Order>(payOrder()))),
      ),
      const PaySpendChanged(SpendFeesLoaded(1, payFees)),
    ]);
    expect(review, isA<PayOrdering>());
    await _pump(tester, review);
    // The full email remains the copy payload, regardless of row width.
    final email = find.byWidgetPredicate(
      (widget) =>
          widget is BullCopyValue && widget.value == 'satoshi@example.com',
    );
    expect(email, findsOneWidget);
    await tester.longPress(email);
    await tester.pump();
    expect(find.byType(BullBottomSheet), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a payout account code is shortened; a tap shows it whole', (
    tester,
  ) async {
    await _pump(tester, payReviewState);
    const account = '001-12345-1234567';
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is BullCopyValue && widget.value == account,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<BullValueSheet>(find.byType(BullValueSheet)).value,
      account,
    );
  });

  testWidgets('paying from another wallet names the fiat and who gets it', (
    tester,
  ) async {
    final paying = payPayingState as PayPaying;
    final labels = await _pump(
      tester,
      PayPaying(
        paying.open,
        paying.request,
        paying.quoted,
        PayinExternal<PayinSpend>(
          payOrder(),
          const OnchainDeposit('bc1qdeposit'),
          WatchWatching<Order>(payOrder(), 0, 0, 1),
        ),
        paying.spend,
      ),
    );
    expect(
      find.text(
        labels.exchangePayinExternalForRecipient(
          r'C$10.00',
          'Satoshi Nakamoto',
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a failed payment leaves through an outlined button', (
    tester,
  ) async {
    final paying = payPayingState as PayPaying;
    for (final failed in <PayinState<PayinSpend>>[
      PayinRefusedByExchange<PayinSpend>(payOrder(), 'tx-1'),
      PayinOrderEnded<PayinSpend>(payOrder()),
      PayinDepositRefused<PayinSpend>(payOrder()),
    ]) {
      final events = <PayFlowEvent>[];
      final labels = await _pump(
        tester,
        PayPaying(
          paying.open,
          paying.request,
          paying.quoted,
          failed,
          paying.spend,
        ),
        events: events,
      );
      // A dead end: its one way out is outlined, never red.
      final leave = tester.widget<BullButton>(
        buttonLabeled(labels.exchangePaymentSentLeave),
      );
      expect(leave.outlined, isTrue, reason: '$failed');
      expect(leave.uppercase, isTrue, reason: '$failed');
      expect(find.byType(BullActionStack), findsNothing, reason: '$failed');
      await tester.tap(buttonLabeled(labels.exchangePaymentSentLeave));
      expect(events.single, isA<PayDonePressed>(), reason: '$failed');
    }
  });

  testWidgets('the description is sent to the amount step', (tester) async {
    final events = <PayFlowEvent>[];
    await _pump(tester, payAmountState, events: events);
    await tester.enterText(find.byType(TextField).last, 'Rent');
    expect(
      (events.last as PayAmountChanged).event,
      isA<AmountDescriptionTyped>().having((e) => e.text, 'text', 'Rent'),
    );
  });

  testWidgets('Confirm sends its time; done says the payment was received', (
    tester,
  ) async {
    final events = <PayFlowEvent>[];
    final labels = await _pump(tester, payReviewState, events: events);
    expect(find.text(labels.exchangePriceHeldFor), findsOneWidget);
    // The deposit address waits under "See trade details".
    expect(find.text(labels.payDepositAddress), findsNothing);
    expect(find.text(labels.payPaymentMethod), findsOneWidget);
    // The fee priority is behind the link under the summary, not in it.
    expect(find.text(labels.payFeePriority), findsNothing);
    expect(find.text(labels.payAdvancedSettings.toUpperCase()), findsOneWidget);
    // The primary action is named after the amount it pays.
    await tester.tap(
      find
          .descendant(
            of: find.byType(BullActionStack),
            matching: find.byType(BullButton),
          )
          .first,
    );
    expect(
      events.single,
      isA<PayConfirmPressed>().having((e) => e.at, 'at', payNow),
    );
    await _pump(tester, payDoneState);
    expect(find.text(labels.exchangePayinReceived), findsOneWidget);
    // The received page is terminal: no status or details detour.
    expect(find.text('View details'), findsNothing);
    expect(find.text('View status'), findsNothing);
    final done = payDoneState.order as FiatPaymentOrder;
    expect(find.textContaining(labels.payNotAvailable), findsNothing);
    if (done.recipientToDisplay case final recipient?) {
      expect(
        find.text(
          labels.payPaymentInProgressDescriptionDetails(
            done.payoutAmountToDisplay,
            recipient,
          ),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('a stalled receipt watch offers Check again', (tester) async {
    final events = <PayFlowEvent>[];
    final receipt = payReceiptState;
    final labels = await _pump(
      tester,
      PayDone(
        receipt.open,
        receipt.order,
        receipt.txid,
        WatchTimedOut<Order>(receipt.order, 2),
      ),
      events: events,
    );
    final checkAgain = find.text(labels.exchangeStepCheckAgain.toUpperCase());
    await tester.ensureVisible(checkAgain);
    await tester.tap(checkAgain);
    expect(events.single, isA<PayRetryPressed>());
  });

  // Pay opens on the recipient list, alone in the flow's navigator: its
  // back must be the flow's event, not an implied pop.
  for (final (name, state) in [
    ('loading', payLoadingState),
    ('recipient', payRecipientState),
    ('amount', payAmountState),
  ]) {
    testWidgets('the $name page has a back that sends PayBackPressed', (
      tester,
    ) async {
      final events = <PayFlowEvent>[];
      await _pump(tester, state, events: events);
      await tester.tap(find.byTooltip('Back').last);
      expect(events.single, isA<PayBackPressed>());
    });
  }

  testWidgets('done hands the payment to its transaction details', (
    tester,
  ) async {
    final opened = <String>[];
    final labels = await _pump(tester, payDoneState, opened: opened);
    expect(opened, ['p-1']);
    expect(find.text(labels.exchangePayinReceived), findsOneWidget);
  });

  testWidgets('a SINPE receipt keeps the receipt under the details', (
    tester,
  ) async {
    final opened = <String>[];
    await _pump(tester, payReceiptState, opened: opened);
    expect(opened, ['p-1']);
    expect(find.byType(SinpeReceiptCard), findsOneWidget);
  });

  testWidgets('an order limit refusal shows the amount page with the limit', (
    tester,
  ) async {
    final back = applyPay(payOrderingState, [
      PayOrderChanged(
        OrderCreateAnswered(
          1,
          GateAdmitted(
            WriteRefused(
              ExchangeRefusal(
                orderLimit: const ExchangeOrderLimit(
                  ExchangeOrderAmountBound.minimum,
                  20,
                  'CAD',
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
    final labels = await _pump(tester, back);
    expect(find.byType(PayAmountView), findsOneWidget);
    expect(
      find.text(labels.exchangeOrderBelowMinimum('20.0', 'CAD')),
      findsOneWidget,
    );
  });
}
