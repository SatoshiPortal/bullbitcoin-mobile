import 'package:exchange_pages/exchange_pages.dart'
    show SupportChatAttachmentChip;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget chip({required bool enabled, required VoidCallback onTap}) =>
      wrapWithTheme(
        Center(
          child: SupportChatAttachmentChip(
            icon: Icons.picture_as_pdf_outlined,
            label: 'statement.pdf',
            isUser: false,
            enabled: enabled,
            onTap: onTap,
          ),
        ),
      );

  testWidgets('an opening attachment keeps its size and stays a button', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      var taps = 0;
      await tester.pumpWidget(chip(enabled: true, onTap: () => taps++));
      final idle = tester.getSize(find.byType(SupportChatAttachmentChip));
      await tester.tap(find.byType(SupportChatAttachmentChip));
      expect(taps, 1);

      await tester.pumpWidget(chip(enabled: false, onTap: () => taps++));
      await tester.tap(find.byType(SupportChatAttachmentChip));

      expect(taps, 1, reason: 'a busy chip ignores taps');
      expect(tester.getSize(find.byType(SupportChatAttachmentChip)), idle);
      expect(idle.height, greaterThanOrEqualTo(48));
      expect(
        tester.getSemantics(find.bySemanticsLabel('statement.pdf')),
        matchesSemantics(
          label: 'statement.pdf',
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
        ),
      );
    } finally {
      semantics.dispose();
    }
  });
}
