part of '../payment_scenes.dart';

/// Payjoin: the sender's input (network colour) and the receiver's input
/// (grey) converge in one wireframe transaction. Once merged every input and
/// the single output are the same white: nobody can tell who paid what.
void _payjoin(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double gx,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
) {
  Offset m(Offset o) =>
      (incoming ? Offset(o.dx, 640 - o.dy) : o).translate(gx * 4, 0);
  final traces = payjoinTraces(incoming: incoming, gx: gx);
  final sender = traces.sender, receiver = traces.receiver;
  final output = traces.output;
  final base = phase == BullPaymentPhase.initiated ? _ease(e / 1.5) : 1.0;
  final success = phase == BullPaymentPhase.success;
  final bypassReceiver = !incoming && s.skipped == 1;
  final a0 = s.stage(0, 3);
  final a1 = bypassReceiver ? 0.0 : s.stage(1, 3);
  final a2 = success ? _ease(_progress(e, 0, .9)) : s.stage(2, 3);
  final pulse = .55 + .45 * math.sin(time * 5);
  final senderColor = _mix(p.payjoin, p.foreground, a2);
  final receiverColor = _mix(p.gray, p.foreground, a2);

  for (final (trace, color, lit) in [
    (sender, senderColor, a0),
    (receiver, receiverColor, a1),
    (output, p.foreground, a2),
  ]) {
    final length = _length(trace);
    _traceTo(c, trace, length * base, _alpha(p.foreground, .28), 2);
    if (lit > 0) _traceTo(c, trace, length * lit, _alpha(color, .95), 2.5);
  }

  // The transaction: chamfered frame, input slots below, output slots above.
  final block = [
    m(const Offset(124, 256)),
    m(const Offset(202, 256)),
    m(const Offset(212, 266)),
    m(const Offset(212, 346)),
    m(const Offset(134, 346)),
    m(const Offset(124, 336)),
  ];
  final frame = Path()..moveTo(block.first.dx, block.first.dy);
  for (final o in block.skip(1)) {
    frame.lineTo(o.dx, o.dy);
  }
  frame.close();
  c.drawPath(frame, _fill(p.background));
  c.drawPath(
    frame,
    _stroke(_alpha(p.foreground, a1 >= 1 || a2 > 0 ? .95 : .55), 1.5),
  );
  _line(
    c,
    [m(const Offset(124, 301)), m(const Offset(212, 301))],
    _alpha(p.foreground, .25),
    1,
  );
  void slot(Offset center, Color color, bool filled) {
    final box = Rect.fromCenter(center: center, width: 14, height: 14);
    if (filled) c.drawRect(box, _fill(_alpha(color, .95)));
    c.drawRect(box, _stroke(_alpha(filled ? color : p.gray, .8), 1.5));
  }

  slot(m(const Offset(150, 324)), senderColor, a0 >= 1);
  slot(m(const Offset(186, 324)), receiverColor, a1 >= 1);
  slot(m(const Offset(150, 278)), p.foreground, a2 >= 1);
  slot(m(const Offset(186, 278)), p.foreground, a2 >= 1);

  for (final end in [sender.first, receiver.first, output.last]) {
    final box = Rect.fromCenter(center: end, width: 12, height: 12);
    c.drawRect(box, _fill(p.background));
    c.drawRect(box, _stroke(_alpha(p.gray, .8), 1.5));
  }
  final awaited = s.tracked ? s.done * 3 ~/ s.count : 0;
  if ((phase == BullPaymentPhase.initiated ||
          phase == BullPaymentPhase.sending) &&
      s.failed == null &&
      s.skipped == null &&
      s.currentState != BullPaymentStepState.held) {
    final live = [
      (sender, p.payjoin, a0),
      (receiver, p.gray, a1),
      (output, p.foreground, a2),
    ];
    for (var i = 0; i < live.length; i++) {
      final (trace, color, lit) = live[i];
      final length = _length(trace);
      final on = s.tracked ? i == awaited && lit < 1 : i < 2 && lit < 1;
      if (on && length * base > length * lit) {
        _signal(c, trace, length * lit, length * base, e * .6 + i * .3, color);
      }
    }
  }
  final layout = layoutPayjoin(
    count: s.count,
    incoming: incoming,
    labels: s.labels,
    bypassReceiver: bypassReceiver,
    gx: gx,
  );
  if (s.tracked) {
    for (var i = 0; i < s.count; i++) {
      final state = s.node(i, phase);
      _node(
        c,
        layout.nodes[i],
        state,
        p,
        ((i + .5) / s.count * 3) < 1 ? p.payjoin : p.foreground,
        pulse,
        size: 12,
      );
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
  }
  _badge(
    c,
    phase,
    e,
    success ? 1.1 : 1.6,
    p,
    s,
    key: 'pj|${s.count}|$incoming|${s.labels.join(',')}',
    ink: () => layout.ink,
  );
}
