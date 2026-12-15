import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart';
import 'package:bull_exchange/src/buy/buy_flow_shell.dart';
import 'package:bull_exchange/src/widgets/flow_busy.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullActionStack, BullAmountHero, BullAmountSign, BullCopyValue;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart'
    show
        MaterialApp,
        MaterialPage,
        Navigator,
        SizedBox,
        ThemeData,
        ValueChanged,
        ValueKey,
        Widget;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import 'buy_fixtures.dart';

Widget _field({
  required BtcNetwork type,
  required String value,
  required String label,
  required String hint,
  required bool enabled,
  required ValueChanged<String> onChanged,
  required ValueChanged<String?> onValidated,
}) => const SizedBox.shrink();

final BuyFlowUi _ui = (
  payoutField: _field,
  bitcoinAsset: '',
  openOrder: (_, _) {},
);

List<String> _keys(BuyFlowState state) => [
  for (final page in buyPagesFor(
    state,
    ui: _ui,
    unit: BitcoinUnit.sats,
    onEvent: (_) {},
    now: () => buyBeforeDeadline,
  ))
    (page.key! as ValueKey<String>).value,
];

void main() {
  testWidgets('buy review credits the payout and confirms the live quote', (
    tester,
  ) async {
    final events = <BuyFlowEvent>[];
    final pages = buyPagesFor(
      buyReviewState,
      ui: _ui,
      unit: BitcoinUnit.sats,
      onEvent: events.add,
      now: () => buyBeforeDeadline,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: Navigator(pages: [pages.last], onDidRemovePage: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    final hero = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
    expect(
      (hero.amount, hero.unit, hero.sign),
      ('20,000', 'SATS', BullAmountSign.credit),
    );
    expect(tester.widget<BullCopyValue>(find.byType(BullCopyValue)).value, '1');
    final actions = tester.widget<BullActionStack>(
      find.byType(BullActionStack),
    );
    expect(actions.secondary, isEmpty);
    await tester.tap(find.bySemanticsLabel(actions.primary.label));
    expect(
      events.single,
      isA<BuyConfirmPressed>().having(
        (event) => event.at,
        'time',
        buyBeforeDeadline,
      ),
    );
  });

  test('each state is its own page stack, with the entry under an order', () {
    expect(_keys(buyLoadingState), ['buy-entry']);
    expect(_keys(buyEntryState), ['buy-entry']);
    // Creating the order keeps the entry on screen: no waiting page.
    expect(_keys(buyOrderingState), ['buy-entry']);
    expect(_keys(buyReviewState), ['buy-entry', 'buy-order']);
    expect(_keys(buyConfirmingState), ['buy-entry', 'buy-confirm']);
    expect(_keys(buyDoneState), ['buy-end']);
    expect(_keys(const BuySessionEnded()), ['buy-end']);
  });

  test('creating the order holds the entry busy', () {
    bool? busyEntry(BuyFlowState state) => switch (buyPagesFor(
      state,
      ui: _ui,
      unit: BitcoinUnit.sats,
      onEvent: (_) {},
      now: () => buyBeforeDeadline,
    ).first) {
      MaterialPage<void>(child: FlowBusy(:final busy)) => busy,
      _ => null,
    };
    expect(busyEntry(buyEntryState), isFalse);
    expect(busyEntry(buyOrderingState), isTrue);
  });

  test('a detour is a page over the entry, which keeps the draft', () {
    final detour = applyBuy(buyEntryState, const [
      BuyAmountChanged(AmountTyped('500')),
      BuyContinuePressed(),
    ]).state;
    expect((detour as BuyEntry).amount, isA<AmountFundingDetour>());
    expect(_keys(detour), ['buy-entry', 'buy-detour']);
  });

  test('a confirmed order has no entry under it: Back cannot reorder', () {
    final done = applyBuy(buyConfirmingState, [
      BuyConfirmChanged(
        ConfirmAnswered(1, buyDone(buyOrder(status: OrderStatus.inProgress))),
      ),
    ]).state;
    expect(_keys(done), isNot(contains('buy-entry')));
  });
}
