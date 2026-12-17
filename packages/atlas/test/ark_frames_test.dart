import 'package:atlas/frames/ark_demo.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton, BullFeeSheet;
import 'package:bull_ui/pages.dart';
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
    await tester.enterText(find.byType(EditableText), '25000');
    await tester.pumpAndSettle();
    await tester.tap(_button('Create request'));
    await tester.pumpAndSettle();
    final invoice = demoArkInvoice(25000);
    await tester.tap(find.text(invoice));
    await tester.pumpAndSettle();
    expect(clipboard(), invoice);
    expect(find.text('Net amount (sats)'), findsOneWidget);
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
      await tester.enterText(find.byType(EditableText), '25000');
      await tester.pumpAndSettle();
      await tester.tap(_button('Continue'));
      await tester.pumpAndSettle();
      expect(find.byType(ArkBoardPage), findsOneWidget);
      expect(find.text('−25,540 sats'), findsOneWidget);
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
