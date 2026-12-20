import 'dart:io';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show InkWell;
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  setUpAll(() async {
    final font = [
      File('assets/fonts/GolosText.ttf'),
      File('../../assets/fonts/GolosText.ttf'),
    ].firstWhere((file) => file.existsSync());
    await (FontLoader(
      'Golos Text',
    )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
  });

  group('BullTabMenuVerticalButton', () {
    Color? backgroundOf(WidgetTester tester) {
      final container = tester.widget<Container>(
        find
            .ancestor(
              of: find.byType(InkWell),
              matching: find.byType(Container),
            )
            .first,
      );
      return (container.decoration! as BoxDecoration).color;
    }

    testWidgets('renders the title and fires onTap', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        wrapWithTheme(
          BullTabMenuVerticalButton(title: 'Import', onTap: () => taps++),
        ),
      );

      await tester.tap(find.text('Import'));

      expect(taps, 1);
      expect(backgroundOf(tester), testBullTheme.surface);
    });

    testWidgets('greys out the row when onTap is null', (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(
          const BullTabMenuVerticalButton(title: 'Import', onTap: null),
        ),
      );

      expect(backgroundOf(tester), testBullTheme.border);
    });

    testWidgets('shows the leading icon when given', (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(
          BullTabMenuVerticalButton(
            title: 'Import',
            icon: const Text('icon'),
            onTap: () {},
          ),
        ),
      );

      expect(find.text('icon'), findsOneWidget);
    });

    for (final (language, label) in [
      ('bn', '- শুধুমাত্র পর্যবেক্ষণ ওয়ালেট আমদানি করুন'),
      ('it', 'Portafoglio in sola lettura (watch-only)'),
    ]) {
      testWidgets('wraps the $language import label at 390 dp', (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          wrapWithTheme(
            Padding(
              padding: const EdgeInsets.all(16),
              child: BullTabMenuVerticalButton(title: label, onTap: () {}),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        final text = tester.getRect(find.text(label));
        final row = tester.getRect(find.byType(InkWell));
        expect(row.contains(text.topLeft), isTrue);
        expect(text.right, lessThan(row.right));
        expect(text.height, greaterThan(24));
      });
    }
  });
}
