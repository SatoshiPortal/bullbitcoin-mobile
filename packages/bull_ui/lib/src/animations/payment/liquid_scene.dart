part of '../payment_scenes.dart';

/// Liquid: a graduated gauge. With caller steps the level sits exactly at
/// completed/total and each step is a labelled tick; the scale carries no
/// number.
void _liquid(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double spring,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
) {
  const gauge = liquidGauge;
  final target = switch (phase) {
    BullPaymentPhase.initiated => s.tracked ? s.fraction : .22,
    BullPaymentPhase.sending when s.tracked => s.fraction,
    BullPaymentPhase.sending => .5 + .03 * math.sin(e * 1.3),
    BullPaymentPhase.success => 1.0,
    BullPaymentPhase.failed => s.tracked ? s.fraction : .04,
  };
  // A tracked level is exact, never an animation from a guessed start.
  final initial = s.tracked
      ? (phase == BullPaymentPhase.success ? (s.count - 1) / s.count : target)
      : switch (phase) {
          BullPaymentPhase.initiated => .02,
          BullPaymentPhase.sending => .22,
          BullPaymentPhase.success || BullPaymentPhase.failed => .46,
        };
  final rate = phase == BullPaymentPhase.success
      ? 1 + e * 1.5
      : phase == BullPaymentPhase.failed
      ? 1.4
      : 1.6;
  final level = target + (initial - target) * math.exp(-e * rate);
  final ampTarget = phase == BullPaymentPhase.sending
      ? 5.0
      : phase == BullPaymentPhase.initiated
      ? 2.0
      : 1.0;
  final amp =
      ampTarget +
      ((phase == BullPaymentPhase.initiated ? 1.0 : 2.0) - ampTarget) *
          math.exp(-3 * e);
  final grey = phase == BullPaymentPhase.failed ? _progress(e, 0, 1) : 0.0;
  c.drawRect(gauge.translate(.5, .5), _stroke(_alpha(p.foreground, .5), 1.5));
  final ticks = s.tracked ? s.count : 4;
  for (var k = 0; k <= ticks; k++) {
    final y = gauge.bottom - gauge.height * k / ticks;
    c.drawRect(
      Rect.fromLTWH(gauge.left - 8, y, 6, 1),
      _fill(_alpha(p.gray, .9)),
    );
  }
  final cx = (gauge.left + gauge.right) / 2;
  // Half-width that reaches every gauge corner whatever the tilt.
  final reach = math
      .sqrt(gauge.width * gauge.width + gauge.height * gauge.height)
      .ceilToDouble();
  c.save();
  c.clipRect(
    Rect.fromLTRB(
      gauge.left + 2,
      gauge.top + 2,
      gauge.right - 1,
      gauge.bottom - 1,
    ),
  );
  c.translate(cx, gauge.bottom - level * gauge.height);
  c.rotate(spring);
  double surface(double x) =>
      amp * math.sin(x * .05 + time * 2) +
      amp * .5 * math.sin(x * .11 - time * 2.6);
  for (var y = 0.0; y < 520; y += 6) {
    final points = <Offset>[];
    for (var x = -reach; x <= reach; x += 8) {
      points.add(Offset(x, y + (y < 18 ? surface(x) * (1 - y / 18) : 0)));
    }
    final color = y == 0
        ? (grey > 0
              ? _alpha(p.gray, .9 - grey * .4)
              : _alpha(p.foreground, .85))
        : (phase == BullPaymentPhase.success
              ? _alpha(p.foreground, _lerp(.35, .9, _progress(e, .6, 1.4)))
              : _alpha(grey > 0 ? p.gray : p.foreground, .35));
    _line(c, points, color, y == 0 ? 2 : 1);
  }
  if (phase == BullPaymentPhase.initiated ||
      phase == BullPaymentPhase.sending) {
    final points = <Offset>[];
    for (var x = -reach; x <= reach; x += 8) {
      points.add(Offset(x, surface(x) - 3));
    }
    _line(c, points, _alpha(p.liquid, .9), 2);
  }
  c.restore();
  _directionSignal(c, p, p.liquid, e, incoming, moving: !s.halted);
  final layout = layoutLiquid(count: s.count, labels: s.labels);
  if (s.tracked) {
    _drawColumn(
      c,
      layout,
      s,
      phase,
      p,
      p.liquid,
      .55 + .45 * math.sin(time * 5),
      leaders: [for (final n in layout.nodes) Offset(gauge.left - 12, n.dy)],
    );
  }
  _badge(
    c,
    phase,
    e,
    phase == BullPaymentPhase.success ? 1.2 : 1.6,
    p,
    s,
    key: 'lq|${s.count}|$incoming|${s.labels.join(',')}',
    ink: () => [
      for (final n in layout.nodes)
        Rect.fromCenter(center: n, width: 14, height: 14),
      for (final l in layout.labels)
        if (!l.isEmpty) l,
    ],
    preferred: Offset(cx, 320),
  );
}
