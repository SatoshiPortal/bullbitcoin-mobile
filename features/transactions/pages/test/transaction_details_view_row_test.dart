import 'dart:io';
import 'dart:typed_data';

import 'package:bull_ui/bull_ui.dart'
    show BullIdentifierSheet, BullTextLink, BullTypography, bullShortIdentifier;
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionDetailsIdentifierRow,
        TransactionDetailsRowsList,
        TransactionDetailsViewRow;
import 'package:bull_ui/testing.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader, SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() async {
    final font = [
      File('assets/fonts/GolosText.ttf'),
      File('../../../assets/fonts/GolosText.ttf'),
    ].firstWhere((file) => file.existsSync());
    await (FontLoader(
      BullTypography.fontFamily,
    )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
  });

  testWidgets('a long label wraps onto a second line instead of truncating', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const label = 'Dernière copie vérifiée';
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: TransactionDetailsViewRow(
              label: label,
              value: Text('09:32'),
            ),
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(find.text(label), findsOneWidget);
  });

  testWidgets(
    'identifier row long-press copies full value without opening sheet while tap opens sheet',
    (tester) async {
      final writes = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.arguments case {'text': final String value}
            when call.method == 'Clipboard.setData') {
          writes.add(value);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      const fullTxid =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      await tester.pumpWidget(
        wrapWithTheme(
          const TransactionDetailsRowsList(
            items: [
              TransactionDetailsIdentifierRow(
                label: 'Transaction ID',
                value: fullTxid,
                copyLabel: 'Copy',
                copiedMessage: 'Copied to clipboard',
                transactionId: true,
              ),
            ],
          ),
        ),
      );

      final link = find.byType(BullTextLink);
      expect(
        tester.widget<BullTextLink>(link).text,
        bullShortIdentifier(fullTxid),
      );

      await tester.longPress(link);
      await tester.pump();
      expect(writes, [fullTxid]);
      expect(find.text('Copied to clipboard'), findsOneWidget);
      expect(find.byType(BullIdentifierSheet), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.byType(BullIdentifierSheet), findsOneWidget);
      expect(find.text(fullTxid), findsOneWidget);
    },
  );
}
