import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Locale, MaterialApp, Semantics, Size, ThemeData;

void expectOneRefreshAction(WidgetTester tester) {
  final actions = tester
      .widgetList<Semantics>(find.byType(Semantics))
      .expand<CustomSemanticsAction>(
        (node) => node.properties.customSemanticsActions?.keys ?? const [],
      )
      .where((action) => action.label?.toLowerCase() == 'refresh');
  expect(actions, hasLength(1));
}

Future<void> mountArk(
  WidgetTester tester,
  Widget page, {
  Locale? locale,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: bullUiLocalizationsDelegates,
      supportedLocales: BullUiLocalizations.supportedLocales,
      home: page,
    ),
  );
}
