import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/autobuy/presentation/autobuy_flow.dart';
import 'package:bull_exchange/src/autobuy/autobuy_flow_shell.dart';
import 'package:bull_ui/bull_ui.dart' show BullCopyValue;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/button_finder.dart';

import 'package:material_ui/material_ui.dart';

import 'autobuy_fixtures.dart';

AutoBuyFlowState _apply(AutoBuyFlowState state, List<AutoBuyFlowEvent> events) {
  var next = state;
  for (final event in events) {
    next = transitionAutoBuyFlow(next, event).state;
  }
  return next;
}

AutoBuyFlowState _review({
  bool active = false,
  DefaultWallets wallets = autoBuyWallets,
}) => _apply(autoBuyFlowStart(autoBuySession).state, [
  AutoBuyContextLoaded(1, ReadGot(autoBuyContext(active: active))),
  const AutoBuyGetStartedPressed(),
  AutoBuyWalletsContinued(wallets),
]);

Widget _field({
  required BtcNetwork type,
  required String value,
  required String label,
  required String hint,
  required bool enabled,
  required ValueChanged<String> onChanged,
  required ValueChanged<bool> onValidationChanged,
}) => const SizedBox.shrink();

Future<ExchangeLocalizations> _pump(
  WidgetTester tester,
  AutoBuyFlowState state,
  List<AutoBuyFlowEvent> events,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
      supportedLocales: ExchangeLocalizations.supportedLocales,
      home: autoBuyPageFor(
        state,
        host: (
          exchange: exchangeForTesting(),
          payoutFields: (validate: (_, _) async => null, buildField: _field),
          terms: Uri.parse('https://example.com/terms'),
        ),
        onEvent: events.add,
        onOpenKyc: () {},
      ),
    ),
  );
  await tester.pump();
  return ExchangeLocalizations.of(tester.element(find.byType(Scaffold).last));
}

void main() {
  testWidgets('the review lists the wallets and activates as an event', (
    tester,
  ) async {
    final events = <AutoBuyFlowEvent>[];
    final labels = await _pump(tester, _review(), events);
    expect(find.text(labels.autoBuyReadyTitle), findsOneWidget);
    expect(find.text(labels.autoBuyEveryDeposit), findsOneWidget);
    expect(find.text(labels.exchangeSendTo), findsOneWidget);
    expect(
      find.text(labels.autoBuyRailDefault(labels.dcaConfirmNetworkBitcoin)),
      findsOneWidget,
    );
    expect(find.text('bc1qauto'), findsOneWidget);
    await tester.tap(find.text(labels.dcaManageDefaultWallets.toUpperCase()));
    expect(events.single, isA<AutoBuyBackPressed>());
    events.clear();
    await tester.tap(buttonLabeled(labels.autoBuyTurnOn));
    expect(events.single, isA<AutoBuyActivatePressed>());
  });

  testWidgets('the review opens the address in full to verify it', (
    tester,
  ) async {
    const address = 'bc1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p';
    await _pump(
      tester,
      _review(
        wallets: const DefaultWallets(
          bitcoin: DefaultWallet(
            walletType: BtcNetwork.bitcoin,
            address: address,
            isDefault: true,
          ),
        ),
      ),
      [],
    );
    expect(find.text(address), findsNothing);
    await tester.tap(find.byType(BullCopyValue));
    await tester.pumpAndSettle();
    expect(find.text(address), findsOneWidget);
  });

  testWidgets('an active account sees it is active and Done (AB-2)', (
    tester,
  ) async {
    final events = <AutoBuyFlowEvent>[];
    final labels = await _pump(tester, _review(active: true), events);
    expect(find.text(labels.autoBuyAlreadyActive), findsOneWidget);
    expect(buttonLabeled(labels.autoBuyTurnOn), findsNothing);
    await tester.tap(buttonLabeled(labels.doneButton));
    expect(events.single, isA<AutoBuyDonePressed>());
  });

  testWidgets('an activation being checked offers no write', (tester) async {
    final verifying = _apply(_review(), const [
      AutoBuyActivatePressed(),
      AutoBuyConfirmChanged(
        ConfirmAnswered(1, GateAdmitted(WriteOutcomeUnknown('lost'))),
      ),
    ]);
    final events = <AutoBuyFlowEvent>[];
    final labels = await _pump(tester, verifying, events);
    expect(find.text(labels.exchangeStepVerifying), findsOneWidget);
    await tester.tap(buttonLabeled(labels.autoBuyTurnOn), warnIfMissed: false);
    expect(events, isEmpty);
  });

  testWidgets('a restricted intro offers no Get started', (tester) async {
    final restricted = _apply(autoBuyFlowStart(autoBuySession).state, [
      AutoBuyContextLoaded(
        1,
        ReadGot(
          autoBuyContext(
            groups: const ['KYC_IDENTITY_VERIFIED', 'RESTRICTED_FULL'],
          ),
        ),
      ),
    ]);
    final labels = await _pump(tester, restricted, []);
    expect(find.text(labels.fundExchangeRestrictedTitle), findsOneWidget);
    expect(buttonLabeled(labels.autoBuyGetStarted), findsNothing);
  });

  testWidgets('the intro shows the three steps and the terms line', (
    tester,
  ) async {
    final intro = _apply(autoBuyFlowStart(autoBuySession).state, [
      AutoBuyContextLoaded(
        1,
        ReadGot(autoBuyContext(groups: const ['KYC_IDENTITY_VERIFIED'])),
      ),
    ]);
    final labels = await _pump(tester, intro, []);
    for (final text in [
      labels.autoBuyDescription,
      labels.autoBuyStepDeposit,
      labels.autoBuyStepBuyCaption,
      labels.autoBuyStepSend,
      labels.autoBuyRiskDisclaimer,
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    expect(
      find.bySemanticsLabel(
        labels.autoBuyAcceptTerms(labels.exchangeTermsLink),
      ),
      findsOneWidget,
    );
    expect(buttonLabeled(labels.autoBuyGetStarted), findsOneWidget);
  });
}
