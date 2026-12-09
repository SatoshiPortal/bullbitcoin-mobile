part of '../payment_scenes.dart';

/// Short bar across a circuit's end: a terminal, not a step node.
void _terminalBar(Canvas c, List<Offset> points, bool atEnd, Color color) {
  final a = atEnd ? points.last : points.first;
  final b = atEnd ? points[points.length - 2] : points[1];
  final d = a - b;
  if (d.distance == 0) return;
  final n = Offset(-d.dy, d.dx) / d.distance;
  _line(c, [a - n * 9, a + n * 9], color, 3);
}

/// Lightning: a circuit whose only squares are the real steps. Bends are
/// plain mitred corners; the two ends carry a terminal bar. Pulses and lit
/// steps run from the source end.
void _lightning(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double gx,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
) {
  final points = lightningTrace(incoming: incoming, gx: gx);
  final length = _length(points);
  final base = phase == BullPaymentPhase.initiated ? _ease(e / 1.5) : 1.0;
  final success = phase == BullPaymentPhase.success;
  final layout = layoutLightning(
    count: s.count,
    incoming: incoming,
    labels: s.labels,
    gx: gx,
  );
  final litTo = success
      ? length * _ease(_progress(e, 0, .9))
      : s.tracked && s.done > 0
      ? layout.distances[s.done - 1]
      : 0.0;
  final failedIndex = s.failed;
  final broken = phase == BullPaymentPhase.failed && e > .5;
  final breakAt = s.tracked && failedIndex != null
      ? layout.distances[failedIndex]
      : length * .5;
  if (broken) {
    _traceTo(c, points, breakAt, _alpha(p.foreground, .28), 2);
    _dashed(
      c,
      points,
      breakAt,
      length,
      _alpha(p.gray, math.sin(e * 40) > 0 ? .25 : .08),
      2,
    );
  } else {
    _traceTo(c, points, length * base, _alpha(p.foreground, .28), 2);
  }
  final lit = broken ? math.min(litTo, breakAt) : litTo;
  if (lit > 0) _traceTo(c, points, lit, _alpha(p.foreground, .95), 2.5);
  _terminalBar(
    c,
    points,
    false,
    lit > 0 || success ? _alpha(p.foreground, .95) : _alpha(p.gray, .75),
  );
  _terminalBar(
    c,
    points,
    true,
    success ? _alpha(p.foreground, .95) : _alpha(p.gray, .75),
  );
  if (s.tracked) {
    final pulse = .55 + .45 * math.sin(e * 5);
    for (var k = 0; k < s.count; k++) {
      final state = s.node(k, phase);
      _node(c, layout.nodes[k], state, p, p.lightning, pulse, size: 12);
      _labelBox(
        c,
        s.label(k),
        layout.labels[k],
        layout.sides[k],
        state,
        p,
        pulse,
      );
    }
  }
  final remaining = length * base - lit;
  if ((phase == BullPaymentPhase.sending ||
          phase == BullPaymentPhase.initiated) &&
      remaining > 1 &&
      s.failed == null &&
      s.currentState != BullPaymentStepState.held) {
    final n = phase == BullPaymentPhase.sending ? 3 : 1,
        speed = n == 3 ? .55 : .3;
    for (var k = 0; k < n; k++) {
      _signal(c, points, lit, lit + remaining, e * speed + k / n, p.lightning);
    }
  }
  _badge(
    c,
    phase,
    e,
    success ? 1.0 : 1.4,
    p,
    s,
    key: 'ln|${s.count}|$incoming|${s.labels.join(',')}',
    ink: () => layout.ink,
  );
}
