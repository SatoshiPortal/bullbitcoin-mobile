part of '../payment_scenes.dart';

/// What stands at an end of an Exchange order.
enum _End { bitcoin, liquid, lightning, ark, balance, bank, person, device }

/// Half the height of a glyph: the legs stop just outside it.
const _glyphHalf = 24.0;

Offset _isoAt(double x, double y, double z) =>
    Offset((x - y) * .866, (x + y) * .5 - z);

List<Offset> _isoPlate(double r, double z) => [
  _isoAt(-r, -r, z),
  _isoAt(r, -r, z),
  _isoAt(r, r, z),
  _isoAt(-r, r, z),
];

/// Draws [end] around [at] in the wireframe of the payment scenes. It is dim
/// until [reached], and [landed] fills it once the value is there.
void _glyph(
  Canvas c,
  Offset at,
  _End end,
  PaymentAnimationPalette p, {
  required Color accent,
  required bool reached,
  required double landed,
  required double time,
}) {
  final pen = _GlyphPen(c, p, accent, reached ? 1 : .42, landed);
  final t = _still ? 0.0 : time;
  c.save();
  c.translate(at.dx, at.dy);
  switch (end) {
    case _End.bitcoin:
      _blockGlyph(pen, t);
    case _End.liquid:
      _dropGlyph(pen, t);
    case _End.lightning:
      _boltGlyph(pen, t);
    case _End.ark:
      _ringsGlyph(pen, t);
    case _End.balance:
      _platesGlyph(pen, reached ? t : 0);
    case _End.bank:
      _bankGlyph(pen);
    case _End.person:
      _personGlyph(pen, t);
    case _End.device:
      pen.slab(15, -3, 4);
      pen.inset(10, 1, pen.hue);
  }
  c.restore();
}

/// The strokes and fills every glyph shares.
final class _GlyphPen {
  final Canvas canvas;
  final PaymentAnimationPalette palette;
  final Color ink;
  final Color thin;
  final Color hue;
  final double landed;

  _GlyphPen(
    this.canvas,
    this.palette,
    Color accent,
    double opacity,
    this.landed,
  ) : ink = _alpha(palette.foreground, .95 * opacity),
      thin = _alpha(palette.foreground, .45 * opacity),
      hue = _alpha(accent, opacity);

  void line(List<Offset> points, [Color? color, double width = 1.5]) =>
      _line(canvas, points, color ?? ink, width);

  void loop(List<Offset> points, [Color? color, double width = 1.5]) => canvas
      .drawPath(Path()..addPolygon(points, true), _stroke(color ?? ink, width));

  /// A face hides what is behind it, and lights up to [shade] with the value.
  void face(List<Offset> points, double shade) {
    final path = Path()..addPolygon(points, true);
    canvas.drawPath(path, _fill(palette.background));
    light(path, shade);
  }

  void light(Path path, double shade) {
    if (landed <= 0) return;
    canvas.drawPath(path, _fill(_alpha(palette.foreground, shade * landed)));
  }

  /// A square plate of half width [r] and height [h], standing on [z].
  void slab(double r, double z, double h) {
    final top = _isoPlate(r, z + h), low = _isoPlate(r, z);
    face([top[3], top[2], low[2], low[3]], .35);
    face([top[2], top[1], low[1], low[2]], .6);
    face(top, .9);
    line([top[3], low[3], low[2], low[1], top[1]]);
    line([top[2], low[2]]);
    loop(top);
  }

  /// A square drawn on top of a slab, still readable once the slab is lit.
  void inset(double r, double z, Color color) =>
      loop(_isoPlate(r, z), landed > .5 ? palette.background : color, 1.2);
}

/// The block of the Bitcoin scene, swaying slowly.
void _blockGlyph(_GlyphPen pen, double t) {
  const tilt = .42, half = 14.5;
  final turn = .62 + .3 * math.sin(t * .7);
  final sinTurn = math.sin(turn), cosTurn = math.cos(turn);
  final sinTilt = math.sin(tilt), cosTilt = math.cos(tilt);
  final mesh = _alpha(pen.hue, .75 * pen.hue.a);
  for (final (ux, uz) in const [
    (1.0, 0.0),
    (0.0, 1.0),
    (-1.0, 0.0),
    (0.0, -1.0),
  ]) {
    // One upright side; [a] runs along it and [b] up it.
    Offset at(double a, double b) {
      final x = ux - uz * a, z = uz + ux * a;
      return Offset(
            x * cosTurn + z * sinTurn,
            b * cosTilt - (z * cosTurn - x * sinTurn) * sinTilt,
          ) *
          half;
    }

    final depth = uz * cosTurn - ux * sinTurn;
    final near = depth < 0;
    final side = [at(-1, -1), at(1, -1), at(1, 1), at(-1, 1)];
    if (near) {
      pen.light(Path()..addPolygon(side, true), .25 - depth * .5);
      for (final g in const [-1 / 3, 1 / 3]) {
        pen
          ..line([at(g, -1), at(g, 1)], mesh, 1)
          ..line([at(-1, g), at(1, g)], mesh, 1);
      }
    }
    pen.loop(side, near ? pen.ink : pen.thin, near ? 1.6 : 1);
  }
}

final _drop = Path()
  ..moveTo(0, -22)
  ..cubicTo(6.16, -11, 16.28, -2.64, 16.28, 6.6)
  ..arcTo(
    Rect.fromCircle(center: const Offset(0, 6.6), radius: 16.28),
    0,
    math.pi,
    false,
  )
  ..cubicTo(-16.28, -2.64, -6.16, -11, 0, -22)
  ..close();

/// A drop made of the lines of the Liquid scene.
void _dropGlyph(_GlyphPen pen, double t) {
  pen.canvas.save();
  pen.canvas.clipPath(_drop);
  final still = _alpha(pen.ink, (.53 + .47 * pen.landed) * pen.ink.a);
  for (var i = 0; i < 9; i++) {
    final y = i * 4 - 10.0;
    pen.line(
      [
        for (var x = -18.0; x <= 18; x += 3)
          Offset(x, y + 1.5 * math.sin(x * .25 + t * 2.4 + i * .5)),
      ],
      i.isOdd ? pen.hue : still,
      (i.isOdd ? 1.4 : 1.1) + pen.landed,
    );
  }
  pen.canvas.restore();
  pen.canvas.drawPath(_drop, _stroke(pen.ink, 1.6));
}

const _bolt = [
  Offset(5, -23),
  Offset(-13, 3),
  Offset(-2, 3),
  Offset(-6, 23),
  Offset(13, -5),
  Offset(2, -5),
];

void _boltGlyph(_GlyphPen pen, double t) {
  const back = Offset(5, -3);
  pen.loop([for (final q in _bolt) q + back], pen.thin, 1);
  for (final q in _bolt) {
    pen.line([q, q + back], pen.thin, 1);
  }
  pen.face(_bolt, .95);
  final glow = .6 + .4 * math.sin(t * 5);
  pen
    ..loop(_bolt, _alpha(pen.hue, .25 * glow * pen.hue.a), 5)
    ..loop(_bolt, pen.hue, 1.7);
}

/// Broken rings turning against each other, as in the Ark scene.
void _ringsGlyph(_GlyphPen pen, double t) {
  const radii = [9.0, 15.5, 22.0];
  const core = Rect.fromLTWH(-3.5, -3.5, 7, 7);
  for (final (i, radius) in radii.indexed) {
    final parts = 3 + i, spin = t * (.5 - i * .13) * (i.isOdd ? -1 : 1);
    for (var j = 0; j < parts; j++) {
      pen.canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: radius),
        spin + i * .7 + j * 2 * math.pi / parts,
        2 * math.pi / parts - .5,
        false,
        _stroke(i == radii.length - 1 ? pen.hue : pen.ink, 1.7),
      );
    }
  }
  pen.light(Path()..addRect(core), 1);
  pen.canvas.drawRect(core, _stroke(pen.ink, 1.4));
}

/// Money kept: plates stacked one over the other, breathing apart.
void _platesGlyph(_GlyphPen pen, double t) {
  final gap = 8.5 + .7 * math.sin(t * 2);
  for (var i = 0; i < 3; i++) {
    pen.slab(13, i * gap - 16, 3);
  }
  pen.inset(6, 2 * gap - 13, pen.ink);
}

/// A hall of columns under a pitched roof.
void _bankGlyph(_GlyphPen pen) {
  pen.canvas.translate(0, 5);
  pen.slab(14.5, -11, 3);
  for (var i = 0; i < 4; i++) {
    final a = i * 7.3 - 11;
    pen
      ..line([_isoAt(a, 11, -8), _isoAt(a, 11, 7)], null, 1.8)
      ..line([_isoAt(11, a, -8), _isoAt(11, a, 7)], null, 1.8);
  }
  final eave = _isoPlate(14.5, 7), apex = _isoAt(0, 0, 21);
  pen
    ..face([eave[3], eave[2], apex], .45)
    ..face([eave[2], eave[1], apex], .85)
    ..line([eave[3], eave[2], eave[1], apex, eave[3]])
    ..line([eave[2], apex])
    ..line(
      [
        for (final i in const [3, 2, 1]) eave[i] + (apex - eave[i]) * .45,
      ],
      pen.thin,
      1,
    );
}

/// Height and half width of each level of the bust.
const _bust = [
  (-22.0, 4.2),
  (-18.6, 7.9),
  (-15.0, 9.4),
  (-11.4, 9.1),
  (-7.8, 6.8),
  (-3.8, 4.2),
  (1.0, 11.5),
  (6.0, 16.0),
  (11.5, 18.8),
  (17.0, 20.0),
];

/// A bust scanned in level lines, as a map draws a hill.
void _personGlyph(_GlyphPen pen, double t) {
  final scan = t * .5 % 1.6 * _bust.length;
  final back = _stroke(pen.thin, .8);
  for (final (i, (y, r)) in _bust.indexed) {
    final box = Rect.fromCenter(
      center: Offset(0, y),
      width: r * 2,
      height: r * .5,
    );
    final near = math.max(0.0, 1 - (scan - i).abs() / 1.6);
    pen.canvas
      ..drawArc(box, math.pi, math.pi, false, back)
      ..drawArc(
        box,
        0,
        math.pi,
        false,
        _stroke(
          _mix(pen.ink, pen.hue, near * (1 - pen.landed)),
          1.4 + 1.5 * pen.landed,
        ),
      );
  }
}
