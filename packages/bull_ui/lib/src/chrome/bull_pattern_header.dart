import 'package:material_ui/material_ui.dart';

import '../theme/bull_pattern_colors.dart';

/// A branded header surface: the Bull pattern, darkened from the top, under
/// caller content.
///
/// [child] carries the screen's own top bar, eyebrow, amount and status. The
/// pattern is decorative fixed brand art rather than theme colour, so a header
/// looks the same in a light and a dark theme. [scheme] picks the account
/// variant. [safeAreaTop] keeps the content below the status bar; the bottom
/// inset is never consumed.
class BullPatternHeader extends StatelessWidget {
  /// Creates a patterned header around [child].
  const BullPatternHeader({
    super.key,
    required this.child,
    this.scheme = BullPatternScheme.bitcoin,
    this.padding = const EdgeInsets.fromLTRB(20, 0, 20, 22),
    this.safeAreaTop = true,
  });

  /// The content drawn above the pattern, supplied by the caller.
  final Widget child;

  /// The fixed art palette of the surface.
  final BullPatternScheme scheme;

  /// The inset around [child]; the top value is added below the status bar.
  final EdgeInsetsGeometry padding;

  /// Whether the content starts below the top `MediaQuery` padding.
  final bool safeAreaTop;

  @override
  Widget build(BuildContext context) {
    final colors = BullPatternColors.of(scheme);
    return ClipRect(
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: CustomPaint(
                painter: _BullPatternPainter(colors),
                isComplex: true,
                willChange: false,
              ),
            ),
          ),
          SafeArea(
            top: safeAreaTop,
            bottom: false,
            child: Padding(padding: padding, child: child),
          ),
        ],
      ),
    );
  }
}

/// The tile geometry of `assets/bull-pattern-tile.svg`.
///
/// The launch, Bitcoin, Instant and Ark tiles share this one path; only the
/// rectangle fill and the two stroke colours differ. The path holds absolute
/// `M` and `L` commands only, which [_parsePatternPath] reads.
final Path _patternPath = _parsePatternPath(
  'M-415.69,-240.00L-415.69,-164.11M-415.69,-240.00L-349.97,-277.95M-415.69,-240.00L-481.42,-277.95'
  'M-311.77,-180.00L-311.77,-104.11M-311.77,-180.00L-246.05,-217.95M-311.77,-180.00L-377.49,-217.95'
  'M-415.69,-120.00L-415.69,-44.11M-415.69,-120.00L-349.97,-157.95M-415.69,-120.00L-481.42,-157.95'
  'M-311.77,-60.00L-311.77,15.89M-311.77,-60.00L-246.05,-97.95M-311.77,-60.00L-377.49,-97.95'
  'M-415.69,0.00L-415.69,75.89M-415.69,0.00L-349.97,-37.95M-415.69,0.00L-481.42,-37.95'
  'M-311.77,60.00L-311.77,135.89M-311.77,60.00L-246.05,22.05M-311.77,60.00L-377.49,22.05'
  'M-415.69,120.00L-415.69,195.89M-415.69,120.00L-349.97,82.05M-415.69,120.00L-481.42,82.05'
  'M-311.77,180.00L-311.77,255.89M-311.77,180.00L-246.05,142.05M-311.77,180.00L-377.49,142.05'
  'M-415.69,240.00L-415.69,315.89M-415.69,240.00L-349.97,202.05M-415.69,240.00L-481.42,202.05'
  'M-311.77,300.00L-311.77,375.89M-311.77,300.00L-246.05,262.05M-311.77,300.00L-377.49,262.05'
  'M-207.85,-240.00L-207.85,-164.11M-207.85,-240.00L-142.12,-277.95M-207.85,-240.00L-273.57,-277.95'
  'M-103.92,-180.00L-103.92,-104.11M-103.92,-180.00L-38.20,-217.95M-103.92,-180.00L-169.65,-217.95'
  'M-207.85,-120.00L-207.85,-44.11M-207.85,-120.00L-142.12,-157.95M-207.85,-120.00L-273.57,-157.95'
  'M-103.92,-60.00L-103.92,15.89M-103.92,-60.00L-38.20,-97.95M-103.92,-60.00L-169.65,-97.95'
  'M-207.85,0.00L-207.85,75.89M-207.85,0.00L-142.12,-37.95M-207.85,0.00L-273.57,-37.95'
  'M-103.92,60.00L-103.92,135.89M-103.92,60.00L-38.20,22.05M-103.92,60.00L-169.65,22.05'
  'M-207.85,120.00L-207.85,195.89M-207.85,120.00L-142.12,82.05M-207.85,120.00L-273.57,82.05'
  'M-103.92,180.00L-103.92,255.89M-103.92,180.00L-38.20,142.05M-103.92,180.00L-169.65,142.05'
  'M-207.85,240.00L-207.85,315.89M-207.85,240.00L-142.12,202.05M-207.85,240.00L-273.57,202.05'
  'M-103.92,300.00L-103.92,375.89M-103.92,300.00L-38.20,262.05M-103.92,300.00L-169.65,262.05'
  'M0.00,-240.00L0.00,-164.11M0.00,-240.00L65.72,-277.95M0.00,-240.00L-65.72,-277.95'
  'M103.92,-180.00L103.92,-104.11M103.92,-180.00L169.65,-217.95M103.92,-180.00L38.20,-217.95'
  'M0.00,-120.00L0.00,-44.11M0.00,-120.00L65.72,-157.95M0.00,-120.00L-65.72,-157.95'
  'M103.92,-60.00L103.92,15.89M103.92,-60.00L169.65,-97.95M103.92,-60.00L38.20,-97.95'
  'M0.00,0.00L0.00,75.89M0.00,0.00L65.72,-37.95M0.00,0.00L-65.72,-37.95M103.92,60.00L103.92,135.89'
  'M103.92,60.00L169.65,22.05M103.92,60.00L38.20,22.05M0.00,120.00L0.00,195.89'
  'M0.00,120.00L65.72,82.05M0.00,120.00L-65.72,82.05M103.92,180.00L103.92,255.89'
  'M103.92,180.00L169.65,142.05M103.92,180.00L38.20,142.05M0.00,240.00L0.00,315.89'
  'M0.00,240.00L65.72,202.05M0.00,240.00L-65.72,202.05M103.92,300.00L103.92,375.89'
  'M103.92,300.00L169.65,262.05M103.92,300.00L38.20,262.05M207.85,-240.00L207.85,-164.11'
  'M207.85,-240.00L273.57,-277.95M207.85,-240.00L142.12,-277.95M311.77,-180.00L311.77,-104.11'
  'M311.77,-180.00L377.49,-217.95M311.77,-180.00L246.05,-217.95M207.85,-120.00L207.85,-44.11'
  'M207.85,-120.00L273.57,-157.95M207.85,-120.00L142.12,-157.95M311.77,-60.00L311.77,15.89'
  'M311.77,-60.00L377.49,-97.95M311.77,-60.00L246.05,-97.95M207.85,0.00L207.85,75.89'
  'M207.85,0.00L273.57,-37.95M207.85,0.00L142.12,-37.95M311.77,60.00L311.77,135.89'
  'M311.77,60.00L377.49,22.05M311.77,60.00L246.05,22.05M207.85,120.00L207.85,195.89'
  'M207.85,120.00L273.57,82.05M207.85,120.00L142.12,82.05M311.77,180.00L311.77,255.89'
  'M311.77,180.00L377.49,142.05M311.77,180.00L246.05,142.05M207.85,240.00L207.85,315.89'
  'M207.85,240.00L273.57,202.05M207.85,240.00L142.12,202.05M311.77,300.00L311.77,375.89'
  'M311.77,300.00L377.49,262.05M311.77,300.00L246.05,262.05M415.69,-240.00L415.69,-164.11'
  'M415.69,-240.00L481.42,-277.95M415.69,-240.00L349.97,-277.95M519.62,-180.00L519.62,-104.11'
  'M519.62,-180.00L585.34,-217.95M519.62,-180.00L453.89,-217.95M415.69,-120.00L415.69,-44.11'
  'M415.69,-120.00L481.42,-157.95M415.69,-120.00L349.97,-157.95M519.62,-60.00L519.62,15.89'
  'M519.62,-60.00L585.34,-97.95M519.62,-60.00L453.89,-97.95M415.69,0.00L415.69,75.89'
  'M415.69,0.00L481.42,-37.95M415.69,0.00L349.97,-37.95M519.62,60.00L519.62,135.89'
  'M519.62,60.00L585.34,22.05M519.62,60.00L453.89,22.05M415.69,120.00L415.69,195.89'
  'M415.69,120.00L481.42,82.05M415.69,120.00L349.97,82.05M519.62,180.00L519.62,255.89'
  'M519.62,180.00L585.34,142.05M519.62,180.00L453.89,142.05M415.69,240.00L415.69,315.89'
  'M415.69,240.00L481.42,202.05M415.69,240.00L349.97,202.05M519.62,300.00L519.62,375.89'
  'M519.62,300.00L585.34,262.05M519.62,300.00L453.89,262.05',
);

/// Width of one tile in source units, from the SVG view box.
const _tileWidthUnits = 207.846;

/// Height of one tile in source units, from the SVG view box.
const _tileHeightUnits = 120.0;

/// Width of one painted tile, matching the prototype's background size.
const _tileWidth = 150.0;

/// Height of one painted tile, matching the prototype's background size.
const _tileHeight = 86.6;

/// The SVG unit to logical px factor of the tile.
const _tileScale = _tileWidth / _tileWidthUnits;

/// Width of the wide tile stroke, in source units.
const _shadeStroke = 42.4;

/// Width of the narrow tile stroke, in source units.
const _lineStroke = 34.0;

final _patternToken = RegExp(r'[ML]|-?\d+(?:\.\d+)?');

/// Reads the absolute `M x,y` and `L x,y` commands of a path into a [Path].
Path _parsePatternPath(String data) {
  final tokens = <String>[];
  for (final match in _patternToken.allMatches(data)) {
    final token = match[0];
    if (token != null) tokens.add(token);
  }
  final path = Path();
  var command = '';
  var index = 0;
  while (index < tokens.length) {
    final token = tokens[index];
    if (token == 'M' || token == 'L') {
      command = token;
      index += 1;
      continue;
    }
    final x = double.tryParse(token);
    final y = index + 1 < tokens.length
        ? double.tryParse(tokens[index + 1])
        : null;
    if (x == null || y == null) break;
    if (command == 'M') {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
    index += 2;
  }
  return path;
}

class _BullPatternPainter extends CustomPainter {
  const _BullPatternPainter(this.colors);

  final BullPatternColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colors.base);
    final shade = Paint()
      ..color = colors.shade
      ..style = PaintingStyle.stroke
      ..strokeWidth = _shadeStroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final line = Paint()
      ..color = colors.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = _lineStroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final columns = (size.width / _tileWidth).ceil();
    final rows = (size.height / _tileHeight).ceil();
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        canvas.save();
        canvas.translate(column * _tileWidth, row * _tileHeight);
        canvas.scale(_tileScale);
        canvas.clipRect(
          const Rect.fromLTWH(0, 0, _tileWidthUnits, _tileHeightUnits),
        );
        canvas.drawPath(_patternPath, shade);
        canvas.drawPath(_patternPath, line);
        canvas.restore();
      }
    }
    final overlay = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors.gradient,
        stops: colors.stops,
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, overlay);
  }

  @override
  bool shouldRepaint(_BullPatternPainter oldDelegate) =>
      oldDelegate.colors != colors;
}
