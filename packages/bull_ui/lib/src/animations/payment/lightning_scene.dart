part of '../payment_scenes.dart';

/// How long the strike runs along the circuit, fade included.
const _strikeDuration = 1.6;

/// A paid circuit's spark: how long it travels, and how often one leaves.
const _loopTravel = 1.5;
const _loopPeriod = 1.9;

/// Short bar across a circuit's end: a terminal, not a step node.
void _terminalBar(Canvas c, List<Offset> points, bool atEnd, Color color) {
  final a = atEnd ? points.last : points.first;
  final b = atEnd ? points[points.length - 2] : points[1];
  final d = a - b;
  if (d.distance == 0) return;
  final n = Offset(-d.dy, d.dx) / d.distance;
  _line(c, [a - n * 9, a + n * 9], color, 3);
}

/// A bar across the circuit at [distance]. Open, it parts to let the line
/// through; shut, it gives by [push] when a spark hits it.
void _barrier(
  Canvas c,
  List<Offset> points,
  double distance, {
  required bool open,
  required double push,
  required Color color,
}) {
  final along = _point(points, distance + 1) - _point(points, distance - 1);
  if (along.distance == 0) return;
  final forward = along / along.distance;
  final side = Offset(-forward.dy, forward.dx);
  // The bar stands just past the point where the spark stops.
  final at = _point(points, distance) + forward * (4 + push);
  if (open) {
    _line(c, [at - side * 7, at - side * 4], color, 1.5);
    _line(c, [at + side * 4, at + side * 7], color, 1.5);
  } else {
    _line(c, [at - side * 6, at + side * 6], color, 2);
  }
}

/// Lightning: a circuit with one barrier per status, evenly spaced. A spark keeps
/// running from the start and bursts against the barrier of the status the
/// payment is on; reached statuses leave theirs open. When the payment goes
/// through, a flash and a strike run the whole way, every barrier opens, and the
/// spark keeps travelling the full line.
///
/// [sentElapsed] is the time since that moment was observed.
void _lightning(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double gx,
  double spring,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
  double? sentElapsed,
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
  final strike = _still ? null : sentElapsed;
  final hide = _flashHide(strike);
  if (strike != null) {
    _flash(
      c,
      p,
      paymentSceneCenterX + gx * 8,
      321,
      spring,
      strike,
      p.lightning,
    );
  }

  // The barriers split the circuit into equal stretches, one per status.
  // A refund adds one status to the list; the barriers must not move for it.
  final stretches = s.refund == null ? s.count : s.count - 1;
  final gates = [
    for (var k = 1; k <= s.count; k++)
      length * math.min(k, stretches) / stretches,
  ];
  // The barrier that never opened: the one the payment stood at.
  final failedIndex = s.failed;
  final shut = failedIndex == null ? null : math.max(0, failedIndex - 1);
  final behind = shut ?? math.min(s.done, s.count);
  final passed = s.tracked && behind > 0 ? gates[behind - 1] : 0.0;
  final refunded = s.refund == BullPaymentRefund.done;
  final home = refunded ? _ease(_progress(e, .1, 1.2)) : 0.0;
  final litTo = success || s.refund != null ? 0.0 : passed;
  final broken = shut != null;
  final breakAt = s.tracked && shut != null ? gates[shut] : length * .5;
  if (broken) {
    _snapped(c, points, breakAt, e, p, refund: s.refund);
  } else {
    _traceTo(c, points, length * base, _alpha(p.foreground, .28), 2);
  }
  final lit = broken ? 0.0 : litTo;
  if (lit > 0) _traceTo(c, points, lit, _alpha(p.foreground, .95), 2.5);
  _terminalBar(
    c,
    points,
    false,
    broken && s.refund == null && (e >= _faultAt || _still)
        ? p.failure
        : lit > 0 || success
        ? _alpha(p.foreground, .95)
        : _alpha(p.gray, .75),
  );
  var impact = 0.0;
  final waiting =
      s.waiting && s.failed == null && phase == BullPaymentPhase.sending;
  if (waiting && !_still) _listen(c, points, time, p);
  if (strike != null && strike < _strikeDuration) {
    _strike(c, points, strike, p);
  }
  if (s.tracked) {
    final pulse = .55 + .45 * math.sin(time * 5);
    _faded(
      c,
      hide,
      () => _drawColumn(c, layout, s, phase, p, p.lightning, pulse),
    );
  }
  if ((phase == BullPaymentPhase.sending ||
          phase == BullPaymentPhase.initiated) &&
      !_still &&
      hide == 0 &&
      s.failed == null &&
      !s.waiting &&
      s.currentState != BullPaymentStepState.held) {
    // Two attempts a second, stopped by the barrier of the current status.
    final block = s.tracked
        ? math.min(gates[math.min(s.done, s.count - 1)], length * base)
        : length * base;
    final run = time * 2;
    _signal(c, points, 0, block, run, p.lightning);
    final age = (run % 1) / 2;
    if (run >= 1 && age < .3) {
      impact = 1 - age / .3;
      _burst(c, _point(points, block), run.floor(), age, p.lightning);
    }
  }
  // Paid: one spark after another travels the whole line, once the strike ends.
  double? spark;
  final free = e - (strike == null ? 0 : _strikeDuration);
  if (success && !_still && free >= 0) {
    final run = (free % _loopPeriod) / _loopTravel;
    if (run < 1) {
      spark = length * run;
      _signal(c, points, 0, length, run, p.lightning);
    }
  }
  if (shut != null && s.tracked) {
    if (s.refund == BullPaymentRefund.available) {
      _returning(c, points, breakAt, e, p.lightning);
    } else if (refunded) {
      if (home < 1) {
        _signal(
          c,
          points.reversed.toList(),
          length - breakAt,
          length,
          home,
          p.lightning,
        );
      } else {
        _coinHome(c, points.first, _progress(e, 1.2, 1.9), p, p.lightning);
      }
    }
    // The last spark reaches the barrier and the line gives way.
    if (!refunded && e < _faultAt) {
      _signal(c, points, 0, breakAt, e / _faultAt, p.lightning);
    }
    _fault(c, _point(points, breakAt), e, p, settled: refunded);
  }
  if (s.tracked && hide == 0) {
    for (var k = 0; k < s.count; k++) {
      final gate = gates[k];
      if (gate > length * base) continue;
      // Reaching the last status ends the payment: nothing is ever held there.
      if (k == s.count - 1 && shut != k) continue;
      // Those past a break will never be reached.
      if (shut != null && k > shut) continue;
      final current = k == s.done && !success && !s.waiting;
      _barrier(
        c,
        points,
        gate,
        open: success || (k < s.done && shut != k),
        push: broken && !refunded && k == shut && e >= _faultAt && !_still
            ? 3 * math.exp(-6 * (e - _faultAt)) * math.cos((e - _faultAt) * 30)
            : current
            ? impact * 2
            : 0,
        color: shut == k
            ? (refunded || e >= _faultAt || _still
                  ? p.failure
                  : _alpha(p.foreground, .8))
            : success
            ? _mix(
                _alpha(p.foreground, .6),
                p.lightning,
                spark == null ? 0 : 1 - _progress((spark - gate).abs(), 4, 40),
              )
            : current
            ? _mix(p.foreground, p.lightning, impact)
            : _alpha(p.foreground, k < s.done ? .6 : .3),
      );
    }
  }
}

/// Nothing sent yet: the terminal breathes and lets out one slow ring at a
/// time. Neutral ink only; the network's colour is kept for a real payment.
void _listen(
  Canvas c,
  List<Offset> points,
  double time,
  PaymentAnimationPalette p,
) {
  const period = 2.4;
  final breath = .5 - .5 * math.cos(time * 2 * math.pi / period);
  _terminalBar(c, points, false, _alpha(p.foreground, .25 + .7 * breath));
  final age = (time / period) % 1;
  c.drawCircle(
    points.first,
    7 + 14 * _ease(age),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = _alpha(p.foreground, .5 * math.sin(math.pi * age)),
  );
}

/// Repeatable noise in -1..1, so a frame always paints the same shape.
double _noise(num a, num b) {
  final v = math.sin(a * 12.9898 + b * 78.233) * 43758.5453;
  return (v - v.floorToDouble()) * 2 - 1;
}

/// Sparks thrown off [at] by impact number [seed], [age] seconds ago.
void _burst(Canvas c, Offset at, int seed, double age, Color color) {
  for (var i = 0; i < 7; i++) {
    final v = Offset(_noise(i, seed), _noise(seed, i + 7)) * 90;
    if (v.distance == 0) continue;
    final head = at + v * age;
    _line(
      c,
      [head, head - v / v.distance * (5 + 2 * _noise(i + 3, seed))],
      _alpha(color, .9 * (1 - age / .3)),
      1.2,
    );
  }
}

/// The lightning strike: a jagged bolt with short forks and a bright head.
void _strike(
  Canvas c,
  List<Offset> points,
  double e,
  PaymentAnimationPalette p,
) {
  final length = _length(points);
  final head = length * _ease(e / 1.1);
  final fade = e < 1.1 ? 1.0 : 1 - _progress(e, 1.1, _strikeDuration);
  final seed = (e * 14).floor();
  final bolt = <Offset>[];
  for (var d = 0.0; d <= head; d += 7) {
    final along =
        _point(points, math.min(length, d + 1)) -
        _point(points, math.max(0.0, d - 1));
    if (along.distance == 0) continue;
    final side = Offset(-along.dy, along.dx) / along.distance;
    bolt.add(_point(points, d) + side * _noise(d, seed) * 6);
  }
  if (bolt.length < 2) return;
  _line(c, bolt, _alpha(p.lightning, .22 * fade), 10);
  _line(c, bolt, _alpha(p.lightning, .95 * fade), 3.5);
  _line(c, bolt, _alpha(p.foreground, fade), 1.4);
  for (var i = 6; i < bolt.length - 2; i += 7) {
    final a = _noise(i, seed + 3) * math.pi;
    _line(
      c,
      [
        bolt[i],
        for (var k = 1; k <= 4; k++)
          bolt[i] +
              Offset(math.cos(a), math.sin(a)) * (k * 7.0) +
              Offset(_noise(i * k, seed), _noise(k, i + seed)) * 3,
      ],
      _alpha(p.lightning, .7 * fade),
      1.5,
    );
  }
  c.drawCircle(
    bolt.last,
    26,
    Paint()
      ..shader = Gradient.radial(bolt.last, 26, [
        _alpha(p.foreground, fade),
        _alpha(p.foreground, 0),
      ]),
  );
}
