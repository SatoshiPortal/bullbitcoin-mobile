import 'dart:io';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Center,
        EditableText,
        EditableTextState,
        FocusNode,
        SizedBox,
        TextEditingController,
        TextSelection;

void main() {
  // The real faces: the placeholder test font draws every glyph alike, which
  // hides how much wider the "0.00" hint is than typed digits.
  setUpAll(() async {
    for (final (family, file) in [
      (BullTypography.brandFamily, 'BebasNeue-Regular.ttf'),
      (BullTypography.fontFamily, 'GolosText.ttf'),
    ]) {
      final font = [
        File('assets/fonts/$file'),
        File('../../assets/fonts/$file'),
      ].firstWhere((candidate) => candidate.existsSync());
      await (FontLoader(
        family,
      )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
    }
  });

  testWidgets('the code sits right after a typed amount, not after the hint', (
    tester,
  ) async {
    final controller = TextEditingController(text: '20');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      wrapWithTheme(
        Center(
          child: SizedBox(
            width: 390,
            child: BullAmountInput.quoted(
              amountController: controller,
              code: 'CAD',
              decimals: 2,
            ),
          ),
        ),
      ),
    );
    final editor = find.byType(EditableText);
    final render = tester.state<EditableTextState>(editor).renderEditable;
    final digits = render
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 2),
        )
        .single;
    final numberEnd = render.localToGlobal(Offset(digits.right, 0)).dx;
    final code = tester.getRect(find.text('CAD'));
    expect(code.left - numberEnd, closeTo(BullSpacing.xxs, 1));

    // The unit follows the wider "0.00" hint without resizing the field.
    final typed = tester.getSize(editor).width;
    controller.clear();
    await tester.pump();
    expect(tester.getSize(editor).width, typed);
    expect(tester.getTopLeft(find.text('CAD')).dx, greaterThan(code.left));
  });

  testWidgets('a quoted amount groups on blur without changing its draft', (
    tester,
  ) async {
    final controller = TextEditingController(text: '25000');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    final edits = <String>[];
    await tester.pumpWidget(
      wrapWithTheme(
        BullAmountInput.quoted(
          amountController: controller,
          code: 'sats',
          decimals: 0,
          equivalent: '≈ 25.00 USD',
          focusNode: focus,
          onRawChanged: edits.add,
        ),
      ),
    );
    final editor = find.byType(EditableText);
    String shown() => tester.widget<EditableText>(editor).controller.text;
    expect(shown(), '25,000');
    expect(controller.text, '25000');
    expect(edits, isEmpty);
    expect(
      tester.getTopLeft(find.text('≈ 25.00 USD')).dx,
      tester.getTopLeft(find.byType(BullAmountInput)).dx,
    );
    await tester.tap(editor);
    await tester.pump();
    expect(shown(), '25000');
    await tester.enterText(editor, '50000');
    expect(controller.text, '50000');
    expect(edits, ['50000']);
    focus.unfocus();
    await tester.pump();
    expect(shown(), '50,000');
    expect(controller.text, '50000');
    expect(edits, ['50000']);
  });
}
