import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:bull_ui/bull_ui.dart'
    show BullQrViewfinder, QrViewfinderController;
import 'package:bull_ui/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/scanner.dart';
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
  ValueNotifier<Duration>? delay,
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
          child: delay == null
              ? QrScannerWidget(onScanned: scans.add, scanDelay: Duration.zero)
              : ValueListenableBuilder(
                  valueListenable: delay,
                  builder: (context, scanDelay, _) => QrScannerWidget(
                    onScanned: scans.add,
                    scanDelay: scanDelay,
                  ),
                ),
        ),
      ),
    ),
  );
  await tester.pump();
  return scans;
}

BarcodeScanner _scanner(WidgetTester tester) =>
    tester.widget<BarcodeScanner>(find.byType(BarcodeScanner));

void _scan(WidgetTester tester, String text) => _scanner(tester).onDetect?.call(
  BarcodeCapture(
    barcodes: [
      Barcode(
        format: BarcodeFormat.qrCode,
        text: text,
        bytes: Uint8List.fromList(utf8.encode(text)),
        position: const BarcodePosition(
          topLeft: Offset.zero,
          topRight: Offset.zero,
          bottomRight: Offset.zero,
          bottomLeft: Offset.zero,
        ),
      ),
    ],
    imageSize: const Size(720, 1280),
    time: DateTime(2026),
  ),
);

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

    final reader = _scanner(tester);
    final viewfinder = tester.widget<BullQrViewfinder>(
      find.byType(BullQrViewfinder),
    );
    expect(reader.template, isNull);
    final readerSize = tester.getSize(find.byType(BarcodeScanner));
    expect(
      reader.controller?.scanWindow.resolve(readerSize),
      rectMoreOrLessEquals(viewfinder.scanArea ?? Rect.zero),
    );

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
    expect(
      painters.whereType<QrViewfinderPainter>().single.geometry.size,
      readerSize,
    );
    expect(
      painters.whereType<QrViewfinderStaticPainter>().single.geometry.size,
      readerSize,
    );
  });

  testWidgets('projects the same crop across a resize and rotation', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(tester);
    final controller = _scanner(tester).controller;
    expect(controller, isNotNull);

    for (final (viewport, preview, expectedSide) in [
      (const Size(390, 844), const Size(720, 1280), 237.375),
      (const Size(844, 390), const Size(1280, 720), 237.375),
      (const Size(300, 920), const Size(1280, 720), 300.0),
    ]) {
      await tester.binding.setSurfaceSize(viewport);
      if (controller != null) {
        controller.value = ScannerState(previewSize: preview);
      }
      await tester.pump();
      await tester.pump();
      final finder = tester.widget<BullQrViewfinder>(
        find.byType(BullQrViewfinder),
      );
      final expected = Rect.fromCenter(
        center: viewport.center(Offset.zero),
        width: expectedSide,
        height: expectedSide,
      );
      expect(finder.scanArea, rectMoreOrLessEquals(expected));
      expect(
        controller?.scanWindow.resolve(viewport),
        rectMoreOrLessEquals(expected),
      );
    }
  });

  testWidgets('exposes localized camera actions with full tap targets', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, reducedMotion: true);
    final controller = _scanner(tester).controller;
    controller?.value = const ScannerState(
      torch: TorchState.on,
      canSwitchCamera: true,
    );
    await tester.pump();
    final labels = ScanningLocalizations.of(
      tester.element(find.byType(BarcodeScanner)),
    );
    for (final label in [
      labels.qrScanGallery,
      labels.qrScanTorch,
      labels.qrScanSwitchCamera,
    ]) {
      final action = find.byTooltip(label);
      expect(action, findsOneWidget);
      expect(tester.getSemantics(action).getSemanticsData().tooltip, label);
    }
    expect(
      tester
          .getSemantics(find.byTooltip(labels.qrScanTorch))
          .flagsCollection
          .isToggled,
      ui.Tristate.isTrue,
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  group('frame cost', () {
    testWidgets('searching repaints only the animated layer', (tester) async {
      await _pump(tester);
      final reader = _scanner(tester);
      await tester.pump();
      final staticBefore = QrViewfinderStaticPainter.paintCount;
      final animatedBefore = QrViewfinderPainter.paintCount;

      await _play(tester, const Duration(seconds: 2));

      // About 40 frames of 50 ms: the animated layer paints, the rest rests.
      expect(QrViewfinderPainter.paintCount - animatedBefore, greaterThan(30));
      expect(QrViewfinderStaticPainter.paintCount, staticBefore);
      // The Stack and the camera widget are never rebuilt by the clock.
      expect(identical(_scanner(tester), reader), isTrue);
    });

    testWidgets('locking repaints the static layer once, then rests', (
      tester,
    ) async {
      final scans = await _pump(tester);
      final reader = _scanner(tester);
      await tester.pump();
      final staticBefore = QrViewfinderStaticPainter.paintCount;

      _scan(tester, 'bitcoin:abc');
      await _play(tester, const Duration(milliseconds: 350));
      expect(scans, isEmpty);
      // One repaint for the frame going from 65% to full.
      expect(QrViewfinderStaticPainter.paintCount - staticBefore, 1);
      expect(identical(_scanner(tester), reader), isTrue);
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

    testWidgets('drops an in-flight acquisition when backgrounded', (
      tester,
    ) async {
      final scans = await _pump(tester);
      _scan(tester, 'first');
      await tester.pump(const Duration(milliseconds: 100));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(milliseconds: 500));
      _scan(tester, 'background');
      expect(scans, isEmpty);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      _scan(tester, 'foreground');
      await _play(tester, _acquire);
      expect(scans, ['foreground']);
    });

    testWidgets('continuous captures honor a changing scan delay', (
      tester,
    ) async {
      final delay = ValueNotifier(const Duration(minutes: 1));
      addTearDown(delay.dispose);
      final scans = await _pump(tester, reducedMotion: true, delay: delay);

      // Multipart BBQR fragments stay untouched for the downstream assembler.
      const first = 'B\$HT02000200000001111111';
      const second = 'B\$HT020111111111111111';
      _scan(tester, first);
      _scan(tester, second);
      expect(scans, [first]);
      delay.value = Duration.zero;
      await tester.pump();
      _scan(tester, second);
      expect(scans, [first, second]);
      expect(_scanner(tester).controller?.detection, DetectionMode.continuous);
    });
  });

  testWidgets('uses the actual gallery decoder and delivers only once', (
    tester,
  ) async {
    final scans = await _pump(tester, reducedMotion: true);
    final id = ScanningLocalizations.of(
      tester.element(find.byType(BarcodeScanner)),
    ).qrScanGallery;
    expect(find.byTooltip(id), findsOneWidget);
    final button = find.ancestor(
      of: find.byIcon(Icons.photo_library),
      matching: find.byType(IconButton),
    );
    const channel = MethodChannel('plugins.flutter.io/image_picker');
    final messenger = tester.binding.defaultBinaryMessenger;
    final temp = Directory.systemTemp.createTempSync('scanner-gallery-');
    addTearDown(() => temp.deleteSync(recursive: true));
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    // A real PNG fixture exercises the new native code asset as well as
    // controller.readImage's emission to the capture stream.
    final image = File('${temp.path}/fixture.png');
    final blank = File('${temp.path}/blank.png');
    await tester.runAsync(() async {
      const barcodeWriter = BarcodeWriter(BarcodeFormat.qrCode);
      await image.writeAsBytes(
        await barcodeWriter.toPng('bitcoin:gallery', size: 300),
      );
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
          .drawColor(ThemeData.light().colorScheme.surface, BlendMode.src);
      final picture = recorder.endRecording();
      final bitmap = await picture.toImage(20, 20);
      final data = await bitmap.toByteData(format: ui.ImageByteFormat.png);
      bitmap.dispose();
      picture.dispose();
      if (data == null) fail('Could not encode the blank image');
      await blank.writeAsBytes(data.buffer.asUint8List());
    });

    for (final (path, expected) in [
      (null, <String>[]),
      (blank.path, <String>[]),
      (image.path, ['bitcoin:gallery']),
    ]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'pickImage');
        return path;
      });
      await tester.runAsync(() async {
        final pressed = tester.widget<IconButton>(button).onPressed;
        if (pressed case Future<void> Function() pick) {
          await pick();
        } else {
          fail(
            'Expected the gallery action to await image selection and decoding',
          );
        }
      });
      await tester.pump();
      expect(scans, expected);
    }
  });

  testWidgets('ignores a gallery picker result after disposal', (tester) async {
    final scans = await _pump(tester, reducedMotion: true);
    final id = ScanningLocalizations.of(
      tester.element(find.byType(BarcodeScanner)),
    ).qrScanGallery;
    final reply = Completer<String?>();
    const channel = MethodChannel('plugins.flutter.io/image_picker');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) => reply.future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.tap(find.byTooltip(id));
    await tester.pumpWidget(const SizedBox());
    reply.complete('unused-after-unmount.png');
    await tester.pump();
    expect(scans, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
