import 'dart:io';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Center, EditableText, SizedBox, TextEditingController;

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
            child: BullHeroAmountField(
              controller: controller,
              code: 'CAD',
              decimals: 2,
            ),
          ),
        ),
      ),
    );
    final number = tester.getRect(find.byType(EditableText));
    final code = tester.getRect(find.text('CAD'));
    expect(code.left - number.right, lessThanOrEqualTo(BullSpacing.xs));

    // The empty field is as wide as its "0.00" hint; "20" is narrower.
    final typed = number.width;
    controller.clear();
    await tester.pump();
    expect(tester.getRect(find.byType(EditableText)).width, greaterThan(typed));
  });
}
