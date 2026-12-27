part of '../payment_scenes.dart';

/// When the broadcast flash has faded enough for the charge to start moving.
const _swapFlowAt = .6;

/// Swap pump: a piston compresses the source coins against a closed valve.
/// Once claimable the valve opens; once the claim is broadcast the charge runs
/// up through the coil, turning from the source colour to the destination's,
/// then the destination comes back down and pushes the piston home.
///
/// [sentElapsed] is the time since the claim broadcast was observed. [motion]
/// eases the piston, valve and gauge between observed steps.
void _swap(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double gx,
  double spring,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
  BullSwapRoute route,
  double? sentElapsed,
  _SceneMotion motion,
) {
  final toLiquid = route == BullSwapRoute.bitcoinToLiquid;
  final source = toLiquid ? p.swapBitcoin : p.liquid;
  final target = toLiquid ? p.liquid : p.swapBitcoin;
  final success = phase == BullPaymentPhase.success;
  final x = swapPumpCenterX + gx * 8;
  const outletTop = 182.0, boxTop = 206.0, boxBottom = 266.0;
  const valveY = 294.0, valveR = 13.0, pipeTop = valveY + valveR;
  const pipeBottom = 410.0, pipeHalf = 13.0, rodBottom = 458.0;
  const compressed = 346.0;

  // 0 sending lockup, 1 lockup sent, 2 claimable, 3 claim broadcast, then done.
  final stage = success
      ? 5
      : !s.tracked || phase == BullPaymentPhase.initiated
      ? 0
      : s.refund != null
      ? 2 // Refunds start from the charge the shut valve held back.
      : s.failed ?? s.done;
  final returning = s.refund == BullPaymentRefund.available;
  final refunded = s.refund == BullPaymentRefund.done;
  // Nothing left the wallet: the pump never took a charge.
  final untouched = s.failed != null && s.refund == null;
  // Refunded: the charge drains back down to the wallet, then rests there.
  final home = refunded ? _ease(_progress(e, .1, 1.3)) : 0.0;
  final live =
      phase == BullPaymentPhase.sending &&
      s.failed == null &&
      s.currentState != BullPaymentStepState.held &&
      !_still;
  final pulse = .55 + .45 * math.sin(time * 5);

  final se = _still ? null : sentElapsed;
  final flash = se != null && live && stage == 3 ? se : null;
  final hide = _flashHide(flash);
  if (flash != null) {
    _flash(c, p, x, (boxTop + boxBottom) / 2, spring, flash, target);
  }

  // The line past the valve: transfer pipe, coil, outlet.
  final coil = [
    Offset(x, boxBottom),
    Offset(x, boxBottom - 8),
    Offset(x - 30, boxBottom - 8),
    Offset(x - 30, boxBottom - 20),
    Offset(x + 30, boxBottom - 20),
    Offset(x + 30, boxBottom - 32),
    Offset(x - 30, boxBottom - 32),
    Offset(x - 30, boxBottom - 44),
    Offset(x + 30, boxBottom - 44),
    Offset(x + 30, boxTop + 8),
    Offset(x, boxTop + 8),
    Offset(x, boxTop),
  ];
  final path = [Offset(x, valveY - valveR), ...coil, Offset(x, outletTop)];
  final length = _length(path);
  const coilStart = valveY - valveR - boxBottom;
  final coilLength = _length(coil), coilEnd = coilStart + coilLength;
  const returnLength = pipeBottom - pipeTop;
  final flowing = success || stage == 3;
  final t = se == null ? double.infinity : se - _swapFlowAt;
  final front = flowing ? (t * 170).clamp(0.0, length) : 0.0;
  final back = flowing
      ? ((t - length / 170) * 150).clamp(0.0, length + returnLength)
      : 0.0;
  final targetFrom = length - back;

  final head =
      motion.ease('head', switch (stage) {
        _ when refunded || untouched => pipeBottom - 8,
        _ when returning => _lerp(pipeBottom - 8, compressed, .5),
        5 => pipeBottom - 8,
        3 when front <= 0 => compressed,
        3 => back > length ? pipeBottom - 8 : pipeTop + 8,
        1 || 2 => compressed,
        _ when phase == BullPaymentPhase.initiated => pipeBottom - 8,
        _ => _lerp(pipeBottom - 8, compressed, .45),
      }, 1.6) +
      (live && stage <= 1 ? 1.2 * math.sin(time * (stage == 1 ? 5 : 2.4)) : 0) +
      (returning && !_still ? 3 * math.sin(time * 2.4) : 0);

  final lock = s.tracked && s.count > swapValveStep
      ? s.node(swapValveStep, phase)
      : null;
  final lockCurrent = lock == _NodeState.awaited && s.refund == null;
  final opened = stage >= 2 && !success && s.failed == null;
  final armed = success || (stage >= 1 && !opened && !refunded && !untouched);
  final turn = motion.ease('valve', opened ? 1 : 0, 3);

  // The pump: rod, gland and the pipe holding the charge.
  final charged =
      !untouched &&
      (!refunded || home < 1) &&
      (stage >= 1 || (stage == 0 && phase == BullPaymentPhase.sending));
  if (untouched) {
    // The push failed: the rod snaps under the pump.
    _snapped(
      c,
      [Offset(x, rodBottom), Offset(x, head + 4)],
      (rodBottom - pipeBottom) * .45,
      e,
      p,
    );
  } else {
    _line(
      c,
      [Offset(x, head + 4), Offset(x, rodBottom)],
      charged && s.refund == null
          ? _alpha(p.foreground, .9)
          : _alpha(p.gray, .5),
      s.refund == null ? 4 : 2,
    );
  }
  final gland = Rect.fromLTWH(x - 9, pipeBottom, 18, 7);
  c.drawRect(gland, _fill(p.background));
  c.drawRect(gland, _stroke(_alpha(p.foreground, .7), 1.4));
  _terminalBar(
    c,
    [Offset(x, rodBottom), Offset(x, rodBottom - 10)],
    false,
    returning || refunded
        ? source
        : untouched && (e >= _faultAt || _still)
        ? p.failure
        : charged
        ? _alpha(p.foreground, .95)
        : _alpha(p.gray, .75),
  );
  const chargeTop = pipeTop + 1;
  void charge(
    Color color,
    double alpha,
    double bottom,
    Iterable<double> rows, {
    double top = chargeTop,
  }) {
    c.drawRect(
      Rect.fromLTRB(x - pipeHalf + 2, top, x + pipeHalf - 2, bottom),
      _fill(_alpha(color, alpha)),
    );
    for (final y in rows) {
      _line(
        c,
        [Offset(x - pipeHalf + 3, y), Offset(x + pipeHalf - 3, y)],
        _alpha(color, .75),
        1,
      );
    }
  }

  if (back > length) {
    final bottom = math.max(
      chargeTop,
      math.min(head - 4, pipeTop + back - length),
    );
    final drift = live ? (time * 14) % 6 : 0.0;
    charge(target, .2, bottom, [
      for (var y = chargeTop + 3 + drift; y < bottom - 1; y += 6) y,
    ]);
  } else if (charged && back <= 0) {
    // Tighter lines as the piston compresses; they stream once it opens.
    const rows = 10;
    final span = math.max(0.0, head - 4 - chargeTop);
    final gap = span / rows;
    final shift = gap <= 0
        ? 0.0
        : opened && live
        ? (time * 26) % gap
        : (returning || refunded) && !_still
        ? -((time * 26) % gap)
        : 0.0;
    final squeeze = _progress(pipeBottom - head, 0, pipeBottom - compressed);
    final top = chargeTop + span * home;
    charge(source, .1 + .14 * squeeze, chargeTop + span, top: top, [
      for (var i = 0; i < rows; i++)
        if (head - 4 - (i + .5) * gap - shift case final y
            when y >= top + 1 && y <= head - 5)
          y,
    ]);
  }
  for (final side in [-1.0, 1.0]) {
    _line(
      c,
      [
        Offset(x + side * pipeHalf, pipeTop),
        Offset(x + side * pipeHalf, pipeBottom),
      ],
      _alpha(p.foreground, .95),
      2,
    );
    for (var y = pipeTop + 8; y < pipeBottom; y += 12) {
      c.drawRect(
        Rect.fromCenter(
          center: Offset(x + side * (pipeHalf + 3), y + 1),
          width: 2,
          height: 2,
        ),
        _fill(_alpha(p.foreground, .5)),
      );
    }
  }
  c.drawRect(
    Rect.fromLTWH(x - pipeHalf + 2, head - 4, 2 * pipeHalf - 4, 7),
    _fill(p.foreground),
  );
  c.drawRect(
    Rect.fromLTWH(x - pipeHalf + 5, head - 1, 2 * pipeHalf - 10, 1.2),
    _fill(p.background),
  );

  // Pressure gauge: climbs with compression, falls back once it flows.
  final pressure =
      motion.ease('gauge', switch (stage) {
        _ when refunded || untouched => 0,
        5 => .45,
        3 => .7,
        2 => .3,
        _ =>
          _progress(pipeBottom - 8 - head, 0, pipeBottom - 8 - compressed) *
              .95,
      }, 3) +
      (live && stage == 1 ? .02 * math.sin(time * 13) : 0);
  final dial = Offset(x + pipeHalf + 26, 362);
  const dialR = 12.0;
  _line(
    c,
    [Offset(x + pipeHalf, dial.dy), Offset(dial.dx - dialR, dial.dy)],
    _alpha(p.foreground, .6),
    1.4,
  );
  c.drawCircle(dial, dialR, _fill(p.background));
  c.drawCircle(dial, dialR, _stroke(_alpha(p.foreground, .9), 1.5));
  Offset onDial(double at, double radius) {
    final a = math.pi * (.75 + at * 1.5);
    return dial + Offset(math.cos(a), math.sin(a)) * radius;
  }

  for (var i = 0; i <= 10; i++) {
    _line(
      c,
      [
        onDial(i / 10, dialR - 1.5),
        onDial(i / 10, dialR - (i % 5 == 0 ? 5 : 3)),
      ],
      _alpha(p.foreground, .6),
      1,
    );
  }
  _line(
    c,
    [dial, onDial(pressure, dialR - 3)],
    charged ? (back > length ? target : source) : _alpha(p.gray, .8),
    1.6,
  );
  c.drawRect(
    Rect.fromCenter(center: dial, width: 3, height: 3),
    _fill(p.foreground),
  );

  // Past the valve: the empty line first, then the flow through it.
  for (final side in [-5.0, 5.0]) {
    for (final (top, bottom) in [
      (boxBottom, valveY - valveR),
      (outletTop, boxTop),
    ]) {
      _line(
        c,
        [Offset(x + side, top), Offset(x + side, bottom)],
        _alpha(p.foreground, .5),
        1.4,
      );
    }
  }
  _traceTo(c, coil, coilLength, _alpha(p.foreground, .22), 6);
  Color flowColor(double d) => d >= targetFrom
      ? target
      : _mix(source, target, _progress(d, coilStart, coilEnd));
  void flow(List<Offset> stretch, Color color) {
    _line(c, stretch, _alpha(color, .35), 7);
    _line(c, stretch, _alpha(color, .95), 2);
  }

  // Short pieces only where the colour changes; the rest is one line, as this
  // scene plays for as long as the network takes to confirm.
  final blendEnd = targetFrom.clamp(0.0, front);
  for (var d = 0.0; d < blendEnd; d += 3) {
    flow([
      _point(path, d),
      _point(path, math.min(blendEnd, d + 3.4)),
    ], flowColor(d));
  }
  if (front > blendEnd) flow(_stretch(path, blendEnd, front), target);
  if (live && front > 0) {
    void packet(double d) {
      final at = _point(path, d);
      c.drawRect(
        Rect.fromCenter(center: at, width: 3, height: 3),
        _fill(p.background),
      );
      c.drawRect(
        Rect.fromCenter(center: at, width: 2, height: 2),
        _fill(flowColor(d)),
      );
    }

    final drift = (time * 40) % 16;
    for (var d = drift; d < math.min(front, targetFrom) - 2; d += 16) {
      packet(d);
    }
    if (back > 0) {
      for (
        var d = math.max(0.0, targetFrom) + 16 - drift;
        d < front - 2;
        d += 16
      ) {
        packet(d);
      }
    }
  }

  // The housing around the coil; its corners breathe while it works.
  c.drawRect(
    Rect.fromLTRB(x - 42, boxTop, x + 42, boxBottom),
    _stroke(_alpha(p.foreground, .95), 2),
  );
  final leg = 7 + (live && stage >= 3 ? 1.5 + 1.5 * math.sin(time * 6) : 0.0);
  for (final sx in [-1.0, 1.0]) {
    for (final (y, sy) in [(boxTop - 4, 1.0), (boxBottom + 4, -1.0)]) {
      final corner = Offset(x + sx * 46, y);
      _line(
        c,
        [corner + Offset(0, sy * leg), corner, corner - Offset(sx * leg, 0)],
        front >= coilEnd ? _alpha(target, .9) : _alpha(p.foreground, .6),
        1.5,
      );
    }
  }
  for (var dx = -34.0; dx <= 34; dx += 12) {
    for (final y in [boxTop + 3, boxBottom - 3]) {
      c.drawRect(
        Rect.fromCenter(center: Offset(x + dx, y), width: 2, height: 2),
        _fill(_alpha(p.foreground, .5)),
      );
    }
  }
  _line(
    c,
    [Offset(x - 12, outletTop), Offset(x + 12, outletTop)],
    front >= length - 6 ? _alpha(target, .95) : _alpha(p.gray, .75),
    3,
  );

  // The valve is the lock: a bar across the line until the swap is claimable.
  final valve = Offset(x, valveY);
  final jammed = s.refund != null && (refunded || e >= _faultAt || _still);
  final valveColor = jammed
      ? p.failure
      : lockCurrent
      ? _alpha(p.foreground, pulse)
      : opened
      ? _alpha(p.foreground, .95)
      : armed
      ? p.foreground
      : _alpha(p.gray, .75);
  // A refund starts at the valve that never opened.
  if (s.refund != null) _fault(c, valve, e, p, settled: refunded, reach: 20);
  c.drawCircle(valve, valveR, _fill(p.background));
  c.drawCircle(valve, valveR, _stroke(valveColor, armed || jammed ? 2.6 : 1.8));
  if (turn > .5 && front > 0) {
    _line(
      c,
      [Offset(x, valveY - valveR + 2), Offset(x, valveY + valveR - 2)],
      _alpha(back >= length ? target : source, .9),
      2,
    );
  }
  final angle = turn * math.pi / 2;
  c.save();
  c.translate(valve.dx, valve.dy);
  c.rotate(angle);
  c.drawRect(
    Rect.fromCenter(center: Offset.zero, width: 2 * (valveR - 3), height: 6),
    turn > .5 ? _stroke(valveColor, 1.4) : _fill(valveColor),
  );
  c.restore();
  final stem = Offset(x - valveR - 4, valveY);
  _line(c, [Offset(x - valveR, valveY), stem], valveColor, 1.6);
  _line(
    c,
    [stem, stem - Offset(math.cos(angle), math.sin(angle)) * 14],
    valveColor,
    2.4,
  );

  final base = Offset(x, rodBottom);
  if (untouched) {
    _fault(c, Offset(x, _lerp(rodBottom, pipeBottom, .45)), e, p);
  }
  if ((returning || refunded && home < 1) && !_still) {
    // The coins drop down the rod to the wallet they came from.
    for (var k = 0; k < 2; k++) {
      final y = _lerp(pipeBottom + 12, rodBottom, (time * .9 + k / 2) % 1);
      c.drawRect(
        Rect.fromCenter(center: Offset(x, y), width: 9, height: 9),
        _fill(source),
      );
    }
  } else if (refunded) {
    _coinHome(c, base, _progress(e, 1.3, 2), p, source);
  }

  final layout = layoutSwap(
    count: s.count,
    labels: s.labels,
    incoming: incoming,
  );
  if (s.tracked) {
    _faded(c, hide, () => _drawColumn(c, layout, s, phase, p, p.boltz, pulse));
  }
}
