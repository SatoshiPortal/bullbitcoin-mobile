import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:flutter/foundation.dart'
    show ValueListenable, visibleForTesting;
import 'package:flutter/scheduler.dart' show Ticker;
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

/// How long the acquisition plays before a decoded code is handed over.
const Duration kQrAcquireDuration = Duration(milliseconds: 400);

/// The zxing action row: 48 dp buttons with 10 dp of padding, above the safe
/// area.
const double kQrActionRowHeight = 10 + 48;

/// The top of the host's close glyph above `height * 0.02`: a 64 dp icon with
/// 8 dp of padding.
const double kQrCloseGlyphTop = 72;

/// Distance from the bottom edge of the screen to the top of the tallest real
/// control: the zxing buttons or the host's close button.
double qrControlsTop(Size size, EdgeInsets safeArea) => math.max(
  safeArea.bottom + kQrActionRowHeight,
  size.height * 0.02 + kQrCloseGlyphTop,
);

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
///
/// The outer frame follows the screen, not the square: its side inset comes
/// from the screen width, its bottom clears the real controls and its top
/// mirrors the bottom, so it stays centred on the (screen-centred) square. Any
/// motif without room is left out rather than overlapping another.
@immutable
class QrScanGeometry {
  /// 48 dp buttons, three of them at most, as `ReaderWidget` lays them out.
  static const Size actionStripSize = Size(144, 48);
  static const double actionStripPadding = 10;

  final Size size;
  final EdgeInsets safeArea;

  /// The area the decoder reads, in the coordinates of the widget.
  final Rect scanArea;

  /// The broken outer frame, or null when it does not fit around the scan area
  /// between the controls and the top of the screen.
  final Rect? frame;

  /// A dp-like scale of 1 at 360 dp, kept within 0.85 to 1.4.
  final double unit;

  final double hairWidth;
  final double bracketThickness;
  final double bracketArm;
  final double dotRadius;

  QrScanGeometry._({
    required this.size,
    required this.safeArea,
    required this.scanArea,
    required this.frame,
    required this.unit,
    required this.hairWidth,
    required this.bracketThickness,
    required this.bracketArm,
    required this.dotRadius,
  });

  factory QrScanGeometry.resolve({
    required Size size,
    required EdgeInsets safeArea,
    required double cropPercent,
    required double previewAspectRatio,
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
    final inset = math.max(
      (size.width * 0.05).clamp(12.0, 28.0),
      math.max(safeArea.left, safeArea.right) + 8,
    );
    final vertical = math.max(
      qrControlsTop(size, safeArea) + 8 * unit,
      safeArea.top + 12 * unit,
    );
    final candidate = Rect.fromLTRB(
      inset,
      vertical,
      size.width - inset,
      size.height - vertical,
    );
    final room = scanArea.inflate(28 * unit);
    final fits =
        candidate.width > 0 &&
        candidate.height > 0 &&
        candidate.contains(room.topLeft) &&
        candidate.contains(room.bottomRight);
    return QrScanGeometry._(
      size: size,
      safeArea: safeArea,
      scanArea: scanArea,
      frame: fits ? candidate : null,
      unit: unit,
      hairWidth: (size.shortestSide / 360).clamp(1.0, 1.5),
      bracketThickness: (side * 0.025).clamp(3.0, 5.0),
      bracketArm: (side * 0.2).clamp(20.0, 48.0),
      dotRadius: (side * 0.016).clamp(2.5, 4.5),
    );
  }

  Offset get center => scanArea.center;

  /// Where `ReaderWidget` puts its gallery, flash and camera buttons.
  Rect get actionStrip => Rect.fromLTWH(
    safeArea.left + actionStripPadding,
    size.height - safeArea.bottom - actionStripPadding - actionStripSize.height,
    actionStripSize.width,
    actionStripSize.height,
  );

  /// The lowest y that decorations around the square may reach.
  double get floor => size.height - qrControlsTop(size, safeArea) - 8 * unit;

  /// The brackets' centre line, outside the scan area so that the inner edge of
  /// the stroke is the edge of the decoded square. [spread] pushes it outwards.
  Rect bracketRect(double spread) =>
      scanArea.inflate(bracketThickness / 2 + spread);

  /// Double broken frame with cut corners, and the ruler in its top opening.
  /// Empty when there is no [frame].
  late final Path framePath = _buildFrame();

  /// Parts that never move: double marks above and below the square, and a
  /// ruler above the square when there is no outer frame to hold it.
  late final Path finePath = _buildFine();

  /// A fine cross around the centre dot, around the origin, unrotated.
  late final Path reticlePath = _buildReticle();

  static void _double(Path p, double unit, Offset a, Offset b) {
    final delta = b - a;
    if (delta.distance == 0) return;
    final n = Offset(-delta.dy, delta.dx) / delta.distance * 2 * unit;
    p
      ..moveTo(a.dx + n.dx, a.dy + n.dy)
      ..lineTo(b.dx + n.dx, b.dy + n.dy)
      ..moveTo(a.dx - n.dx, a.dy - n.dy)
      ..lineTo(b.dx - n.dx, b.dy - n.dy);
  }

  Path _buildFrame() {
    final p = Path();
    final rect = frame;
    if (rect == null) return p;
    final u = unit;
    // Opening wide enough for the close button, ruler a bit narrower.
    final opening = (rect.width * 0.34).clamp(96.0, 220.0);
    final rulerWidth = opening * 0.7;
    final armX = math.max(0.0, (rect.width - opening) / 2);
    final cy = scanArea.center.dy;
    final armY = math.max(
      0.0,
      math.min(
        rect.height * 0.26,
        math.min(cy - rect.top, rect.bottom - cy) - 24 * u,
      ),
    );
    final gap = 4 * u;
    final cut = (rect.shortestSide * 0.03).clamp(8.0, 16.0);
    _corners(p, rect, cut, armX, armY);
    _corners(p, rect.deflate(gap), cut - gap * (2 - math.sqrt2), armX, armY);

    // Ruler centred in the top opening, ticks rising from the frame's top line.
    final cx = rect.center.dx;
    final x0 = cx - rulerWidth / 2;
    p
      ..moveTo(x0, rect.top)
      ..lineTo(x0 + rulerWidth, rect.top);
    for (var i = 0; i < 7; i++) {
      final x = x0 + rulerWidth * i / 6;
      final h = i == 3 ? 9 * u : (i.isEven ? 6 * u : 3.5 * u);
      p
        ..moveTo(x, rect.top)
        ..lineTo(x, rect.top - h);
    }
    p
      ..moveTo(cx, rect.top + 3 * u)
      ..lineTo(cx - 3.5 * u, rect.top + 9 * u)
      ..lineTo(cx + 3.5 * u, rect.top + 9 * u)
      ..close();
    return p;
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

  Path _buildFine() {
    final p = Path();
    final u = unit;
    final scan = scanArea;
    final off = bracketThickness + 5 * u;
    final len = (scan.shortestSide * 0.07).clamp(8.0, 16.0);
    final x = scan.center.dx;
    if (frame != null) {
      if (scan.top - off - len >= safeArea.top) {
        _double(
          p,
          u,
          Offset(x, scan.top - off - len),
          Offset(x, scan.top - off),
        );
      }
    } else {
      final base = scan.top - bracketThickness - 15 * u;
      final width = (scan.width * 0.55).clamp(50 * u, 150 * u);
      final x0 = x - width / 2;
      if (base - 12 * u > safeArea.top) {
        p
          ..moveTo(x0, base)
          ..lineTo(x0 + width, base);
        for (var i = 0; i <= 8; i++) {
          final tx = x0 + width * i / 8;
          final h = i == 4 ? 10 * u : (i.isEven ? 6.5 * u : 3.5 * u);
          p
            ..moveTo(tx, base)
            ..lineTo(tx, base - h);
        }
        p
          ..moveTo(x - 4 * u, base + 3 * u)
          ..lineTo(x + 4 * u, base + 3 * u)
          ..lineTo(x, base + 9 * u)
          ..close();
      }
    }
    if (scan.bottom + off + len <= floor) {
      _double(
        p,
        u,
        Offset(x, scan.bottom + off),
        Offset(x, scan.bottom + off + len),
      );
    }
    return p;
  }

  Path _buildReticle() {
    final p = Path();
    final inner = dotRadius + 2.5 * unit;
    final outer = (scanArea.shortestSide * 0.085).clamp(10.0, 22.0);
    for (final s in [-1.0, 1.0]) {
      _double(p, unit, Offset(s * inner, 0), Offset(s * outer, 0));
      _double(p, unit, Offset(0, s * inner), Offset(0, s * outer));
    }
    return p;
  }

  /// A rail on each side, from the screen edge towards the square: hollow
  /// triangle, double line and dashes. Skipped when the side is too narrow.
  /// [spread] pushes the inner end away from the square.
  Path railsPath(double spread) {
    final p = Path();
    final y = scanArea.center.dy;
    for (final left in [true, false]) {
      final sign = left ? 1.0 : -1.0; // towards the square
      final x0 = left
          ? safeArea.left + 4 * unit
          : size.width - safeArea.right - 4 * unit;
      final stop =
          (left ? scanArea.left : scanArea.right) -
          sign * (bracketThickness + 10 * unit + spread);
      if ((stop - x0) * sign < 32 * unit) continue;
      final head = 8 * unit;
      p
        ..moveTo(x0, y - 5 * unit)
        ..lineTo(x0 + sign * head, y)
        ..lineTo(x0, y + 5 * unit)
        ..close();
      final start = x0 + sign * (head + 3 * unit);
      final run = (stop - start) * sign;
      Offset at(double t) => Offset(start + sign * run * t, y);
      final dash = (run * 0.14).clamp(4 * unit, 12 * unit) / run;
      _double(p, unit, at(0), at(0.45));
      _double(p, unit, at(0.62), at(0.62 + dash));
      _double(p, unit, at(1 - dash), at(1));
    }
    return p;
  }

  /// The four corner brackets, as a centre line.
  Path bracketsPath(double spread) {
    final r = bracketRect(spread);
    final a = bracketArm;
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

  /// Everything that stays still while searching, as one path: the frame, the
  /// fixed marks, the rails and the reticle, for geometry checks.
  Path get restingPath => Path()
    ..addPath(framePath, Offset.zero)
    ..addPath(finePath, Offset.zero)
    ..addPath(railsPath(0), Offset.zero)
    ..addPath(reticlePath, center);
}

/// Timings, in seconds.
abstract final class QrViewfinderTiming {
  static const breath = 2.4;
  static const rotation = 16.0;
  static const snap = 0.11;
  static const blinkEnd = 0.35;
  static const blinks = 3;
  static const total = 0.4;
  static const flash = 0.2;
}

/// The animation state of a [QrViewfinder], advanced by its single ticker.
/// Listeners repaint the painter only.
class QrViewfinderController extends ChangeNotifier {
  /// Called once per acquisition, when the brackets turn green.
  final VoidCallback? onGreen;

  /// Reduced motion: no sweep, rotation or blinking; green at once.
  bool reduced = false;

  /// Seconds spent searching; frozen once locked.
  double searchTime = 0;

  /// Seconds since acquisition, or null while searching.
  double? lockTime;

  /// Seconds since a partial code was received, or null.
  double? flashTime;

  /// Flips once when a code is locked and back on [reset]: the only thing the
  /// static layer listens to.
  final ValueNotifier<bool> lockState = ValueNotifier<bool>(false);

  double _rotationAtLock = 0;
  bool _greenSent = false;

  QrViewfinderController({this.onGreen});

  @override
  void dispose() {
    lockState.dispose();
    super.dispose();
  }

  bool get isLocked => lockTime != null;

  double get lockedRotation => _rotationAtLock;

  double get rotation => searchTime * 2 * math.pi / QrViewfinderTiming.rotation;

  /// Nothing left to animate: the ticker can rest.
  bool get isSettled {
    final locked = lockTime;
    if (locked != null) return locked >= QrViewfinderTiming.total;
    return reduced;
  }

  /// A valid code was decoded: tighten, blink, then stay green.
  void lock() {
    if (isLocked) return;
    _rotationAtLock = rotation;
    flashTime = null;
    if (reduced) {
      lockTime = QrViewfinderTiming.total;
      _sendGreen();
    } else {
      lockTime = 0;
    }
    lockState.value = true;
    notifyListeners();
  }

  /// A part of a longer code was received: a brief green flash, still searching.
  void flash() {
    if (reduced || isLocked) return;
    flashTime = 0;
    notifyListeners();
  }

  void reset() {
    searchTime = 0;
    lockTime = null;
    flashTime = null;
    _greenSent = false;
    lockState.value = false;
    notifyListeners();
  }

  void advance(double dt) {
    final locked = lockTime;
    if (locked != null) {
      if (locked >= QrViewfinderTiming.total) return;
      final next = locked + dt;
      lockTime = next;
      if (next >= QrViewfinderTiming.blinkEnd) _sendGreen();
    } else if (reduced) {
      return;
    } else {
      searchTime += dt;
      final flashing = flashTime;
      if (flashing != null) {
        final next = flashing + dt;
        flashTime = next >= QrViewfinderTiming.flash ? null : next;
      }
    }
    notifyListeners();
  }

  void _sendGreen() {
    if (_greenSent) return;
    _greenSent = true;
    onGreen?.call();
  }
}

/// The viewfinder: an interpretation of the Bull madex reticle that follows the
/// scan area. It searches until [controller] locks, then acquires. One ticker
/// drives it, resting when hidden (`TickerMode`), settled or in reduced motion.
class QrViewfinder extends StatefulWidget {
  final QrViewfinderController controller;
  final double cropPercent;
  final double previewAspectRatio;

  const QrViewfinder({
    super.key,
    required this.controller,
    this.cropPercent = kQrCropPercent,
    this.previewAspectRatio = kQrAssumedPreviewAspectRatio,
  });

  @override
  State<QrViewfinder> createState() => _QrViewfinderState();
}

class _QrViewfinderState extends State<QrViewfinder>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_ensureTicking);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.controller.reduced = MediaQuery.disableAnimationsOf(context);
    _ensureTicking();
  }

  @override
  void didUpdateWidget(QrViewfinder old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_ensureTicking);
      widget.controller.addListener(_ensureTicking);
      widget.controller.reduced = MediaQuery.disableAnimationsOf(context);
      _ensureTicking();
    }
  }

  void _ensureTicking() {
    if (!_ticker.isActive && !widget.controller.isSettled) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final controller = widget.controller;
    controller.advance((elapsed - _last).inMicroseconds / 1e6);
    _last = elapsed;
    if (controller.isSettled && _ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_ensureTicking);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final safeArea = MediaQuery.paddingOf(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            if (!size.isFinite || size.isEmpty) return const SizedBox();
            final geometry = QrScanGeometry.resolve(
              size: size,
              safeArea: safeArea,
              cropPercent: widget.cropPercent,
              previewAspectRatio: widget.previewAspectRatio,
            );
            final halo = colors.onSurfaceFixed.withValues(alpha: 0.65);
            return Stack(
              fit: StackFit.expand,
              children: [
                // Painted again only on a new size, theme or lock state.
                RepaintBoundary(
                  child: CustomPaint(
                    size: size,
                    isComplex: true,
                    willChange: false,
                    painter: QrViewfinderStaticPainter(
                      lockState: widget.controller.lockState,
                      geometry: geometry,
                      scrim: colors.onSurfaceFixed.withValues(alpha: 0.55),
                      lineColor: colors.surfaceFixed,
                      haloColor: halo,
                    ),
                  ),
                ),
                // The only layer that follows the animation clock.
                RepaintBoundary(
                  child: CustomPaint(
                    size: size,
                    painter: QrViewfinderPainter(
                      controller: widget.controller,
                      geometry: geometry,
                      lineColor: colors.surfaceFixed,
                      haloColor: halo,
                      searchColor: colors.primaryFixed,
                      lockedColor: colors.success,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

Paint _stroke(Color color, double width) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeJoin = StrokeJoin.miter
  ..strokeCap = StrokeCap.butt
  ..color = color;

/// What never moves: the scrim around the scan area, the outer frame with its
/// ruler, the rails and the marks. Repainted only when its inputs change, and
/// the frame brightens once when a code is locked.
class QrViewfinderStaticPainter extends CustomPainter {
  /// Counts paints, to prove the layer rests while searching.
  @visibleForTesting
  static int paintCount = 0;

  final ValueListenable<bool> lockState;
  final QrScanGeometry geometry;
  final Color scrim;
  final Color lineColor;
  final Color haloColor;

  late final Paint _scrim = Paint()..color = scrim;
  late final Paint _halo = _stroke(haloColor, geometry.hairWidth + 1);
  late final Paint _line = _stroke(lineColor, geometry.hairWidth);

  QrViewfinderStaticPainter({
    required this.lockState,
    required this.geometry,
    required this.scrim,
    required this.lineColor,
    required this.haloColor,
  }) : super(repaint: lockState);

  @override
  void paint(Canvas canvas, Size size) {
    paintCount++;
    final g = geometry;
    final scan = g.scanArea;
    // Four rectangles around the square: no path operation, no layer.
    canvas
      ..drawRect(Rect.fromLTRB(0, 0, size.width, scan.top), _scrim)
      ..drawRect(Rect.fromLTRB(0, scan.bottom, size.width, size.height), _scrim)
      ..drawRect(Rect.fromLTRB(0, scan.top, scan.left, scan.bottom), _scrim)
      ..drawRect(
        Rect.fromLTRB(scan.right, scan.top, size.width, scan.bottom),
        _scrim,
      );

    // The outer frame is dim while searching and full once locked.
    if (g.frame != null) {
      canvas
        ..drawPath(g.framePath, _halo)
        ..drawPath(
          g.framePath,
          _line
            ..color = lineColor.withValues(alpha: lockState.value ? 1 : 0.65),
        );
    }
    canvas
      ..drawPath(g.finePath, _halo)
      ..drawPath(g.finePath, _stroke(lineColor, g.hairWidth))
      ..drawPath(g.railsPath(0), _halo)
      ..drawPath(g.railsPath(0), _stroke(lineColor, g.hairWidth));
  }

  @override
  bool shouldRepaint(QrViewfinderStaticPainter old) =>
      old.lockState != lockState ||
      old.geometry.size != geometry.size ||
      old.geometry.safeArea != geometry.safeArea ||
      old.geometry.scanArea != geometry.scanArea ||
      old.geometry.frame != geometry.frame ||
      old.scrim != scrim ||
      old.lineColor != lineColor ||
      old.haloColor != haloColor;
}

/// What moves: the brackets and the reticle with its dot. A frame costs a
/// handful of short strokes, with no layer, shader or path operation.
class QrViewfinderPainter extends CustomPainter {
  /// Counts paints, for tests.
  @visibleForTesting
  static int paintCount = 0;

  final QrViewfinderController controller;
  final QrScanGeometry geometry;
  final Color lineColor;
  final Color haloColor;
  final Color searchColor;
  final Color lockedColor;

  late final Path _corner = Path()
    ..moveTo(0, geometry.bracketArm)
    ..lineTo(0, 0)
    ..lineTo(geometry.bracketArm, 0);
  late final Paint _halo = _stroke(haloColor, geometry.hairWidth + 1);
  late final Paint _line = _stroke(lineColor, geometry.hairWidth);
  late final Paint _bracketHalo = _stroke(
    haloColor,
    geometry.bracketThickness + 1.5,
  );
  late final Paint _bracket = _stroke(searchColor, geometry.bracketThickness);
  late final Paint _dotHalo = Paint()..color = haloColor;
  late final Paint _dot = Paint()..color = searchColor;

  QrViewfinderPainter({
    required this.controller,
    required this.geometry,
    required this.lineColor,
    required this.haloColor,
    required this.searchColor,
    required this.lockedColor,
  }) : super(repaint: controller);

  static double _easeOut(double t) =>
      1 - math.pow(1 - t.clamp(0.0, 1.0), 3).toDouble();

  @override
  void paint(Canvas canvas, Size size) {
    paintCount++;
    final g = geometry;
    final u = g.unit;
    final reduced = controller.reduced;
    final lockTime = controller.lockTime;
    final searchTime = controller.searchTime;
    final breath =
        (1 + math.sin(searchTime * 2 * math.pi / QrViewfinderTiming.breath)) *
        1.5 *
        u;

    var spread = 0.0;
    var rotation = 0.0;
    var bracketColor = searchColor;
    var bracketAlpha = 1.0;
    var greenDot = false;
    if (lockTime == null) {
      if (!reduced) {
        spread = breath;
        rotation = controller.rotation;
      }
      final flash = controller.flashTime;
      if (flash != null) {
        bracketColor =
            Color.lerp(
              searchColor,
              lockedColor,
              1 - flash / QrViewfinderTiming.flash,
            ) ??
            searchColor;
      }
    } else if (reduced) {
      bracketColor = lockedColor;
      greenDot = true;
    } else {
      final snap = _easeOut(lockTime / QrViewfinderTiming.snap);
      spread = (breath + 8 * u) * (1 - snap);
      final from = controller.lockedRotation;
      final target = (from / (math.pi / 2)).round() * math.pi / 2;
      rotation = from + (target - from) * snap;
      if (lockTime >= QrViewfinderTiming.snap &&
          lockTime < QrViewfinderTiming.blinkEnd) {
        final per =
            (QrViewfinderTiming.blinkEnd - QrViewfinderTiming.snap) /
            QrViewfinderTiming.blinks;
        final phase = ((lockTime - QrViewfinderTiming.snap) / per) % 1;
        bracketAlpha = phase < 0.5 ? 1.0 : 0.2;
      } else if (lockTime >= QrViewfinderTiming.blinkEnd) {
        bracketColor = lockedColor;
        greenDot = true;
      }
    }

    // Brackets: one corner path drawn four times, mirrored into place.
    _bracketHalo.color = haloColor.withValues(
      alpha: haloColor.a * bracketAlpha,
    );
    _bracket.color = bracketColor.withValues(alpha: bracketAlpha);
    final half = g.scanArea.width / 2 + g.bracketThickness / 2 + spread;
    for (final sx in const [-1.0, 1.0]) {
      for (final sy in const [-1.0, 1.0]) {
        canvas
          ..save()
          ..translate(g.center.dx + sx * half, g.center.dy + sy * half)
          ..scale(sx, sy)
          ..drawPath(_corner, _bracketHalo)
          ..drawPath(_corner, _bracket)
          ..restore();
      }
    }

    canvas
      ..save()
      ..translate(g.center.dx, g.center.dy)
      ..rotate(rotation)
      ..drawPath(g.reticlePath, _halo)
      ..drawPath(g.reticlePath, _line)
      ..restore();

    _dot.color = greenDot ? lockedColor : searchColor;
    canvas
      ..drawCircle(g.center, g.dotRadius + 0.75, _dotHalo)
      ..drawCircle(g.center, g.dotRadius, _dot);
  }

  @override
  bool shouldRepaint(QrViewfinderPainter old) =>
      old.controller != controller ||
      old.geometry.size != geometry.size ||
      old.geometry.scanArea != geometry.scanArea ||
      old.lineColor != lineColor ||
      old.haloColor != haloColor ||
      old.searchColor != searchColor ||
      old.lockedColor != lockedColor;
}
