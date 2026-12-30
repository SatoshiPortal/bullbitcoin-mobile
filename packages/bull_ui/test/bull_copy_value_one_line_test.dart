import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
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
              copiedMessage: 'Copied',
              oneLine: true,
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
    expect(_address, startsWith(start));
    expect(_address, endsWith(end));
    // One line: no taller than the 48 dp touch target.
    expect(tester.getSize(find.byType(BullTextLink)).height, 48);
    // A tap copies the whole value, not what is shown.
    await tester.tap(find.byType(BullTextLink));
    await tester.pump();
    expect(copied, [_address]);
    await tester.pump(const Duration(seconds: 5));
  });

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
