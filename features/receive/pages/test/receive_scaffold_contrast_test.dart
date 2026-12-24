import 'package:receive_pages/receive_pages.dart'
    show ReceiveLocalizations, ReceiveScaffoldPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, MaterialApp, Scaffold;

void main() {
  Widget wrapTheme(Brightness brightness, Widget child) => MaterialApp(
    theme: testBullThemeData(brightness),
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
        Brightness.dark,
        ReceiveScaffoldPage(
          onBack: () {},
          loading: true,
          networkSelection: const SizedBox.shrink(),
          child: const SizedBox.shrink(),
        ),
      ),
    );
    final progress = find.byType(BullFadingLinearProgress);
    expect(
      tester.widget<BullFadingLinearProgress>(progress).backgroundColor,
      tester.element(progress).bull.transparent,
    );
  });
}
