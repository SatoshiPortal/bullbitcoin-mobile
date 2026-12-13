import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons, Text;
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  group('BullSettingsEntryItem', () {
    testWidgets('draws the leading widget instead of the icon', (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(
          const BullSettingsEntryItem(
            icon: Icons.code,
            title: 'Source code',
            leading: SizedBox(key: ValueKey('glyph')),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('glyph')), findsOneWidget);
      expect(find.byIcon(Icons.code), findsNothing);
    });

    testWidgets('keeps the icon without a leading widget', (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(
          const BullSettingsEntryItem(
            icon: Icons.code,
            title: 'Source code',
            subtitle: 'View the repository',
          ),
        ),
      );

      expect(find.byIcon(Icons.code), findsOneWidget);
      final context = tester.element(find.byType(BullSettingsEntryItem));
      final subtitle = tester.widget<Text>(find.text('View the repository'));
      expect(
        subtitle.style,
        context.bullType.caption.copyWith(color: context.bull.textMuted),
      );
      final chevron = tester.widget<BullGlyph>(find.byType(BullGlyph));
      expect(chevron.shape, BullGlyphShape.chevronRight);
      expect(chevron.color, context.bull.textMuted);
      expect(chevron.size, 20);
    });
  });
}
