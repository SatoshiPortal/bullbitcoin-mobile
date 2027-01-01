import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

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
        data: ArkInformationData(
          arkUrl: Uri.parse('https://ark.example'),
          primaryEsploraUrl: Uri.parse('https://esplora.example?auth=fixture'),
          hasServerInfo: true,
          renewalThresholdBlocks: 1008,
        ),
        onBack: () {},
      ),
    );
    expect(find.text('ark.example'), findsOneWidget);
    expect(find.text('esplora.example'), findsOneWidget);
    expect(find.byType(BullValueLink), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('auth=fixture')), findsNothing);
    final server = find.bySemanticsLabel('Ark server, https://ark.example');
    expect(server, findsOneWidget);
    await tester.tap(server);
    await tester.pumpAndSettle();
    expect(find.byType(BullValueSheet), findsOneWidget);
    await tester.tap(find.text('Copy'));
    expect(clipboard, ['https://ark.example']);
    await tester.pump();
    expect(find.text('Copied to clipboard'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  for (final locale in arkAmountLocales) {
    testWidgets('limits and timings keep their formatting in $locale', (
      tester,
    ) async {
      await mountArk(
        tester,
        ArkInformationPage(
          data: ArkInformationData(
            arkUrl: Uri.parse('https://ark.example'),
            primaryEsploraUrl: Uri.parse('https://esplora.example'),
            hasServerInfo: true,
            minimumBoardSats: BigInt.from(1234567),
            vtxoLifetimeBlocks: 123456,
            renewalThresholdBlocks: 1008,
          ),
          onBack: () {},
        ),
        locale: locale,
      );
      // Sats keep ASCII digits; block counts use the language's own digits.
      expect(
        find.textContaining(arkExpectedGrouping(locale, 1234567)),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          NumberFormat.decimalPattern(locale.toString()).format(123456),
        ),
        findsOneWidget,
      );
    });
  }
}
