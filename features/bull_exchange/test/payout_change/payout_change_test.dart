import 'dart:async';

import 'package:address_view/payment_destination.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show BuyInvoiceProblem, BuyPayoutOwner, buyInvoiceProblem;
import 'package:bull_exchange/src/buy/views/voucher_claim_view.dart';
import 'package:bull_exchange/src/payout_change/payout_change_router.dart';
import 'package:bull_exchange/src/payout_change/payout_change_shell.dart';
import 'package:bull_exchange/src/payout_change/presentation/payout_change_bloc.dart';
import 'package:bull_exchange/src/payout_change/presentation/payout_change_flow.dart';
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:exchange_pages/exchange_pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import '../buy/buy_fixtures.dart';
import '../payout_field_localizations.dart';

final _now = DateTime.utc(2026, 12, 1);

BuyOrder _voucher({double btc = 0.00125, bool updatable = true}) =>
    buyOrder(payout: OrderPayoutStatus.awaitingClaim).copyWith(
      payoutAmount: btc,
      payoutMethod: OrderPaymentMethod.lnUrl,
      lnUrl: 'LNURL1VOUCHER',
      liquidAddress: null,
      isPPBitcoinOutUpdatable: updatable,
    );

final class _Calls {
  _Calls(this.order);

  BuyOrder order;
  final sent = <PayoutChangeTarget>[];
  int reads = 0;
  String? address = 'lq1mine';
  GatedWrite<ExchangeWrite<BuyOrder>> answer = GateAdmitted(
    WriteDone(_voucher()),
  );

  PayoutChangeCalls of(ExchangeSession _) => (
    load: () async => ReadGot(
      PayoutChangeContext(order, const [buyBitcoinWallet, buyLiquidWallet]),
    ),
    receiveAddress: (_) async => address,
    change: (effect) async {
      sent.add(effect.target);
      return ConfirmAnswered(effect.attempt, answer);
    },
    readOrder: () async {
      reads++;
      return ReadGot(order);
    },
  );
}

PayoutChangeBloc _bloc(_Calls calls) => PayoutChangeBloc(
  calls: calls.of,
  session: buySession,
  accessChanges: const Stream.empty(),
);

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 1));

void main() {
  const liquid = PayoutChangeDraft(wallet: buyLiquidWallet);
  const invoice = DestinationInvoice('lnbc1');

  test('a wallet gives its own address, once', () async {
    final calls = _Calls(_voucher());
    final bloc = _bloc(calls);
    addTearDown(bloc.close);
    await _settle();
    bloc
      ..add(const PayoutChangeEdited(liquid))
      ..add(PayoutChangeSubmitted(_now))
      ..add(PayoutChangeSubmitted(_now));
    await _settle();
    expect(calls.sent.single.destination.address, 'lq1mine');
    expect(calls.sent.single.destination.rail, BtcNetwork.liquid);
    expect(calls.sent.single.ownerName, isNull);
    expect((bloc.state as PayoutChangeClosed).changed, isTrue);
  });

  test('a wallet without an address sends nothing', () async {
    final calls = _Calls(_voucher())..address = null;
    final bloc = _bloc(calls);
    addTearDown(bloc.close);
    await _settle();
    bloc.add(PayoutChangeSubmitted(_now));
    await _settle();
    expect((bloc.state as PayoutChangeEditing).addressUnavailable, isTrue);
    expect(calls.sent, isEmpty);
  });

  test('a refused change can be edited and sent again', () async {
    final calls = _Calls(_voucher())
      ..answer = const GateAdmitted(
        WriteNotSent(ExchangeNotSentReason.sessionChanged),
      );
    final bloc = _bloc(calls);
    addTearDown(bloc.close);
    await _settle();
    bloc.add(PayoutChangeSubmitted(_now));
    await _settle();
    expect(
      (bloc.state as PayoutChangeSending).confirm,
      isA<ConfirmFailed<PayoutChangeTarget, BuyOrder>>(),
    );
    calls.answer = GateAdmitted(WriteDone(_voucher()));
    bloc
      ..add(const PayoutChangeEdited(PayoutChangeDraft(entered: invoice)))
      ..add(PayoutChangeSubmitted(_now));
    await _settle();
    expect(calls.sent.last.destination, invoice);
    expect(bloc.state, isA<PayoutChangeClosed>());
  });

  test('an unknown outcome reads the order, never sends twice', () async {
    final calls = _Calls(_voucher())
      ..answer = const GateAdmitted(WriteOutcomeUnknown('lost'));
    final bloc = _bloc(calls);
    addTearDown(bloc.close);
    await _settle();
    bloc
      ..add(const PayoutChangeEdited(liquid))
      ..add(PayoutChangeSubmitted(_now));
    await _settle();
    expect(
      (bloc.state as PayoutChangeSending).confirm,
      isA<ConfirmUnverified<PayoutChangeTarget, BuyOrder>>(),
    );
    calls.order = _voucher().copyWith(liquidAddress: 'lq1mine');
    bloc.add(const PayoutChangeRetryPressed());
    await _settle();
    expect(calls.sent, hasLength(1));
    expect(calls.reads, 2);
    expect((bloc.state as PayoutChangeClosed).changed, isTrue);
  });

  test('an order paid out meanwhile takes no destination', () async {
    final bloc = _bloc(_Calls(_voucher(updatable: false)));
    addTearDown(bloc.close);
    await _settle();
    expect(bloc.state, isA<PayoutChangeUnavailable>());
  });

  test('a refusal ends the change once the order was paid out', () async {
    final calls = _Calls(_voucher())
      ..answer = const GateAdmitted(WriteRefused(ExchangeRefusal()));
    final bloc = _bloc(calls);
    addTearDown(bloc.close);
    await _settle();
    bloc.add(PayoutChangeSubmitted(_now));
    await _settle();
    expect(
      (bloc.state as PayoutChangeSending).confirm,
      isA<ConfirmFailed<PayoutChangeTarget, BuyOrder>>(),
    );
    calls.order = _voucher(updatable: false);
    bloc.add(PayoutChangeSubmitted(_now));
    await _settle();
    expect(bloc.state, isA<PayoutChangeUnavailable>());
  });

  test('an invoice has to fit the order', () {
    BuyInvoiceProblem? problem(int? sats, [Duration left = _hour]) =>
        buyInvoiceProblem(
          DestinationInvoice(
            'lnbc1',
            amountSat: sats,
            expiresAt: _now.add(left),
          ),
          _voucher(),
          _now,
        );

    expect(problem(125000), isNull);
    expect(problem(null), isNull);
    expect(problem(125001), BuyInvoiceProblem.amountDiffers);
    expect(problem(null, Duration.zero), BuyInvoiceProblem.expired);
  });

  test("someone else's wallet needs a name, an invoice does not", () {
    final order = PayoutChangeContext(_voucher(), const []);
    bool ready(Destination entered, {String name = ''}) => canSubmitPayout(
      PayoutChangeEditing(
        order,
        PayoutChangeDraft(
          entered: entered,
          owner: BuyPayoutOwner(isUser: false, name: name),
        ),
      ),
      _now,
    );
    const address = DestinationAddress(BtcNetwork.liquid, 'lq1');
    expect(ready(address, name: 'Ana '), isFalse);
    expect(ready(address, name: 'Ana Mora'), isTrue);
    expect(ready(invoice), isTrue);
  });

  testWidgets('the voucher page sends elsewhere, then closes with it', (
    tester,
  ) async {
    final calls = _Calls(_voucher());
    final loc = ExchangeLocalizationsEn();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => TextButton(
            onPressed: () => openVoucherClaim(context, _voucher()),
            child: const Text('open'),
          ),
        ),
        GoRoute(
          name: PayoutChangeNavigation.name,
          path: PayoutChangeNavigation.path,
          builder: (_, _) => BlocProvider(
            create: (_) => _bloc(calls),
            child: PayoutChangeShell(unit: Stream.value(BitcoinUnit.sats)),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: payoutFieldLocalizationsDelegates,
        routerConfig: router,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.payoutChangeOther.toUpperCase()));
    await tester.pumpAndSettle();
    expect(find.byType(PaymentDestinationField), findsNothing);

    // A Liquid wallet takes any amount, so it comes chosen.
    await tester.tap(find.text(loc.globalDefaultLiquidWalletLabel));
    await tester.pumpAndSettle();
    expect(find.text(loc.buyExternalWallet), findsOneWidget);
    await tester.tap(find.text('Savings').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text(loc.continueButton.toUpperCase()));
    await tester.pumpAndSettle();
    expect(find.textContaining('125,000'), findsWidgets);
    expect(calls.sent, isEmpty);
    await tester.tap(find.text(loc.payoutChangeConfirm.toUpperCase()));
    await tester.pumpAndSettle();

    expect(calls.sent.single.destination.rail, BtcNetwork.bitcoin);
    expect(find.byType(VoucherClaimView), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });
}

const _hour = Duration(hours: 1);
