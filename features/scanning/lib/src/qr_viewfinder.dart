import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:material_ui/material_ui.dart';

/// The share of the camera frame's shorter side that `ReaderWidget` decodes.
///
/// One value feeds both the decoder and the viewfinder, so the red brackets
/// cannot drift away from the area that is really scanned.
const double kQrCropPercent = 0.5;

/// The preview ratio (width / height) assumed until the camera reports its own.
///
/// `ResolutionPreset.high` is 720p, so a portrait preview is 9:16. Nothing is
/// decoded before the camera is ready, so this only shapes the first frames.
const double kQrAssumedPreviewAspectRatio = 9 / 16;

/// Height kept free under the frame, measured from the bottom safe area.
///
/// It clears the 68 dp strip of `ReaderWidget` action buttons (48 dp buttons
/// with 10 dp of padding), the 64 dp close icon that hosts place 2% of the
/// screen height above the bottom edge, and the UR progress card that sits
/// 100 dp above the bottom edge.
const double kQrBottomReserve = 168;

/// The preview aspect ratio (width / height) `ReaderWidget` lays out for a
/// camera whose sensor ratio is [sensorAspectRatio] in [orientation]: the sensor
/// ratio in landscape, its inverse otherwise.
///
/// Mirrors `ReaderWidget._previewSizeIn` (flutter_zxing 3.1.1), which picks the
/// orientation the same way `CameraPreview` does.
double qrPreviewAspectRatio({
  required double sensorAspectRatio,
  required DeviceOrientation orientation,
}) {
  final isLandscape =
      orientation == DeviceOrientation.landscapeLeft ||
      orientation == DeviceOrientation.landscapeRight;
  return isLandscape ? sensorAspectRatio : 1 / sensorAspectRatio;
}

/// Where the decoder looks and where the viewfinder is drawn, from layout alone.
///
/// `ReaderWidget` scans a centred square of `cropPercent` of the camera
/// frame's shorter side. The preview covers the widget (`BoxFit.cover`) with
/// the camera's aspect ratio, so that square lands on the screen with side
/// `min(preview.shortestSide * cropPercent, size.shortestSide)`, centred. The
/// stock overlay cut-out uses the same formula.
@immutable
class QrScanGeometry {
  /// 48 dp buttons, three of them at most, as `ReaderWidget` lays them out.
  static const Size actionStripSize = Size(144, 48);
  static const double actionStripPadding = 10;

  final Size size;
  final EdgeInsets safeArea;

  /// The area the decoder reads, in the coordinates of the widget.
  final Rect scanArea;

  /// The broken outer frame, or null when it cannot fit around the scan area
  /// without entering the space reserved at the bottom.
  final Rect? frame;

  /// A dp-like scale of 1 at 360 dp, kept within 0.85 to 1.4.
  final double unit;

  QrScanGeometry._({
    required this.size,
    required this.safeArea,
    required this.scanArea,
    required this.frame,
    required this.unit,
  });

  factory QrScanGeometry.resolve({
    required Size size,
    required EdgeInsets safeArea,
    required double cropPercent,
    required double previewAspectRatio,
    double bottomReserve = kQrBottomReserve,
  }) {
    final preview = size.width / size.height > previewAspectRatio
        ? Size(size.width, size.width / previewAspectRatio)
        : Size(size.height * previewAspectRatio, size.height);
    final side = math.min(
      preview.shortestSide * cropPercent.clamp(0.0, 1.0),
      size.shortestSide,
    );
    final scanArea = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: side,
      height: side,
    );
    final unit = (size.shortestSide / 360).clamp(0.85, 1.4);
    final margin = 16 * unit;
    final candidate = Rect.fromLTRB(
      safeArea.left + margin,
      safeArea.top + margin,
      size.width - safeArea.right - margin,
      size.height - safeArea.bottom - bottomReserve,
    );
    final fits =
        candidate.width > 0 &&
        candidate.height > 0 &&
        candidate.contains(scanArea.inflate(28 * unit).topLeft) &&
        candidate.contains(scanArea.inflate(28 * unit).bottomRight);
    return QrScanGeometry._(
      size: size,
      safeArea: safeArea,
      scanArea: scanArea,
      frame: fits ? candidate : null,
      unit: unit,
    );
  }

  /// Hairline width, bounded so it never fattens on a tablet.
  double get hairWidth => (size.shortestSide / 360).clamp(1.0, 1.5);

  /// Thickness of the red brackets, drawn outside [scanArea].
  double get bracketThickness => (scanArea.shortestSide * 0.025).clamp(3, 5);

  double get bracketArm => (scanArea.shortestSide * 0.2).clamp(20, 48);

  double get dotRadius => (scanArea.shortestSide * 0.016).clamp(2.5, 4.5);

  Offset get center => scanArea.center;

  /// Where `ReaderWidget` puts its gallery, flash and camera buttons.
  Rect get actionStrip => Rect.fromLTWH(
    safeArea.left + actionStripPadding,
    size.height - safeArea.bottom - actionStripPadding - actionStripSize.height,
    actionStripSize.width,
    actionStripSize.height,
  );

  /// Width of the notch in the horizontal sides of the frame.
  double get frameNotch => rulerWidth + 28 * unit;

  double get rulerWidth =>
      ((frame?.width ?? 0) * 0.22).clamp(50 * unit, 120 * unit);
}

/// The viewfinder: an interpretation of the Bull madex reticle that follows the
/// scan area. Static, so reduced motion needs no special case.
class QrViewfinder extends StatelessWidget {
  final double cropPercent;
  final double previewAspectRatio;

  const QrViewfinder({
    super.key,
    this.cropPercent = kQrCropPercent,
    this.previewAspectRatio = kQrAssumedPreviewAspectRatio,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final safeArea = MediaQuery.paddingOf(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              if (!size.isFinite || size.isEmpty) return const SizedBox();
              return CustomPaint(
                size: size,
                painter: QrViewfinderPainter(
                  geometry: QrScanGeometry.resolve(
                    size: size,
                    safeArea: safeArea,
                    cropPercent: cropPercent,
                    previewAspectRatio: previewAspectRatio,
                  ),
                  lineColor: colors.surfaceFixed,
                  accentColor: colors.primaryFixed,
                  haloColor: colors.onSurfaceFixed.withValues(alpha: 0.5),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class QrViewfinderPainter extends CustomPainter {
  final QrScanGeometry geometry;
  final Color lineColor;
  final Color accentColor;
  final Color haloColor;

  const QrViewfinderPainter({
    required this.geometry,
    required this.lineColor,
    required this.accentColor,
    required this.haloColor,
  });

  /// Everything drawn as a hairline: frame, ruler, rails, ticks and reticle.
  static Path finePath(QrScanGeometry g) {
    final path = Path();
    final frame = g.frame;
    if (frame != null) _frame(path, g, frame);
    _rails(path, g);
    _edgeTicks(path, g);
    _reticle(path, g);
    return path;
  }

  /// The four red corner brackets, as a centre line.
  ///
  /// The stroke is [QrScanGeometry.bracketThickness] wide and lies outside the
  /// scan area, so the inner edge of each bracket is the edge of the decoded
  /// square.
  static Path bracketPath(QrScanGeometry g) {
    final r = g.scanArea.inflate(g.bracketThickness / 2);
    final a = g.bracketArm;
    return Path()
      ..moveTo(r.left, r.top + a)
      ..lineTo(r.left, r.top)
      ..lineTo(r.left + a, r.top)
      ..moveTo(r.right - a, r.top)
      ..lineTo(r.right, r.top)
      ..lineTo(r.right, r.top + a)
      ..moveTo(r.right, r.bottom - a)
      ..lineTo(r.right, r.bottom)
      ..lineTo(r.right - a, r.bottom)
      ..moveTo(r.left + a, r.bottom)
      ..lineTo(r.left, r.bottom)
      ..lineTo(r.left, r.bottom - a);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final fine = finePath(geometry);
    final brackets = bracketPath(geometry);
    final hair = geometry.hairWidth;
    final t = geometry.bracketThickness;
    Paint stroke(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.miter
      ..strokeCap = StrokeCap.butt
      ..color = color;

    canvas
      ..drawPath(fine, stroke(haloColor, hair + 1))
      ..drawPath(fine, stroke(lineColor, hair))
      ..drawPath(brackets, stroke(haloColor, t + 1.5))
      ..drawPath(brackets, stroke(accentColor, t))
      ..drawCircle(
        geometry.center,
        geometry.dotRadius + 0.75,
        Paint()..color = haloColor,
      )
      ..drawCircle(
        geometry.center,
        geometry.dotRadius,
        Paint()..color = accentColor,
      );
  }

  @override
  bool shouldRepaint(QrViewfinderPainter old) =>
      old.geometry.size != geometry.size ||
      old.geometry.safeArea != geometry.safeArea ||
      old.geometry.scanArea != geometry.scanArea ||
      old.geometry.frame != geometry.frame ||
      old.lineColor != lineColor ||
      old.accentColor != accentColor ||
      old.haloColor != haloColor;

  static void _double(Path p, QrScanGeometry g, Offset a, Offset b) {
    final delta = b - a;
    if (delta.distance == 0) return;
    final normal = Offset(-delta.dy, delta.dx) / delta.distance * 2 * g.unit;
    p
      ..moveTo(a.dx + normal.dx, a.dy + normal.dy)
      ..lineTo(b.dx + normal.dx, b.dy + normal.dy)
      ..moveTo(a.dx - normal.dx, a.dy - normal.dy)
      ..lineTo(b.dx - normal.dx, b.dy - normal.dy);
  }

  /// Double broken frame with cut corners: the long sides open in the middle,
  /// the top opening holding the ruler.
  static void _frame(Path p, QrScanGeometry g, Rect frame) {
    final u = g.unit;
    final armX = (frame.width - g.frameNotch) / 2;
    final centerY = g.center.dy;
    // The side openings stay centred on the scan area so the rails cross them.
    final armY = math.max(
      0.0,
      math.min(
        frame.height * 0.26,
        math.min(centerY - frame.top, frame.bottom - centerY) - 24 * u,
      ),
    );
    final gap = 4 * u;
    final cut = 10 * u;
    _corners(p, frame, cut, armX, armY);
    _corners(p, frame.deflate(gap), cut - gap * (2 - math.sqrt2), armX, armY);

    // Ruler centred in the top opening, ticks rising from the frame's top line.
    final cx = frame.center.dx;
    final width = g.rulerWidth;
    final x0 = cx - width / 2;
    p
      ..moveTo(x0, frame.top)
      ..lineTo(x0 + width, frame.top);
    for (var i = 0; i < 7; i++) {
      final x = x0 + width * i / 6;
      final h = i == 3 ? 9 * u : (i.isEven ? 6 * u : 3.5 * u);
      p
        ..moveTo(x, frame.top)
        ..lineTo(x, frame.top - h);
    }
    p
      ..moveTo(cx, frame.top + 3 * u)
      ..lineTo(cx - 3.5 * u, frame.top + 9 * u)
      ..lineTo(cx + 3.5 * u, frame.top + 9 * u)
      ..close();
  }

  static void _corners(Path p, Rect r, double cut, double armX, double armY) {
    final xl = r.left + armX;
    final xr = r.right - armX;
    final yt = r.top + armY;
    final yb = r.bottom - armY;
    p
      ..moveTo(r.left, yt)
      ..lineTo(r.left, r.top + cut)
      ..lineTo(r.left + cut, r.top)
      ..lineTo(xl, r.top)
      ..moveTo(xr, r.top)
      ..lineTo(r.right - cut, r.top)
      ..lineTo(r.right, r.top + cut)
      ..lineTo(r.right, yt)
      ..moveTo(r.right, yb)
      ..lineTo(r.right, r.bottom - cut)
      ..lineTo(r.right - cut, r.bottom)
      ..lineTo(xr, r.bottom)
      ..moveTo(xl, r.bottom)
      ..lineTo(r.left + cut, r.bottom)
      ..lineTo(r.left, r.bottom - cut)
      ..lineTo(r.left, yb);
  }

  /// A rail on each side of the scan area: triangle, double line and dashes
  /// pointing at the centre. Skipped when the side is too narrow to hold one.
  static void _rails(Path p, QrScanGeometry g) {
    final u = g.unit;
    final y = g.center.dy;
    final scan = g.scanArea;
    for (final left in [true, false]) {
      final sign = left ? 1.0 : -1.0;
      final x0 = left
          ? g.safeArea.left + 4 * u
          : g.size.width - g.safeArea.right - 4 * u;
      final stop = (left ? scan.left : scan.right) - sign * 12 * u;
      final length = (stop - x0) * sign;
      if (length < 32 * u) continue;
      final head = 8 * u;
      p
        ..moveTo(x0, y - 5 * u)
        ..lineTo(x0 + sign * head, y)
        ..lineTo(x0, y + 5 * u)
        ..close();
      final start = x0 + sign * (head + 3 * u);
      final run = (stop - start) * sign;
      Offset at(double t) => Offset(start + sign * run * t, y);
      final dash = (run * 0.14).clamp(4 * u, 12 * u) / run;
      _double(p, g, at(0), at(0.45));
      _double(p, g, at(0.62), at(0.62 + dash));
      _double(p, g, at(1 - dash), at(1));
    }
  }

  /// Short double ticks above and below the middle of the scan area.
  static void _edgeTicks(Path p, QrScanGeometry g) {
    final scan = g.scanArea;
    final length = (scan.shortestSide * 0.07).clamp(8.0, 16.0);
    final offset = 5 * g.unit;
    final x = scan.center.dx;
    final top = scan.top - offset;
    final bottom = scan.bottom + offset;
    if (top - length >= 0) {
      _double(p, g, Offset(x, top - length), Offset(x, top));
    }
    final floor = g.size.height - g.safeArea.bottom - kQrBottomReserve;
    if (bottom + length <= floor) {
      _double(p, g, Offset(x, bottom), Offset(x, bottom + length));
    }
  }

  /// A fine cross around the centre dot.
  static void _reticle(Path p, QrScanGeometry g) {
    final c = g.center;
    final inner = g.dotRadius + 2.5 * g.unit;
    final outer = (g.scanArea.shortestSide * 0.085).clamp(10.0, 22.0);
    for (final s in [-1.0, 1.0]) {
      _double(
        p,
        g,
        Offset(c.dx + s * inner, c.dy),
        Offset(c.dx + s * outer, c.dy),
      );
      _double(
        p,
        g,
        Offset(c.dx, c.dy + s * inner),
        Offset(c.dx, c.dy + s * outer),
      );
    }
  }
}
