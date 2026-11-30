import 'dart:typed_data';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// A transparent 1x1 PNG. Each image gets its own copy, so they compare unequal.
const _png = <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
];
final _light = MemoryImage(Uint8List.fromList(_png));
final _dark = MemoryImage(Uint8List.fromList(_png));

const _plain = BullHeaderStyle(imageWidthFactor: 1, dim: 0, fadeFromTop: false);

Future<void> _pump(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  BullHeaderStyle? style,
  ImageProvider? darkImage,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        brightness: brightness,
        extensions: [
          testBullTheme,
          BullShapes.standard,
          BullTypography.standard,
          ?style,
        ],
      ),
      home: SizedBox(
        width: 390,
        height: 300,
        child: BullHeaderBackground(_light, darkImage: darkImage),
      ),
    ),
  );
}

Finder _within(Type type) => find.descendant(
  of: find.byType(BullHeaderBackground),
  matching: find.byType(type),
);

void main() {
  testWidgets("Bull's style crops, dims and fades the image", (tester) async {
    await _pump(tester, style: BullHeaderStyle.standard);
    expect(tester.widget<Align>(_within(Align)).widthFactor, 0.8);
    expect(_within(ColoredBox), findsOneWidget);
    expect(_within(DecoratedBox), findsOneWidget);
  });

  testWidgets('a theme without a header style gets Bull\'s', (tester) async {
    await _pump(tester);
    expect(tester.widget<Align>(_within(Align)).widthFactor, 0.8);
    expect(_within(DecoratedBox), findsOneWidget);
  });

  testWidgets('a plain style shows the whole image untouched', (tester) async {
    await _pump(tester, style: _plain);
    expect(tester.widget<Align>(_within(Align)).widthFactor, 1);
    expect(_within(ColoredBox), findsNothing);
    expect(_within(DecoratedBox), findsNothing);
  });

  for (final (brightness, darkImage, shown) in [
    (Brightness.light, _dark, _light),
    (Brightness.dark, _dark, _dark),
    (Brightness.dark, null, _light),
  ]) {
    testWidgets('shows the ${shown == _dark ? 'dark' : 'light'} image '
        '($brightness, dark image ${darkImage == null ? 'absent' : 'given'})', (
      tester,
    ) async {
      await _pump(tester, brightness: brightness, darkImage: darkImage);
      expect(tester.widget<Image>(_within(Image)).image, shown);
    });
  }

  test('lerp blends the numbers and switches the fade halfway', () {
    final half = BullHeaderStyle.standard.lerp(_plain, 0.5);
    expect(half.imageWidthFactor, closeTo(0.9, 1e-9));
    expect(half.dim, closeTo(0.15, 1e-9));
    expect(BullHeaderStyle.standard.lerp(_plain, 0.4).fadeFromTop, isTrue);
    expect(half.fadeFromTop, isFalse);
  });
}
