import 'dart:ui' show Tristate;

import 'package:address_view/payment_destination.dart'
    show PaymentDestinationField;
import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart';
import 'package:bull_exchange/src/buy/views/buy_entry_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountScope,
        BullAmountSnapshot,
        BullButton,
        bullUiLocalizationsDelegates,
        BullSwitch,
        BullSwitchField;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart'
    show BitcoinUnit, Err, FormatAmount, Ok;

import '../buy_fixtures.dart';
import '../../payout_field_localizations.dart';

/// The fixture's default payout wallet is Liquid, which offers no payjoin; the
/// payjoin row shows once the bitcoin wallet is the destination.
final _payjoinEntry =
    applyBuy(buyLoadingState, [
          BuyContextLoaded(1, ReadGot(buyContext)),
          const BuyAmountChanged(
            AmountRateArrived(ExchangeCatalog.cad, ReadGot(50000.0)),
          ),
          BuyDestinationChanged(PickChose(buyBitcoinWallet.option)),
          BuyDestinationChanged(
            PickResolved(
              buyBitcoinWallet.option,
              const Ok(buyBitcoinDestination),
            ),
          ),
        ]).state
        as BuyEntry;

/// The field parses its text for real, and without the native libraries only a
/// Bitcoin address parses.
const _bitcoinAddress = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';

Future<List<BuyFlowEvent>> _pumpEntry(
  WidgetTester tester,
  BuyEntry entry,
) async {
  final events = <BuyFlowEvent>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: payoutFieldLocalizationsDelegates,
      supportedLocales: ExchangeLocalizations.supportedLocales,
      home: BuyEntryView(
        entry: entry,
        unit: BitcoinUnit.sats,
        onEvent: events.add,
      ),
    ),
  );
  await tester.pump();
  return events;
}

Future<void> _pump(WidgetTester tester, {double textScale = 1}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: [
        ...ExchangeLocalizations.localizationsDelegates,
        ...bullUiLocalizationsDelegates,
      ],
      supportedLocales: ExchangeLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child ?? const SizedBox.shrink(),
      ),
      home: BuyEntryView(
        entry: _payjoinEntry,
        unit: BitcoinUnit.sats,
        onEvent: (_) {},
      ),
    ),
  );
  await tester.pump();
}

void main() {
  for (final scale in [1.0, 1.3]) {
    testWidgets('the buy content clears the pinned review at $scale', (
      tester,
    ) async {
      await _pump(tester, textScale: scale);
      final labels = ExchangeLocalizations.of(
        tester.element(find.byType(BuyEntryView)),
      );
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -500),
      );
      await tester.pumpAndSettle();
      final content = tester.getRect(find.byType(BullSwitchField));
      final review = tester.getRect(
        find.widgetWithText(
          BullButton,
          labels.exchangeReviewButton.toUpperCase(),
        ),
      );
      expect(content.bottom, lessThanOrEqualTo(review.top));
      expect(review.bottom, lessThanOrEqualTo(844));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an external wallet names the networks it can be on', (
    tester,
  ) async {
    await _pumpEntry(
      tester,
      applyBuy(buyEntryState, const [BuyDestinationPicked(null)]).state
          as BuyEntry,
    );
    expect(find.text('External wallet'), findsOneWidget);
    expect(find.text('BITCOIN, LIGHTNING OR LIQUID'), findsOneWidget);
    expect(find.text('This is my own wallet'), findsNothing);
  });

  for (final (failure, message) in const [
    (
      BuyAddressInvalid(),
      'Enter a Bitcoin, Lightning or Liquid address, or a Lightning invoice.',
    ),
    (
      BuyLnurlUnsupported(),
      "LNURL codes aren't supported here. Use a Lightning address, like "
          'name@domain.com.',
    ),
    (BuyInvoiceExpired(), 'This invoice has expired.'),
    (
      BuyInvoiceFraction(),
      'This invoice asks for a fraction of a satoshi, which can’t be paid. Ask '
          'for one in whole satoshis.',
    ),
  ]) {
    testWidgets('${failure.runtimeType} says why under the field', (
      tester,
    ) async {
      await _pumpEntry(
        tester,
        applyBuy(buyEntryState, [
              const BuyDestinationPicked(null),
              const BuyAddressTyped('typed'),
              BuyDestinationChanged(PickValidated('typed', Err(failure))),
            ]).state
            as BuyEntry,
      );
      expect(find.text(message), findsOneWidget);
    });
  }

  testWidgets('an address still being checked as the page opens stays shown', (
    tester,
  ) async {
    final checking = applyBuy(buyEntryState, const [
      BuyDestinationPicked(null),
      BuyAddressTyped(_bitcoinAddress),
    ]).state;
    await _pumpEntry(tester, checking as BuyEntry);

    expect(
      tester
          .widget<PaymentDestinationField>(find.byType(PaymentDestinationField))
          .value,
      _bitcoinAddress,
    );
  });

  testWidgets("someone else's address asks for their full name", (
    tester,
  ) async {
    final entry = buyExternalEntry(
      const DestinationAddress(BtcNetwork.bitcoin, _bitcoinAddress),
    );
    final events = await _pumpEntry(tester, entry);
    expect(find.text("RECIPIENT'S FULL NAME"), findsNothing);
    await tester.tap(find.bySemanticsLabel('This is my own wallet').last);
    expect(
      (events.single as BuyOwnerChanged).owner,
      const BuyPayoutOwner(isUser: false),
    );
    await _pumpEntry(tester, applyBuy(entry, events).state as BuyEntry);
    expect(find.text("RECIPIENT'S FULL NAME"), findsOneWidget);
  });

  testWidgets('an invoice sets the amount: no typing, flip or Max', (
    tester,
  ) async {
    await _pumpEntry(
      tester,
      buyExternalEntry(
        const DestinationInvoice(_bitcoinAddress, amountSat: 20000),
      ),
    );
    final amount = tester.widget<EditableText>(find.byType(EditableText).first);
    expect(amount.controller.text, '20000');
    expect(amount.readOnly, isTrue);
    expect(find.text('Amount set by the invoice'), findsOneWidget);
    expect(find.text('MAX'), findsNothing);
    expect(find.text('This is my own wallet'), findsNothing);
  });

  testWidgets('the payjoin switch names itself and carries its state', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);

    final labels = ExchangeLocalizations.of(
      tester.element(find.byType(BuyEntryView)),
    );
    expect(find.byType(BullSwitchField), findsOneWidget);
    expect(tester.getSize(find.byType(BullSwitchField)).height, 64);
    final node = tester.getSemantics(find.byType(BullSwitch));
    expect(node.label, labels.payjoinUseToggle);
    expect(node.flagsCollection.isToggled, Tristate.isTrue);

    handle.dispose();
  });

  testWidgets('the flip button switches the amount unit', (tester) async {
    final handle = tester.ensureSemantics();
    final events = <BuyFlowEvent>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: [
          ...ExchangeLocalizations.localizationsDelegates,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: BuyEntryView(
          entry: _payjoinEntry,
          unit: BitcoinUnit.sats,
          onEvent: events.add,
        ),
      ),
    );
    await tester.pump();
    final labels = ExchangeLocalizations.of(
      tester.element(find.byType(BuyEntryView)),
    );
    // The flip button is named after the unit it switches to.
    final name = labels.exchangeAmountSwitchUnit('sats');
    await tester.tap(find.bySemanticsLabel(name));
    expect((events.single as BuyAmountChanged).event, isA<AmountUnitToggled>());
    expect(
      tester.getSemantics(find.bySemanticsLabel(name)),
      isSemantics(label: name, isButton: true, hasTapAction: true),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('an amount over the balance says so in red under it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final over =
        applyBuy(_payjoinEntry, [
              const BuyAmountChanged(AmountTyped('150')),
            ]).state
            as BuyEntry;
    Future<void> pump({required bool hideAmounts}) => tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: [
          ...ExchangeLocalizations.localizationsDelegates,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: BullAmountScope(
          snapshot: BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: hideAmounts,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: BuyEntryView(
            entry: over,
            unit: BitcoinUnit.sats,
            onEvent: (_) {},
          ),
        ),
      ),
    );
    await pump(hideAmounts: false);
    await tester.pump();
    final labels = ExchangeLocalizations.of(
      tester.element(find.byType(BuyEntryView)),
    );
    final balance = FormatAmount.fiat(100, 'CAD', simpleFormat: true);
    final visible = labels.exchangeAmountOverBalance(balance);
    final message = find.text(visible);
    expect(find.bySemanticsLabel(visible), findsOneWidget);
    expect(message, findsOneWidget);
    expect(find.textContaining('100'), findsWidgets);
    // Max stays, the message goes under it (prototype `ex-withdraw`).
    expect(find.text(labels.buyMax.toUpperCase()), findsOneWidget);
    expect(
      tester.getTopLeft(message).dy,
      greaterThan(tester.getTopLeft(find.text(labels.buyMax.toUpperCase())).dy),
    );

    await pump(hideAmounts: true);
    final hidden = labels.exchangeAmountOverBalance('**');
    expect(find.text(hidden), findsOneWidget);
    expect(find.bySemanticsLabel(hidden), findsOneWidget);
    expect(find.textContaining(balance), findsNothing);
    expect(find.bySemanticsLabel(RegExp(RegExp.escape(balance))), findsNothing);
    handle.dispose();
  });
}
