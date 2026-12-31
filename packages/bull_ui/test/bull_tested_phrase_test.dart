import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget page({bool reduced = false}) => MaterialApp(
    theme: AppTheme.themeData(AppThemeType.dark),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: const Material(
        child: SingleChildScrollView(
          child: BullTestedPhrase(status: 'Tested', description: 'All good'),
        ),
      ),
    ),
  );

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('The status shows once the last word is lit, then all rests', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(page());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('TESTED').hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(find.text('TESTED').hitTestable(), findsOneWidget);
    expect(find.text('All good').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('Reduced motion shows the result without moving', (tester) async {
    phone(tester);
    await tester.pumpWidget(page(reduced: true));
    expect(find.text('TESTED').hitTestable(), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
