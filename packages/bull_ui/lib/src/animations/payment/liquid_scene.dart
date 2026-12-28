part of '../payment_scenes.dart';

/// Liquid: a graduated gauge. With caller steps the level rises to
/// the tick of the status the payment is in; the scale carries no number.
/// Reaching the network flashes, then every other line runs teal; confirmation
/// turns them all teal.
void _liquid(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double spring,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
  double? sentElapsed,
) {
  const gauge = liquidGauge;
  final success = phase == BullPaymentPhase.success;
  final sent =
      success || (phase == BullPaymentPhase.sending && sentElapsed != null);
  final se = _still || !sent ? null : sentElapsed;
  final hide = _flashHide(se);
  if (se != null) {
    _flash(c, p, gauge.center.dx, gauge.center.dy, spring, se, p.liquid);
  }
  // The level stands at the end of the status the payment is in.
  final reached = s.failed == null
      ? math.min(s.done + 1, s.count) / s.count
      : s.fraction;
  final target = switch (phase) {
    BullPaymentPhase.initiated => s.tracked ? reached : .22,
    BullPaymentPhase.sending when s.tracked => reached,
    BullPaymentPhase.sending => .5 + .03 * math.sin(e * 1.3),
    BullPaymentPhase.success => 1.0,
    BullPaymentPhase.failed => .04,
  };
  // A tracked level rises from the previous status, never from a guess.
  final initial = s.tracked
      ? switch (phase) {
          BullPaymentPhase.success => (s.count - 1) / s.count,
          BullPaymentPhase.sending => math.max(0.0, target - 1 / s.count),
          BullPaymentPhase.failed => reached,
          _ => target,
        }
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
  final settling = se != null && !success ? se * (1 + se * 3) : e * rate;
  final level = target + (initial - target) * math.exp(-settling);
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
  // No tilt brings a line deeper than this into the gauge.
  final depth = level * gauge.height + gauge.width / 2;
  for (var y = 0.0; y < depth; y += 6) {
    // Only the lines near the surface wave.
    final points = y < 18
        ? [
            for (var x = -reach; x <= reach; x += 8)
              Offset(x, y + surface(x) * (1 - y / 18)),
          ]
        : [Offset(-reach, y), Offset(reach, y)];
    final teal = (y ~/ 6).isOdd;
    final confirmed = _ease(_progress(e, .1, .8));
    final color = y != 0 && sent
        ? success
              ? teal
                    ? _alpha(p.liquid, .85)
                    : _alpha(
                        _mix(p.foreground, p.liquid, confirmed),
                        .45 + .4 * confirmed,
                      )
              : teal
              ? _alpha(p.liquid, .65 * (se == null ? 1 : _progress(se, 1, 1.4)))
              : _alpha(p.foreground, .45)
        : y == 0
        ? (grey > 0
              ? _alpha(p.gray, .9 - grey * .4)
              : _alpha(p.foreground, .85))
        : _alpha(grey > 0 ? p.gray : p.foreground, .35);
    _line(c, points, color, y == 0 ? 2 : 1);
  }
  if (phase != BullPaymentPhase.failed) {
    final points = <Offset>[];
    for (var x = -reach; x <= reach; x += 8) {
      points.add(Offset(x, surface(x) - 3));
    }
    _line(c, points, _alpha(p.liquid, .9), 2);
  }
  c.restore();
  _faded(
    c,
    hide,
    () => _directionSignal(
      c,
      p,
      p.liquid,
      e,
      incoming,
      moving: !s.halted && phase != BullPaymentPhase.failed,
    ),
  );
  final layout = layoutLiquid(
    count: s.count,
    labels: s.labels,
    incoming: incoming,
  );
  if (s.tracked) {
    _faded(
      c,
      hide,
      () => _drawColumn(
        c,
        layout,
        s,
        phase,
        p,
        p.liquid,
        .55 + .45 * math.sin(time * 5),
      ),
    );
  }
}
