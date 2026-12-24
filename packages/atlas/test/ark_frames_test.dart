import 'package:atlas/frames/ark_demo.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullFeeSheet, BullIdentifierSheet;
import 'package:ark_pages/ark_pages.dart'
    show
        ArkBoardAmountPage,
        ArkBoardPage,
        ArkExitRequestPage,
        ArkInformationPage,
        ArkMovementDetailsPage,
        ArkOperationReviewPage,
        ArkPaymentPage,
        ArkPaymentPageStep,
        ArkReceivePage,
        ArkReviewAddressRow,
        ArkReviewFact,
        ArkReviewTable,
        ArkVtxoDetailTone,
        ArkVtxoDetailsPage,
        ArkVtxoTone,
        ArkVtxosData,
        ArkVtxosPage;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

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
    for (final sats in [1000, 25000, 150000]) {
      final invoice = demoArkInvoice(sats);
      expect(invoice, startsWith('lnbcrt${sats * 10}n1'));
      expect(_polymod(invoice), isNot(anyOf(1, 0x2bc830a3)));
    }
  });

  testWidgets('regtest Ark receive copies the actual address and invoice', (
    tester,
  ) async {
    final clipboard = _mockClipboard(tester);
    await mountRefreshFrame(tester, 'ark-receive');
    await tester.pumpAndSettle();
    await tester.tap(find.text(demoArkAddress));
    await tester.pumpAndSettle();
    expect(clipboard(), demoArkAddress);
    expect(find.text('Copied to clipboard'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Lightning'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '369');
    await tester.pumpAndSettle();
    expect(
      tester.widget<BullButton>(_button('Create request')).disabled,
      isFalse,
    );
    await tester.tap(_button('Create request'));
    await tester.pumpAndSettle();
    final rejected = tester.widget<ArkReceivePage>(find.byType(ArkReceivePage));
    expect(rejected.data.destination, isNull);
    expect(find.text('Check the destination and amount.'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '369',
    );
    await tester.enterText(find.byType(EditableText), '370');
    await tester.pumpAndSettle();
    expect(find.text('Check the destination and amount.'), findsNothing);
    expect(
      tester.widget<BullButton>(_button('Create request')).disabled,
      isFalse,
    );
    await tester.enterText(find.byType(EditableText), '25000');
    await tester.pumpAndSettle();
    await tester.tap(_button('Create request'));
    await tester.pumpAndSettle();
    final invoice = demoArkInvoice(25000);
    await tester.tap(find.text(invoice));
    await tester.pumpAndSettle();
    expect(clipboard(), invoice);
    final net = tester.widget<ArkReviewFact>(
      find.byWidgetPredicate(
        (widget) =>
            widget is ArkReviewFact && widget.label == 'Net amount (sats)',
      ),
    );
    expect(net.value, '24960');
    expect(net.detail, '~24.96 USD');
    expect(find.text('Invoice expires'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'Ark Board uses the shared review and fee sheet without submitting',
    (tester) async {
      await mountRefreshFrame(tester, 'ark-board');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '999');
      await tester.pumpAndSettle();
      expect(tester.widget<BullButton>(_button('Continue')).disabled, isTrue);
      await tester.enterText(find.byType(EditableText), '250000');
      await tester.pumpAndSettle();
      expect(tester.widget<BullButton>(_button('Continue')).disabled, isFalse);
      expect(find.text('Insufficient funds, including fees.'), findsNothing);
      await tester.tap(_button('Continue'));
      await tester.pumpAndSettle();
      expect(find.byType(ArkBoardAmountPage), findsOneWidget);
      expect(find.text('Insufficient funds, including fees.'), findsOneWidget);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        isEmpty,
      );
      expect(tester.widget<BullButton>(_button('Continue')).disabled, isTrue);
      await tester.enterText(find.byType(EditableText), '25000');
      await tester.pumpAndSettle();
      await tester.tap(_button('Continue'));
      await tester.pumpAndSettle();
      expect(find.byType(ArkBoardPage), findsOneWidget);
      final board = tester.widget<ArkBoardPage>(find.byType(ArkBoardPage));
      expect(board.data.review?.amount, '24,960');
      expect(find.text('−25,500 sats'), findsOneWidget);
      await tester.tap(find.text('−540 sats'));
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

  testWidgets('Ark payment pastes from clipboard and confirms in place', (
    tester,
  ) async {
    _mockClipboard(tester, initial: demoArkAddress);
    await mountRefreshFrame(tester, 'ark-pay');
    await tester.pumpAndSettle();
    await tester.tap(_button('Paste'));
    await tester.pumpAndSettle();
    ArkPaymentPage payment() => tester.widget(find.byType(ArkPaymentPage));
    expect(payment().data.destination, demoArkAddress);
    await tester.tap(_button('Continue'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '329');
    await tester.pumpAndSettle();
    await tester.tap(_button('Continue'));
    await tester.pumpAndSettle();
    expect(payment().data.step, ArkPaymentPageStep.amount);
    expect(payment().data.failure, isNotNull);
    await tester.enterText(find.byType(EditableText), '330');
    await tester.pumpAndSettle();
    await tester.tap(_button('Continue'));
    await tester.pumpAndSettle();
    expect(payment().data.step, ArkPaymentPageStep.review);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '15000');
    await tester.pumpAndSettle();
    await tester.tap(_button('Continue'));
    await tester.pumpAndSettle();
    expect(payment().data.step, ArkPaymentPageStep.review);
    expect(find.text('−15,040 sats'), findsOneWidget);
    expect(find.byType(ArkReviewAddressRow), findsOneWidget);
    await tester.tap(_button('Confirm'));
    await tester.pumpAndSettle();
    expect(_path(tester, ArkPaymentPage), '/ark/pay');
    expect(payment().data.step, ArkPaymentPageStep.review);
    expect(find.text('Atlas fixture only'), findsNothing);
  });

  testWidgets('Ark operation review previews the internal Bitcoin transfer', (
    tester,
  ) async {
    await mountRefreshFrame(tester, 'ark-review');
    await tester.pumpAndSettle();
    final review = tester.widget<ArkOperationReviewPage>(
      find.byType(ArkOperationReviewPage),
    );
    expect(review.copy.title, 'Send');
    expect(review.data.rows, isEmpty);
    expect(find.byType(ArkReviewTable), findsOneWidget);
    final recipient = tester.widget<ArkReviewAddressRow>(
      find.byType(ArkReviewAddressRow),
    );
    expect(recipient.address, matches(RegExp(r'^bcrt1q[0-9ac-hj-np-z]{38}$')));
    expect(_polymod(recipient.address), isNot(anyOf(1, 0x2bc830a3)));
    expect(recipient.onExplorer, isNull);
    expect(find.text('−25,040 sats'), findsOneWidget);
    await tester.tap(_button('Confirm'));
    await tester.pumpAndSettle();
    expect(_path(tester, ArkOperationReviewPage), '/ark/review');
  });

  testWidgets(
    'Ark exit deducts the claim fee but not the reserve broadcast fee',
    (tester) async {
      await mountRefreshFrame(tester, 'ark-exit-request');
      final request = tester.widget<ArkExitRequestPage>(
        find.byType(ArkExitRequestPage),
      );
      expect(request.data.fees.total, '1,200 sats');
      expect(request.data.fees.breakdown, (
        broadcast: '800 sats',
        claim: '400 sats',
        net: '149,600 sats',
      ));
    },
  );

  testWidgets('Ark VTXO applies the default regtest renewal threshold', (
    tester,
  ) async {
    await mountRefreshFrame(tester, 'ark-vtxos');
    final page = find.byType(ArkVtxosPage);
    ArkVtxosData list() => tester.widget<ArkVtxosPage>(page).data;
    expect(list().rows.single.tone, ArkVtxoTone.expiring);
    expect(
      list().rows.single.semantics,
      '150,000 sats, Expiring · in ~2 days. Show details',
    );
    expect(
      list().filters.map((item) => item.label),
      containsAll(['Active 0', 'Expiring 1']),
    );
    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Expiring 1'));
    await tester.pumpAndSettle();
    expect(list().rows, hasLength(1));
    await tester.tap(find.text('150,000 sats').last);
    await tester.pumpAndSettle();
    final detail = tester
        .widget<ArkVtxoDetailsPage>(find.byType(ArkVtxoDetailsPage))
        .data;
    expect(detail.tone, ArkVtxoDetailTone.expiring);
    expect(detail.noteWarning, isTrue);
    expect(
      detail.note,
      'Less than 1008 blocks left. Renew now so this VTXO does not expire.',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await mountRefreshFrame(tester, 'ark-info');
    final info = tester.widget<ArkInformationPage>(
      find.byType(ArkInformationPage),
    );
    final rows = info.data.sections.expand((section) => section.rows);
    expect(
      rows
          .singleWhere((row) => row.label == 'Auto-renew before expiry')
          .displayValue,
      '1,008 blocks (~7 days)',
    );
  });

  testWidgets(
    'Ark keeps exact identifier truncation and copies the VTXO anchor',
    (tester) async {
      final clipboard = _mockClipboard(tester);
      await mountRefreshFrame(tester, 'ark-vtxos');
      await tester.tap(find.text('150,000 sats').last);
      await tester.pumpAndSettle();
      final details = tester.widget<ArkVtxoDetailsPage>(
        find.byType(ArkVtxoDetailsPage),
      );
      final id = details.data.rows.singleWhere((row) => row.label == 'VTXO ID');
      expect(id.displayValue, '9f52dc08…4ef1:0');
      expect(id.copyValue, endsWith('074ef1:0'));
      final anchor = details.data.rows.singleWhere(
        (row) => row.label == 'Anchor point',
      );
      expect(anchor.displayValue, id.displayValue);
      expect(anchor.copyValue, id.copyValue);
      final copyAnchor = find.bySemanticsLabel(
        'Anchor point: ${anchor.displayValue}',
      );
      await tester.ensureVisible(copyAnchor);
      await tester.tap(copyAnchor);
      await tester.pumpAndSettle();
      final sheet = tester.widget<BullIdentifierSheet>(
        find.byType(BullIdentifierSheet),
      );
      expect(sheet.value, id.copyValue);
      expect(sheet.onShare, isNotNull);
      expect(sheet.onExplorer, isNotNull);
      await tester.tap(_button('Copy'));
      expect(clipboard(), id.copyValue);
      await tester.pump();
      expect(find.text('Anchor point copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await mountRefreshFrame(tester, 'ark-info');
      final info = tester.widget<ArkInformationPage>(
        find.byType(ArkInformationPage),
      );
      final rows = info.data.sections.expand((section) => section.rows);
      expect(
        rows
            .singleWhere((row) => row.label == 'Server public key')
            .displayValue,
        '0279be…f81798',
      );
    },
  );

  testWidgets('Ark movement details show the app SATS unit', (tester) async {
    await mountRefreshFrame(tester, 'ark-account');
    await tester.tap(find.text('Board'));
    await tester.pumpAndSettle();
    final movement = tester.widget<ArkMovementDetailsPage>(
      find.byType(ArkMovementDetailsPage),
    );
    expect(movement.data.unit, 'SATS');
  });
}

Finder _button(String label) => find.byWidgetPredicate(
  (widget) => widget is BullButton && widget.label == label,
);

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
