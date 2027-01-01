import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullAmountInput, BullAmountText;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart'
    show MediaQuery, MediaQueryData, Size, TextScaler;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show EditableText, EditableTextState, SelectionChangedCause, ValueChanged;

import 'ark_test_app.dart';

void main() {
  ArkBoardAmountPage page({
    String input = '100',
    ValueChanged<String>? onEdit,
    String? failure,
  }) => ArkBoardAmountPage(
    data: ArkBoardAmountData(
      availableSats: BigInt.from(200000),
      hidden: false,
      issue: null,
      input: input,
      amountError: null,
      minimumSats: 1000,
      failure: failure,
      minimumMissed: false,
      busy: false,
      inputDisabled: false,
      unavailable: false,
    ),
    fiat: const ArkFiat(value: 1, currencyCode: 'USD'),
    onBack: () {},
    onContinue: () {},
    onEdit: onEdit ?? (_) {},
  );

  testWidgets('board forwards consecutive edits before the host rebuilds', (
    tester,
  ) async {
    final changes = <String>[];
    await mountArk(tester, page(onEdit: changes.add));
    await tester.showKeyboard(find.byType(EditableText));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '1000'),
    );
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '100'),
    );
    expect(changes, ['1000', '100']);
  });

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
    final available = tester.widget<BullAmountText>(
      find.byType(BullAmountText),
    );
    expect(available.amount, '200,000');
    expect(available.unit, 'sats');
    expect(find.bySemanticsLabel('200,000 sats'), findsOneWidget);
    final field = find.byType(BullAmountInput);
    expect(tester.widget<BullAmountInput>(field).hero, isTrue);
    expect(find.text('AMOUNT TO MOVE'), findsNothing);
    expect(find.text('AMOUNT'), findsNothing);
    expect(find.text('Minimum: 1,000 sats'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BullAmountText),
        matching: find.text('Minimum: 1,000 sats'),
      ),
      findsNothing,
    );
    expect(find.text('≈ 1.00 USD'), findsOneWidget);
    expect(find.bySemanticsLabel('Continue'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Continue'));
    expect(actions, 1);
  });

  testWidgets('board accepts a pasted sats amount as raw digits', (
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
      if (call.method == 'Clipboard.getData') return {'text': '12345'};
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

  testWidgets(
    'board: a grouped paste is refused and keeps the previous amount',
    (tester) async {
      final changes = <String>[];
      await mountArk(tester, page(onEdit: changes.add));
      await tester.enterText(find.byType(EditableText), '42');
      await pasteArkAmount(tester, '12,345');
      expect(changes, ['42']);
      expect(
        tester
            .widget<BullAmountInput>(find.byType(BullAmountInput))
            .amountController
            .text,
        '42',
      );
    },
  );

  testWidgets(
    'board keeps the focused amount above Continue through rejection',
    (tester) async {
      await mountArk(tester, page(), size: arkKeyboardViewport);
      await tester.showKeyboard(find.byType(EditableText));
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      await tester.pumpAndSettle();
      expectArkAmountAboveAction(tester, 'Continue');
      await mountArk(
        tester,
        page(failure: 'Board rejected'),
        size: arkKeyboardViewport,
      );
      await tester.pumpAndSettle();
      expect(find.text('Board rejected'), findsOneWidget);
      expectArkAmountAboveAction(tester, 'Continue');
    },
  );

  testWidgets('board amount does not overflow at 320dp x 1.3 with max supply', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await mountArk(
      tester,
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: ArkBoardAmountPage(
          data: ArkBoardAmountData(
            availableSats: BigInt.from(2100000000000000),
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
          onContinue: () {},
          onEdit: (_) {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(BullAmountText), findsOneWidget);
  });
}
