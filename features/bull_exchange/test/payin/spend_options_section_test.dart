import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Tristate;

import 'package:address_view/address_view.dart' show AddressViewer;
import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/src/payin/spend_options_runner.dart';
import 'package:bull_exchange/src/payin/spend_options_section.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullFadingLinearProgress, BullFeeSheet, BullSwitchField, BullThemeX;
import 'package:bull_ui/testing.dart';
import 'package:fees/fees.dart';
import 'package:fees_feature/fee_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sync/sync.dart' show BitcoinCoin, Keychain;

import '../support/button_finder.dart';

const _fees = FeeOptions(
  fastest: RelativeFee(2500),
  economic: RelativeFee(1250),
  slow: RelativeFee(500),
  minRelay: RelativeFee(25),
);
const _ready = SpendOptionsReady(
  walletId: 'w1',
  fees: _fees,
  target: SpendPreviewTarget('bc1q', 20000),
  previews: BitcoinFeePreviewCache(
    fastest: BitcoinFeePreviewSlot(feeSat: 352, txSize: 141),
  ),
);
const SpendOptionsLabels _labels = (
  feePriority: 'Fee Priority',
  fastest: 'Fastest',
  networkFees: 'Network fees',
  advancedSettings: 'Advanced Settings',
  replaceByFee: 'Replace-by-fee activated',
  selectCoins: 'Select coins manually',
  feesUnavailable: 'Fees unavailable',
);

Future<ExchangeLocalizations> _pump(
  WidgetTester tester,
  SpendOptionsState spend,
  List<SpendOptionsEvent> events, {
  bool payjoin = false,
  Stream<SpendOptionsState>? changes,
  void Function(SpendOptionsEvent)? onEvent,
  (String, String)? reviewRate,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
      supportedLocales: ExchangeLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          child: Builder(
            builder: (context) {
              final section = SpendOptionsSection(
                spend: spend,
                changes: changes ?? const Stream.empty(),
                current: () => spend,
                labels: _labels,
                payjoinOffered: payjoin,
                amountSat: 20000,
                exchangeRate: 50000,
                fiatCurrency: 'CAD',
                onEvent: onEvent ?? events.add,
                reviewRate: reviewRate,
              );
              // As a review lays them out: the rows, payjoin under the total, the links.
              return Column(
                children: [
                  if (section.hasRows) section,
                  ?section.payjoin,
                  ?section.links,
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return ExchangeLocalizations.of(tester.element(find.byType(Scaffold)));
}

void main() {
  testWidgets('the fee priority and the network fee of the payin', (
    tester,
  ) async {
    await _pump(tester, _ready, []);
    // One link under the rows: its sheet holds the fee, RBF and the coins,
    // and it names the fee priority picked.
    expect(find.text('Fee Priority'), findsNothing);
    expect(find.text('ADVANCED SETTINGS'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Advanced Settings, Fee Priority: Fastest')),
      findsOneWidget,
    );
    expect(find.text('Fees'), findsOneWidget);
    expect(find.textContaining('352'), findsOneWidget);
  });

  testWidgets('Payjoin marks the preview fee as estimated only when enabled', (
    tester,
  ) async {
    await _pump(tester, _ready.copyWith(payjoin: true), [], payjoin: true);
    expect(find.bySemanticsLabel(RegExp('Fees: ≈ −352')), findsOneWidget);
    await _pump(tester, _ready.copyWith(payjoin: false), [], payjoin: true);
    expect(find.bySemanticsLabel(RegExp('Fees: −352')), findsOneWidget);
  });

  testWidgets("Advanced settings opens Send's sheet; a preset applies", (
    tester,
  ) async {
    final events = <SpendOptionsEvent>[];
    await _pump(tester, _ready, events);
    await tester.tap(find.text('ADVANCED SETTINGS'));
    await tester.pumpAndSettle();
    expect(find.byType(FeeSettingsSheet), findsOneWidget);
    expect(events, contains(isA<SpendPresetPreviewsRequested>()));
    // The picked fee's time and sats under the choices.
    expect(find.textContaining('352'), findsWidgets);
    await tester.tap(find.text('ECONOMY'));
    await tester.pump();
    expect(
      events.last,
      isA<SpendFeePicked>().having(
        (e) => e.selection,
        'selection',
        FeeSelection.economic,
      ),
    );
  });

  testWidgets("Custom opens Send's fee editor; Use this fee applies it", (
    tester,
  ) async {
    final events = <SpendOptionsEvent>[];
    await _pump(tester, _ready, events);
    await tester.tap(find.text('ADVANCED SETTINGS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CUSTOM'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomFeeEditor), findsOneWidget);

    await tester.enterText(find.byType(TextField), '5');
    await tester.pump();
    expect(
      events.last,
      isA<SpendCustomFeeArmed>().having(
        (e) => e.fee,
        'fee',
        const NetworkFee.relativeSatPerKwu(1250),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(events.last, isA<SpendCustomPreviewRequested>());

    await tester.tap(find.bySemanticsLabel('Use this fee'));
    await tester.pumpAndSettle();
    expect(events.last, isA<SpendCustomFeeFinalized>());
    expect(find.byType(CustomFeeEditor), findsNothing);
    expect(find.byType(FeeSettingsSheet), findsOneWidget);
  });

  testWidgets('leaving the fee editor rolls the typed fee back', (
    tester,
  ) async {
    final events = <SpendOptionsEvent>[];
    await _pump(tester, _ready, events);
    await tester.tap(find.text('ADVANCED SETTINGS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CUSTOM'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '5');
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(events.last, isA<SpendCustomFeeDisarmed>());
    expect(events.whereType<SpendCustomFeeFinalized>(), isEmpty);
  });

  testWidgets(
    'the fee breakdown includes the quote rate without changing spend options',
    (tester) async {
      final events = <SpendOptionsEvent>[];
      const rate = ('Exchange rate', r'$50,000.00 CAD');
      await _pump(tester, _ready, events, reviewRate: rate);
      expect(find.text(rate.$1), findsNothing);
      await tester.tap(find.bySemanticsLabel(RegExp('Fees: −352')));
      await tester.pumpAndSettle();
      final fees = tester.widget<BullFeeSheet>(find.byType(BullFeeSheet));
      expect(fees.total.value, contains('−352'));
      expect(fees.total.label, 'Network fees');
      expect(fees.afterTotal.single.label, rate.$1);
      expect(fees.afterTotal.single.value, rate.$2);
      expect(events, isEmpty);
    },
  );

  testWidgets('opening the fee sheet after a coin refusal never builds', (
    tester,
  ) async {
    var state = transitionSpendOptions(
      _ready,
      const SpendCoinsRequested(),
    ).state;
    state = transitionSpendOptions(state, const SpendCoinsRead(null)).state;
    final builds = <SpendPreviewShape>[];
    late final SpendOptionsRunner runner;
    void dispatch(SpendOptionsEvent event) {
      final next = transitionSpendOptions(state, event);
      state = next.state;
      runner.run(next.effects);
    }

    runner = SpendOptionsRunner((
      fees: () async => _fees,
      coins: (_) async => null,
      presets: (shape, _) async {
        builds.add(shape);
        return {};
      },
      custom: (shape, _) async {
        builds.add(shape);
        return const BitcoinFeePreviewSlot();
      },
    ), dispatch);
    addTearDown(runner.close);

    await _pump(tester, state, [], onEvent: dispatch);
    await tester.tap(find.text('ADVANCED SETTINGS'));
    await tester.pumpAndSettle();
    expect(builds, isEmpty);
    expect(spendOptionsChosen(state), isA<SpendNotChosen>());
  });

  testWidgets('a failed fee estimate says so and offers Retry, no fee', (
    tester,
  ) async {
    final events = <SpendOptionsEvent>[];
    final labels = await _pump(
      tester,
      const SpendFeesUnavailable('w1', 1),
      events,
    );
    expect(find.text('Fees unavailable'), findsOneWidget);
    expect(find.text('Fees'), findsNothing);
    await tester.tap(buttonLabeled(labels.retry));
    expect(events.single, isA<SpendRetryPressed>());
  });

  testWidgets('the payjoin switch shows only when the order offers it', (
    tester,
  ) async {
    final events = <SpendOptionsEvent>[];
    final labels = await _pump(tester, _ready, events, payjoin: true);
    expect(find.text(labels.payjoinUseToggle), findsOneWidget);
    expect(find.byType(BullSwitchField), findsOneWidget);
    expect(tester.getSize(find.byType(BullSwitchField)).height, 64);
    await tester.tap(find.byType(Switch));
    expect(
      events.single,
      isA<SpendPayjoinChanged>().having((e) => e.enabled, 'enabled', false),
    );
    await _pump(tester, _ready, []);
    expect(find.text(labels.payjoinUseToggle), findsNothing);
  });

  testWidgets('the payjoin switch names itself and carries its state', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final labels = await _pump(tester, _ready, [], payjoin: true);

    final node = tester.getSemantics(find.byType(Switch));
    expect(node.label, labels.payjoinUseToggle);
    expect(node.flagsCollection.isToggled, Tristate.isTrue);

    handle.dispose();
  });

  testWidgets('the fee sheet: RBF and the coin selection', (tester) async {
    final events = <SpendOptionsEvent>[];
    final changes = StreamController<SpendOptionsState>.broadcast();
    await _pump(tester, _ready, events, changes: changes.stream);
    await tester.tap(find.text('ADVANCED SETTINGS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replace-by-fee activated'));
    expect(
      events.last,
      isA<SpendRbfChanged>().having((e) => e.enabled, 'enabled', false),
    );
    await tester.tap(find.text('Select coins manually'));
    await tester.pump();
    expect(events.last, isA<SpendCoinsRequested>());
    expect(find.byType(BullFadingLinearProgress), findsOneWidget);
    changes.add(_ready.copyWith(coins: const SpendCoinsUnavailable()));
    await tester.pump();
    final labels = ExchangeLocalizations.of(
      tester.element(find.byType(Scaffold).first),
    );
    expect(find.text(labels.exchangePayinCoinsUnavailable), findsOneWidget);
    await changes.close();
  });

  testWidgets('the picked coins sheet shows each coin with its address', (
    tester,
  ) async {
    final changes = StreamController<SpendOptionsState>.broadcast();
    await _pump(tester, _ready, [], changes: changes.stream);
    await tester.tap(find.text('ADVANCED SETTINGS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select coins manually'));
    await tester.pump();
    changes.add(
      _ready.copyWith(
        coins: SpendCoinsLoaded([
          BitcoinCoin(
            outpoint: (txId: 'c1', vout: 0),
            amountSat: BigInt.from(50000),
            scriptPubkey: Uint8List(0),
            address: 'tb1qcoin',
            keychain: Keychain.external,
            confirmations: 3,
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final viewerFinder = find.byType(AddressViewer);
    final viewer = tester.widget<AddressViewer>(viewerFinder);
    expect(viewer.data, 'tb1qcoin');
    expect(viewer.style, isNotNull);
    final address = find.descendant(
      of: viewerFinder,
      matching: find.byType(Text),
    );
    expect(
      tester.widget<Text>(address).style?.color,
      tester.element(address).bull.primaryText,
    );
    final size = tester.getSize(viewerFinder);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    await changes.close();
  });

  testWidgets('external and fixed payins have nothing to choose', (
    tester,
  ) async {
    await _pump(tester, const SpendOptionsNone(), []);
    expect(find.text('Fee Priority'), findsNothing);
    // And nothing for a review to lay out: no empty row, link or switch.
    expect(find.byType(SpendOptionsSection), findsNothing);
    expect(find.text('ADVANCED SETTINGS'), findsNothing);
    expect(find.byType(Switch), findsNothing);
  });
}
