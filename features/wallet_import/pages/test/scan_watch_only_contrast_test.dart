import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportLocalizations, ScanWatchOnlyPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, MaterialApp, Scaffold;

void main() {
  Widget wrapTheme(Brightness brightness, Widget child) => MaterialApp(
    theme: testBullThemeData(brightness),
    localizationsDelegates: const [
      ImportLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('ScanWatchOnlyPage renders scanned label with onDark styling', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapTheme(
        Brightness.light,
        ScanWatchOnlyPage(
          scanner: const SizedBox.expand(),
          onBack: () {},
          scannedLabel: 'xpub1234',
          onCopy: () {},
        ),
      ),
    );
    final text = find.text('xpub1234');
    expect(
      tester.widget<Text>(text).style?.color,
      tester.element(text).bull.onPrimaryFixed,
    );
  });
}
