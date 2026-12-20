import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('configuration facts retain their value and named copy action', (
    tester,
  ) async {
    await mountArk(
      tester,
      ArkInformationPage(
        data: const ArkInformationData(
          sections: [
            ArkInformationSectionData(
              title: 'Servers',
              rows: [
                ArkInformationRowData(
                  label: 'Ark server',
                  displayValue: 'ark.example',
                  copyValue: 'https://ark.example',
                ),
              ],
            ),
          ],
        ),
        copy: const ArkInformationCopy(
          arkInfo: 'Ark info',
          backgroundNotice: 'Background notice',
          copied: 'Copied',
        ),
        onBack: () {},
      ),
    );
    expect(find.text('ark.example'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Ark server: ark.example.com'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Copy Ark server'));
    await tester.pump();
    expect(find.text('Copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });
}
