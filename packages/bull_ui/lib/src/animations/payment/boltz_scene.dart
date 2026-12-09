part of '../payment_scenes.dart';

/// A vector padlock (square-cut body, round shackle, keyhole), one stroke
/// weight. Closed and filled when [locked], open otherwise.
void _padlock(
  Canvas c,
  Offset o, {
  required bool locked,
  required Color color,
  required PaymentAnimationPalette p,
}) {
  final x0 = o.dx - 13, x1 = o.dx + 13, y0 = o.dy - 2, y1 = o.dy + 18;
  final body = Path()
    ..moveTo(x0, y0)
    ..lineTo(x1 - 4, y0)
    ..lineTo(x1, y0 + 4)
    ..lineTo(x1, y1)
    ..lineTo(x0 + 4, y1)
    ..lineTo(x0, y1 - 4)
    ..close();
  final lift = locked ? 0.0 : 6.0;
  final shackle = Path()
    ..moveTo(o.dx - 8, y0)
    ..lineTo(o.dx - 8, y0 - 6 - lift)
    ..arcTo(
      Rect.fromCircle(center: Offset(o.dx, y0 - 6 - lift), radius: 8),
      math.pi,
      math.pi,
      false,
    )
    ..lineTo(o.dx + 8, locked ? y0 : y0 - 6 - lift + 4);
  c.drawPath(body, _fill(locked ? color : p.background));
  c.drawPath(body, _stroke(color, 1.5));
  c.drawPath(shackle, _stroke(color, 1.5));
  final hole = locked ? p.background : color;
  c.drawCircle(Offset(o.dx, o.dy + 6), 2.2, _stroke(hole, 1.5));
  _line(c, [Offset(o.dx, o.dy + 8.5), Offset(o.dx, o.dy + 13)], hole, 1.5);
}

/// Boltz swap: source rail (bottom-left) → HTLC padlock (centre) →
/// destination rail (top-right), one node per real step. A refund returns
/// from the padlock to the source: dashed red while it can be broadcast, solid
/// white once it has been. Mirrored through the centre when incoming.
void _boltz(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double gx,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
) {
  final layout = layoutBoltz(
    count: s.count,
    incoming: incoming,
    labels: s.labels,
    refund: s.refund != null,
    gx: gx,
  );
  final pts = boltzPath(incoming: incoming, gx: gx);
  final length = _length(pts), n = s.count;
  double at(int i) => layout.distances[i];
  final base = phase == BullPaymentPhase.initiated ? _ease(e / 1.5) : 1.0;
  final success = phase == BullPaymentPhase.success;
  final failedIndex = s.failed;
  final broken = failedIndex != null && e > .5;
  final breakAt = failedIndex == null ? length : at(failedIndex);
  final litFull = success
      ? length * _ease(_progress(e, 0, .9))
      : s.done == 0
      ? 0.0
      : s.done >= n
      ? length
      : at(s.done - 1);
  final lit = broken ? math.min(litFull, breakAt) : litFull;
  final pulse = .55 + .45 * math.sin(time * 5);

  _traceTo(
    c,
    pts,
    broken ? breakAt : length * base,
    _alpha(p.foreground, .28),
    2,
  );
  if (broken) {
    _dashed(
      c,
      pts,
      breakAt,
      length,
      _alpha(p.gray, math.sin(e * 40) > 0 ? .25 : .08),
      2,
    );
  }
  if (lit > 0) _traceTo(c, pts, lit, _alpha(p.foreground, .95), 2.5);

  for (var k = 0; k < 2; k++) {
    final end = k == 0 ? pts.first : pts.last;
    final done = k == 0 ? s.done >= 1 : s.done >= n;
    final box = Rect.fromCenter(center: end, width: 16, height: 16);
    c.drawRect(box, _fill(p.background));
    c.drawRect(box, _stroke(_alpha(done ? p.foreground : p.gray, .8), 1.5));
    if (done) {
      c.drawRect(
        Rect.fromCenter(center: end, width: 6, height: 6),
        _fill(p.foreground),
      );
    }
  }

  final sailing =
      (phase == BullPaymentPhase.initiated ||
          phase == BullPaymentPhase.sending) &&
      s.skipped == null &&
      s.failed == null &&
      s.currentState != BullPaymentStepState.held;
  if (sailing) {
    final target = s.tracked ? (s.done < n ? at(s.done) : lit) : length * base;
    final limit = math.min(target, length * base);
    _signal(c, pts, lit, limit, e * .6, p.boltz);
    if (!s.tracked) _signal(c, pts, lit, limit, e * .6 + .5, p.boltz);
  }

  for (var i = 0; i < n; i++) {
    final state = s.node(i, phase);
    if (i != layout.lockIndex) {
      _node(c, layout.nodes[i], state, p, p.boltz, pulse);
    }
    _labelBox(
      c,
      s.label(i),
      layout.labels[i],
      layout.sides[i],
      state,
      p,
      pulse,
    );
  }
  if (s.refund case final refund?) {
    final back = boltzRefundPath(incoming: incoming, gx: gx);
    final settled = refund == BullPaymentRefund.done;
    final color = settled ? _alpha(p.foreground, .95) : p.failure;
    final backLength = _length(back);
    if (settled) {
      _traceTo(c, back, backLength, color, 2.5);
    } else {
      _dashed(c, back, (time * 24) % 8, backLength, color, 2.5, 4, 4);
    }
    _chevron(c, back, backLength - 3, color);
  }
  final lockLit = s.done * 2 >= n;
  final lockFailed = failedIndex != null && failedIndex == layout.lockIndex;
  final lockCurrent =
      layout.lockIndex >= 0 &&
      s.node(layout.lockIndex, phase) == _NodeState.awaited &&
      failedIndex == null;
  c.save();
  c.translate(pts[4].dx, 320);
  c.scale(boltzLockScale);
  _padlock(
    c,
    Offset.zero,
    locked: lockLit && !lockFailed,
    color: lockFailed
        ? p.failure
        : lockLit
        ? p.foreground
        : lockCurrent
        ? _alpha(p.boltz, pulse)
        : _alpha(p.gray, .85),
    p: p,
  );
  c.restore();
  _badge(
    c,
    phase,
    e,
    success ? 1.1 : 1.6,
    p,
    s,
    key: 'boltz|$n|$incoming|${s.refund?.name}|${s.labels.join(',')}',
    ink: () => layout.ink,
  );
}
