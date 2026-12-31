import 'package:ark_pages/ark_pages.dart' show ArkLocalizations;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart'
    show
        EditableText,
        EditableTextState,
        Locale,
        MaterialApp,
        SelectionChangedCause,
        Semantics,
        SingleChildScrollView,
        Size,
        ThemeData;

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
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      locale: locale,
      localizationsDelegates: [
        ArkLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      supportedLocales: BullUiLocalizations.supportedLocales,
      home: page,
    ),
  );
}

const arkKeyboardViewport = Size(320, 480);

void expectArkAmountAboveAction(WidgetTester tester, String action) {
  final editor = find.byType(EditableText);
  final viewport = find.ancestor(
    of: editor,
    matching: find.byType(SingleChildScrollView),
  );
  expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isTrue);
  final field = tester.getRect(editor);
  final visible = tester.getRect(viewport);
  final button = tester.getRect(find.bySemanticsLabel(action));
  expect(field.top, greaterThanOrEqualTo(visible.top));
  expect(field.bottom, lessThanOrEqualTo(visible.bottom));
  expect(field.bottom, lessThan(button.top));
  expect(button.bottom, lessThanOrEqualTo(280));
  expect(tester.takeException(), isNull);
}

Future<void> pasteArkAmount(WidgetTester tester, String text) async {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.getData') return {'text': text};
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  final editor = find.byType(EditableText);
  final state = tester.state<EditableTextState>(editor);
  final controller = state.widget.controller;
  controller.selection = TextSelection(
    baseOffset: 0,
    extentOffset: controller.text.length,
  );
  await state.pasteText(SelectionChangedCause.toolbar);
  await tester.pump();
}

/// Locales whose digits or separators differ from English, in the languages
/// Ark's amounts must keep ASCII digits for.
const arkAmountLocales = [
  Locale('ar'),
  Locale('bn'),
  Locale.fromSubtags(languageCode: 'hi', scriptCode: 'Latn'),
];

/// The amount Ark showed before it moved into bull_ui: ASCII digits grouped
/// with the locale's separator.
String arkExpectedGrouping(Locale locale, int sats) {
  final separator = NumberFormat.decimalPattern(locale.toString())
      .symbols
      .GROUP_SEP;
  return sats.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => separator,
  );
}
