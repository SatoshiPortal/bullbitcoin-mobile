import 'package:atlas/frames/pages/tools_fee_source_frame.dart';
import 'package:fees_pages/fees_pages.dart' show FeeSourcePage;
import 'package:flutter_test/flutter_test.dart';

import 'tools_locale_harness.dart';

void main() {
  loadToolsFont();

  eachToolsLocale('renders the fee source from the catalogue', (
    tester,
    locale,
    theme,
  ) async {
    final loc = await pumpToolsFrame(
      tester,
      'tools-fee-source',
      ToolsFeeSourceFrame.new,
      locale: locale,
      theme: theme,
    );
    expect(find.byType(FeeSourcePage), findsOneWidget);
    expect(find.text(loc.feeSourceMempool), findsOneWidget);
    expect(find.text(loc.feeSourceElectrum), findsOneWidget);
    expect(find.text(loc.feeSourceMempoolDescription), findsOneWidget);
    expect(find.text(loc.feeSourceElectrumDescription), findsOneWidget);
    expect(find.text(loc.feeSourceCaption), findsOneWidget);
    final page = tester.widget<FeeSourcePage>(find.byType(FeeSourcePage));
    expect(page.options.map((data) => data.selected), [true, false]);
    expect(tester.takeException(), isNull);
  });
}
