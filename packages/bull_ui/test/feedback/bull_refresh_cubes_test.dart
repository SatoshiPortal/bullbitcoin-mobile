import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gif/gif.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _mount(
  WidgetTester tester, {
  required bool looping,
  bool reducedMotion = false,
}) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: reducedMotion),
        child: Center(child: BullRefreshCubes(looping: looping)),
      ),
    );
    for (var i = 0; i < 50 && !_hasFrame(tester); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump();
    }
  });
  expect(_hasFrame(tester), isTrue, reason: 'the GIF frames never loaded');
}

bool _hasFrame(WidgetTester tester) =>
    tester.widget<RawImage>(find.byType(RawImage)).image != null;

GifController _controller(WidgetTester tester) {
  final controller = tester.widget<Gif>(find.byType(Gif)).controller;
  if (controller == null) fail('the cubes drive no GifController');
  return controller;
}

void main() {
  testWidgets('at rest the cubes hold their first frame', (tester) async {
    await _mount(tester, looping: false);
    expect(_controller(tester).isAnimating, isFalse);
    expect(_controller(tester).value, 0);
  });

  testWidgets('looping cubes animate and come back to rest', (tester) async {
    await _mount(tester, looping: true);
    expect(_controller(tester).isAnimating, isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(_controller(tester).value, greaterThan(0));

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(),
        child: Center(child: BullRefreshCubes()),
      ),
    );
    expect(_controller(tester).isAnimating, isFalse);
    expect(_controller(tester).value, 0);
  });

  testWidgets('reduced motion keeps looping cubes still', (tester) async {
    await _mount(tester, looping: true, reducedMotion: true);
    expect(_controller(tester).isAnimating, isFalse);
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(),
        child: Center(child: BullRefreshCubes(looping: true)),
      ),
    );
    expect(_controller(tester).isAnimating, isTrue);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Center(child: BullRefreshCubes(looping: true)),
      ),
    );
    expect(_controller(tester).isAnimating, isFalse);
    expect(_controller(tester).value, 0);
  });
}
