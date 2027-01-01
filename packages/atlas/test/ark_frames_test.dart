import 'package:atlas/frames/ark_demo.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullFeeSheet, BullTopBar, BullValueLink, BullValueSheet;
import 'package:ark_pages/ark_pages.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:send_pages/send_pages.dart'
    show SendAddressInput, SendDestinationError, SendPaymentPage;

import 'ark_frame_checks.dart';
import 'refresh_frame_checks.dart';

void main() {
  test('Ark fixtures have regtest prefixes and reject both Bech32 checksums', () {
    // Public, valid Bech32m control from the Ark codec contract test.
    const control =
        'ark1pwh9vsmezqqpharv69q4z8m6x364d5m5prnmcalcalq9pdmzw0y7mpveck4pcfhezqypczkrrj3lkx5ue4qrf4jc7ztpt9htdttmh2judhqnu7aue8p0y9mqkr4cf5';
    expect(_polymod(control), 0x2bc830a3);
    expect(demoArkAddress, matches(RegExp(r'^tark1p[0-9ac-hj-np-z]+$')));
    expect(demoArkAddress.length, control.length + 1);
    expect(_polymod(demoArkAddress), isNot(anyOf(1, 0x2bc830a3)));
    expect(
      demoArkBitcoinAddress,
      matches(RegExp(r'^bcrt1q[0-9ac-hj-np-z]{38}$')),
    );
    expect(_polymod(demoArkBitcoinAddress), isNot(anyOf(1, 0x2bc830a3)));
    for (final (sats, invoice) in [
      (370, demoArkInvoice370),
      (25000, demoArkInvoice25000),
      (100000, demoArkInvoice100000),
    ]) {
      expect(invoice, startsWith('lnbcrt${sats * 10}n1'));
      expect(_polymod(invoice), isNot(anyOf(1, 0x2bc830a3)));
    }
  });

  test('Ark fixture fiat equivalents are the sats at 1,000 sats per cent', () {
    for (final sats in [
      329,
      330,
      369,
      370,
      999,
      24960,
      25000,
      99960,
      100000,
      demoArkPaymentOverBalance,
      250000,
      300000,
    ]) {
      final fiat = demoArkFiatValue(sats);
      expect(fiat.value, closeTo(sats / 1000, 1e-9));
      expect(fiat.currencyCode, 'USD');
    }
    expect(() => demoArkFiatValue(1234), throwsArgumentError);
  });

  testWidgets('regtest Ark receive copies the actual address and invoice', (
    tester,
  ) async {
    final clipboard = _mockClipboard(tester);
    final selected = await mountArkVariant(tester, 'ark-receive');
    await tester.pumpAndSettle();
    await tester.longPress(
      find.byWidgetPredicate(
        (widget) => widget is BullValueLink && widget.value == demoArkAddress,
      ),
    );
    await tester.pumpAndSettle();
    expect(clipboard(), demoArkAddress);
    expect(find.text('Copied to clipboard'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Lightning'));
    await tester.pumpAndSettle();
    expect(selected['ark-receive'], 'lightning-amount');
    expect(
      tester.widget<BullButton>(_button('Create request')).disabled,
      isFalse,
    );
    await tester.tap(_button('Create request'));
    await tester.pumpAndSettle();
    expect(selected['ark-receive'], 'lightning-invoice');
    final invoice = demoArkInvoice25000;
    final request = find.byWidgetPredicate(
      (widget) => widget is BullValueLink && widget.value == invoice,
    );
    await tester.ensureVisible(request);
    await tester.longPress(request);
    await tester.pumpAndSettle();
    expect(clipboard(), invoice);
    final page = tester.widget<ArkReceivePage>(find.byType(ArkReceivePage));
    expect(page.data.feeSats, 40);
    expect(page.data.netSats, 24960);
    expect(page.data.netFiat?.value, 24.96);
    expect(page.data.netFiat?.currencyCode, 'USD');
    expect(find.text('24960'), findsOneWidget);
    expect(find.text('~24.96 USD'), findsOneWidget);
    expect(find.text('Invoice expires'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('regtest Ark receive rejects 369 sats until the amount changes', (
    tester,
  ) async {
    final selected = await mountArkVariant(tester, 'ark-receive');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lightning'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '369');
    await tester.pumpAndSettle();
    expect(selected['ark-receive'], 'lightning-minimum');
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '369',
    );
    expect(find.text('Check the destination and amount.'), findsNothing);
    await tester.tap(_button('Create request'));
    await tester.pumpAndSettle();
    expect(selected['ark-receive'], 'lightning-rejected');
    final rejected = tester.widget<ArkReceivePage>(find.byType(ArkReceivePage));
    expect(rejected.data.destination, isNull);
    expect(find.text('Check the destination and amount.'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '369',
    );
    await tester.tap(_button('Create request'));
    await tester.pumpAndSettle();
    expect(selected['ark-receive'], 'lightning-rejected');
    await tester.enterText(find.byType(EditableText), '370');
    await tester.pumpAndSettle();
    expect(selected['ark-receive'], 'lightning-low');
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '370',
    );
    expect(find.text('Check the destination and amount.'), findsNothing);
    await tester.tap(_button('Create request'));
    await tester.pumpAndSettle();
    expect(selected['ark-receive'], 'lightning-invoice-low');
    final page = tester.widget<ArkReceivePage>(find.byType(ArkReceivePage));
    expect(page.data.destination, demoArkInvoice370);
    expect(page.data.feeSats, 40);
    expect(page.data.netSats, 330);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('regtest Ark receive keeps its variant for unregistered input', (
    tester,
  ) async {
    final selected = await mountArkVariant(tester, 'ark-receive');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lightning'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '1234');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(selected['ark-receive'], 'lightning-amount');
    await tester.enterText(find.byType(EditableText), '');
    await tester.pumpAndSettle();
    expect(selected['ark-receive'], 'lightning-empty');
    await tester.tap(_button('Create request'));
    await tester.pumpAndSettle();
    expect(selected['ark-receive'], 'lightning-empty');
  });

  testWidgets('regtest Ark receive makes the invoice of the amount typed', (
    tester,
  ) async {
    final selected = await mountArkVariant(tester, 'ark-receive');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lightning'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '100000');
    await tester.pumpAndSettle();
    expect(selected['ark-receive'], 'lightning-large');
    await tester.tap(_button('Create request'));
    await tester.pumpAndSettle();
    expect(selected['ark-receive'], 'lightning-invoice-large');
    final page = tester.widget<ArkReceivePage>(find.byType(ArkReceivePage));
    expect(page.data.destination, demoArkInvoice100000);
    expect(page.data.feeSats, 40);
    expect(page.data.netSats, 99960);
    expect(find.text('99960'), findsOneWidget);
    expect(find.text('~99.96 USD'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets(
    'Ark Board uses the shared review and fee sheet without submitting',
    (tester) async {
      final selected = await mountArkVariant(tester, 'ark-board');
      expect(find.byType(ArkBoardAmountPage), findsOneWidget);
      expect(tester.widget<BullButton>(_button('Continue')).disabled, isFalse);
      await tester.tap(_button('Continue'));
      await tester.pumpAndSettle();
      expect(selected['ark-board'], 'review');
      expect(find.byType(ArkBoardPage), findsOneWidget);
      expect(find.text('+24,960'), findsOneWidget);
      expect(find.text('−25,500 SATS', findRichText: true), findsOneWidget);
      await tester.tap(find.text('−540 SATS', findRichText: true));
      await tester.pumpAndSettle();
      expect(find.byType(BullFeeSheet), findsOneWidget);
      expect(find.text('Ark boarding fee'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(_button('Confirm'));
      await tester.pumpAndSettle();
      expect(find.byType(ArkBoardPage), findsOneWidget);
      expect(_path(tester, ArkBoardPage), '/ark/board');
      expect(find.text('Atlas fixture only'), findsNothing);
    },
  );

  testWidgets('Ark Board below the minimum cannot continue', (tester) async {
    final selected = await mountArkVariant(tester, 'ark-board');
    await tester.enterText(find.byType(EditableText), '999');
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'minimum');
    expect(tester.widget<BullButton>(_button('Continue')).disabled, isTrue);
    expect(find.text('Minimum: 1,000 sats'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '999',
    );
  });

  testWidgets('Ark Board refuses an amount above the available funds', (
    tester,
  ) async {
    final selected = await mountArkVariant(tester, 'ark-board');
    await tester.enterText(find.byType(EditableText), '300000');
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'insufficient');
    expect(find.text('Insufficient funds, including fees.'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '300,000',
    );
    expect(tester.widget<BullButton>(_button('Continue')).disabled, isTrue);
    await tester.enterText(find.byType(EditableText), '25000');
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'amount');
    expect(tester.widget<BullButton>(_button('Continue')).disabled, isFalse);
  });

  testWidgets('Ark Board reviews the amount that was typed', (tester) async {
    final selected = await mountArkVariant(tester, 'ark-board');
    await tester.enterText(find.byType(EditableText), '100000');
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'large');
    await tester.tap(_button('Continue'));
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'review-large');
    expect(find.text('+99,960'), findsOneWidget);
    expect(find.text('−100,500 SATS', findRichText: true), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'large');
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '100,000',
    );
  });

  testWidgets('Ark Board refuses all the available funds once the fees show', (
    tester,
  ) async {
    final selected = await mountArkVariant(tester, 'ark-board');
    await tester.enterText(find.byType(EditableText), '250000');
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'available');
    expect(tester.widget<BullButton>(_button('Continue')).disabled, isFalse);
    expect(find.text('Insufficient funds, including fees.'), findsNothing);
    await tester.tap(_button('Continue'));
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'refused');
    expect(find.byType(ArkBoardAmountPage), findsOneWidget);
    expect(find.text('Insufficient funds, including fees.'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      isEmpty,
    );
    expect(tester.widget<BullButton>(_button('Continue')).disabled, isTrue);
    await tester.enterText(find.byType(EditableText), '25000');
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'amount');
    await tester.tap(_button('Continue'));
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'review');
    expect(find.text('−25,500 SATS', findRichText: true), findsOneWidget);
  });

  testWidgets('Ark Board keeps its variant for unregistered input', (
    tester,
  ) async {
    final selected = await mountArkVariant(tester, 'ark-board');
    await tester.enterText(find.byType(EditableText), '1234');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(selected['ark-board'], isNull);
    await tester.enterText(find.byType(EditableText), '');
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'empty');
    expect(tester.widget<BullButton>(_button('Continue')).disabled, isTrue);
  });

  testWidgets('Ark Board review closes through the system back', (
    tester,
  ) async {
    final selected = await mountArkVariant(tester, 'ark-board');
    await tester.tap(_button('Continue'));
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'review');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(selected['ark-board'], 'amount');
    expect(find.byType(ArkBoardAmountPage), findsOneWidget);
  });

  testWidgets('Ark payment pastes, types the amount and reviews it', (
    tester,
  ) async {
    _mockClipboard(tester, initial: demoArkAddress);
    final selected = await mountArkVariant(tester, 'ark-pay');
    SendPaymentPage payment() => tester.widget(find.byType(SendPaymentPage));
    SendAddressInput recipient() =>
        tester.widget(find.byType(SendAddressInput));
    expect(recipient().value, isEmpty);
    expect(tester.widget<BullButton>(_button('Continue')).disabled, isTrue);
    await _pasteDestination(tester);
    expect(selected['ark-pay'], 'address-filled');
    expect(recipient().value, demoArkAddress);
    expect(recipient().recognised, isTrue);
    await tester.tap(_button('Continue'));
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'amount');
    expect(payment().recipientReady, isTrue);
    expect(tester.widget<BullButton>(_button('Next')).disabled, isTrue);
    await tester.enterText(find.byType(EditableText), '25000');
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'amount-ready');
    expect(find.text('≈ 25.00 USD'), findsOneWidget);
    await tester.tap(_button('Next'));
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'review');
    expect(find.byType(ArkPaymentReviewPage), findsOneWidget);
    expect(
      tester
          .widget<ArkReviewAddressRow>(find.byType(ArkReviewAddressRow))
          .address,
      demoArkAddress,
    );
    expect(find.text('−25,040 SATS', findRichText: true), findsOneWidget);
  });

  testWidgets('Ark payment reviews the amount typed, not a fixed one', (
    tester,
  ) async {
    final selected = await mountArkVariant(
      tester,
      'ark-pay',
      variant: 'amount',
    );
    await tester.enterText(find.byType(EditableText), '100000');
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'amount-large');
    expect(find.text('≈ 100.00 USD'), findsOneWidget);
    await tester.tap(_button('Next'));
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'review-large');
    expect(find.text('−100,040 SATS', findRichText: true), findsOneWidget);
    expect(find.text('~100.00 USD'), findsOneWidget);
  });

  testWidgets('Ark payment pastes an invoice and reviews its destination', (
    tester,
  ) async {
    _mockClipboard(tester, initial: demoArkInvoice25000);
    final selected = await mountArkVariant(tester, 'ark-pay');
    await _pasteDestination(tester);
    expect(selected['ark-pay'], 'address-invoice');
    await tester.tap(_button('Continue'));
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'review-invoice');
    expect(find.byType(ArkReviewCopyRow), findsOneWidget);
    expect(find.text('−25,040 SATS', findRichText: true), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'address-invoice');
  });

  testWidgets('Ark payment refuses an unknown destination', (tester) async {
    _mockClipboard(tester, initial: 'not a destination');
    final selected = await mountArkVariant(tester, 'ark-pay');
    await _pasteDestination(tester);
    expect(selected['ark-pay'], 'address-invalid');
    expect(
      tester.widget<SendAddressInput>(find.byType(SendAddressInput)).error,
      SendDestinationError.invalid,
    );
    expect(tester.widget<BullButton>(_button('Continue')).disabled, isTrue);
  });

  testWidgets('Ark payment rejects low or over-balance amounts', (
    tester,
  ) async {
    final selected = await mountArkVariant(
      tester,
      'ark-pay',
      variant: 'amount',
    );
    SendPaymentPage payment() => tester.widget(find.byType(SendPaymentPage));
    await tester.enterText(
      find.byType(EditableText),
      '$demoArkPaymentOverBalance',
    );
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'amount-over-balance');
    expect(payment().externalIssue?.concernsAmount, isTrue);
    await tester.enterText(find.byType(EditableText), '329');
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'amount-rejected');
    expect(payment().amount.controller.text, '329');
    expect(payment().externalIssue?.concernsAmount, isTrue);
    await tester.tap(_button('Next'));
    await tester.pumpAndSettle();
    expect(payment().recipientReady, isTrue);
    expect(selected['ark-pay'], 'amount-rejected');
    await tester.enterText(find.byType(EditableText), '330');
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'amount-minimum');
    expect(payment().externalIssue, isNull);
    expect(find.text('≈ 0.33 USD'), findsOneWidget);
    await tester.tap(_button('Next'));
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'review-minimum');
    expect(find.byType(ArkPaymentReviewPage), findsOneWidget);
    expect(find.text('−370 SATS', findRichText: true), findsOneWidget);
  });

  testWidgets('Ark payment review confirms in place and goes back', (
    tester,
  ) async {
    final selected = await mountArkVariant(
      tester,
      'ark-pay',
      variant: 'review',
    );
    SendPaymentPage payment() => tester.widget(find.byType(SendPaymentPage));
    expect(find.byType(ArkPaymentReviewPage), findsOneWidget);
    expect(find.text('−25,040 SATS', findRichText: true), findsOneWidget);
    expect(find.byType(ArkReviewAddressRow), findsOneWidget);
    await tester.tap(_button('Confirm'));
    await tester.pumpAndSettle();
    expect(_path(tester, ArkPaymentReviewPage), '/ark/pay');
    expect(find.byType(ArkPaymentReviewPage), findsOneWidget);
    expect(find.text('Atlas fixture only'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'amount-ready');
    expect(payment().recipientReady, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(selected['ark-pay'], 'address-filled');
    expect(payment().recipientReady, isFalse);
  });

  testWidgets('Ark payment review copies an invoice destination', (
    tester,
  ) async {
    await mountArkVariant(tester, 'ark-pay', variant: 'review-invoice');
    expect(find.byType(ArkReviewCopyRow), findsOneWidget);
    expect(find.byType(ArkReviewAddressRow), findsNothing);
  });

  testWidgets('Ark operation review previews the internal Bitcoin transfer', (
    tester,
  ) async {
    await mountRefreshFrame(tester, 'ark-review');
    await tester.pumpAndSettle();
    final review = tester.widget<ArkOperationReviewPage>(
      find.byType(ArkOperationReviewPage),
    );
    expect(review.data.isPayment, isTrue);
    expect(tester.widget<BullTopBar>(find.byType(BullTopBar)).title, 'Send');
    expect(review.data.rows, isEmpty);
    expect(find.byType(ArkPaymentReviewSummary), findsOneWidget);
    final recipient = tester.widget<ArkReviewAddressRow>(
      find.byType(ArkReviewAddressRow),
    );
    expect(recipient.address, matches(RegExp(r'^bcrt1q[0-9ac-hj-np-z]{38}$')));
    expect(_polymod(recipient.address), isNot(anyOf(1, 0x2bc830a3)));
    expect(recipient.onExplorer, isNull);
    expect(find.text('−25,040 SATS', findRichText: true), findsOneWidget);
    await tester.tap(_button('Confirm'));
    await tester.pumpAndSettle();
    expect(_path(tester, ArkOperationReviewPage), '/ark/review');
  });

  testWidgets(
    'Ark exit deducts the claim fee but not the reserve broadcast fee',
    (tester) async {
      await mountArkVariant(tester, 'ark-exit-request');
      final request = tester.widget<ArkExitRequestPage>(
        find.byType(ArkExitRequestPage),
      );
      expect(request.data.fees.totalSats, BigInt.from(1200));
      expect(request.data.fees.breakdown, (
        broadcast: BigInt.from(800),
        claim: BigInt.from(400),
        net: BigInt.from(149600),
      ));
      expect(find.text('1,200 SATS', findRichText: true), findsOneWidget);
      expect(find.text('800 SATS', findRichText: true), findsOneWidget);
      expect(find.text('400 SATS', findRichText: true), findsOneWidget);
      expect(find.text('149,600 SATS', findRichText: true), findsOneWidget);
    },
  );

  testWidgets('Ark VTXO applies the default regtest renewal threshold', (
    tester,
  ) async {
    final selected = await mountArkVariant(tester, 'ark-vtxos');
    final page = find.byType(ArkVtxosPage);
    ArkVtxosData list() => tester.widget<ArkVtxosPage>(page).data;
    expect(list().rows.map((r) => r.tone), [
      ArkVtxoTone.expiring,
      ArkVtxoTone.other,
    ]);
    expect(
      find.bySemanticsLabel(
        '150,000 sats, Expiring · in ~2 days. Show details',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    expect(find.text('Active 0'), findsOneWidget);
    expect(find.text('Expiring 1'), findsOneWidget);
    await tester.tap(find.text('Expiring 1'));
    await tester.pumpAndSettle();
    expect(selected['ark-vtxos'], 'expiring');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(list().rows, hasLength(1));
    await tester.tap(find.text('150,000 SATS', findRichText: true).last);
    await tester.pumpAndSettle();
    expect(selected['ark-vtxos'], 'details');
    final detail = tester
        .widget<ArkVtxoDetailsPage>(find.byType(ArkVtxoDetailsPage))
        .data;
    expect(detail.tone, ArkVtxoDetailTone.expiring);
    expect(
      find.text(
        'Less than 1008 blocks left. Renew now so this VTXO does not expire.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await mountRefreshFrame(tester, 'ark-info');
    expect(find.text('Auto-renew before expiry'), findsOneWidget);
    expect(find.text('1,008 blocks (~7 days)'), findsOneWidget);
  });

  testWidgets('Ark VTXO of an unknown state shows its state, not an expiry', (
    tester,
  ) async {
    final selected = await mountArkVariant(tester, 'ark-vtxos');
    final label = find.bySemanticsLabel(RegExp(r'^12,345 sats, '));
    expect(label, findsOneWidget);
    final text = tester.getSemantics(label).label;
    expect(text, isNot(contains('Expires')));
    expect(text, isNot(contains('Expiring')));
    expect(text, contains('Unknown'));
    // The unknown VTXO makes the total unknowable, never a partial sum.
    final summary = tester.widget<ArkVtxosPage>(find.byType(ArkVtxosPage)).data;
    expect(summary.summary?.totalSats, isNull);
    expect(find.textContaining('162,345'), findsNothing);
    expect(
      find.textContaining('150,000 SATS', findRichText: true).first,
      findsOneWidget,
    );
    // Touching it opens its own details, not those of the first VTXO.
    await tester.tap(label);
    await tester.pumpAndSettle();
    expect(selected['ark-vtxos'], 'details-unknown');
    final detail = tester
        .widget<ArkVtxoDetailsPage>(find.byType(ArkVtxoDetailsPage))
        .data;
    expect(detail.tone, ArkVtxoDetailTone.other);
    expect(detail.sats, demoArkOtherVtxoSats);
    expect(find.textContaining('12,345'), findsWidgets);
    expect(find.text('Renew'), findsNothing);
  });

  testWidgets('Ark VTXO shows the total once no VTXO is unknown', (
    tester,
  ) async {
    await mountArkVariant(tester, 'ark-vtxos', variant: 'known');
    final page = tester.widget<ArkVtxosPage>(find.byType(ArkVtxosPage)).data;
    expect(page.summary?.totalSats, demoArkVtxoSats);
    expect(page.rows, hasLength(1));
    expect(find.textContaining('150,000'), findsWidgets);
  });

  testWidgets('Ark VTXO details close through the system back', (tester) async {
    final selected = await mountArkVariant(
      tester,
      'ark-vtxos',
      variant: 'details',
    );
    expect(find.byType(ArkVtxoDetailsPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(selected['ark-vtxos'], 'all');
    expect(find.byType(ArkVtxoDetailsPage), findsNothing);
    expect(find.byType(ArkVtxosPage), findsOneWidget);
  });

  testWidgets(
    'Ark links the exact VTXO identifier and anchor and copies the anchor',
    (tester) async {
      final clipboard = _mockClipboard(tester);
      await mountArkVariant(tester, 'ark-vtxos', variant: 'details');
      expect(find.text('VTXO ID'), findsOneWidget);
      expect(find.text('Anchor point'), findsOneWidget);
      const anchor =
          '9f52dc08b371f4336f78a772bcf470ace23ae13404617ddcc0ade751a4074ef1:0';
      expect(
        find.byWidgetPredicate(
          (widget) => widget is BullValueLink && widget.value == anchor,
        ),
        findsNWidgets(2),
      );
      expect(find.bySemanticsLabel('VTXO ID, $anchor'), findsOneWidget);
      final copyAnchor = find.bySemanticsLabel('Anchor point, $anchor');
      expect(copyAnchor, findsOneWidget);
      await tester.ensureVisible(copyAnchor);
      await tester.tap(copyAnchor);
      await tester.pumpAndSettle();
      final sheet = tester.widget<BullValueSheet>(find.byType(BullValueSheet));
      expect(sheet.value, anchor);
      expect(
        sheet.actions.map((action) => action.label),
        unorderedEquals(['Share', 'View in explorer']),
      );
      await tester.tap(find.text('Copy'));
      expect(clipboard(), anchor);
      await tester.pump();
      expect(find.text('Anchor point copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await mountRefreshFrame(tester, 'ark-info');
      expect(find.text('Server public key'), findsOneWidget);
      const serverKey =
          '0279be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798';
      expect(
        find.byWidgetPredicate(
          (widget) => widget is BullValueLink && widget.value == serverKey,
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('Ark exit details close through the system back', (tester) async {
    final selected = await mountArkVariant(
      tester,
      'ark-exits',
      variant: 'details',
    );
    expect(find.byType(ArkExitDetailsPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(selected['ark-exits'], 'list');
    expect(find.byType(ArkExitsPage), findsOneWidget);
  });

  testWidgets('Ark movement details show the app SATS unit', (tester) async {
    final selected = await mountArkVariant(tester, 'ark-account');
    await tester.tap(find.text('Board'));
    await tester.pumpAndSettle();
    expect(selected['ark-account'], 'movement-details');
    expect(find.byType(ArkMovementDetailsPage), findsOneWidget);
    expect(find.text('SATS'), findsOneWidget);
    expect(find.text('+150,000'), findsOneWidget);
  });

  testWidgets('Ark movement details close through the system back', (
    tester,
  ) async {
    final selected = await mountArkVariant(
      tester,
      'ark-account',
      variant: 'movement-details',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(selected['ark-account'], 'overview');
    expect(find.byType(ArkAccountPage), findsOneWidget);
    expect(_path(tester, ArkAccountPage), '/ark/account');
  });
}

Finder _button(String label) => find.byWidgetPredicate(
  (widget) => widget is BullButton && widget.label == label,
);

Future<void> _pasteDestination(WidgetTester tester) async {
  final editor = find.byType(EditableText);
  await tester.tap(editor);
  await tester.pump();
  await tester
      .state<EditableTextState>(editor)
      .pasteText(SelectionChangedCause.toolbar);
  await tester.pumpAndSettle();
}

String _path(WidgetTester tester, Type page) =>
    GoRouterState.of(tester.element(find.byType(page))).uri.path;

String? Function() _mockClipboard(WidgetTester tester, {String? initial}) {
  var text = initial;
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      text = (call.arguments as Map<Object?, Object?>)['text'] as String?;
    }
    if (call.method == 'Clipboard.getData') return {'text': text};
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return () => text;
}

/// BIP 173's polymod, also used by Bech32m (BIP 350) with a different constant.
int _polymod(String data) {
  const alphabet = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';
  final index = data.lastIndexOf('1');
  final hrp = data.substring(0, index).codeUnits;
  var checksum = 1;
  for (final value in [
    ...hrp.map((byte) => byte >> 5),
    0,
    ...hrp.map((byte) => byte & 31),
    for (final char in data.substring(index + 1).split(''))
      alphabet.indexOf(char),
  ]) {
    expect(value, inInclusiveRange(0, 31));
    final high = checksum >> 25;
    checksum = ((checksum & 0x1ffffff) << 5) ^ value;
    if ((high & 1) != 0) checksum ^= 0x3b6a57b2;
    if ((high & 2) != 0) checksum ^= 0x26508e6d;
    if ((high & 4) != 0) checksum ^= 0x1ea119fa;
    if ((high & 8) != 0) checksum ^= 0x3d4233dd;
    if ((high & 16) != 0) checksum ^= 0x2a1462b3;
  }
  return checksum;
}
