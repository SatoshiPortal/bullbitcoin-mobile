part of '../payment_scenes.dart';

// Angles advance from the left springer across the crown to the right springer.
Offset _archPoint(double r, double a) =>
    Offset(168 - r * math.cos(a), 322 - r * math.sin(a));

List<Offset> _rib(double r, double from, double to, [int samples = 32]) => [
  for (var i = 0; i <= samples; i++)
    _archPoint(r, from + (to - from) * i / samples),
];

// Reserve a centred crown even when the two flanks have unequal counts.
(double, double) _stoneAngles(int i, int count) {
  if (count <= 4) {
    final shoulder = math.pi * (5 - count) / 18;
    if (count == 1) return (shoulder, math.pi - shoulder);
    if (count == 2) {
      return i == 0 ? (shoulder, math.pi * .4) : (math.pi * .4, math.pi * .6);
    }
    final (a, b) = _partition(i, count);
    final scale = (math.pi - 2 * shoulder) / math.pi;
    return (shoulder + a * scale, shoulder + b * scale);
  }
  return _partition(i, count);
}

(double, double) _partition(int i, int count) {
  final crown = math.pi / count;
  final flank = (math.pi - crown) / 2;
  if (i == count - 1) return (flank, math.pi - flank);
  final left = i.isEven;
  final total = left ? count ~/ 2 : (count - 1) ~/ 2;
  final width = flank / total;
  final start = (i ~/ 2) * width;
  return left
      ? (start, start + width)
      : (math.pi - start - width, math.pi - start);
}

// Times are in seconds from the start of Ready.
// The last 350 ms hold the finished pose before startup resumes.
const _firstPair = .475;
const _lastPair = .995;
const _stoneRise = .14;
const _pillarStart = _lastPair + _stoneRise;
const _archFlash = _pillarStart + .32;
const _pendulumFlash = _archFlash + .28;
const _pendulumStop = _pendulumFlash - .025;
const _pendulumPeak = _pendulumFlash + .12;
const _pendulumEnd = _pendulumPeak + .38;
const _appSetupSuccessDuration = _pendulumEnd + .35;
const _swingSpeed = 2.6;

// Owners alternate from the feet toward the crown.
// Reverse each side independently so each pair shares a beat.
// In even rows, light the extra left stone between the last two pairs.
double _stoneStart(int index, int count) {
  final pairs = (count - 1) ~/ 2;
  final side = index.isEven ? count ~/ 2 : pairs;
  final rank = side - 1 - index ~/ 2;
  if (pairs < 2) return rank == 0 ? _firstPair : _lastPair;
  final last = pairs - 1;
  final beat = side > pairs && rank == last ? last - .5 : math.min(rank, last);
  return _lerp(_firstPair, _lastPair, beat / last);
}

// Continue the swing from whatever phase startup reached.
// Aim for the nearest centre crossing and brake over the last 92 ms.
double _finishingSwing(double time, double elapsed) {
  if (elapsed >= _pendulumStop) return 0;
  const speed = _swingSpeed, ramp = .19, brake = .092;
  final start = (time - elapsed) * speed;
  final target = ((start + speed * _pendulumStop) / math.pi).round() * math.pi;
  final rate =
      (target - start - speed * ramp / 2) /
      (_pendulumStop - (ramp + brake) / 2);
  final remaining = _pendulumStop - elapsed;
  final phase = elapsed < ramp
      ? time * speed + (rate - speed) * elapsed * elapsed / (2 * ramp)
      : remaining < brake
      ? target - rate * remaining * remaining / (2 * brake)
      : start + (speed - rate) * ramp / 2 + rate * elapsed;
  return math.sin(phase);
}

void _setupGlow(
  Canvas c,
  Offset centre,
  double radius,
  Color color,
  double strength,
) {
  if (strength <= 0) return;
  c.drawCircle(
    centre,
    radius,
    Paint()
      ..shader = Gradient.radial(
        centre,
        radius,
        [
          _alpha(color, strength),
          _alpha(color, strength * .45),
          _alpha(color, 0),
        ],
        const [0, .4, 1],
      ),
  );
}

void _appSetup(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  PaymentAnimationPalette p,
  _Steps s,
  BullAppSetupScene d,
  double tilt,
  BullSetupScene? previous,
) {
  const centre = Offset(168, 322);
  final done = phase == BullPaymentPhase.success && !d.fault;
  // Already-open stores can reach Ready without any owner events.
  // Size the decorative arch before laying out its pillars and guides.
  final decorative = done && d.owners.isEmpty;
  final n = decorative ? 12 : d.owners.length;
  final short = n > 0 && n <= 4;
  final inner = short ? 82.0 : 96.0;
  final outer = n > 24 ? 132.0 : 122.0;
  final rowCount = n > 24 ? 2 : 1;
  final split = (n + 1) ~/ 2;
  final completeRing = decorative || n > 0 && d.admitted == n;
  final finishing = done && completeRing;
  final pillarTop = n == 0 ? 322.0 : 323.4;
  final fill = finishing ? _progress(e, _pillarStart, _archFlash) : 0.0;
  final flash = finishing
      ? _ease(_progress(e, _archFlash - .045, _archFlash)) *
            (1 - _ease(_progress(e, _archFlash, _pendulumFlash)))
      : 0.0;
  final glow = flash > 0 ? Path() : null;
  final finalizing = d.phases.any(
    (phase) => phase.indeterminate && phase.state == BullSetupPhaseState.active,
  );
  final prior = previous is BullAppSetupScene ? previous : null;
  final moving = !_still && !d.fault && !done;
  final entry = moving ? _out(time / .6) : 1.0;
  final structure = _alpha(
    p.foreground,
    done ? _lerp(.68, .95, _out(e / .4)) : .68,
  );
  _line(
    c,
    [const Offset(34, 440), const Offset(302, 440)],
    structure,
    1.5 + (done ? _ease(_progress(e, .28, .54)) : 0),
  );
  for (var x = 46.0; x < 302; x += 12) {
    _line(
      c,
      [Offset(x, 440), Offset(x, x % 24 == 10 ? 446 : 443)],
      _alpha(p.gray, .65),
      1,
    );
  }
  for (final x in [168 - outer, 168 + inner]) {
    final end = x + outer - inner;
    _line(
      c,
      [
        Offset(end, 440),
        Offset(end + 6, 434),
        Offset(end + 6, pillarTop - 6),
        Offset(end, pillarTop),
      ],
      _alpha(p.gray, .45),
      1,
    );
    _line(
      c,
      [
        Offset(x, 440),
        Offset(x, pillarTop),
        Offset(end, pillarTop),
        Offset(end, 440),
      ],
      structure,
      1.4,
    );
    for (var i = 0; i < 4; i++) {
      _line(
        c,
        [Offset(x + 2 + 6 * i, 439), Offset(x + 8 + 6 * i, 427)],
        _alpha(p.gray, .6),
        1,
      );
    }
    if (fill > 0) {
      final depth = _lerp(fill, _ease(fill), .35);
      final edge = _lerp(pillarTop - 4, 444, depth);
      final pillar = Rect.fromLTRB(x, pillarTop, end, 440);
      final paint = _fill(p.foreground);
      if (fill < 1) {
        paint.shader = Gradient.linear(
          Offset(x, edge - 4),
          Offset(x, edge + 4),
          [p.foreground, _alpha(p.foreground, 0)],
          const [.4, 1],
        );
      }
      c.drawRect(pillar, paint);
      glow?.addRect(pillar);
    }
  }
  // Built-in springers carry short manifests up to the narrower working span.
  if (short) {
    final left = _stoneAngles(0, n).$1;
    final right = n == 2 ? _stoneAngles(1, n).$2 : math.pi - left;
    for (final (a, b) in [(0.0, left), (right, math.pi)]) {
      final outline = [
        ..._rib(outer, a, b),
        ..._rib(inner, b, a),
        _archPoint(outer, a),
      ];
      _face(
        c,
        outline,
        _mix(
          p.background,
          p.foreground,
          finishing ? _ease(_progress(e, _lastPair, _pillarStart)) : 0,
        ),
      );
      glow?.addPolygon(outline, true);
      _line(c, outline, structure, 1.4);
    }
  }
  final newlyClosed =
      completeRing && prior != null && prior.admitted < n && moving;
  final fade = newlyClosed ? _ease(_progress(e, 0, .4)) : 1.0;
  final guides = _alpha(p.gray, completeRing ? _lerp(.45, .15, fade) : .45);
  for (final r in [inner, outer]) {
    final arc = _rib(r, 0, math.pi, 48);
    _dashed(c, arc, 0, _length(arc) * entry, guides, 1, 1, 4);
  }
  for (var row = 0; row < rowCount; row++) {
    final count = rowCount == 1
        ? n
        : row == 0
        ? split
        : n - split;
    final low = row == 0 ? inner : 116.0;
    final high = rowCount == 1 || row == 1 ? outer : 113.0;
    for (var k = 0; k < count; k++) {
      final (start, end) = _stoneAngles(k, count);
      for (final a in [start, end]) {
        _trace(
          c,
          [_archPoint(low - 2, a), _archPoint(high + 4, a)],
          entry,
          guides,
          1,
        );
      }
    }
  }
  final global = d.failure == BullSetupArchFailure.centre || !d.valid;
  final centreInk = global ? p.failure : _alpha(p.gray, .8);
  _line(c, [centre.translate(-6, 0), centre.translate(6, 0)], centreInk, 1.5);
  _line(c, [centre.translate(0, -6), centre.translate(0, 6)], centreInk, 1.5);
  if (global) c.drawCircle(centre, 10, _stroke(p.failure, 1.6));
  c.save();
  c.translate(-3 * tilt, 0);
  for (final (i, item) in d.phases.indexed) {
    final r = 76.0 - 24.0 * i / math.max(1, d.phases.length - 1);
    final path = [
      Offset(168 - r, 440),
      ..._rib(r, 0, math.pi, 48),
      Offset(168 + r, 440),
    ];
    if (item.state == BullSetupPhaseState.pending) {
      _dashed(c, path, 0, _length(path), _alpha(p.gray, .32), 1, 1, 5);
    } else {
      final started =
          prior != null &&
          i < prior.phases.length &&
          prior.phases[i].state == BullSetupPhaseState.pending;
      _trace(
        c,
        path,
        moving && started ? _out(e / .45) : 1,
        item.state == BullSetupPhaseState.failed ? p.failure : structure,
        1.4,
      );
    }
  }
  c.restore();
  c.save();
  c.translate(3 * tilt * (done ? 1 - _out(e / .4) : 1), 0);
  for (var i = 0; i < n; i++) {
    final owner = decorative ? null : d.owners[i];
    final state = owner?.state;
    final admitted = owner == null || owner.state.isAdmitted;
    if (state == BullSetupOwnerState.pending &&
        !(d.failure == BullSetupArchFailure.crown && i == n - 1)) {
      continue;
    }
    final second = rowCount > 1 && i >= split;
    final count = rowCount == 1
        ? n
        : second
        ? n - split
        : split;
    final inner = second
        ? 116.0
        : short
        ? 82.0
        : 96.0;
    final outer = rowCount == 1
        ? 122.0
        : second
        ? 132.0
        : 113.0;
    final index = second ? i - split : i;
    final (left, right) = _stoneAngles(index, count);
    final gap = 1.55 / inner;
    final start = left + gap, end = right - gap, mid = (start + end) / 2;
    final samples = math.max(5, ((end - start) * 20).ceil());
    final edge = [
      ..._rib(outer, start, end, samples),
      ..._rib(inner, end, start, samples),
      _archPoint(outer, start),
    ];
    final old = prior?.owners
        .where((o) => o.id == owner?.id)
        .firstOrNull
        ?.state;
    final failed =
            state == BullSetupOwnerState.failed ||
            d.failure == BullSetupArchFailure.crown && i == n - 1,
        active = state == BullSetupOwnerState.inFlight;
    final decay = moving && old == BullSetupOwnerState.inFlight && admitted
        ? 1 - _out(e / .28)
        : 0.0;
    final displacement = failed
        ? 5.0
        : active && old == BullSetupOwnerState.failed && moving
        ? 5 * (1 - _out(e / .2))
        : 3 * decay;
    final outward = Offset(-math.cos(mid), -math.sin(mid));
    final keystone = done && admitted && index == count - 1;
    c.save();
    final lift =
        displacement + (keystone ? 9 * (1 - _out(e / setupImpactAt)) : 0);
    c.translate(outward.dx * lift, outward.dy * lift);
    if (admitted) {
      for (final r in [inner, outer]) {
        final arc = _rib(r, start, end, samples);
        _line(
          c,
          [arc.first, ...arc.map((pt) => pt.translate(6, -6)), arc.last],
          _alpha(p.gray, .36),
          1,
        );
      }
    }
    var tone = 0.0;
    if (keystone) {
      tone = _ease(_progress(e, .14, .5));
    } else if (finishing) {
      final startAt = _stoneStart(index, count);
      tone = _ease(_progress(e, startAt, startAt + _stoneRise));
      final pulse =
          tone * (1 - _ease(_progress(e, startAt + .12, startAt + .26)));
      _setupGlow(
        c,
        _archPoint((inner + outer) / 2, mid),
        27,
        p.foreground,
        .24 * pulse,
      );
    }
    _face(c, edge, _mix(p.background, p.foreground, tone));
    glow?.addPolygon(edge, true);
    final ink = failed
        ? p.failure
        : _alpha(p.foreground, active ? 0.45 : .92 + .08 * decay);
    _line(c, edge, ink, active ? 1 : 1.5 + decay);
    if (failed) _cross(c, _archPoint((inner + outer) / 2, mid), p.failure, 5);
    c.restore();
  }
  c.restore();
  if (glow != null) {
    c.drawPath(
      glow,
      _fill(_alpha(p.foreground, .34 * flash))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
  }
  if (finalizing ||
      done &&
          d.phases.any(
            (p) => p.indeterminate && p.state == BullSetupPhaseState.done,
          )) {
    final top = centre.translate(0, -inner);
    final drop = moving && finalizing ? _out(e / .35) : 1.0;
    const amplitude = 4.2 * math.pi / 180;
    final swing = moving && finalizing
        ? amplitude * math.sin(time * _swingSpeed)
        : done
        ? amplitude * _finishingSwing(time, e)
        : 0.0;
    if (!done) _dash(c, [top, centre], _alpha(p.gray, .4));
    c.save();
    c.translate(top.dx, top.dy);
    c.rotate(-swing);
    final y = (inner - 6) * drop;
    _line(c, [Offset.zero, Offset(0, y)], p.foreground, 1);
    final bob = [
      Offset(0, y),
      Offset(4, y + 5),
      Offset(0, y + 14),
      Offset(-4, y + 5),
    ];
    final white = done
        ? _ease(_progress(e, _pendulumFlash, _pendulumPeak))
        : 0.0;
    final pulse =
        white * (1 - _ease(_progress(e, _pendulumPeak, _pendulumEnd)));
    _setupGlow(c, Offset(0, y + 6), 34, p.foreground, .52 * pulse);
    _face(c, bob, _mix(p.background, p.foreground, white));
    _line(c, [...bob, bob.first], p.foreground, 1.4);
    c.restore();
  }
  if (global) {
    _text(
      c,
      s.label(0),
      const Offset(168, 458),
      p.foreground,
      align: _Align.center,
      width: 240,
    );
    _text(
      c,
      d.caption,
      const Offset(168, 470),
      d.fault ? p.foreground : p.gray,
      size: 9,
      align: _Align.center,
      width: 240,
    );
  }
}
