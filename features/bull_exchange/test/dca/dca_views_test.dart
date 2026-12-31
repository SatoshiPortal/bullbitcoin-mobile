import 'dart:ui' show Tristate;

import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/dca/dca_flow_shell.dart';
import 'package:bull_exchange/src/dca/presentation/dca_flow.dart';
import 'package:bull_exchange/src/exchange_payout_field.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountScope,
        BullAmountSnapshot,
        BullCopyValue,
        BullSegmented,
        BullSwitch,
        BullSwitchField,
        bullUiLocalizationsDelegate;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

import '../support/button_finder.dart';
import 'dca_fixtures.dart';

Widget _field({
  required BtcNetwork type,
  required String value,
  required String label,
  required String hint,
  required bool enabled,
  required ValueChanged<String> onChanged,
  required ValueChanged<String?> onValidated,
}) => const SizedBox.shrink();

Future<ExchangeLocalizations> _pump(
  WidgetTester tester,
  DcaFlowState state,
  List<DcaFlowEvent> events, {
  bool hideAmounts = false,
  ExchangePayoutField payoutField = _field,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: const [
        ...ExchangeLocalizations.localizationsDelegates,
        bullUiLocalizationsDelegate,
      ],
      supportedLocales: ExchangeLocalizations.supportedLocales,
      home: BullAmountScope(
        snapshot: BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: hideAmounts,
          isReady: true,
        ),
        writeUnit: (_) async => true,
        child: Navigator(
          pages: dcaPagesFor(
            state,
            payoutField: payoutField,
            onEvent: events.add,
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
  testWidgets('the amount names its balance and segment of frequency', (
    tester,
  ) async {
    final events = <DcaFlowEvent>[];
    final labels = await _pump(tester, dcaSetupState, events);

    expect(find.text(labels.exchangePayWith), findsOneWidget);
    expect(
      find.textContaining(labels.exchangeBalanceOf('CAD')),
      findsOneWidget,
    );
    expect(find.byType(BullSegmented), findsOneWidget);
    final often = tester.widget<BullSegmented>(find.byType(BullSegmented));
    expect(often.outlined, isTrue);
    expect(often.initialValue, DcaBuyFrequency.daily.name);
    expect(buttonLabeled(labels.payNext), findsOneWidget);
    expect(find.byTooltip(labels.dcaChooseCurrency), findsNothing);
  });

  testWidgets('the payout offers the app wallets, Lightning and an external '
      'wallet, and Next sends the one picked', (tester) async {
    final events = <DcaFlowEvent>[];
    final labels = await _pump(tester, dcaPayoutState, events);
    for (final option in [
      labels.globalDefaultBitcoinWalletLabel,
      labels.dcaWalletTypeLightning,
      labels.globalDefaultLiquidWalletLabel,
      labels.buyConfirmExternalWallet,
    ]) {
      expect(find.text(option), findsOneWidget);
    }

    final next = buttonLabeled(labels.dcaWalletSelectionContinueButton);
    await tester.tap(next);
    await tester.pump();
    expect(events, isEmpty);
    expect(find.text(labels.dcaPayoutChoiceMissing), findsOneWidget);

    await tester.tap(find.text(labels.globalDefaultLiquidWalletLabel));
    await tester.pump();
    await tester.tap(next);
    expect(
      events.single,
      isA<DcaWalletChosen>().having((e) => e.wallet, 'wallet', dcaLiquidWallet),
    );
  });

  testWidgets('Next waits for a Lightning address', (tester) async {
    final events = <DcaFlowEvent>[];
    final labels = await _pump(tester, dcaPayoutState, events);
    await tester.tap(find.text(labels.dcaWalletTypeLightning));
    await tester.pump();
    await tester.tap(buttonLabeled(labels.dcaWalletSelectionContinueButton));
    expect(events, isEmpty);
  });

  testWidgets('the saved Lightning address is selected by its form switch', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    const address = 'recurring@example.com';
    final saved = applyDca(dcaLoadingState, [
      DcaContextLoaded(
        1,
        ReadGot(
          dcaContextWith(
            summary: buySummaryWith().copyWith(
              autoBuy: const UserAutoBuy(
                isActive: false,
                addresses: UserAutoBuyAddresses(lightning: address),
              ),
            ),
          ),
        ),
      ),
      const DcaAmountChanged(
        AmountRateArrived(ExchangeCatalog.cad, ReadGot(50000.0)),
      ),
      const DcaAmountChanged(AmountTyped('10')),
      const DcaFrequencyPicked(DcaBuyFrequency.weekly),
      const DcaContinuePressed(),
    ]).state;
    final fieldValues = <String>[];
    final labels = await _pump(
      tester,
      saved,
      [],
      payoutField:
          ({
            required type,
            required value,
            required label,
            required hint,
            required enabled,
            required onChanged,
            required onValidated,
          }) {
            fieldValues.add(value);
            return const SizedBox.shrink();
          },
    );
    await tester.tap(find.text(labels.dcaWalletTypeLightning));
    await tester.pump();

    expect(find.byType(BullSwitchField), findsOneWidget);
    expect(tester.getSize(find.byType(BullSwitchField)).height, 64);
    expect(
      tester.getSemantics(find.byType(BullSwitch)).label,
      labels.dcaUseDefaultLightningAddress,
    );
    await tester.tap(find.byType(BullSwitchField));
    await tester.pump();
    expect(fieldValues.last, address);
    expect(
      tester.getSemantics(find.byType(BullSwitch)).flagsCollection.isToggled,
      Tristate.isTrue,
    );
    handle.dispose();
  });

  group('a payout address can be verified in full', () {
    const address = 'bc1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p';
    final payoutState = applyDca(dcaLoadingState, [
      DcaContextLoaded(1, ReadGot(dcaContext)),
      const DcaAmountChanged(
        AmountRateArrived(ExchangeCatalog.cad, ReadGot(50000.0)),
      ),
      const DcaAmountChanged(AmountTyped('10')),
      const DcaFrequencyPicked(DcaBuyFrequency.weekly),
      const DcaContinuePressed(),
    ]).state;

    testWidgets('on the review, from its row', (tester) async {
      final review = applyDca(payoutState, const [
        DcaPayoutChosen(DcaPayout(BtcNetwork.bitcoin, address)),
      ]).state;
      await _pump(tester, review, []);
      expect(find.text(address), findsNothing);
      await tester.tap(find.byType(BullCopyValue));
      await tester.pumpAndSettle();
      expect(find.text(address), findsOneWidget);
    });
  });

  testWidgets('done says what buys how often, and goes back to exchange', (
    tester,
  ) async {
    final events = <DcaFlowEvent>[];
    final labels = await _pump(tester, dcaDoneState, events);

    expect(find.text(labels.dcaSuccessTitle), findsOneWidget);
    expect(
      find.textContaining(labels.globalDefaultBitcoinWalletLabel),
      findsOneWidget,
    );
    await tester.tap(buttonLabeled(labels.dcaBackToHomeButton));
    expect(events.last, isA<DcaDonePressed>());
  });

  testWidgets('over the balance says so in red under it and holds Next', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final events = <DcaFlowEvent>[];
    final over = applyDca(dcaSetupState, const [
      DcaAmountChanged(AmountTyped('500')),
    ]).state;
    final labels = await _pump(tester, over, events);

    final balance = FormatAmount.fiat(100, 'CAD', simpleFormat: true);
    final visible = labels.exchangeAmountOverBalance(balance);
    expect(find.text(visible), findsOneWidget);
    expect(find.bySemanticsLabel(visible), findsOneWidget);

    await _pump(tester, over, events, hideAmounts: true);
    final hidden = labels.exchangeAmountOverBalance('**');
    expect(find.text(hidden), findsOneWidget);
    expect(find.bySemanticsLabel(hidden), findsOneWidget);
    expect(find.textContaining(balance), findsNothing);
    expect(find.bySemanticsLabel(RegExp(RegExp.escape(balance))), findsNothing);
    await tester.tap(buttonLabeled(labels.payNext));
    expect(events, isEmpty);
    handle.dispose();
  });
}
