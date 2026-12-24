import 'package:bull_ui/testing.dart' show testBullThemeData;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, MaterialApp, Size;
import 'package:signers_pages/signers_pages.dart' show SignersLocalizations;

Future<void> mountSigner(
  WidgetTester tester,
  Widget page, {
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: testBullThemeData(Brightness.light),
      localizationsDelegates: const [
        SignersLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      supportedLocales: BullUiLocalizations.supportedLocales,
      locale: locale,
      home: page,
    ),
  );
}

Future<void> expectSignerTapTargets(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
}

/// A failed operation announces its title and stops the progress bar.
void expectFailedStatus(WidgetTester tester, String title) {
  expect(
    tester.getSemantics(find.text(title)),
    matchesSemantics(label: title, isLiveRegion: true),
  );
  expect(
    tester
        .widget<BullFadingLinearProgress>(find.byType(BullFadingLinearProgress))
        .trigger,
    isFalse,
  );
}
