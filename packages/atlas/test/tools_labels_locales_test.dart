import 'package:atlas/frames/pages/tools_labels_frame.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tools_locale_harness.dart';

void main() {
  loadToolsFont();

  eachToolsLocale('renders the labels page from the catalogue', (
    tester,
    locale,
    theme,
  ) async {
    final loc = await pumpToolsFrame(
      tester,
      'tools-labels',
      ToolsLabelsFrame.new,
      locale: locale,
      theme: theme,
    );
    expect(find.text(loc.bip329LabelsDescription), findsOneWidget);
    expect(find.text(loc.bip329LabelsImportButton), findsOneWidget);
    expect(find.text(loc.bip329LabelsImportSubtitle), findsOneWidget);
    expect(find.text(loc.bip329LabelsExportButton), findsOneWidget);
    expect(find.text(loc.bip329LabelsExportSubtitle), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
