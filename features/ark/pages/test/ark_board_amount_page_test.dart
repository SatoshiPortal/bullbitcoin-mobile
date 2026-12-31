import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountInput, BullFieldAction, BullTypographyX;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show EditableText, EditableTextState, SelectionChangedCause;

import 'ark_test_app.dart';

void main() {
  testWidgets('board amount shows the available funds and names Continue', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkBoardAmountPage(
        data: ArkBoardAmountData(
          availableSats: BigInt.from(200000),
          hidden: false,
          issue: null,
          input: '1000',
          amountError: null,
          minimumSats: 1000,
          failure: null,
          minimumMissed: false,
          busy: false,
          inputDisabled: false,
          unavailable: false,
        ),
        fiat: const ArkFiat(value: 1, currencyCode: 'USD'),
        onBack: () {},
        onContinue: () => actions++,
        onEdit: (_) {},
      ),
    );
    expect(find.text('200,000 sats'), findsOneWidget);
    final field = find.byType(BullAmountInput);
    final caption = find.text('AMOUNT TO MOVE');
    final amount = find.byType(EditableText);
    final captionRect = tester.getRect(caption);
    expect(tester.getRect(field).contains(captionRect.center), isTrue);
    expect(captionRect.bottom, lessThan(tester.getTopLeft(amount).dy));
    expect(captionRect.left, tester.getTopLeft(amount).dx);
    final context = tester.element(field);
    expect(
      tester.widget<EditableText>(amount).style.fontSize,
      context.bullType.body.fontSize,
    );
    expect(
      find.descendant(of: field, matching: find.byType(BullFieldAction)),
      findsOneWidget,
    );
    expect(find.text('Minimum: 1,000 sats'), findsOneWidget);
    for (final text in ['Minimum: 1,000 sats', '≈ 1.00 USD']) {
      expect(
        tester.getTopLeft(find.text(text)).dx,
        tester.getTopLeft(field).dx,
      );
    }
    expect(find.bySemanticsLabel('Continue'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Continue'));
    expect(actions, 1);
  });

  testWidgets('board accepts a pasted grouped sats amount as raw digits', (
    tester,
  ) async {
    final changes = <String>[];
    await mountArk(
      tester,
      ArkBoardAmountPage(
        data: ArkBoardAmountData(
          availableSats: BigInt.from(200000),
          hidden: false,
          issue: null,
          input: '',
          amountError: null,
          minimumSats: 1000,
          failure: null,
          minimumMissed: false,
          busy: false,
          inputDisabled: false,
          unavailable: false,
        ),
        fiat: null,
        onBack: () {},
        onContinue: () {},
        onEdit: changes.add,
      ),
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': '12,345'};
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final editor = find.byType(EditableText);
    await tester.tap(editor);
    await tester.pump();
    await tester
        .state<EditableTextState>(editor)
        .pasteText(SelectionChangedCause.toolbar);
    await tester.pump();
    expect(
      tester
          .widget<BullAmountInput>(find.byType(BullAmountInput))
          .amountController
          .text,
      '12345',
    );
    expect(changes, ['12345']);
  });
}
