import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/limit_orders/presentation/limit_order_flow.dart';
import 'package:bull_exchange/src/limit_orders/limit_order_flow_shell.dart';
import 'package:bull_exchange/src/limit_orders/views/limit_order_pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountScope,
        BullAmountSnapshot,
        BullButton,
        BullCopyValue,
        BullThemeX,
        BullTopBar;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeLimitWaitingStatus;
import 'package:exchange/steps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

import '../support/button_finder.dart';

import 'package:material_ui/material_ui.dart';

import 'limit_order_fixtures.dart';

LimitFlowState _apply(LimitFlowState state, List<LimitFlowEvent> events) {
  var next = state;
  for (final event in events) {
    next = transitionLimitFlow(next, event).state;
  }
  return next;
}

const _btcOption = DestinationOptionDefaultWallet(
  BtcNetwork.bitcoin,
  limitBitcoinAddress,
);

final _intro = _apply(limitFlowStart(limitSession).state, [
  LimitContextLoaded(
    1,
    ReadGot(LimitOrderContext(userSummary(), limitDefaultWallets(), const [])),
  ),
]);
final _destination = _apply(_intro, [
  const LimitContinuePressed(),
  LimitTargetRateArrived(ExchangeCatalog.cad, 1, ReadGot(limitOrderRate())),
  const LimitContinuePressed(),
]);
final _amount = _apply(_destination, const [
  LimitDestinationChanged(PickChose(_btcOption)),
  LimitContinuePressed(),
]);
final _review = _apply(_amount, const [
  LimitAmountChanged(AmountTyped('200')),
  LimitContinuePressed(),
]);
final _live = _apply(_review, [
  LimitReviewRateArrived(1, ReadGot(limitOrderRate())),
]);

Widget _payoutField({
  required BtcNetwork type,
  required String value,
  required String label,
  required String hint,
  required bool enabled,
  required ValueChanged<String> onChanged,
  required ValueChanged<String?> onValidated,
}) => TextField(onChanged: onChanged);

Future<ExchangeLocalizations> _pump(
  WidgetTester tester,
  LimitFlowState state,
  List<LimitFlowEvent> events, {
  bool hideAmounts = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
      supportedLocales: ExchangeLocalizations.supportedLocales,
      home: BullAmountScope(
        snapshot: BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: hideAmounts,
          isReady: true,
        ),
        writeUnit: (_) async => true,
        child: limitPageFor(
          state,
          payoutField: _payoutField,
          onEvent: events.add,
          onFund: () {},
          onManageDefaultWallets: () {},
          onOpenKyc: () {},
        ),
      ),
    ),
  );
  await tester.pump();
  return ExchangeLocalizations.of(tester.element(find.byType(Scaffold).last));
}

Finder _button(String label) => buttonLabeled(label);

BullButton _buttonWidget(WidgetTester tester, String label) =>
    tester.widget<BullButton>(buttonLabeled(label));

void main() {
  testWidgets('masks the available balance in the amount header', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final labels = await _pump(tester, _amount, []);
    expect(find.byType(LimitAmountView), findsOneWidget);

    final balance = FormatAmount.fiat(500, 'CAD');
    final visible = labels.limitOrdersAvailableBalance(balance);
    expect(find.text(visible), findsOneWidget);
    expect(find.bySemanticsLabel(visible), findsOneWidget);

    await _pump(tester, _amount, [], hideAmounts: true);
    final hidden = labels.limitOrdersAvailableBalance('**');
    expect(find.text(hidden), findsOneWidget);
    expect(find.bySemanticsLabel(hidden), findsOneWidget);
    expect(find.textContaining(balance), findsNothing);
    expect(find.bySemanticsLabel(RegExp(RegExp.escape(balance))), findsNothing);
    handle.dispose();
  });

  testWidgets('the intro continues as an event', (tester) async {
    final events = <LimitFlowEvent>[];
    final labels = await _pump(tester, _intro, events);
    expect(find.byType(LimitIntroView), findsOneWidget);
    await tester.tap(_button(labels.continueButton));
    expect(events.single, isA<LimitContinuePressed>());
  });

  testWidgets('the destination lists the default wallet and waits for a '
      'pick', (tester) async {
    final events = <LimitFlowEvent>[];
    final labels = await _pump(tester, _destination, events);
    // The default wallet's row names its address.
    final address = find.textContaining(limitBitcoinAddress);
    expect(address, findsOneWidget);
    expect(_buttonWidget(tester, labels.continueButton).disabled, isTrue);
    await tester.tap(address);
    expect(
      events.single,
      isA<LimitDestinationChanged>().having(
        (e) => e.event,
        'event',
        isA<PickChose<DestinationOption, Destination>>(),
      ),
    );
  });

  testWidgets('the review offers Confirm only on a live check', (tester) async {
    final events = <LimitFlowEvent>[];
    var labels = await _pump(tester, _review, events);
    expect(_buttonWidget(tester, labels.limitOrdersConfirm).disabled, isTrue);
    labels = await _pump(tester, _live, events);
    expect(find.textContaining(limitBitcoinAddress), findsOneWidget);
    // Prototype `ex-limit-review`: your price, until when, and the terms
    // under the action.
    expect(find.text(labels.limitOrdersYourPrice), findsOneWidget);
    expect(find.text(labels.limitOrdersOpenUntilValue), findsOneWidget);
    expect(find.text(labels.limitOrdersYourPriceCaption), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        labels.limitOrdersAcceptTerms(labels.exchangeTermsLink),
      ),
      findsOneWidget,
    );
    await tester.tap(_button(labels.limitOrdersConfirm));
    expect(events.single, isA<LimitConfirmPressed>());
  });

  testWidgets('the review shows the address shortened and alone, and opens '
      'it in full', (tester) async {
    const address = 'bc1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p';
    const option = DestinationOptionDefaultWallet(BtcNetwork.bitcoin, address);
    final live = _apply(limitFlowStart(limitSession).state, [
      LimitContextLoaded(
        1,
        ReadGot(
          LimitOrderContext(
            userSummary(),
            limitDefaultWallets(address: address),
            const [],
          ),
        ),
      ),
      const LimitContinuePressed(),
      LimitTargetRateArrived(ExchangeCatalog.cad, 1, ReadGot(limitOrderRate())),
      const LimitContinuePressed(),
      const LimitDestinationChanged(PickChose(option)),
      const LimitContinuePressed(),
      const LimitAmountChanged(AmountTyped('200')),
      const LimitContinuePressed(),
      LimitReviewRateArrived(1, ReadGot(limitOrderRate())),
    ]);
    expect(live, isA<LimitReview>());
    final labels = await _pump(tester, live, []);
    // No network name before it ("Bitcoin · …"): the address alone.
    expect(find.byType(BullCopyValue), findsOneWidget);
    expect(find.text(address), findsNothing);
    await tester.tap(find.byType(BullCopyValue));
    await tester.pumpAndSettle();
    expect(find.text(address), findsOneWidget);
    expect(find.text(labels.copyDialogButton), findsOneWidget);
  });

  testWidgets('a target above the index price says so', (tester) async {
    final above = _apply(_review, [
      LimitReviewRateArrived(1, ReadGot(limitOrderRate(indexPrice: 90000))),
    ]);
    final labels = await _pump(tester, above, []);
    expect(find.text(labels.limitOrderInvalidTargetError), findsOneWidget);
    expect(_buttonWidget(tester, labels.limitOrdersConfirm).disabled, isTrue);
  });

  testWidgets('a create being checked offers no write and no Back', (
    tester,
  ) async {
    final verifying = _apply(_live, const [
      LimitConfirmPressed(),
      LimitConfirmChanged(
        ConfirmAnswered(1, GateAdmitted(WriteOutcomeUnknown('lost'))),
      ),
    ]);
    final labels = await _pump(tester, verifying, []);
    final status = find.text(labels.exchangeStepVerifying);
    expect(status, findsOneWidget);
    expect(
      tester.widget<Text>(status).style?.color,
      tester.element(status).bull.textMuted,
    );
    expect(
      find.ancestor(
        of: status,
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      ),
      findsOneWidget,
    );
    expect(_buttonWidget(tester, labels.limitOrdersConfirm).disabled, isTrue);
  });

  testWidgets('a refused create names the reason', (tester) async {
    final refused = _apply(_live, const [
      LimitConfirmPressed(),
      LimitConfirmChanged(
        ConfirmAnswered(
          1,
          GateAdmitted(
            WriteRefused(ExchangeRefusal(apiCode: 'ERR_ORDTRG_LOMAX429')),
          ),
        ),
      ),
    ]);
    final labels = await _pump(tester, refused, []);
    expect(find.text(labels.limitOrdersMaximumActiveError), findsOneWidget);
  });

  testWidgets('the done page opens the order or goes back', (tester) async {
    final events = <LimitFlowEvent>[];
    final done = _apply(_live, [
      const LimitConfirmPressed(),
      LimitConfirmChanged(
        ConfirmAnswered(1, GateAdmitted(WriteDone(limitOrder()))),
      ),
    ]);
    final labels = await _pump(tester, done, events);
    expect(find.text(labels.limitOrdersWaiting), findsOneWidget);
    // Prototype `ex-limit-done`: no top bar, and the state, the title and
    // the description share the left edge.
    expect(find.byType(BullTopBar), findsNothing);
    final title = find.text(labels.limitOrdersCreatedTitle);
    expect(
      tester.getSemantics(title),
      matchesSemantics(label: labels.limitOrdersCreatedTitle, isHeader: true),
    );
    final left = tester.getTopLeft(title).dx;
    expect(tester.getTopLeft(find.byType(ExchangeLimitWaitingStatus)).dx, left);
    expect(
      tester.getTopLeft(find.textContaining('index price reaches')).dx,
      left,
    );
    await tester.tap(find.text(labels.limitOrdersViewOrder.toUpperCase()));
    await tester.tap(_button(labels.limitOrdersBackToExchange));
    expect(events, [isA<LimitViewOrderPressed>(), isA<LimitDonePressed>()]);
  });

  testWidgets('the target page steps the discount by half a percent', (
    tester,
  ) async {
    final events = <LimitFlowEvent>[];
    final target = _apply(_intro, [
      const LimitContinuePressed(),
      LimitTargetRateArrived(ExchangeCatalog.cad, 1, ReadGot(limitOrderRate())),
    ]);
    final labels = await _pump(tester, target, events);
    expect(
      find.text(labels.limitOrdersTargetTitle.toUpperCase()),
      findsOneWidget,
    );
    expect(find.text(labels.limitOrdersDiscount), findsOneWidget);
    await tester.tap(find.byTooltip(labels.limitOrdersDiscountMore));
    final discount = switch (target) {
      LimitTarget(step: TargetReady(:final target)) => target.discount,
      _ => fail('expected a ready target'),
    };
    expect(
      events.whereType<LimitDiscountChanged>().single.discount,
      discount + 0.5,
    );
  });
}
