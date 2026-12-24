import 'package:receive_pages/receive_pages.dart'
    show ReceiveLocalizations, ReceiveScaffoldPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart' show testBullTheme;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, Colors, MaterialApp, Scaffold, ThemeData;

void main() {
  Widget wrapOledTheme(Widget child) => MaterialApp(
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: Colors.black,
      extensions: bullUiExtensions(
        colors: testBullTheme.copyWith(background: Colors.black),
        brightness: Brightness.dark,
      ),
    ),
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
      wrapOledTheme(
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
    expect(progress.backgroundColor, Colors.transparent);
  });
}
