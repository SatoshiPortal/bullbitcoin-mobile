import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<FontWeight?> weightOf(
    WidgetTester tester, {
    required bool bold,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: bullUiExtensions(
            colors: testBullTheme,
            brightness: Brightness.light,
          ),
        ),
        home: Scaffold(
          body: BullTextLink(text: 'Change', onTap: () {}, bold: bold),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byType(BullTextLink),
        matching: find.byType(RichText),
      ),
    );
    return paragraph.text.style?.fontWeight;
  }

  testWidgets('a bold link draws its text bold', (tester) async {
    expect(await weightOf(tester, bold: true), FontWeight.w700);
    expect(await weightOf(tester, bold: false), isNot(FontWeight.w700));
  });

  testWidgets('an uppercase link draws capitals and keeps its spoken name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: bullUiExtensions(
            colors: testBullTheme,
            brightness: Brightness.light,
          ),
        ),
        home: Scaffold(
          body: BullTextLink(
            text: 'Technical details',
            onTap: () {},
            uppercase: true,
          ),
        ),
      ),
    );
    expect(find.text('TECHNICAL DETAILS'), findsOneWidget);
    expect(find.bySemanticsLabel('Technical details'), findsOneWidget);
    // Prototype `.link`: the small tracked label, not body text.
    final text = tester.widget<Text>(find.text('TECHNICAL DETAILS'));
    final label = tester.element(find.text('TECHNICAL DETAILS')).bullType;
    expect(text.style?.fontSize, label.sectionLabel.fontSize);
    expect(text.style?.letterSpacing, label.sectionLabel.letterSpacing);
    handle.dispose();
  });
}
