import 'dart:async';

import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ark/src/domain/ark_display_data_port.dart';
import 'package:bull_ark/src/domain/ark_failure.dart';
import 'package:bull_ark/src/presentation/ark_payment_cubit.dart';
import 'package:bull_ark/src/views/ark_payment_view.dart';
import 'package:bull_pricer/bull_pricer.dart'
    show BitcoinPrice, SupportedCurrency;
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmount,
        BullAmountHero,
        BullSuccessScreen,
        BullAmountSign,
        BullAmountSnapshot,
        BullCopyValue,
        BullButton,
        BullDetailsTableItem,
        BullFeeSheet,
        BullIdentifierSheet,
        BullPaymentTransition,
        BullPaymentDestinationInput,
        BullTopBar,
        BullTextLink,
        SizedBox,
        ValueChanged,
        ValueKey,
        VoidCallback;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'ark_information_widget_test.dart' show app;
import 'ark_invoice_amount_test.dart' show invoiceOf17000;
import 'ark_operations_test.dart' show account;
import 'ark_payment_cubit_test.dart' show PaymentRig, paymentQuote, destination;

/// The send confirmation's rows, as label to value.
Map<String, String> details(WidgetTester tester) => {
  for (final fact in tester.widgetList<ArkReviewFact>(
    find.byType(ArkReviewFact),
  ))
    fact.label: fact.value,
  for (final row in tester.widgetList<BullDetailsTableItem>(
    find.byType(BullDetailsTableItem),
  ))
    if (row.displayValue case final value?)
      row.label: value
    else if (row.displayWidget case BullTextLink(:final text))
      row.label: text,
  for (final address in tester.widgetList<ArkReviewAddressRow>(
    find.byType(ArkReviewAddressRow),
  ))
    address.label: address.address,
};

Future<void> frame(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

BullButton action(WidgetTester tester, String label) {
  final finder = find.byWidgetPredicate(
    (widget) => widget is BullButton && widget.label == label,
  );
  expect(finder, findsOneWidget, reason: 'Explicit $label action');
  return tester.widget<BullButton>(finder);
}

/// The address field (0) or the amount field (1): its value and edit callback.
({String value, ValueChanged<String> onChanged}) input(
  WidgetTester tester,
  int index,
) {
  if (index == 0) {
    final field = tester.widget<BullPaymentDestinationInput>(
      find.byKey(const ValueKey('ark-payment-address')),
    );
    return (value: field.value, onChanged: field.onChanged);
  }
  final page = tester.widget<ArkPaymentPage>(find.byType(ArkPaymentPage));
  return (
    value: page.data.amount.text,
    onChanged: (value) => page.onAmount(BigInt.tryParse(value)),
  );
}

/// The destination field's scan action.
VoidCallback scanAction(WidgetTester tester) => tester
    .widget<BullPaymentDestinationInput>(
      find.byKey(const ValueKey('ark-payment-address')),
    )
    .onScan;

VoidCallback cancelAction(WidgetTester tester) {
  final callback = tester.widget<BullTopBar>(find.byType(BullTopBar)).onBack;
  if (callback == null) throw StateError('Expected explicit back action');
  return callback;
}

Future<void> expectDestination(WidgetTester tester, String value) async {
  cancelAction(tester)();
  await frame(tester);
  expect(input(tester, 0).value, value);
  action(tester, 'Continue').onPressed();
  await frame(tester);
}

ArkPaymentView page(
  PaymentRig r, {
  void Function()? reconcile,
  String initial = destination,
}) => ArkPaymentView(
  cubit: r.cubit,
  initialDestination: initial,
  onReconcile: reconcile ?? () {},
);

void main() {
  testWidgets('preference read late: Confirm waits, then no transition', (
    tester,
  ) async {
    final r = PaymentRig();
    final read = Completer<bool>();
    r.client.submitted = Ok(
      ArkOperation(
        id: 'payment-1',
        kind: ArkOperationKind.payment,
        status: ArkOperationStatus.pending,
        chainSource: Uri.parse('http://localhost:3000'),
        configGeneration: 1,
      ),
    );
    await tester.pumpWidget(
      app(
        ArkPaymentView(
          cubit: r.cubit,
          initialDestination: destination,
          onReconcile: () {},
          readPaymentAnimations: () => read.future,
        ),
      ),
    );
    await r.ready();
    await frame(tester);
    action(tester, 'Confirm').onPressed();
    await frame(tester);
    expect(r.client.calls.where((call) => call == 'submit'), isEmpty);
    expect(find.byType(BullPaymentTransition), findsNothing);
    read.complete(false);
    await frame(tester);
    action(tester, 'Confirm').onPressed();
    await frame(tester);
    expect(find.byType(BullPaymentTransition), findsNothing);
    expect(r.client.calls.where((call) => call == 'submit').length, 1);
  });

  testWidgets('payment animations off: confirming shows no transition', (
    tester,
  ) async {
    final r = PaymentRig();
    r.client.submitted = Ok(
      ArkOperation(
        id: 'payment-1',
        kind: ArkOperationKind.payment,
        status: ArkOperationStatus.pending,
        chainSource: Uri.parse('http://localhost:3000'),
        configGeneration: 1,
      ),
    );
    await tester.pumpWidget(
      app(
        ArkPaymentView(
          cubit: r.cubit,
          initialDestination: destination,
          onReconcile: () {},
          readPaymentAnimations: () async => false,
        ),
      ),
    );
    await r.ready();
    await frame(tester);
    action(tester, 'Confirm').onPressed();
    await frame(tester);
    expect(find.byType(BullPaymentTransition), findsNothing);
    expect(r.client.calls.where((call) => call == 'submit').length, 1);
  });

  testWidgets('a pending payment pins Details on Status without tabs', (
    tester,
  ) async {
    final r = PaymentRig();
    r.client.submitted = Ok(
      ArkOperation(
        id: 'payment-1',
        kind: ArkOperationKind.payment,
        status: ArkOperationStatus.pending,
        chainSource: Uri.parse('http://localhost:3000'),
        configGeneration: 1,
      ),
    );
    await tester.pumpWidget(
      app(
        ArkPaymentView(
          cubit: r.cubit,
          initialDestination: destination,
          onReconcile: () {},
        ),
      ),
    );
    await r.ready();
    await frame(tester);
    action(tester, 'Confirm').onPressed();
    await frame(tester);
    expect(find.byType(BullPaymentTransition), findsOneWidget);
    // The transition is the status view; Details is its only counterpart.
    final presentation = tester.widget<BullPaymentTransition>(
      find.byType(BullPaymentTransition),
    );
    expect(
      presentation.amount,
      isA<BullAmount>().having(
        (amount) => amount.magnitude,
        'quoted net amount',
        Sats.fromInt(900),
      ),
    );
    expect(presentation.fiat, isNull);
    expect(find.widgetWithText(BullButton, 'STATUS'), findsNothing);
    expect(find.widgetWithText(BullButton, 'DETAILS'), findsOneWidget);
    expect(find.text('View status'), findsNothing);
    expect(find.text('View details'), findsNothing);
    await tester.tapAt(const Offset(100, 100));
    await frame(tester);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Payment sent'), findsNothing);
    expect(find.widgetWithText(BullButton, 'View details'), findsNothing);
    expect(find.widgetWithText(BullButton, 'Operation details'), findsNothing);
    expect(r.client.calls.where((call) => call == 'submit').length, 1);
  });

  for (final (hasPrice, hideAmounts) in [
    (true, false),
    (true, true),
    (false, false),
  ]) {
    testWidgets(
      'Payment transition fiat: price=$hasPrice hidden=$hideAmounts',
      (tester) async {
        final rig = PaymentRig();
        rig.client.submitted = Ok(
          ArkOperation(
            id: 'payment-1',
            kind: ArkOperationKind.payment,
            status: ArkOperationStatus.pending,
            chainSource: Uri.parse('http://localhost:3000'),
            configGeneration: 1,
          ),
        );
        await tester.pumpWidget(
          app(
            ArkPaymentView(
              cubit: rig.cubit,
              initialDestination: destination,
              onReconcile: () {},
              displayData: ArkDisplayData(
                account: rig.cubit.account,
                walletId: 'source',
                available: null,
                price: hasPrice
                    ? BitcoinPrice(
                        currency: SupportedCurrency.cad,
                        fiatAmount: 100000,
                        fetchedAt: DateTime.utc(2026),
                      )
                    : null,
              ),
            ),
            amountPreferences: BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: hideAmounts,
              isReady: true,
            ),
          ),
        );
        await rig.ready();
        await frame(tester);
        action(tester, 'Confirm').onPressed();
        await frame(tester);
        await tester.pump(const Duration(seconds: 2));
        expect(
          find.textContaining('~0.90 CAD', findRichText: true),
          hasPrice && !hideAmounts ? findsOneWidget : findsNothing,
        );
      },
    );
  }

  for (final hideAmounts in [false, true]) {
    testWidgets(
      'the payment success screen ${hideAmounts ? 'hides' : 'shows'} the amount',
      (tester) async {
        final rig = PaymentRig();
        rig.client.submitted = Ok(
          ArkOperation(
            id: 'payment-1',
            kind: ArkOperationKind.payment,
            status: ArkOperationStatus.pending,
            chainSource: Uri.parse('http://localhost:3000'),
            configGeneration: 1,
          ),
        );
        await tester.pumpWidget(
          app(
            ArkPaymentView(
              cubit: rig.cubit,
              initialDestination: destination,
              onReconcile: () {},
              displayData: null,
            ),
            amountPreferences: BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: hideAmounts,
              isReady: true,
            ),
          ),
        );
        await rig.ready();
        await frame(tester);
        action(tester, 'Confirm').onPressed();
        await frame(tester);
        await tester.tapAt(const Offset(100, 100));
        await tester.pumpAndSettle();
        expect(find.byType(BullSuccessScreen), findsOneWidget);
        expect(
          find.textContaining('900'),
          hideAmounts ? findsNothing : findsOneWidget,
        );
        if (hideAmounts) {
          expect(
            find.descendant(
              of: find.byType(BullSuccessScreen),
              matching: find.textContaining('••••'),
            ),
            findsOneWidget,
          );
        }
      },
    );
  }

  testWidgets('Details opens the payment facts and pins Status', (
    tester,
  ) async {
    final r = PaymentRig();
    r.client.submitted = Ok(
      ArkOperation(
        id: 'payment-1',
        kind: ArkOperationKind.payment,
        status: ArkOperationStatus.pending,
        chainSource: Uri.parse('http://localhost:3000'),
        configGeneration: 1,
      ),
    );
    await tester.pumpWidget(app(page(r)));
    await r.ready();
    await frame(tester);
    action(tester, 'Confirm').onPressed();
    await frame(tester);
    await tester.tap(find.widgetWithText(BullButton, 'DETAILS'));
    await frame(tester);
    final facts = details(tester);
    expect(facts['From wallet'], 'Ark');
    expect(
      tester.widget<BullCopyValue>(find.byType(BullCopyValue)).value,
      destination,
    );
    expect(
      tester.widget<BullAmountHero>(find.byType(BullAmountHero)).amount,
      '900',
    );
    expect(find.widgetWithText(BullButton, 'STATUS'), findsOneWidget);
    expect(find.text('−100 sats'), findsOneWidget);
    expect(facts['Status'], 'Pending');
    // The details' back returns to the status, without closing the flow.
    cancelAction(tester)();
    await frame(tester);
    expect(find.byType(BullPaymentTransition), findsOneWidget);
  });

  testWidgets('an unclear payment closes to home and Ark checks it', (
    tester,
  ) async {
    final r = PaymentRig(reconciliation: true);
    var reconciles = 0, homes = 0;
    await tester.pumpWidget(
      app(
        ArkPaymentView(
          cubit: r.cubit,
          onReconcile: () => reconciles++,
          onHome: () => homes++,
        ),
      ),
    );
    await frame(tester);
    r.cubit.emit(const ArkPaymentUncertain('original'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // No page of its own: a snackbar, Ark refreshed, back home.
    expect(find.widgetWithText(BullButton, 'Refresh'), findsNothing);
    expect(
      find.textContaining('couldn’t confirm whether your payment'),
      findsOneWidget,
    );
    expect(reconciles, 1);
    expect(homes, 1);
    expect(r.client.calls.where((c) => c == 'submit'), isEmpty);
    await tester.pump(const Duration(seconds: 4)); // Snackbar timer.
  });
  testWidgets('a payment that cancels an exit is sent only once agreed', (
    tester,
  ) async {
    final r = PaymentRig();
    r.client.quoted = Ok(paymentQuote(r.cubit.account, cancelsExit: true));
    int submits() => r.client.calls.where((c) => c == 'submit').length;
    await tester.pumpWidget(app(page(r, initial: '')));
    await frame(tester);
    input(tester, 0).onChanged(invoiceOf17000);
    await frame(tester);
    action(tester, 'Continue').onPressed();
    await frame(tester);
    final warning = find.textContaining('Sending it cancels their exit');
    expect(warning, findsNothing);

    action(tester, 'Confirm').onPressed();
    await tester.pumpAndSettle();
    expect(warning, findsOneWidget);
    expect(
      find.textContaining('only if the Ark server is down'),
      findsOneWidget,
    );
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    expect(warning, findsNothing);
    expect(submits(), 0);

    action(tester, 'Confirm').onPressed();
    await tester.pumpAndSettle();
    await tester.tap(find.text('SEND ANYWAY'));
    await frame(tester);
    await frame(tester);
    expect(submits(), 1);
  });

  testWidgets('an invoice that names its amount goes straight to its review', (
    tester,
  ) async {
    final r = PaymentRig();
    r.client.quoted = Ok(paymentQuote(r.cubit.account));
    await tester.pumpWidget(app(page(r, initial: '')));
    await frame(tester);
    input(tester, 0).onChanged(invoiceOf17000);
    await frame(tester);
    action(tester, 'Continue').onPressed();
    await frame(tester);
    expect(r.client.calls, ['quote']);
    expect(details(tester).keys, contains('Total sent'));
    // Back shows the amount it was asked for.
    cancelAction(tester)();
    await frame(tester);
    expect(input(tester, 1).value, '17000');
    expect(r.ids, 0);
  });

  testWidgets(
    'initial destination and edits never quote; explicit Review captures current locals',
    (tester) async {
      final r = PaymentRig();
      await tester.pumpWidget(app(page(r)));
      await frame(tester);
      expect(r.client.calls, isEmpty);
      await expectDestination(tester, destination);
      input(tester, 1).onChanged('1000');
      await frame(tester);
      expect(r.client.calls, isEmpty);
      r.client.quoted = Ok(paymentQuote(r.cubit.account));
      final review = action(tester, 'Next').onPressed;
      review();
      review();
      await frame(tester);
      expect(r.client.calls, ['quote']);
      // The app's send confirmation rows; Ark has no fee priority.
      expect(details(tester), {
        'From': 'Ark',
        'To': destination,
        'Fees': '−100 sats',
        'Total sent': '−1,000 sats',
      });
      final hero = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
      expect(
        (hero.amount, hero.sign, hero.status),
        ('900', BullAmountSign.debit, null),
      );
      expect(details(tester).keys, ['From', 'To', 'Fees', 'Total sent']);
      expect(find.textContaining('+'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Fees: −100 sats'));
      await tester.pumpAndSettle();
      final fees = tester.widget<BullFeeSheet>(find.byType(BullFeeSheet));
      expect(fees.title, 'Fee details');
      expect(fees.rows.single.label, 'Network fees');
      expect((fees.total.label, fees.total.value), ('Total fees', '−100 sats'));
      expect(find.widgetWithText(BullButton, 'Next'), findsNothing);
      expect(r.ids, 0);
    },
  );

  testWidgets(
    'Ark recipient opens its full shareable address without an explorer',
    (tester) async {
      final r = PaymentRig();
      await r.ready();
      await tester.pumpWidget(app(page(r)));
      await frame(tester);
      final recipient = tester.widget<ArkReviewAddressRow>(
        find.byType(ArkReviewAddressRow),
      );
      final addressLink = find.descendant(
        of: find.byWidget(recipient),
        matching: find.byType(BullTextLink),
      );
      expect(tester.getSize(addressLink).height, greaterThanOrEqualTo(48));
      await tester.tap(addressLink);
      await tester.pumpAndSettle();
      final sheet = tester.widget<BullIdentifierSheet>(
        find.byType(BullIdentifierSheet),
      );
      expect(sheet.value, destination);
      expect(sheet.onShare, isNotNull);
      expect(sheet.onExplorer, isNull);
      expect(r.client.calls, ['quote']);
    },
  );
  testWidgets(
    'field callback invalidates pending epoch but cannot edit current Review',
    (tester) async {
      final r = PaymentRig();
      await tester.pumpWidget(app(page(r)));
      await frame(tester);
      final oldField = input(tester, 1).onChanged;
      oldField('1000');
      await frame(tester);
      final reply = Completer<Result<ArkQuote, ArkWalletFailure>>();
      r.client.replies.add(reply);
      action(tester, 'Next').onPressed();
      await frame(tester);
      expect(r.cubit.state, isA<ArkPaymentQuoting>());
      oldField('2000');
      await frame(tester);
      expect(input(tester, 1).value, '2000');
      reply.complete(Ok(paymentQuote(r.cubit.account)));
      await frame(tester);
      expect(r.cubit.state, isA<ArkPaymentEditing>());
      r.client.quoted = Ok(paymentQuote(r.cubit.account, amount: 2000));
      action(tester, 'Next').onPressed();
      await frame(tester);
      oldField('9999');
      await frame(tester);
      expect(r.cubit.state, isA<ArkPaymentReview>());
      expect(
        tester.widget<BullAmountHero>(find.byType(BullAmountHero)).amount,
        '1,900',
      );
      expect(details(tester)['Total sent'], '−2,000 sats');
      cancelAction(tester)();
      await frame(tester);
      expect(input(tester, 1).value, '2000');
      expect(r.client.calls, ['quote', 'quote']);
    },
  );
  testWidgets(
    'q1 Confirm and Cancel cannot act on same-ID q2; pending admission locks all old controls',
    (tester) async {
      final r = PaymentRig();
      await r.ready();
      await tester.pumpWidget(app(page(r)));
      await frame(tester);
      final confirm1 = action(tester, 'Confirm').onPressed;
      final cancel1 = cancelAction(tester);
      r.cubit.edit();
      await r.ready(amount: 2000);
      await frame(tester);
      confirm1();
      cancel1();
      await frame(tester);
      expect(r.cubit.state, isA<ArkPaymentReview>());
      expect(r.ids, 0);
      final pending = Completer<Result<ArkOperation, ArkWalletFailure>>();
      r.client.submission = pending;
      final confirm2 = action(tester, 'Confirm').onPressed;
      final cancel2 = cancelAction(tester);
      confirm2();
      confirm2();
      cancel2();
      await frame(tester);
      expect(r.cubit.state, isA<ArkPaymentSubmitting>());
      expect(r.ids, 1);
      expect(r.client.calls.where((c) => c == 'submit'), hasLength(1));
      pending.complete(const Err(ArkStorageFailure()));
      await frame(tester);
      expect(r.cubit.state, isA<ArkPaymentUncertain>());
      // Unclear: no page of its own, the flow closes and Ark checks it.
      expect(find.widgetWithText(BullButton, 'Refresh'), findsNothing);
      confirm1();
      cancel1();
      confirm2();
      cancel2();
      r.cubit.edit();
      await r.cubit.confirm();
      await r.cubit.review(destination: destination, amount: '2000');
      await frame(tester);
      expect(r.ids, 1);
      expect(r.client.journal.keys, ['payment-1']);
      expect(find.widgetWithText(BullButton, 'Next'), findsNothing);
      expect(find.widgetWithText(BullButton, 'Cancel'), findsNothing);
      await tester.pump(const Duration(seconds: 4)); // Snackbar timer.
    },
  );
  for (final sameAccount in [true, false]) {
    testWidgets(
      'all old controls refuse new owner sameAccount=$sameAccount and disposal',
      (tester) async {
        final a = PaymentRig();
        var oldReconciles = 0, newReconciles = 0;
        await tester.pumpWidget(app(page(a, reconcile: () => oldReconciles++)));
        await frame(tester);
        final oldField = input(tester, 1).onChanged;
        final oldReview = action(tester, 'Next').onPressed;
        await a.ready();
        await frame(tester);
        final oldConfirm = action(tester, 'Confirm').onPressed;
        final oldCancel = cancelAction(tester);
        a.cubit.emit(const ArkPaymentUncertain('original'));
        await frame(tester);
        final original = account();
        final b = PaymentRig(
          owner: sameAccount
              ? original
              : ArkAccountId(
                  parent: original.parent,
                  network: original.network,
                  serverIdentity: 'new-server',
                ),
        );
        await tester.pumpWidget(
          app(
            page(b, initial: 'new-initial', reconcile: () => newReconciles++),
          ),
        );
        await frame(tester);
        oldField('9999');
        oldReview();
        oldConfirm();
        oldCancel();
        await frame(tester);
        await expectDestination(tester, 'new-initial');
        expect(input(tester, 1).value, '');
        expect(b.client.calls, isEmpty);
        expect(a.client.calls, ['quote']);
        // The unclear payment refreshed Ark once, by itself; nothing else.
        expect(a.ids + b.ids + newReconciles, 0);
        expect(oldReconciles, 1);
        expect(a.cubit.isClosed, false);
        final field = input(tester, 1).onChanged;
        final review = action(tester, 'Next').onPressed;
        await b.ready();
        await frame(tester);
        final confirm = action(tester, 'Confirm').onPressed;
        final cancel = cancelAction(tester);
        b.cubit.emit(const ArkPaymentUncertain('current'));
        await frame(tester);
        await tester.pumpWidget(app(const SizedBox.shrink()));
        field('1');
        review();
        confirm();
        cancel();
        await frame(tester);
        expect(b.client.calls, ['quote']);
        expect(b.ids, 0);
        expect(b.cubit.isClosed, false);
        await tester.pump(const Duration(seconds: 4)); // Snackbar timer.
      },
    );
  }
  testWidgets(
    'Review belongs to exact Editing state and locals cannot change after submission',
    (tester) async {
      final r = PaymentRig();
      await tester.pumpWidget(app(page(r)));
      await frame(tester);
      final field = input(tester, 1).onChanged;
      field('1000');
      await frame(tester);
      // A disabled Continue is inert, so capture it once enabled; then edit
      // again. Editing may retain its canonical state identity: Review
      // captures CURRENT locals, not the ones from the captured frame.
      final oldReview = action(tester, 'Next').onPressed;
      field('2000');
      await frame(tester);
      r.client.quoted = Ok(paymentQuote(r.cubit.account));
      oldReview();
      await frame(tester);
      expect(r.client.calls, ['quote']);
      r.cubit.emit(const ArkPaymentEditing(ArkInvalidRequestFailure()));
      await frame(tester);
      final stale = action(tester, 'Next').onPressed;
      r.cubit.edit();
      await frame(tester);
      stale();
      expect(r.client.calls, ['quote']);
      await r.ready();
      await frame(tester);
      final submit = Completer<Result<ArkOperation, ArkWalletFailure>>();
      r.client.submission = submit;
      action(tester, 'Confirm').onPressed();
      await frame(tester);
      field('9999');
      await frame(tester);
      expect(r.cubit.state, isA<ArkPaymentSubmitting>());
      submit.complete(const Err(ArkStorageFailure()));
      await frame(tester);
      field('9999');
      await frame(tester);
      expect(r.cubit.state, isA<ArkPaymentUncertain>());
      expect(r.client.calls, ['quote', 'quote', 'submit']);
      await tester.pump(const Duration(seconds: 4)); // Snackbar timer.
    },
  );
  testWidgets('the details of a sent payment are its full record once read', (
    tester,
  ) async {
    final r = PaymentRig();
    final hash = 'ab' * 32;
    r.cubit.emit(
      ArkPaymentSubmitted(
        ArkOperation(
          id: 'sent',
          kind: ArkOperationKind.payment,
          status: ArkOperationStatus.succeeded,
          chainSource: Uri.parse('http://localhost:3000'),
          configGeneration: 1,
          nativeReference: hash,
        ),
        ArkMovement(
          id: '12',
          kind: ArkMovementKind.payment,
          direction: ArkMovementDirection.outgoing,
          status: ArkMovementStatus.successful,
          amount: Sats.fromInt(3317),
          fee: Sats.fromInt(17),
          sentTo: const ['lnbcrt33u1p4n0p0jsp5p3n2p7vwmqjch2c9'],
          paymentHash: hash,
          paymentPreimage: 'cd' * 32,
          completedAt: DateTime.utc(2027, 1, 1, 18),
        ),
      ),
    );
    await tester.pumpWidget(app(page(r)));
    await frame(tester);
    await tester.tap(find.text('DETAILS'));
    await frame(tester);
    for (final label in [
      'Date',
      'Lightning invoice',
      'Payment hash',
      'Preimage',
      'Fees',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('STATUS'));
    await frame(tester);
    expect(find.text('Payment hash'), findsNothing);
    expect(find.text('Payment sent'), findsOneWidget);
    expect(r.client.calls, isEmpty);
  });
  testWidgets(
    'backend status and original ID remain non-rearm, including failed/conflicted',
    (tester) async {
      final r = PaymentRig();
      const started = {
        ArkOperationStatus.prepared,
        ArkOperationStatus.admitted,
        ArkOperationStatus.pending,
        ArkOperationStatus.succeeded,
      };
      for (final status in ArkOperationStatus.values) {
        r.cubit.emit(
          ArkPaymentSubmitted(
            ArkOperation(
              id: 'backend-original',
              kind: ArkOperationKind.payment,
              status: status,
              chainSource: Uri.parse('http://localhost:3000'),
              configGeneration: 1,
            ),
          ),
        );
        await tester.pumpWidget(app(page(r)));
        await frame(tester);
        // Only a completed operation can be announced as sent.
        expect(
          find.text('Payment sent'),
          status == ArkOperationStatus.succeeded
              ? findsOneWidget
              : findsNothing,
        );
        if (started.contains(status) &&
            status != ArkOperationStatus.succeeded) {
          expect(
            find.text(
              status == ArkOperationStatus.pending
                  ? 'Pending'
                  : status == ArkOperationStatus.admitted
                  ? 'Admitted'
                  : 'Prepared',
            ),
            findsOneWidget,
          );
        }
        // A submitted payment never re-arms editing, review or confirm.
        r.cubit.edit();
        await r.cubit.confirm();
        await r.cubit.review(destination: destination, amount: '1000');
        expect(r.client.calls, isEmpty);
        expect(r.ids, 0);
        await tester.pump(const Duration(seconds: 4)); // Snackbar timer.
      }
    },
  );
  testWidgets(
    'foreign quote is unavailable and never exposes confirm or cancel',
    (tester) async {
      final r = PaymentRig();
      final owner = account();
      r.cubit.emit(
        ArkPaymentReview(
          paymentQuote(
            ArkAccountId(
              parent: owner.parent,
              network: owner.network,
              serverIdentity: 'foreign',
            ),
          ),
        ),
      );
      await tester.pumpWidget(app(page(r)));
      await frame(tester);
      expect(find.widgetWithText(BullButton, 'Confirm'), findsNothing);
      expect(find.widgetWithText(BullButton, 'Cancel'), findsNothing);
      expect(r.ids, 0);
      expect(r.client.calls, isEmpty);
    },
  );
}
