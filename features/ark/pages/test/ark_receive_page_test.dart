import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountInput, BullAmountUnitToggle, BullValueSheet;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show EditableText, ValueChanged;
import 'package:primitives/primitives.dart' show BitcoinUnit;

import 'ark_test_app.dart';

void main() {
  ArkReceivePage lightning({
    bool loading = false,
    ArkRequestFailure? failure,
    ValueChanged<String>? onAmount,
  }) => ArkReceivePage(
    data: ArkReceiveData(
      lightning: true,
      loading: loading,
      destination: null,
      destinationKind: null,
      failure: failure,
      hidden: false,
    ),
    amountInput: ArkReceiveAmountField(
      input: '25000',
      readOnly: loading,
      equivalent: const ArkFiat(value: 25, currencyCode: 'USD'),
      onAmountChanged: onAmount ?? (_) {},
    ),
    onBack: () {},
    onSelect: (_) {},
    onGenerate: () {},
  );

  testWidgets(
    'a failed invoice preserves the selected denomination and editor',
    (tester) async {
      final unit = find.byType(BullAmountUnitToggle);
      final editor = find.byType(EditableText);
      await mountArk(tester, lightning());
      await tester.tap(unit);
      await tester.pump();
      expect(tester.widget<BullAmountUnitToggle>(unit).unit, BitcoinUnit.btc);
      await tester.showKeyboard(editor);
      final focus = tester.widget<EditableText>(editor).focusNode;
      expect(focus.hasFocus, isTrue);
      await mountArk(tester, lightning(loading: true));
      await mountArk(tester, lightning(failure: const ArkRequestRejected()));
      expect(tester.widget<BullAmountUnitToggle>(unit).unit, BitcoinUnit.btc);
      expect(tester.widget<EditableText>(editor).focusNode, same(focus));
      expect(focus.hasFocus, isTrue);
    },
  );

  testWidgets(
    'Lightning amount uses hero input without boxed label and one approximation sign',
    (tester) async {
      await mountArk(
        tester,
        ArkReceivePage(
          data: const ArkReceiveData(
            lightning: true,
            loading: false,
            destination: null,
            destinationKind: null,
            failure: null,
            hidden: false,
          ),
          amountInput: ArkReceiveAmountField(
            input: '25000',
            readOnly: false,
            equivalent: const ArkFiat(value: 25, currencyCode: 'USD'),
            onAmountChanged: (_) {},
          ),
          onBack: () {},
          onSelect: (_) {},
          onGenerate: null,
        ),
      );
      final input = tester.widget<BullAmountInput>(
        find.byType(BullAmountInput),
      );
      expect(input.hero, isTrue);
      expect(find.text('AMOUNT'), findsNothing);
      expect(find.text('Amount'), findsNothing);
      expect(find.byType(EditableText), findsOneWidget);
      expect(find.text('≈ 25.00 USD'), findsOneWidget);
      expect(find.textContaining('≈ ~'), findsNothing);
    },
  );

  testWidgets(
    'generating a Lightning invoice allows a display-only unit switch',
    (tester) async {
      final changes = <String>[];
      await mountArk(tester, lightning(loading: true, onAmount: changes.add));
      final editor = find.byType(EditableText);
      final unit = find.byType(BullAmountUnitToggle);
      expect(tester.widget<EditableText>(editor).readOnly, isTrue);
      expect(tester.widget<BullAmountUnitToggle>(unit).unit, BitcoinUnit.sats);
      await tester.tap(unit);
      await tester.pump();
      expect(tester.widget<BullAmountUnitToggle>(unit).unit, BitcoinUnit.btc);
      expect(tester.widget<EditableText>(editor).controller.text, '0.00025');
      expect(
        tester
            .widget<BullAmountInput>(find.byType(BullAmountInput))
            .amountController
            .text,
        '25000',
      );
      expect(changes, isEmpty);
    },
  );

  testWidgets(
    'receive keeps the focused amount above Generate through rejection',
    (tester) async {
      await mountArk(tester, lightning(), size: arkKeyboardViewport);
      await tester.showKeyboard(find.byType(EditableText));
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      await tester.pumpAndSettle();
      expectArkAmountAboveAction(tester, 'Create request');
      await mountArk(
        tester,
        lightning(failure: const ArkRequestFailed('Invoice rejected')),
        size: arkKeyboardViewport,
      );
      await tester.pumpAndSettle();
      expect(find.text('Invoice rejected'), findsOneWidget);
      expectArkAmountAboveAction(tester, 'Create request');
    },
  );

  for (final grouped in [false, true]) {
    testWidgets(
      grouped
          ? 'receive: a grouped paste is refused and keeps the previous amount'
          : 'receive accepts a pasted sats amount as raw digits',
      (tester) async {
        final changes = <String>[];
        await mountArk(tester, lightning(onAmount: changes.add));
        await tester.enterText(find.byType(EditableText), '42');
        await pasteArkAmount(tester, grouped ? '12,345' : '12345');
        expect(changes, grouped ? ['42'] : ['42', '12345']);
        expect(
          tester
              .widget<BullAmountInput>(find.byType(BullAmountInput))
              .amountController
              .text,
          grouped ? '42' : '12345',
        );
      },
    );
  }

  testWidgets(
    'receive displays a labelled QR, opens its address and copies it',
    (tester) async {
      final copied = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text']);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await mountArk(
        tester,
        ArkReceivePage(
          data: const ArkReceiveData(
            lightning: false,
            loading: false,
            destination: 'atlas-demo-address',
            destinationKind: ArkReceiveDestinationKind.ark,
            failure: null,
            hidden: false,
          ),
          amountInput: null,
          onBack: () {},
          onSelect: (_) {},
          onGenerate: null,
        ),
      );
      expect(find.bySemanticsLabel('Ark address'), findsOneWidget);
      final address = find.bySemanticsLabel('Address, atlas-demo-address');
      expect(address, findsOneWidget);
      await tester.longPress(address);
      expect(copied, ['atlas-demo-address']);
      await tester.pump(const Duration(seconds: 5));
      await tester.tap(address);
      await tester.pumpAndSettle();
      expect(
        tester.widget<BullValueSheet>(find.byType(BullValueSheet)).value,
        'atlas-demo-address',
      );
    },
  );

  testWidgets('receive formats the invoice facts from raw values', (
    tester,
  ) async {
    final expiry = DateTime.utc(2026, 12, 20, 19, 8);
    await mountArk(
      tester,
      ArkReceivePage(
        data: ArkReceiveData(
          lightning: true,
          loading: false,
          destination: 'lnbcrt-demo-invoice',
          destinationKind: ArkReceiveDestinationKind.lightning,
          failure: null,
          hidden: false,
          feeSats: 40,
          netSats: 124960,
          netFiat: const ArkFiat(value: 124.96, currencyCode: 'USD'),
          expiresAt: expiry,
        ),
        amountInput: null,
        onBack: () {},
        onSelect: (_) {},
        onGenerate: null,
      ),
    );
    expect(
      find.bySemanticsLabel('Invoice, lnbcrt-demo-invoice'),
      findsOneWidget,
    );
    expect(find.text('40'), findsOneWidget);
    expect(find.text('124960'), findsOneWidget);
    expect(find.text('~124.96 USD'), findsOneWidget);
    expect(find.text(expiry.toLocal().toString()), findsOneWidget);
  });

  testWidgets('hidden amounts mask the fee, the net amount and its fiat', (
    tester,
  ) async {
    await mountArk(
      tester,
      ArkReceivePage(
        data: const ArkReceiveData(
          lightning: true,
          loading: false,
          destination: 'lnbcrt-demo-invoice',
          destinationKind: ArkReceiveDestinationKind.lightning,
          failure: null,
          hidden: true,
          feeSats: 40,
          netSats: 124960,
          netFiat: ArkFiat(value: 124.96, currencyCode: 'USD'),
        ),
        amountInput: null,
        onBack: () {},
        onSelect: (_) {},
        onGenerate: null,
      ),
    );
    expect(
      find.bySemanticsLabel('Invoice, lnbcrt-demo-invoice'),
      findsOneWidget,
    );
    expect(find.text('40'), findsNothing);
    expect(find.textContaining('124960'), findsNothing);
    expect(find.textContaining('124.96'), findsNothing);
    expect(find.text('••••'), findsNWidgets(2));
  });
}
