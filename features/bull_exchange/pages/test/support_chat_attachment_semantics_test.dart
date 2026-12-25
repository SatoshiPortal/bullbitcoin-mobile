import 'package:bull_ui/testing.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show SupportChatAttachmentChip;
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('only an enabled attachment exposes the semantic tap action', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(Brightness.light),
          home: Scaffold(
            body: Column(
              children: [
                SupportChatAttachmentChip(
                  icon: Icons.attach_file,
                  label: 'statement.pdf',
                  isUser: false,
                  onTap: () {},
                ),
                SupportChatAttachmentChip(
                  icon: Icons.attach_file,
                  label: 'opening.pdf',
                  isUser: false,
                  enabled: false,
                  onTap: () {},
                ),
                const SupportChatAttachmentChip(
                  icon: Icons.attach_file,
                  label: 'sent.pdf',
                  isUser: true,
                ),
              ],
            ),
          ),
        ),
      );

      bool exposesTap(String label) => tester
          .getSemantics(find.bySemanticsLabel(label))
          .getSemanticsData()
          .hasAction(SemanticsAction.tap);

      expect(exposesTap('statement.pdf'), isTrue);
      expect(exposesTap('opening.pdf'), isFalse);
      expect(exposesTap('sent.pdf'), isFalse);
    } finally {
      semantics.dispose();
    }
  });
}
