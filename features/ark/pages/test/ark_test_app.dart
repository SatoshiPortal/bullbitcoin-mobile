import 'package:ark_pages/ark_pages.dart' show ArkLocalizations;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart'
    show Locale, MaterialApp, Semantics, Size, ThemeData;
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:receive_pages/receive_pages.dart' show ReceiveLocalizations;
import 'package:send_pages/send_pages.dart' show SendLocalizations;
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionsLocalizations;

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
  bool hideAmounts = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      locale: locale,
      localizationsDelegates: [
        ArkLocalizations.delegate,
        ReceiveLocalizations.delegate,
        SendLocalizations.delegate,
        TransactionsLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      supportedLocales: BullUiLocalizations.supportedLocales,
      home: BullAmountScope(
        snapshot: BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: hideAmounts,
          isReady: true,
        ),
        writeUnit: (_) async => false,
        child: page,
      ),
    ),
  );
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
