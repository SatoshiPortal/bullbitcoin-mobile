import 'dart:ui' as ui;

import 'package:bull_ui/bull_ui.dart'
    show BullQrViewfinder, QrViewfinderController, kQrCropPercent;
import 'package:bull_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scanning/scanning.dart';

const _acquire = Duration(milliseconds: 400);
final _captureKey = GlobalKey();

/// The pixels (RGBA) in a square of [half] px around the screen centre.
Future<List<int>> _centrePixels(WidgetTester tester, {int half = 24}) async {
  late List<int> out;
  await tester.runAsync(() async {
    final boundary =
        _captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final bytes = data?.buffer.asUint8List() ?? Uint8List(0);
    final cx = image.width ~/ 2;
    final cy = image.height ~/ 2;
    out = [
      for (var y = cy - half; y < cy + half; y++)
        for (var x = cx - half; x < cx + half; x++)
          ...bytes.sublist(
            (y * image.width + x) * 4,
            (y * image.width + x) * 4 + 4,
          ),
    ];
  });
  return out;
}

Future<List<String>> _pump(
  WidgetTester tester, {
  bool reducedMotion = false,
  List<String>? haptics,
}) async {
  const cameraChannel = MethodChannel('plugins.flutter.io/camera');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    cameraChannel,
    (call) async => call.method == 'availableCameras' ? [] : null,
  );
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') {
      haptics?.add(call.arguments as String);
    }
    return null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(cameraChannel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });
  final scans = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      supportedLocales: ScanningLocalizations.supportedLocales,
      localizationsDelegates: const [
        ScanningLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: ThemeData(extensions: testBullExtensions),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion),
        child: child ?? const SizedBox(),
      ),
      home: Scaffold(
        body: RepaintBoundary(
          key: _captureKey,
          child: QrScannerWidget(onScanned: scans.add),
        ),
      ),
    ),
  );
  await tester.pump();
  return scans;
}

void _scan(WidgetTester tester, String text) {
  final reader = tester.widget<ReaderWidget>(find.byType(ReaderWidget));
  reader.onScan!(Code(text: text, isValid: true));
}

QrViewfinderController _viewfinder(WidgetTester tester) =>
    tester.widget<BullQrViewfinder>(find.byType(BullQrViewfinder)).controller;

/// Pumps [total] in 50 ms frames so the ticker advances like on a device.
Future<void> _play(WidgetTester tester, Duration total) async {
  var left = total;
  while (left > Duration.zero) {
    final step = left < const Duration(milliseconds: 50)
        ? left
        : const Duration(milliseconds: 50);
    await tester.pump(step);
    left -= step;
  }
}

void main() {
  testWidgets('draws the viewfinder over a camera that decodes the same area', (
    tester,
  ) async {
    await _pump(tester);

    final reader = tester.widget<ReaderWidget>(find.byType(ReaderWidget));
    final viewfinder = tester.widget<BullQrViewfinder>(
      find.byType(BullQrViewfinder),
    );
    expect(reader.showScannerOverlay, isFalse);
    expect(reader.cropPercent, kQrCropPercent);
    expect(viewfinder.cropPercent, reader.cropPercent);

    // The viewfinder takes no touch and exposes nothing to accessibility.
    final ignore = find.descendant(
      of: find.byType(BullQrViewfinder),
      matching: find.byType(IgnorePointer),
    );
    expect(
      tester.widgetList<IgnorePointer>(ignore).any((w) => w.ignoring),
      isTrue,
    );
    expect(
      find.descendant(
        of: find.byType(BullQrViewfinder),
        matching: find.byType(ExcludeSemantics),
      ),
      findsOneWidget,
    );
    expect(find.byType(Image), findsNothing);

    // Two layers, each in its own repaint boundary, sized like the reader.
    final painters = tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(BullQrViewfinder),
            matching: find.byType(CustomPaint),
          ),
        )
        .map((paint) => paint.painter);
    expect(painters.whereType<QrViewfinderStaticPainter>(), hasLength(1));
    expect(painters.whereType<QrViewfinderPainter>(), hasLength(1));
    for (final type in [CustomPaint]) {
      final layers = find.descendant(
        of: find.byType(BullQrViewfinder),
        matching: find.byType(type),
      );
      for (final layer in layers.evaluate()) {
        expect(
          find.ancestor(
            of: find.byWidget(layer.widget),
            matching: find.byType(RepaintBoundary),
          ),
          findsWidgets,
        );
      }
    }
    final readerSize = tester.getSize(find.byType(ReaderWidget));
    expect(
      painters.whereType<QrViewfinderPainter>().single.geometry.size,
      readerSize,
    );
    expect(
      painters.whereType<QrViewfinderStaticPainter>().single.geometry.size,
      readerSize,
    );
  });

  group('frame cost', () {
    testWidgets('searching repaints only the animated layer', (tester) async {
      await _pump(tester);
      final reader = tester.widget<ReaderWidget>(find.byType(ReaderWidget));
      await tester.pump();
      final staticBefore = QrViewfinderStaticPainter.paintCount;
      final animatedBefore = QrViewfinderPainter.paintCount;

      await _play(tester, const Duration(seconds: 2));

      // About 40 frames of 50 ms: the animated layer paints, the rest rests.
      expect(QrViewfinderPainter.paintCount - animatedBefore, greaterThan(30));
      expect(QrViewfinderStaticPainter.paintCount, staticBefore);
      // The Stack and the camera widget are never rebuilt by the clock.
      expect(
        identical(
          tester.widget<ReaderWidget>(find.byType(ReaderWidget)),
          reader,
        ),
        isTrue,
      );
    });

    testWidgets('locking repaints the static layer once, then rests', (
      tester,
    ) async {
      final scans = await _pump(tester);
      final reader = tester.widget<ReaderWidget>(find.byType(ReaderWidget));
      await tester.pump();
      final staticBefore = QrViewfinderStaticPainter.paintCount;

      _scan(tester, 'bitcoin:abc');
      await _play(tester, const Duration(milliseconds: 350));
      expect(scans, isEmpty);
      // One repaint for the frame going from 65% to full.
      expect(QrViewfinderStaticPainter.paintCount - staticBefore, 1);
      expect(
        identical(
          tester.widget<ReaderWidget>(find.byType(ReaderWidget)),
          reader,
        ),
        isTrue,
      );
    });

    testWidgets('the reticle does not move while searching', (tester) async {
      await _pump(tester);
      await tester.pump();
      final first = await _centrePixels(tester);
      await _play(tester, const Duration(seconds: 1));
      final second = await _centrePixels(tester);
      expect(second, first);
      // And it is really drawn: the area is not a flat colour.
      expect(first.toSet().length, greaterThan(8));
    });

    testWidgets('the centre dot turns green at once on lock', (tester) async {
      await _pump(tester);
      await tester.pump();
      final before = await _centrePixels(tester, half: 1);
      expect(before[0], greaterThan(before[1]));

      _scan(tester, 'bitcoin:abc');
      await tester.pump(const Duration(milliseconds: 16));
      final after = await _centrePixels(tester, half: 1);
      expect(after[1], greaterThan(after[0]));
    });

    testWidgets('a settled viewfinder paints nothing', (tester) async {
      await _pump(tester, reducedMotion: true);
      await tester.pump();
      final staticBefore = QrViewfinderStaticPainter.paintCount;
      final animatedBefore = QrViewfinderPainter.paintCount;

      await _play(tester, const Duration(seconds: 1));

      expect(QrViewfinderStaticPainter.paintCount, staticBefore);
      expect(QrViewfinderPainter.paintCount, animatedBefore);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('simple QR', () {
    testWidgets('is handed over once, only after the acquisition', (
      tester,
    ) async {
      final scans = await _pump(tester);

      _scan(tester, 'bitcoin:abc');
      expect(_viewfinder(tester).isLocked, isTrue);
      await _play(tester, const Duration(milliseconds: 350));
      expect(scans, isEmpty);
      await _play(tester, const Duration(milliseconds: 49));
      expect(scans, isEmpty);
      await _play(tester, const Duration(milliseconds: 1));
      expect(scans, ['bitcoin:abc']);

      // Back to searching once handed over.
      expect(_viewfinder(tester).isLocked, isFalse);
      await _play(tester, const Duration(seconds: 1));
      expect(scans, hasLength(1));
    });

    testWidgets('ignores repeated scans during the acquisition', (
      tester,
    ) async {
      final scans = await _pump(tester);

      _scan(tester, 'first');
      await _play(tester, const Duration(milliseconds: 100));
      _scan(tester, 'first');
      _scan(tester, 'second');
      await _play(tester, _acquire);
      expect(scans, ['first']);

      // A later code is accepted again.
      _scan(tester, 'second');
      await _play(tester, _acquire);
      expect(scans, ['first', 'second']);
    });

    testWidgets('is handed over at once with reduced motion', (tester) async {
      final haptics = <String>[];
      final scans = await _pump(tester, reducedMotion: true, haptics: haptics);

      _scan(tester, 'bitcoin:abc');
      expect(scans, ['bitcoin:abc']);
      await tester.pump();
      expect(haptics, ['HapticFeedbackType.lightImpact']);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('vibrates once, when the brackets turn green', (tester) async {
      final haptics = <String>[];
      await _pump(tester, haptics: haptics);

      _scan(tester, 'bitcoin:abc');
      await _play(tester, const Duration(milliseconds: 300));
      expect(haptics, isEmpty);
      await _play(tester, const Duration(milliseconds: 100));
      expect(haptics, ['HapticFeedbackType.lightImpact']);
    });

    testWidgets('does nothing when disposed during the acquisition', (
      tester,
    ) async {
      final scans = await _pump(tester);

      _scan(tester, 'bitcoin:abc');
      await _play(tester, const Duration(milliseconds: 100));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));

      expect(scans, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
