import 'dart:math' as math;

import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Colour palette tone for [BullPatternBackground].
enum BullPatternTone {
  /// Brand red launch screen pattern (defaults to [BullPatternScrim.bottom]).
  launch,

  /// Bitcoin account hero pattern (defaults to [BullPatternScrim.top]).
  bitcoin,

  /// Instant / Liquid teal pattern (defaults to [BullPatternScrim.top]).
  instant,

  /// Ark dark slate pattern (defaults to [BullPatternScrim.top]).
  ark,

  /// Ark account's blue pattern (defaults to [BullPatternScrim.top]).
  arkBlue,
}

/// Vertical contrast scrim layered over [BullPatternBackground] so foreground
/// typography and buttons remain readable.
enum BullPatternScrim {
  /// Darkens towards the bottom (launch & onboarding CTA footer).
  bottom,

  /// Darkens towards the top (account headers & balances).
  top,

  /// Raw pattern with no scrim overlay.
  none,
}

/// Resolution-independent Bull hexagonal Y-lattice pattern painted directly on
/// [Canvas] with a built-in contrast gradient scrim (no bitmap or external SVG
/// asset dependency; works identically on mobile, desktop and web atlas).
class BullPatternBackground extends StatelessWidget {
  const BullPatternBackground({
    super.key,
    this.tone = BullPatternTone.launch,
    this.scrim,
    this.tileSize = 86.6,
    this.child,
  });

  /// Palette preset for the tiled surface.
  final BullPatternTone tone;

  /// Contrast gradient scrim over the pattern. Defaults to
  /// [BullPatternScrim.bottom] for [BullPatternTone.launch] and
  /// [BullPatternScrim.top] for account tones.
  final BullPatternScrim? scrim;

  /// Vertical tile pitch in logical pixels (matches 150×86.6 prototype tile).
  final double tileSize;

  /// Optional foreground widget layered over the pattern.
  final Widget? child;

  BullPatternScrim get _effectiveScrim =>
      scrim ??
      (tone == BullPatternTone.launch
          ? BullPatternScrim.bottom
          : BullPatternScrim.top);

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final (Color base, Color darkStroke, Color lightStroke) = switch (tone) {
      BullPatternTone.launch || BullPatternTone.bitcoin => (
        colors.primaryFixed,
        Color.lerp(colors.primaryFixed, const Color(0xFF000000), 0.22)!,
        Color.lerp(colors.primaryFixed, const Color(0xFFFFFFFF), 0.06)!,
      ),
      BullPatternTone.instant => (
        const Color(0xFF0F6E68),
        const Color(0xFF0A5651),
        colors.liquidTeal.withValues(alpha: 0.35),
      ),
      BullPatternTone.ark => (
        colors.arkSlate,
        const Color(0xFF24252B),
        const Color(0xFF42454F),
      ),
      BullPatternTone.arkBlue => (
        colors.arkBlue,
        Color.lerp(colors.arkBlue, colors.onSurfaceFixed, .16) ??
            colors.arkBlue,
        Color.lerp(colors.arkBlue, colors.onPrimary, .055) ?? colors.arkBlue,
      ),
    };

    return RepaintBoundary(
      child: CustomPaint(
        painter: _HexLatticePainter(
          base: base,
          darkStroke: darkStroke,
          lightStroke: lightStroke,
          tileHeight: tileSize,
          scrim: _effectiveScrim,
        ),
        child: child ?? const SizedBox.expand(),
      ),
    );
  }
}

class _HexLatticePainter extends CustomPainter {
  const _HexLatticePainter({
    required this.base,
    required this.darkStroke,
    required this.lightStroke,
    required this.tileHeight,
    required this.scrim,
  });

  final Color base;
  final Color darkStroke;
  final Color lightStroke;
  final double tileHeight;
  final BullPatternScrim scrim;

  static final Map<(double, double, double), Path> _pathCache = {};

  static Path _latticePath(Size size, double tileHeight) {
    final key = (
      (size.width * 2).roundToDouble() / 2,
      (size.height * 2).roundToDouble() / 2,
      tileHeight,
    );
    final cached = _pathCache[key];
    if (cached != null) return cached;

    // Matches the hexagonal Y-lattice proportions of bull-pattern-tile.svg:
    // tileWidth = tileHeight * sqrt(3), armLength = tileHeight * 0.6324.
    final h = tileHeight;
    final w = h * math.sqrt(3);
    final arm = h * 0.6324;
    final dx = arm * math.sqrt(3) / 2;
    final dy = arm * 0.5;

    final path = Path();
    final cols = (size.width / w).ceil() + 2;
    final rows = (size.height / h).ceil() + 2;

    void addVertex(double x, double y) {
      path
        ..moveTo(x, y)
        ..lineTo(x, y + arm)
        ..moveTo(x, y)
        ..lineTo(x + dx, y - dy)
        ..moveTo(x, y)
        ..lineTo(x - dx, y - dy);
    }

    for (var col = -1; col <= cols; col++) {
      for (var row = -1; row <= rows; row++) {
        final x = col * w;
        final y = row * h;
        addVertex(x, y);
        addVertex(x + w / 2, y + h / 2);
      }
    }

    if (_pathCache.length >= 8) _pathCache.clear();
    _pathCache[key] = path;
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = base);
    if (size.isEmpty || tileHeight <= 0) return;

    canvas.save();
    canvas.clipRect(rect);

    final h = tileHeight;
    final path = _latticePath(size, h);

    final outerPaint = Paint()
      ..color = darkStroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * (42.4 / 120.0)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final innerPaint = Paint()
      ..color = lightStroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * (34.0 / 120.0)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas
      ..drawPath(path, outerPaint)
      ..drawPath(path, innerPaint);

    // OLED-anchored vertical scrim gradient matching .pat-launch / .pat-btc.
    final LinearGradient? gradient = switch (scrim) {
      BullPatternScrim.bottom => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.40, 1.0],
        colors: [Color(0x0D000000), Color(0x40000000), Color(0xFA000000)],
      ),
      BullPatternScrim.top => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.60, 1.0],
        colors: [Color(0xEB000000), Color(0x8C000000), Color(0x26000000)],
      ),
      BullPatternScrim.none => null,
    };

    if (gradient != null) {
      canvas.drawRect(rect, Paint()..shader = gradient.createShader(rect));
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_HexLatticePainter oldDelegate) =>
      oldDelegate.base != base ||
      oldDelegate.darkStroke != darkStroke ||
      oldDelegate.lightStroke != lightStroke ||
      oldDelegate.tileHeight != tileHeight ||
      oldDelegate.scrim != scrim;
}
