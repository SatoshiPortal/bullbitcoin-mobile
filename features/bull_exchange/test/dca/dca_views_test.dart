import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/dca/dca_flow_shell.dart';
import 'package:bull_exchange/src/dca/presentation/dca_flow.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountScope,
        BullAmountSnapshot,
        BullPickerSheet,
        BullSegmented,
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
          pages: dcaPagesFor(state, payoutField: _field, onEvent: events.add),
          onDidRemovePage: (_) {},
        ),
      ),
    ),
  );
  await tester.pump();
  return ExchangeLocalizations.of(tester.element(find.byType(Navigator).last));
}

void main() {
  testWidgets(
    'the amount says which balance pays, how often sits under it, and the '
    'currency opens the balances',
    (tester) async {
      final events = <DcaFlowEvent>[];
      final labels = await _pump(tester, dcaSetupState, events);

      expect(
        find.textContaining(
          labels.dcaFromBalance(labels.exchangeBalanceOf('CAD')),
        ),
        findsOneWidget,
      );
      final often = tester.widget<BullSegmented>(find.byType(BullSegmented));
      expect(often.outlined, isTrue);
      expect(buttonLabeled(labels.payNext), findsOneWidget);

      await tester.tap(find.byTooltip(labels.dcaChooseCurrency));
      await tester.pumpAndSettle();
      expect(find.byType(BullPickerSheet<Market>), findsOneWidget);
    },
  );

  group('a default address can be verified in full', () {
    const address = 'bc1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p';
    final payoutState = applyDca(dcaLoadingState, [
      DcaContextLoaded(
        1,
        ReadGot(
          dcaContextWith(
            wallets: const DefaultWallets(
              bitcoin: DefaultWallet(
                walletType: BtcNetwork.bitcoin,
                address: address,
                isDefault: true,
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

    testWidgets('on the review, from its row', (tester) async {
      final review = applyDca(payoutState, const [
        DcaPayoutChosen(
          DcaPayout(BtcNetwork.bitcoin, address, isDefault: true),
        ),
      ]).state;
      await _pump(tester, review, []);
      expect(find.text(address), findsNothing);
      await tester.tap(find.text('bc1qa7j…usc2v2p'));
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
      find.textContaining(labels.dcaConfirmNetworkBitcoin),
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
