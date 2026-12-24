import 'package:bull_ui/bull_ui.dart';
import 'package:ark_pages/ark_pages.dart'
    show
        ArkInformationCopy,
        ArkInformationData,
        ArkInformationPage,
        ArkInformationRowData,
        ArkInformationSectionData;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('configuration facts retain their value and named copy action', (
    tester,
  ) async {
    final clipboard = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.arguments case {'text': final String value}
          when call.method == 'Clipboard.setData') {
        clipboard.add(value);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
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
          copyLabel: 'Copy',
          copied: 'Copied',
        ),
        onBack: () {},
      ),
    );
    expect(find.text('ark.example'), findsOneWidget);
    expect(find.bySemanticsLabel('Ark server: ark.example'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Ark server: ark.example'));
    await tester.pumpAndSettle();
    expect(find.byType(BullIdentifierSheet), findsOneWidget);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is BullButton && widget.label == 'Copy',
      ),
    );
    expect(clipboard, ['https://ark.example']);
    await tester.pump();
    expect(find.text('Copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });
}
