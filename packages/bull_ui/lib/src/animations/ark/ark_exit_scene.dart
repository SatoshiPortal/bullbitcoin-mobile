part of '../payment_scenes.dart';

/// Ark unilateral exit: the rings open, the round tree unrolls down one
/// branch to the chain, a timelock gauge runs, then the claim lands on the
/// base line. [fraction] is the observed progress of the awaited stage; null
/// pulses indeterminately.
void _arkExit(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double gx,
  PaymentAnimationPalette p,
  _Steps s,
  double? fraction,
) {
  Offset q(double x, double y) => Offset(x + gx * 6, y);
  const cx = arkExitCenterX, baseY = 440.0;
  final success = phase == BullPaymentPhase.success;
  final draw = phase == BullPaymentPhase.initiated ? _ease(e / 1.5) : 1.0;
  final pulse = .55 + .45 * math.sin(time * 5);
  _NodeState state(int k) => s.node(arkExitStep(k, s.count), phase);
  Color edge(int k, {double grey = .6}) => switch (state(k)) {
    _NodeState.done => p.foreground,
    _NodeState.confirmed => p.success,
    _NodeState.broadcast => _alpha(p.broadcast, pulse),
    _NodeState.awaited => _alpha(p.ark, pulse),
    _NodeState.failed => p.failure,
    _NodeState.held ||
    _NodeState.settled ||
    _NodeState.skipped => _alpha(p.gray, .9),
    _NodeState.later => _alpha(p.gray, grey),
  };
  double lit(int k) => switch (state(k)) {
    _NodeState.done => 1.0,
    _NodeState.awaited => fraction ?? 0.0,
    _ => 0.0,
  };

  // The on-chain base line.
  _line(
    c,
    [const Offset(34, baseY), const Offset(302, baseY)],
    _alpha(p.foreground, success ? .95 : .5),
    1.5,
  );
  for (var x = 46.0; x <= 302; x += 12) {
    _line(
      c,
      [Offset(x, baseY), Offset(x, baseY + (x % 24 == 10 ? 6 : 3))],
      _alpha(p.foreground, .3),
      1,
    );
  }

  // Stage 0: the rings, opened once the exit exists.
  final opened = state(0) == _NodeState.done;
  const radii = [34.0, 24.0, 14.0], gaps = [6, 4, 3];
  final center = q(cx, 214);
  for (var i = 0; i < 3; i++) {
    final seg = 2 * math.pi / gaps[i], gap = opened ? .5 : .09;
    for (var j = 0; j < gaps[i]; j++) {
      c.drawArc(
        Rect.fromCircle(center: center, radius: radii[i]),
        (i.isEven ? 1 : -1) * time * .2 + j * seg + gap / 2,
        seg - gap,
        false,
        _stroke(
          opened
              ? _alpha(p.foreground, .9)
              : state(0) == _NodeState.failed
              ? p.failure
              : _alpha(p.gray, .5 * draw),
          i == 0 ? 1.5 : 2,
        ),
      );
    }
  }

  // The round tree, grey; one branch lights as it unrolls (stage 1).
  final tree = arkExitTree(gx: gx);
  for (final link in const [(0, 1), (0, 2), (1, 3), (1, 4), (2, 5), (2, 6)]) {
    _line(c, [tree[link.$1], tree[link.$2]], _alpha(p.foreground, .16), 1);
  }
  final branch = arkExitBranch(gx: gx), length = _length(branch);
  _traceTo(c, branch, length * draw, _alpha(p.foreground, .28), 2);
  final unrolled = length * lit(1);
  if (unrolled > 0) {
    _traceTo(c, branch, unrolled, _alpha(p.foreground, .95), 2.5);
  }
  // Tree boxes the branch passes through, with their vertex in the branch.
  const onBranch = {0: 1, 1: 2, 4: 3};
  for (var i = 0; i < tree.length; i++) {
    final box = Rect.fromCenter(center: tree[i], width: 10, height: 10);
    final vertex = onBranch[i];
    final lighted =
        vertex != null &&
        unrolled >= _length(branch.sublist(0, vertex + 1)) - .5;
    c.drawRect(box, _fill(lighted ? p.foreground : p.background));
    c.drawRect(
      box,
      _stroke(
        vertex == null
            ? _alpha(p.gray, .35)
            : (lighted ? p.foreground : edge(1, grey: .5)),
        1.2,
      ),
    );
  }
  if (state(1) == _NodeState.awaited && fraction == null) {
    _signal(c, branch, unrolled, length, e * .5, p.ark);
  }

  // Stage 2: the timelock gauge, a half arc filling with the elapsed delay.
  final gaugeCenter = q(cx, 376);
  final arc = Rect.fromCircle(center: gaugeCenter, radius: 28);
  _line(
    c,
    [gaugeCenter + const Offset(-32, 0), gaugeCenter + const Offset(32, 0)],
    _alpha(p.foreground, .25),
    1,
  );
  for (var i = 0; i <= 8; i++) {
    final a = math.pi + math.pi * i / 8;
    _line(
      c,
      [
        gaugeCenter + Offset(math.cos(a), math.sin(a)) * 31,
        gaugeCenter + Offset(math.cos(a), math.sin(a)) * (i.isEven ? 36 : 34),
      ],
      _alpha(p.foreground, .3),
      1,
    );
  }
  c.drawArc(
    arc,
    math.pi,
    math.pi,
    false,
    _stroke(
      state(2) == _NodeState.failed ? p.failure : _alpha(p.foreground, .28),
      2,
    ),
  );
  final filled = lit(2);
  if (filled > 0) {
    c.drawArc(
      arc,
      math.pi,
      math.pi * filled,
      false,
      _stroke(
        state(2) == _NodeState.done ? p.foreground : _alpha(p.ark, .95),
        3,
      ),
    );
  } else if (state(2) == _NodeState.awaited) {
    // Indeterminate: a short segment sweeps the arc.
    final at = math.pi + (math.pi - .5) * (.5 + .5 * math.sin(e * 2));
    c.drawArc(arc, at, .5, false, _stroke(_alpha(p.ark, pulse), 3));
  }

  // Stage 3: the claim, a wireframe block that lands on the base line.
  final landed = state(3) == _NodeState.done;
  final lift = landed ? 0.0 : 16 + (success ? 0 : 2 * math.sin(time * 3));
  final connectorLit = state(2) == _NodeState.done;
  _line(
    c,
    [gaugeCenter, q(cx, baseY - 36 - lift - 4)],
    _alpha(connectorLit ? p.foreground : p.gray, connectorLit ? .95 : .3),
    2,
  );
  final front = Rect.fromLTWH(cx - 18 + gx * 6, baseY - 36 - lift, 36, 36);
  const d = Offset(7, -7);
  final top = Path()
    ..moveTo(front.left, front.top)
    ..lineTo(front.left + d.dx, front.top + d.dy)
    ..lineTo(front.right + d.dx, front.top + d.dy)
    ..lineTo(front.right, front.top)
    ..close();
  final side = Path()
    ..moveTo(front.right, front.top)
    ..lineTo(front.right + d.dx, front.top + d.dy)
    ..lineTo(front.right + d.dx, front.bottom + d.dy)
    ..lineTo(front.right, front.bottom)
    ..close();
  final blockColor = edge(3, grey: .6);
  if (landed) {
    c.drawRect(front, _fill(_alpha(p.foreground, .92)));
    c.drawPath(top, _fill(_alpha(p.foreground, .7)));
    c.drawPath(side, _fill(_alpha(p.foreground, .5)));
  } else {
    c.drawRect(front, _fill(p.background));
  }
  c.drawRect(front, _stroke(blockColor, 1.5));
  c.drawPath(top, _stroke(blockColor, 1.5));
  c.drawPath(side, _stroke(blockColor, 1.5));

  // Step markers and labels.
  final layout = layoutArkExit(count: s.count, labels: s.labels, gx: gx);
  _drawColumn(
    c,
    layout,
    s,
    phase,
    p,
    p.ark,
    pulse,
    labelOf: (k) =>
        layout.labels[k].isEmpty ? '' : s.label(arkExitStep(k, s.count)),
    stateOf: state,
  );
  // The claim lands on the base line: the badge stays clear of the proof.
  _badge(
    c,
    phase,
    e,
    success ? 1.1 : 1.6,
    p,
    s,
    key: 'exit|${s.count}|${s.labels.join(',')}',
    ink: () => layout.ink,
  );
}
