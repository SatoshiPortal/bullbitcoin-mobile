part of '../payment_scenes.dart';

const bitcoinFailureBadgeAt = 1.5;

/// Bitcoin, cube V2 (reference `sceneBitcoinV2`, HTML l. 1771): white only; the
/// block breathes while broadcasting, echoes itself along the direction of
/// travel, snaps and flashes when the value is sent, then keeps a light
/// orange front face that fills at confirmation, without a success badge.
///
/// [sentElapsed] is the time since the observed "sent" moment, kept across
/// the success phase so the flash plays once.
void _bitcoin(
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
  final success = phase == BullPaymentPhase.success;
  final failed = phase == BullPaymentPhase.failed;
  final grey = failed ? _progress(e, 0, .6) : 0.0;
  final edgeColor = _mix(p.foreground, p.gray, grey);
  final held = s.currentState == BullPaymentStepState.held;
  final sent =
      success || (phase == BullPaymentPhase.sending && sentElapsed != null);
  final n = s.count;
  const centerX = bitcoinCubeCenterX, y = 320.0, rot = .6;
  // Bounded so the block never leaves the frame; the reference lets it travel
  // ±50 px with the device roll (HTML l. 1773: gx * 2600 / 18).
  final x =
      centerX +
      (gx * 30).clamp(-bitcoinCubeTravel, bitcoinCubeTravel).toDouble();
  _directionSignal(c, p, p.bitcoin, e, incoming, moving: !s.halted);
  final rx = -.55 + spring * .3;
  Offset at(int i, double size, {double dy = 0}) {
    final vx = i < 4 ? -1.0 : 1.0,
        vy = i % 4 < 2 ? -1.0 : 1.0,
        vz = i.isEven ? -1.0 : 1.0;
    final xx = vx * math.cos(rot) + vz * math.sin(rot),
        z = -vx * math.sin(rot) + vz * math.cos(rot);
    return Offset(
      x + xx * size,
      y + dy + (vy * math.cos(rx) - z * math.sin(rx)) * size,
    );
  }

  final se = sent ? sentElapsed : null;
  // The snap right after the flash, then a gentle confirming pulse; otherwise
  // the block only breathes while broadcasting (HTML l. 1778). A settled pose
  // (reduced motion) keeps the block at rest.
  final bump = _still
      ? 1.0
      : se == null
      ? (phase == BullPaymentPhase.sending && !held
            ? 1 + .03 * math.sin(time * 4)
            : 1.0)
      : 1 +
            .05 * math.sin(((se - .5) / .35).clamp(0.0, 1.0) * math.pi) +
            (phase == BullPaymentPhase.sending
                ? .02 * math.sin(time * 3) * ((se - .9) / .5).clamp(0.0, 1.0)
                : 0.0);
  final size = 52 * bump;
  // White flash from .06 s, decaying over 1.24 s (HTML l. 1785).
  final ff = se != null && !_still && se < 1.3
      ? (se < .06 ? se / .06 : math.max(0.0, 1 - (se - .06) / 1.24))
      : 0.0;
  if (ff > 0 && se != null) {
    _cubeFlash(c, p, x, y, size, rx, se, ff, signal: p.bitcoin);
  }

  const edges = [
    (0, 1),
    (0, 2),
    (0, 4),
    (1, 3),
    (1, 5),
    (2, 3),
    (2, 6),
    (3, 7),
    (4, 5),
    (4, 6),
    (5, 7),
    (6, 7),
  ];

  // Broadcasting: echoes of the block itself, drifting the way value travels.
  if (phase == BullPaymentPhase.sending && !sent && !held && !_still) {
    final up = incoming ? 1.0 : -1.0;
    for (var k = 0; k < 3; k++) {
      final ph = (time * .55 + k / 3) % 1;
      final echo = size * (1 + ph * .5);
      for (final (a, b) in edges) {
        _line(
          c,
          [at(a, echo, dy: up * ph * 24), at(b, echo, dy: up * ph * 24)],
          _alpha(p.foreground, (1 - ph) * .3),
          1,
        );
      }
    }
  }

  // Faces: wire grid only; the flash washes them white, and at confirmation
  // they fill one after another (HTML l. 1832).
  double fill(int k) => math.max(
    success && !(sent && k == 0)
        ? _ease(_progress(e, .1 + k * .3, .5 + k * .3)) * .45
        : 0.0,
    ff * .85,
  );
  for (final (a, b, d, k) in [(1, 3, 5, 0), (4, 5, 6, 1), (0, 1, 4, 2)]) {
    final va = at(a, size), vb = at(b, size), vd = at(d, size);
    final cc = vb + vd - va;
    final face = Path()
      ..moveTo(va.dx, va.dy)
      ..lineTo(vb.dx, vb.dy)
      ..lineTo(cc.dx, cc.dy)
      ..lineTo(vd.dx, vd.dy)
      ..close();
    final alpha = fill(k);
    if (alpha > 0) c.drawPath(face, _fill(_alpha(p.foreground, alpha)));
    for (var g = 1; g < 3; g++) {
      final t = g / 3;
      _line(
        c,
        [Offset.lerp(va, vb, t) ?? va, Offset.lerp(vd, cc, t) ?? vd],
        _alpha(p.foreground, .45 * (1 - grey * .5)),
        1,
      );
      _line(
        c,
        [Offset.lerp(va, vd, t) ?? va, Offset.lerp(vb, cc, t) ?? vb],
        _alpha(p.foreground, .45 * (1 - grey * .5)),
        1,
      );
    }
  }

  // Edges: drawn in one sweep on entry, breathing while broadcasting, solid
  // and heavier from Sent on (HTML l. 1834).
  final draw = phase == BullPaymentPhase.initiated ? _ease(e / 1.4) : 1.0;
  final breathe = phase == BullPaymentPhase.sending && !sent && !_still
      ? .55 + .3 * (.5 + .5 * math.sin(time * 4))
      : .85 - grey * .5;
  for (var i = 0; i < edges.length; i++) {
    final (a, b) = edges[i];
    final t = (draw * edges.length - i).clamp(0.0, 1.0);
    if (t <= 0) continue;
    final va = at(a, size), vb = at(b, size);
    _line(
      c,
      [va, Offset.lerp(va, vb, t) ?? va],
      _alpha(edgeColor, breathe),
      1.5,
    );
  }
  if (sent) {
    for (var i = 0; i < edges.length; i++) {
      final (a, b) = edges[i];
      final t = se == null
          ? 1.0
          : (((se - .5) / .6) * edges.length - i).clamp(0.0, 1.0);
      if (t <= 0) continue;
      final va = at(a, size), vb = at(b, size);
      _line(
        c,
        [va, Offset.lerp(va, vb, t) ?? va],
        _alpha(p.foreground, .95),
        2.5,
      );
    }
    // Light orange front face at Sent, more solid at Confirmed; no check mark.
    final q = success ? 1.0 : ((se ?? 0) - 1) / .4;
    if (q > 0) {
      final alpha =
          (success ? _lerp(.14, .6, _ease(_progress(e, .1, .5))) : .14) *
          q.clamp(0.0, 1.0);
      final a = at(1, size), b = at(3, size), d = at(5, size);
      final cc = b + d - a;
      final face = Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(cc.dx, cc.dy)
        ..lineTo(d.dx, d.dy)
        ..close();
      c.drawPath(face, _fill(_alpha(p.bitcoin, alpha)));
    }
  }

  final layout = layoutBitcoin(count: n, labels: s.labels, incoming: incoming);
  if (s.tracked) {
    _faded(
      c,
      _flashHide(se),
      () => _drawColumn(
        c,
        layout,
        s,
        phase,
        p,
        p.bitcoin,
        .55 + .45 * math.sin(time * 5),
      ),
    );
  }
  if (failed) {
    _badge(
      c,
      phase,
      e,
      bitcoinFailureBadgeAt,
      p,
      s,
      key: 'btc|$n|$incoming|${s.labels.join(',')}',
      ink: () => [
        for (final node in layout.nodes)
          Rect.fromCenter(center: node, width: 14, height: 14),
        for (final label in layout.labels)
          if (!label.isEmpty) label,
      ],
      preferred: const Offset(centerX, y),
    );
  }
}
