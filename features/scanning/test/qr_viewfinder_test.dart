import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scanning/src/qr_viewfinder.dart';

/// A notched phone, or a small one with only a status bar.
EdgeInsets _safeAreaOf(Size size) => size.height < 700
    ? const EdgeInsets.only(top: 24)
    : const EdgeInsets.fromLTRB(0, 48, 0, 34);

/// 6a, small phone, mainstream phone, large phone, tablet, landscape phone.
const _portraitSizes = [
  Size(320, 568),
  Size(360, 800),
  Size(412, 915),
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
/// Follows `ReaderWidget.processImageStream` (crop of `cropPercent` of the
/// frame's shorter side, centred) and `CameraPreview` under `BoxFit.cover`.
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

    test('derives the preview ratio like ReaderWidget does', () {
      expect(
        qrPreviewAspectRatio(
          sensorAspectRatio: 16 / 9,
          orientation: DeviceOrientation.portraitUp,
        ),
        closeTo(9 / 16, 1e-9),
      );
      expect(
        qrPreviewAspectRatio(
          sensorAspectRatio: 16 / 9,
          orientation: DeviceOrientation.landscapeLeft,
        ),
        closeTo(16 / 9, 1e-9),
      );
    });
  });

  group('red brackets', () {
    test('hug the outside of the scan area', () {
      for (final size in _portraitSizes) {
        final g = _resolve(size);
        final bounds = QrViewfinderPainter.bracketPath(g).getBounds();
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

  group('frame and ornaments', () {
    test('stay inside the safe area and above the reserved bottom', () {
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
        final bounds = QrViewfinderPainter.finePath(g).getBounds();
        _expectContains(safe, bounds, reason: '$size');
        expect(
          frame!.bottom,
          lessThanOrEqualTo(safe.bottom - kQrBottomReserve),
        );
        expect(frame.contains(g.scanArea.topLeft), isTrue);
        expect(frame.contains(g.scanArea.bottomRight), isTrue);
      }
    });

    test('keep clear of the action buttons and the host close button', () {
      for (final size in _portraitSizes) {
        final g = _resolve(size);
        final path = QrViewfinderPainter.finePath(g);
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
        // And the UR progress card, 100 dp up, 16 dp from each side.
        final progress = Rect.fromLTRB(
          16,
          size.height - 100 - 56,
          size.width - 16,
          size.height - 100,
        );
        final frame = g.frame!;
        expect(frame.bottom, lessThanOrEqualTo(progress.top), reason: '$size');
      }
    });

    test('reach the screen sides in the rails, never the scan area', () {
      final g = _resolve(const Size(412, 915));
      final bounds = QrViewfinderPainter.finePath(g).getBounds();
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
      final path = QrViewfinderPainter.finePath(landscape);
      final bounds = path.getBounds();
      expect(_touches(path, landscape.actionStrip.inflate(4)), isFalse);
      final close = Rect.fromCenter(
        center: Offset(915 / 2, 412 * 0.98 - 40),
        width: 80,
        height: 80,
      );
      expect(_touches(path, close), isFalse);
      _expectContains(const Offset(0, 0) & landscape.size, bounds);
    });
  });
}
