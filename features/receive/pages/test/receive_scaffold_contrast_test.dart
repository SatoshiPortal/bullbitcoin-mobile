import 'package:receive_pages/receive_pages.dart'
    show ReceiveLocalizations, ReceiveScaffoldPage;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

void main() {
  Widget wrapTheme(AppThemeType type, Widget child) => MaterialApp(
    theme: AppTheme.themeData(type),
    localizationsDelegates: const [
      ReceiveLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('ReceiveScaffoldPage uses transparent progress track', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapTheme(
        AppThemeType.dark,
        ReceiveScaffoldPage(
          onBack: () {},
          loading: true,
          networkSelection: const SizedBox.shrink(),
          child: const SizedBox.shrink(),
        ),
      ),
    );
    final progress = tester.widget<BullFadingLinearProgress>(
      find.byType(BullFadingLinearProgress),
    );
    expect(progress.backgroundColor, AppColors.dark.transparent);
  });
}
