import 'package:atlas/frames/pages/tools_map_frame.dart';
import 'package:btc_map_pages/btc_map_pages.dart' show MerchantMapPage;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tools_locale_harness.dart';

/// Finds the text of [copy], whatever case the locale's page style applies.
Finder _copy(String copy) => find.byWidgetPredicate(
  (widget) =>
      widget is Text &&
      (widget.data ?? widget.textSpan?.toPlainText() ?? '').toUpperCase() ==
          copy.toUpperCase(),
);

void main() {
  loadToolsFont();

  eachToolsLocale('renders the map page with its stand-ins', (
    tester,
    locale,
    theme,
  ) async {
    final loc = await pumpToolsFrame(
      tester,
      'tools-map',
      ToolsMapFrame.new,
      locale: locale,
      theme: theme,
    );
    expect(find.byType(MerchantMapPage), findsOneWidget);
    expect(_copy(loc.merchantMapTitle), findsOneWidget);
    expect(find.text(loc.merchantMapSearchHint), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  eachToolsLocale('names the retry of a blocking map failure', (
    tester,
    locale,
    theme,
  ) async {
    final loc = await pumpToolsFrame(
      tester,
      'tools-map',
      ({required entry}) => MerchantMapPage(
        onBack: () {},
        map: const SizedBox(),
        syncing: false,
        merchantList: const SizedBox(),
        failure: (message: 'Unavailable', onRetry: () {}),
      ),
      locale: locale,
      theme: theme,
    );
    expect(_copy(loc.merchantMapTitle), findsOneWidget);
    expect(_copy(loc.merchantMapRetry), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
