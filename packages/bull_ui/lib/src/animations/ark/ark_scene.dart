part of '../payment_scenes.dart';

void _ark(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double gx,
  double gy,
  double spring,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
) {
  final cx = arkCenterX + gx * 12, cy = 320 + (gy - 1) * 10;
  final lock = phase == BullPaymentPhase.success
      ? _ease(_progress(e, 0, 1))
      : s.tracked && s.reached(2, 3) && phase != BullPaymentPhase.failed
      ? 1.0
      : 0.0;
  final failStage = phase == BullPaymentPhase.failed ? s.failedStage(3) : -1;
  final draw = phase == BullPaymentPhase.initiated ? _ease(e / 1.4) : 1.0;
  final mult = phase == BullPaymentPhase.initiated
      ? .4
      : phase == BullPaymentPhase.sending
      ? 1.4
      : phase == BullPaymentPhase.failed
      ? .2
      : 1 - lock;
  const radii = arkRingRadii, gaps = [6, 4, 3];
  final initial = [0.0, 1.2, 2.4], velocities = [.5, -.35, .22];
  final angles = List.generate(
    3,
    (i) => _lerp(
      initial[i] + velocities[i] * mult * time,
      -math.pi / 2 + .09,
      lock,
    ),
  );
  for (var i = 0; i < 3; i++) {
    if (phase == BullPaymentPhase.failed && i == 0 && e > .5) continue;
    final opacity = (draw * 3 - i).clamp(0.0, 1.0), seg = 2 * math.pi / gaps[i];
    // With caller steps a ring is lit only once its own step is proven
    // (outer: submitted, middle: in round, core: settled); the ring awaiting
    // its step pulses in the network colour.
    final stepLit = s.tracked && s.reached(i, 3);
    final awaited = s.tracked && !stepLit && s.reached(i - 1, 3);
    final pulse = .55 + .45 * math.sin(time * 5);
    final color = phase == BullPaymentPhase.failed
        ? (i == failStage && s.tracked
              ? _alpha(p.failure, opacity)
              : _alpha(p.gray, (stepLit ? .9 : .6) * opacity))
        : s.tracked
        ? (stepLit
              ? _alpha(p.foreground, .95 * opacity)
              : awaited && phase == BullPaymentPhase.sending
              ? _alpha(p.ark, pulse * opacity)
              : _alpha(p.foreground, .25 * opacity))
        : _alpha(
            p.foreground,
            (.35 +
                    .5 *
                        (lock > 0
                            ? lock
                            : i == 2
                            ? .3
                            : 0)) *
                opacity,
          );
    for (var j = 0; j < gaps[i]; j++) {
      c.drawArc(
        Rect.fromCircle(center: Offset(cx, cy), radius: radii[i]),
        angles[i] + j * seg + .09,
        seg - .18,
        false,
        _stroke(color, i == 0 ? 1.5 : 2),
      );
    }
  }
  for (var k = 0; k < 48; k++) {
    final a = k / 48 * math.pi * 2, end = (k % 4 == 0 ? 134 : 128) * arkScale;
    _line(
      c,
      [
        Offset(
          cx + math.cos(a) * arkTickRadius,
          cy + math.sin(a) * arkTickRadius,
        ),
        Offset(cx + math.cos(a) * end, cy + math.sin(a) * end),
      ],
      _alpha(p.foreground, .2),
      1,
    );
  }
  if (!_still &&
      (phase == BullPaymentPhase.initiated ||
          phase == BullPaymentPhase.sending)) {
    final k = (e * .35) % 1;
    if (incoming) {
      // Incoming: the payment drops from the top rim through the core, then
      // on toward the user at the bottom.
      const reach = 134.0 * arkScale;
      final lane = [Offset(cx, cy - reach), Offset(cx, cy + reach)];
      _line(c, lane, _alpha(p.foreground, .16), 1);
      c.drawRect(
        Rect.fromCenter(center: lane.last, width: 8, height: 8),
        _stroke(_alpha(p.foreground, .6), 1.5),
      );
      final point = Offset(cx, cy - reach + 2 * reach * _ease(k));
      _line(c, [Offset(cx, cy - reach), point], _alpha(p.ark, .4), 1);
      c.drawRect(
        Rect.fromCenter(center: point, width: 6, height: 6),
        _fill(p.ark),
      );
    } else {
      final r = _lerp(radii[0], 0, _ease(k)),
          a = angles[1] + k * 4,
          point = Offset(cx + math.cos(a) * r, cy + math.sin(a) * r);
      _line(c, [point, Offset(cx, cy)], _alpha(p.ark, .4), 1);
      c.drawRect(
        Rect.fromCenter(center: point, width: 6, height: 6),
        _fill(p.ark),
      );
    }
  }
  final core = Rect.fromCenter(center: Offset(cx, cy), width: 20, height: 20);
  c.drawRect(
    core,
    _fill(lock > 0 ? _alpha(p.foreground, lock * .95) : p.background),
  );
  c.drawRect(core, _stroke(_alpha(p.foreground, .7), 1.5));
  if (phase == BullPaymentPhase.failed && e > .5) {
    final t = e - .5;
    for (var i = 0; i < 6; i++) {
      final a = angles[0] + (i + .5) * math.pi / 3,
          dx = gx * 450 * t * t + math.sin(i * 7) * 40 * t,
          dy = gy * 450 * t * t - 30 * t;
      c.save();
      c.translate(cx + dx, cy + dy);
      c.rotate(math.sin(i * 3) * t);
      c.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: radii[0]),
        a - .42,
        .84,
        false,
        _stroke(_alpha(p.gray, .7), 1.5),
      );
      c.restore();
    }
  }
  final layout = layoutArk(count: s.count, labels: s.labels, gx: gx);
  if (s.tracked) {
    final steps = [
      for (var k = 0; k < 3; k++) ((k + 1) * s.count / 3).ceil() - 1,
    ];
    final ringPulse = .55 + .45 * math.sin(time * 5);
    for (var k = 0; k < 3; k++) {
      // A tick on each ring's top shows its state; the column names it.
      final state = s.node(steps[k], phase);
      c.drawRect(
        Rect.fromCenter(center: layout.extra[k], width: 4, height: 4),
        _fill(switch (state) {
          _NodeState.done => p.foreground,
          _NodeState.failed => p.failure,
          _NodeState.awaited => _alpha(p.ark, ringPulse),
          _ => _alpha(p.gray, .7),
        }),
      );
    }
    _drawColumn(
      c,
      layout,
      s,
      phase,
      p,
      p.ark,
      ringPulse,
      size: 8,
      labelOf: (k) => layout.labels[k].isEmpty ? '' : s.label(steps[k]),
      stateOf: (k) => s.node(steps[k], phase),
      leaders: layout.extra,
    );
  }
  _badge(
    c,
    phase,
    e,
    phase == BullPaymentPhase.success ? 1.1 : 1.6,
    p,
    s,
    key: 'ark|${s.count}|$incoming|${s.labels.join(',')}',
    ink: () => [
      for (final nd in layout.nodes)
        Rect.fromCenter(center: nd, width: 14, height: 14),
      for (final l in layout.labels)
        if (!l.isEmpty) l,
    ],
    preferred: const Offset(arkCenterX, 320),
  );
}
