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

/// Cache entry counts for setup geometry tests.
({int sizes, int labels}) get debugSetupCacheSizes =>
    (sizes: _setupLabelSizes.length, labels: _setupLabelSpots.length);

/// Geometry of the last setup paint, populated only with assertions enabled.
({List<Rect> labels, List<Rect> obstacles})? debugSetupGeometry;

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
    assert(() {
      debugSetupGeometry = (
        labels: [for (final spot in spots) spot.$1],
        obstacles: originalObstacles,
      );
      return true;
    }());
  }
}
