import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/src/inputs/bull_qr_viewfinder.dart';

/// A notched phone, or a small one with only a status bar.
EdgeInsets _safeAreaOf(Size size) => size.height < 700
    ? const EdgeInsets.only(top: 24)
    : const EdgeInsets.fromLTRB(0, 48, 0, 34);

/// 6a, small phone, mainstream phone, large phone, tablet, landscape phone.
const _portraitSizes = [
  Size(320, 568),
  Size(360, 800),
  Size(390, 844),
  Size(412, 915),
  Size(768, 1024),
  Size(800, 1280),
  Size(1024, 1366),
];

QrScanGeometry _resolve(
  Size size, {
  EdgeInsets? safeArea,
  double previewAspectRatio = kQrAssumedPreviewAspectRatio,
}) => QrScanGeometry.resolve(
  size: size,
  safeArea: safeArea ?? _safeAreaOf(size),
  cropPercent: kQrCropPercent,
  previewAspectRatio: previewAspectRatio,
);

/// The square flutter_zxing decodes, mapped onto the screen from pixels.
///
/// Projects a crop of the frame's shorter side through `BoxFit.cover`.
Rect _decodedRectOnScreen(Size screen, {required Size frame}) {
  const cropPercent = kQrCropPercent;
  final cropSize = (math.min(frame.width, frame.height) * cropPercent)
      .roundToDouble();
  final cropLeft = ((frame.width - cropSize) ~/ 2).toDouble();
  final cropTop = ((frame.height - cropSize) ~/ 2).toDouble();
  final scale = math.max(
    screen.width / frame.width,
    screen.height / frame.height,
  );
  final shown = Size(frame.width * scale, frame.height * scale);
  final origin = Offset(
    (screen.width - shown.width) / 2,
    (screen.height - shown.height) / 2,
  );
  final raw = Rect.fromLTWH(
    origin.dx + cropLeft * scale,
    origin.dy + cropTop * scale,
    cropSize * scale,
    cropSize * scale,
  );
  // The stock overlay caps the cut-out at the widget's shorter side.
  final side = math.min(raw.width, screen.shortestSide);
  return Rect.fromCenter(center: raw.center, width: side, height: side);
}

void _expectContains(Rect outer, Rect inner, {String? reason}) {
  const e = 1e-3;
  expect(
    outer.inflate(e).contains(inner.topLeft) &&
        outer.inflate(e).contains(inner.bottomRight),
    isTrue,
    reason: '${reason ?? ''} $outer should contain $inner',
  );
}

/// Whether any point of [path] falls in [rect], sampled every dp.
bool _touches(Path path, Rect rect) {
  for (final metric in path.computeMetrics()) {
    for (var d = 0.0; d <= metric.length; d += 1) {
      final point = metric.getTangentForOffset(d)?.position;
      if (point != null && rect.contains(point)) return true;
    }
  }
  return false;
}

void main() {
  group('scan area', () {
    test('is the square flutter_zxing decodes, on every portrait screen', () {
      // CameraX 720p frames arrive sideways: 1280x720 pixels, shown as 720x1280.
      for (final size in _portraitSizes) {
        final expected = _decodedRectOnScreen(
          size,
          frame: const Size(720, 1280),
        );
        final scan = _resolve(size).scanArea;
        expect(scan.left, closeTo(expected.left, 1e-6), reason: '$size');
        expect(scan.top, closeTo(expected.top, 1e-6), reason: '$size');
        expect(scan.width, closeTo(expected.width, 1e-6), reason: '$size');
      }
    });

    test('follows another camera shape (4:3, 1080p) and landscape', () {
      const frames = [Size(720, 960), Size(1080, 1920)];
      for (final frame in frames) {
        for (final size in _portraitSizes) {
          final expected = _decodedRectOnScreen(size, frame: frame);
          final scan = _resolve(
            size,
            previewAspectRatio: frame.width / frame.height,
          ).scanArea;
          expect(scan.width, closeTo(expected.width, 1e-6), reason: '$size');
          expect(scan.center, offsetMoreOrLessEquals(expected.center));
        }
      }
      const landscape = Size(915, 412);
      final expected = _decodedRectOnScreen(
        landscape,
        frame: const Size(1280, 720),
      );
      final scan = _resolve(
        landscape,
        safeArea: EdgeInsets.zero,
        previewAspectRatio: 1280 / 720,
      ).scanArea;
      expect(scan.width, closeTo(expected.width, 1e-6));
      expect(scan.center, offsetMoreOrLessEquals(expected.center));
    });

    test('never exceeds the widget and stays centred', () {
      for (final size in [..._portraitSizes, const Size(915, 412)]) {
        final scan = _resolve(size).scanArea;
        expect(scan.shortestSide, lessThanOrEqualTo(size.shortestSide));
        expect(scan.center, offsetMoreOrLessEquals(size.center(Offset.zero)));
        _expectContains(Offset.zero & size, scan);
      }
    });

    test(
      'keeps the explicit window through orientation and aspect changes',
      () {
        for (final (viewport, preview) in [
          (const Size(412, 915), const Size(720, 1280)),
          (const Size(915, 412), const Size(1280, 720)),
          (const Size(270, 900), const Size(1280, 720)),
        ]) {
          final scanArea = qrScanAreaForPreview(
            viewport: viewport,
            previewSize: preview,
          );
          final geometry = QrScanGeometry.resolve(
            size: viewport,
            safeArea: EdgeInsets.zero,
            cropPercent: kQrCropPercent,
            previewAspectRatio: kQrAssumedPreviewAspectRatio,
            scanArea: scanArea,
          );
          expect(
            scanArea,
            rectMoreOrLessEquals(
              _decodedRectOnScreen(viewport, frame: preview),
            ),
          );
          expect(geometry.scanArea, scanArea);
          _expectContains(Offset.zero & viewport, scanArea);
        }
      },
    );
  });

  group('red brackets', () {
    test('hug the outside of the scan area', () {
      for (final size in _portraitSizes) {
        final g = _resolve(size);
        final bounds = g.bracketsPath(0).getBounds();
        final centreLine = g.scanArea.inflate(g.bracketThickness / 2);
        expect(bounds, rectMoreOrLessEquals(centreLine), reason: '$size');
        // The inner edge of the stroke is the decoded square, exactly.
        expect(
          bounds.deflate(g.bracketThickness / 2),
          rectMoreOrLessEquals(g.scanArea),
        );
      }
    });

    test('keep bounded dp widths from a phone to a tablet', () {
      for (final size in [..._portraitSizes, const Size(2048, 2732)]) {
        final g = _resolve(size, safeArea: EdgeInsets.zero);
        expect(g.hairWidth, inInclusiveRange(1.0, 1.5));
        expect(g.bracketThickness, inInclusiveRange(3, 5));
        expect(g.bracketArm, inInclusiveRange(20, 48));
        expect(g.dotRadius, inInclusiveRange(2.5, 4.5));
        expect(g.unit, inInclusiveRange(0.85, 1.4));
      }
    });
  });

  group('outer frame', () {
    test('is centred with symmetric, screen-proportional margins', () {
      const sizes = [
        Size(320, 568),
        Size(390, 844),
        Size(412, 915),
        Size(768, 1024),
      ];
      for (final size in sizes) {
        final g = _resolve(size);
        final frame = g.frame;
        expect(frame, isNotNull, reason: '$size');
        final inset = (size.width * 0.05).clamp(12.0, 28.0);
        expect(frame!.left, closeTo(inset, 1e-9), reason: '$size');
        expect(size.width - frame.right, closeTo(inset, 1e-9));
        // Top equals bottom, so the frame is centred on the screen.
        expect(frame.top, closeTo(size.height - frame.bottom, 1e-9));
        expect(frame.center.dx, closeTo(size.width / 2, 1e-9));
        expect(frame.center.dy, closeTo(size.height / 2, 1e-9));
        // The bottom edge sits just above the real controls.
        final controls = size.height - qrControlsTop(size, g.safeArea);
        expect(frame.bottom, closeTo(controls - 8 * g.unit, 1e-9));
        // The square is inside it, equally far from both sides.
        expect(g.scanArea.center, offsetMoreOrLessEquals(frame.center));
      }
    });

    test('keeps the side inset within 12 to 28 dp', () {
      expect(_resolve(const Size(200, 568)).frame, isNull);
      for (final size in [const Size(320, 568), const Size(1024, 1366)]) {
        final frame = _resolve(size).frame;
        expect(frame, isNotNull);
        expect(frame!.left, inInclusiveRange(12, 28));
      }
    });

    test('is left out when the screen is too short for it', () {
      // 1024x768 landscape: the square leaves no room below the controls.
      expect(
        _resolve(const Size(1024, 768), safeArea: EdgeInsets.zero).frame,
        isNull,
      );
    });
  });

  group('frame and ornaments', () {
    test('stay inside the safe area and above the real controls', () {
      for (final size in _portraitSizes) {
        final g = _resolve(size);
        final frame = g.frame;
        expect(frame, isNotNull, reason: '$size');
        final safe = Rect.fromLTRB(
          g.safeArea.left,
          g.safeArea.top,
          size.width - g.safeArea.right,
          size.height - g.safeArea.bottom,
        );
        final bounds = g.restingPath.getBounds();
        _expectContains(safe, bounds, reason: '$size');
        expect(
          frame!.bottom,
          lessThanOrEqualTo(size.height - qrControlsTop(size, g.safeArea)),
        );
        expect(frame.contains(g.scanArea.topLeft), isTrue);
        expect(frame.contains(g.scanArea.bottomRight), isTrue);
      }
    });

    test('keep clear of the action buttons and the host close button', () {
      for (final size in _portraitSizes) {
        final g = _resolve(size);
        final path = g.restingPath;
        expect(
          _touches(path, g.actionStrip.inflate(4)),
          isFalse,
          reason: '$size actions',
        );
        // Hosts centre a 64 dp icon (80 dp hit box) 2% of the height above the
        // bottom edge.
        final close = Rect.fromCenter(
          center: Offset(size.width / 2, size.height * 0.98 - 40),
          width: 80,
          height: 80,
        );
        expect(_touches(path, close), isFalse, reason: '$size close');
      }
    });

    test('reach the screen sides in the rails, never the scan area', () {
      final g = _resolve(const Size(412, 915));
      final bounds = g.railsPath(0).getBounds();
      expect(bounds.left, closeTo(g.safeArea.left + 4 * g.unit, 1e-3));
      expect(bounds.right, closeTo(412 - 4 * g.unit, 1e-3));
    });

    test('the reticle is centred on the scan area', () {
      final g = _resolve(const Size(412, 915));
      expect(g.center, g.scanArea.center);
    });

    test('drop the frame instead of crossing the controls when too short', () {
      final landscape = _resolve(
        const Size(915, 412),
        safeArea: EdgeInsets.zero,
        previewAspectRatio: 1280 / 720,
      );
      expect(landscape.frame, isNull);
      final path = landscape.restingPath;
      final bounds = path.getBounds();
      expect(_touches(path, landscape.actionStrip.inflate(4)), isFalse);
      final close = Rect.fromCenter(
        center: const Offset(915 / 2, 412 * 0.98 - 40),
        width: 80,
        height: 80,
      );
      expect(_touches(path, close), isFalse);
      _expectContains(const Offset(0, 0) & landscape.size, bounds);
    });
  });

  group('animation state', () {
    test('searches, then locks green after the blinks, once', () {
      var greens = 0;
      final c = QrViewfinderController(onGreen: () => greens++);
      expect(c.isSettled, isFalse);
      c.advance(1);
      expect(c.searchTime, 1);
      c.lock();
      expect(c.isLocked, isTrue);
      c.advance(0.2);
      expect(greens, 0);
      c.advance(0.2);
      expect(greens, 1);
      expect(c.isSettled, isTrue);
      c.advance(1);
      expect(greens, 1);
      c.reset();
      expect(c.isLocked, isFalse);
      expect(c.isSettled, isFalse);
      c.dispose();
    });

    test('reduced motion is green at once and never moves', () {
      var greens = 0;
      final c = QrViewfinderController(onGreen: () => greens++)..reduced = true;
      expect(c.isSettled, isTrue);
      c.advance(1);
      expect(c.searchTime, 0);
      c.flash();
      expect(c.flashTime, isNull);
      c.lock();
      expect(greens, 1);
      expect(c.lockTime, QrViewfinderTiming.total);
      c.dispose();
    });

    test('a partial code flashes without locking', () {
      final c = QrViewfinderController()..flash();
      expect(c.flashTime, 0);
      c.advance(QrViewfinderTiming.flash + 0.01);
      expect(c.flashTime, isNull);
      expect(c.isLocked, isFalse);
      c.dispose();
    });

    test('the acquisition lasts as long as the hand-over delay', () {
      expect(
        QrViewfinderTiming.total,
        kQrAcquireDuration.inMilliseconds / 1000,
      );
    });
  });
}
