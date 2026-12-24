import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportLocalizations, ScanWatchOnlyPage;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

void main() {
  Widget wrapTheme(AppThemeType type, Widget child) => MaterialApp(
    theme: AppTheme.themeData(type),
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
        AppThemeType.light,
        ScanWatchOnlyPage(
          scanner: const SizedBox.expand(),
          onBack: () {},
          scannedLabel: 'xpub1234',
          onCopy: () {},
        ),
      ),
    );
    final text = tester.widget<Text>(find.text('xpub1234'));
    expect(text.style?.color, AppColors.light.onPrimaryFixed);
  });
}
