part of '../payment_scenes.dart';

void _trace(
  Canvas c,
  List<Offset> points,
  double fraction,
  Color color,
  double width,
) => _traceTo(c, points, _length(points) * fraction, color, width);

void _dash(Canvas c, List<Offset> points, Color color, [double width = 1]) =>
    _dashed(c, points, 0, _length(points), color, width);

void _face(Canvas c, List<Offset> points, Color fill) {
  _setupPlacement[c]?.face(c, points);
  c.drawPath(Path()..addPolygon(points, true), _fill(fill));
}

final _setupPlacement = Expando<_SetupPlacement>();

final _setupLabelSizes = <(String, double), Size>{};

final _setupLabelSpots = <String, List<(Rect, PaymentLabelSide)>>{};

final _setupBadgeSpots = <String, ({Offset center, double size})>{};

/// Cache entry counts for setup geometry tests.
({int sizes, int labels, int badges}) get debugSetupCacheSizes => (
  sizes: _setupLabelSizes.length,
  labels: _setupLabelSpots.length,
  badges: _setupBadgeSpots.length,
);

/// Geometry of the last setup paint, populated only with assertions enabled.
({List<Rect> labels, List<Rect> obstacles, Rect? badge})? debugSetupGeometry;

class _SetupPlacement {
  final String key;
  final double unit;
  final double originX;
  final double originY;
  final obstacles = <Rect>[];
  final labels =
      <
        ({
          String text,
          Offset at,
          Color color,
          double size,
          _Align align,
          double width,
        })
      >[];
  Offset? badge;

  _SetupPlacement(Canvas canvas, this.key)
    : unit = canvas.getTransform()[0],
      originX = canvas.getTransform()[12],
      originY = canvas.getTransform()[13];

  List<Offset> logical(Canvas canvas, List<Offset> points) {
    final m = canvas.getTransform();
    return [
      for (final point in points)
        Offset(
          (m[0] * point.dx + m[4] * point.dy + m[12] - originX) / unit,
          (m[1] * point.dx + m[5] * point.dy + m[13] - originY) / unit,
        ),
    ];
  }

  void stroke(Canvas canvas, List<Offset> points, double width) {
    if (points.length < 2) return;
    obstacles.addAll(strokeBoxes(logical(canvas, points), size: width + 2));
  }

  void face(Canvas canvas, List<Offset> points) {
    if (points.isEmpty) return;
    obstacles.add(
      (Path()..addPolygon(logical(canvas, points), true)).getBounds(),
    );
  }

  void label(
    Canvas canvas,
    String text,
    Offset at,
    Color color,
    double size,
    _Align align,
    double width,
  ) {
    labels.add((
      text: text,
      at: logical(canvas, [at]).single,
      color: color,
      size: size,
      align: align,
      width: width,
    ));
  }

  Size measure(String text, double size) =>
      _setupLabelSizes.putIfAbsent((text, size), () {
        final paragraph =
            (ParagraphBuilder(
                ParagraphStyle(
                  fontFamily: 'League Spartan',
                  fontSize: size,
                  fontWeight: FontWeight.w700,
                  maxLines: 1,
                ),
              )..addText(text)).build()
              ..layout(const ParagraphConstraints(width: 1000));
        final measured = Size(paragraph.maxIntrinsicWidth, paragraph.height);
        paragraph.dispose();
        return measured;
      });

  void finish(
    Canvas canvas,
    BullPaymentPhase phase,
    double elapsed,
    PaymentAnimationPalette palette,
    _Steps steps,
  ) {
    // Scene labels are user-provided; keep only a bounded set of measurements.
    if (_setupLabelSizes.length > 256) _setupLabelSizes.clear();
    if (_setupLabelSpots.length > 128) _setupLabelSpots.clear();
    if (_setupBadgeSpots.length > 128) _setupBadgeSpots.clear();
    final layoutKey =
        '$key|${labels.map((l) => (l.text, l.size, l.width)).toList()}';
    final spots = _setupLabelSpots.putIfAbsent(
      layoutKey,
      () => placePaymentLabels(
        anchors: [for (final label in labels) label.at],
        labels: [for (final label in labels) label.text],
        preferred: [
          for (final label in labels)
            [
              switch (label.align) {
                _Align.left => PaymentLabelSide.right,
                _Align.right => PaymentLabelSide.left,
                _Align.center => PaymentLabelSide.above,
              },
            ],
        ],
        skipNodeBox: {for (var i = 0; i < labels.length; i++) i},
        measuredWidths: [
          for (final label in labels) measure(label.text, label.size).width + 2,
        ],
        measuredHeights: [
          for (final label in labels) measure(label.text, label.size).height,
        ],
        searchFrame: true,
        maxWidth: 240,
        obstacles: obstacles,
      ),
    );
    final originalObstacles = [...paymentBrackets, ...obstacles];
    for (final (index, label) in labels.indexed) {
      final rect = spots[index].$1;
      _text(
        canvas,
        label.text,
        Offset(rect.left, rect.top + label.size),
        label.color,
        size: label.size,
        width: rect.width,
      );
      obstacles.add(rect);
    }
    Rect? badgeRect;
    if (badge case final preferred?) {
      final ink = [...paymentBrackets, ...obstacles];
      final spot = _setupBadgeSpots.putIfAbsent(
        '$layoutKey|setup-small-success',
        () => placePaymentBadge(
          ink,
          preferred: preferred,
          sizes: const [36, 32, 28],
        ),
      );
      badgeRect = Rect.fromCenter(
        center: spot.center,
        width: spot.size,
        height: spot.size,
      );
      _badge(
        canvas,
        phase,
        elapsed,
        setupImpactAt,
        palette,
        steps,
        key: layoutKey,
        ink: () => ink,
        solved: spot,
      );
    }
    assert(() {
      debugSetupGeometry = (
        labels: [for (final spot in spots) spot.$1],
        obstacles: originalObstacles,
        badge: badgeRect,
      );
      return true;
    }());
  }
}

void _smallSuccess(Canvas c, Offset at) => _setupPlacement[c]?.badge = at;
