import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _address = 'bc1qr28yy3l8506k8qnyfwqxfkdm2wy4979e62dje9';

Future<List<String>> _pump(WidgetTester tester, double width) async {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: const BullCopyValue(
              value: _address,
              copyLabel: 'Copy',
              semanticsLabel: 'Address',
              copiedMessage: 'Copied',
            ),
          ),
        ),
      ),
    ),
  );
  return copied;
}

String? _shown(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.byType(BullTextLink),
        matching: find.byType(Text),
      ),
    )
    .data;

void main() {
  testWidgets('a value that fits stays whole', (tester) async {
    await _pump(tester, 2000);
    expect(_shown(tester), _address);
  });

  testWidgets('a value too wide keeps both ends with … in the middle', (
    tester,
  ) async {
    final copied = await _pump(tester, 200);
    final shown = _shown(tester);
    expect(shown, contains('…'));
    final [start, end] = (shown ?? '').split('…');
    expect(start, isNotEmpty);
    expect(end, isNotEmpty);
    expect(_address, startsWith(start));
    expect(_address, endsWith(end));
    // One line: no taller than the 48 dp touch target.
    expect(tester.getSize(find.byType(BullTextLink)).height, 48);
    // A long press copies the whole value, not what is shown.
    final semantics = tester.ensureSemantics();
    final link = find.bySemanticsLabel('Address, $_address');
    await tester.pump();
    final data = tester.getSemantics(link).getSemanticsData();
    expect(data.hasAction(SemanticsAction.longPress), isTrue);
    expect(
      data.customSemanticsActionIds,
      contains(
        CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: 'Copy'),
        ),
      ),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.longPress(link);
    await tester.pump();
    expect(copied, [_address]);
    expect(find.byType(BullBottomSheet), findsNothing);
    expect(find.text('Copied'), findsOneWidget);
    semantics.dispose();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('tap reveals the full value without writing to the clipboard', (
    tester,
  ) async {
    final copied = await _pump(tester, 160);
    await tester.tap(find.byType(BullValueLink));
    await tester.pumpAndSettle();
    expect(copied, isEmpty);
    final sheet = find.byType(BullSheetContent);
    expect(sheet, findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      _address,
    );
    await tester.tap(find.descendant(of: sheet, matching: find.text('Copy')));
    await tester.pumpAndSettle();
    expect(copied, [_address]);
    expect(sheet, findsNothing);
    expect(find.text('Copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets(
    'a value link works inside intrinsic layout and calls an extra action after pop',
    (tester) async {
      var edited = false;
      final semantics = tester.ensureSemantics();
      final sheet = find.byType(BullSheetContent);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          home: Scaffold(
            body: BullScrollableColumn(
              children: [
                SizedBox(
                  width: 100,
                  child: BullValueLink(
                    value: _address,
                    semanticsLabel: 'Address',
                    sheetTitle: 'Destination',
                    copyLabel: 'Copy',
                    copiedMessage: 'Copied',
                    actions: [
                      BullValueAction(
                        label: 'Edit',
                        onPressed: () {
                          expect(sheet, findsNothing);
                          edited = true;
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(_shown(tester), contains('…'));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(BullValueLink));
      await tester.pumpAndSettle();
      expect(find.text('Destination'), findsOneWidget);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Destination'))
            .flagsCollection
            .namesRoute,
        isTrue,
      );
      expect(
        tester.getTopLeft(find.text('Edit')).dy,
        lessThan(tester.getTopLeft(find.text('Copy')).dy),
      );
      await tester.tap(find.text('Edit'));
      await tester.pump();
      expect(edited, isFalse);
      await tester.pumpAndSettle();
      expect(edited, isTrue);
      expect(sheet, findsNothing);
      semantics.dispose();
    },
  );

  testWidgets('small draws the value at caption size, with a full tap target', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        home: const Scaffold(
          body: Center(
            child: BullCopyValue(
              value: 'bc1qr28',
              copyLabel: 'Copy',
              copiedMessage: 'Copied',
              small: true,
            ),
          ),
        ),
      ),
    );
    final context = tester.element(find.byType(BullCopyValue));
    expect(
      tester.widget<Text>(find.text('bc1qr28')).style?.fontSize,
      context.bullType.caption.fontSize,
    );
    expect(
      tester.getSize(find.byType(BullCopyValue)).height,
      greaterThanOrEqualTo(48),
    );
  });
}
