import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/semantics.dart' show SemanticsFlag;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

void main() {
  testWidgets('only a toggle exposes a selected state', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      wrapWithTheme(
        BullActionBar(
          onScene: true,
          items: [
            BullActionBarItem(
              label: 'Action',
              icon: Icons.sync,
              onPressed: () {},
            ),
            BullActionBarItem(
              label: 'On',
              icon: Icons.ac_unit,
              selected: true,
              onPressed: () {},
            ),
            BullActionBarItem(
              label: 'Off',
              icon: Icons.ac_unit,
              selected: false,
              onPressed: () {},
            ),
          ],
        ),
      ),
    );

    expect(
      tester
          .getSemantics(find.text('Action'))
          // ignore: deprecated_member_use
          .hasFlag(SemanticsFlag.hasSelectedState),
      isFalse,
    );
    expect(
      tester.getSemantics(find.text('On')),
      matchesSemantics(
        label: 'On',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
        hasEnabledState: true,
        isEnabled: true,
      ),
    );
    expect(
      tester.getSemantics(find.text('Off')),
      matchesSemantics(
        label: 'Off',
        isButton: true,
        hasSelectedState: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
        hasEnabledState: true,
        isEnabled: true,
      ),
    );
    handle.dispose();
  });
}
