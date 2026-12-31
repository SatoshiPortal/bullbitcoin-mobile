part of '../payment_scenes.dart';

const _sealRadius = 40.0;

/// From the centre of the seal to the centre of each end.
const _endReach = 115.0;

/// Seconds after success when the value lands and the scene flashes.
const exchangeFlashAt = .95;

/// Seconds after the money goes in when it strikes the seal, and how long the
/// strike rings out.
const _strikeAt = .35;
const _strikeRing = .9;

/// Seconds between two cycles of a paid-out order.
const _cyclePeriod = 4.4;

/// What stands at each end, source first. A wallet whose network the order does
/// not say is drawn as a Bitcoin one.
(_End, _End) _exchangeEnds(BullExchangeScene x) {
  final wallet = switch (x.wallet) {
    BullExchangeWallet.liquid => _End.liquid,
    BullExchangeWallet.lightning => _End.lightning,
    BullExchangeWallet.ark => _End.ark,
    BullExchangeWallet.bitcoin || null => _End.bitcoin,
  };
  final fiat = x.fiatBalance ? _End.balance : _End.bank;
  return switch (x.kind) {
    BullExchangeKind.buy => (fiat, wallet),
    BullExchangeKind.sell => (wallet, fiat),
    BullExchangeKind.pay => (x.wallet == null ? fiat : wallet, _End.person),
    BullExchangeKind.orderSwap => (_End.device, wallet),
  };
}

/// Exchange order scene (Buy, Sell, Pay, order swap): where the money comes
/// from, the Bull seal and where it goes, joined by two legs that light as the
/// order's statuses are proven.
///
/// It reads in two parts. The money going in runs into the seal, strikes it and
/// closes its ring: the user's own part is done. The payout is then a dashed
/// line on its way to the other end, and ends on the scene's big flash.
void _exchange(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double gx,
  double spring,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
  BullExchangeScene? x,
  List<String> captions,
  Image? mark,
  double? sentElapsed,
  _SceneMotion motion,
) {
  if (x == null) return;
  final success = phase == BullPaymentPhase.success;
  final center = Offset(exchangeCenterX + gx * 6, exchangeSealCenterY);
  // Received value comes down to the user; paid value goes up.
  final down = Offset(0, incoming ? 1 : -1);
  final source = center - down * _endReach, end = center + down * _endReach;

  // Seconds into the closing run, null when there is none to play.
  final closing = success && !_still ? e : null;
  final run = closing == null ? 1.0 : _progress(closing, .15, exchangeFlashAt);
  final flash = closing == null || closing < exchangeFlashAt
      ? null
      : closing - exchangeFlashAt;
  final landed = !success
      ? 0.0
      : closing == null
      ? 1.0
      : _ease(_progress(closing, exchangeFlashAt - .12, exchangeFlashAt + .2));
  // Once paid out the drawing rests, and the full cycle lights it up again.
  final cycle = _exchangeCycle(flash);
  final rest = flash == null ? 0.0 : _progress(flash, .7, _flashDuration);

  // Seconds since the money went in: it runs into the seal, then strikes it.
  final paid = success || _still ? null : sentElapsed;
  final surge = paid == null || paid >= _strikeAt ? null : paid / _strikeAt;
  final strike = paid == null || paid < _strikeAt ? null : paid - _strikeAt;

  final failed = s.failed;
  final refunded = s.refund == BullPaymentRefund.done;
  final reached = failed == null ? s.done : failed - 1;
  // The share of a leg's statuses that are behind us.
  double share(BullExchangeLeg leg) {
    if (success) return 1;
    if (refunded || phase == BullPaymentPhase.initiated) return 0;
    var count = 0, done = 0;
    for (final (i, of) in x.legs.indexed) {
      if (of != leg) continue;
      count++;
      if (i < reached) done++;
    }
    return count == 0 ? 1 : done / count;
  }

  bool broke(BullExchangeLeg leg) =>
      failed != null && x.legs.elementAtOrNull(failed) == leg;

  final payin = surge == null
      ? motion.ease('payin', share(BullExchangeLeg.payin), 5)
      : _lerp((x.paidInStep - 1) / x.paidInStep, 1, surge * surge);
  final payout = motion.ease('payout', share(BullExchangeLeg.payout), 5);
  final paidIn = surge == null && share(BullExchangeLeg.payin) >= 1;
  final processed = share(BullExchangeLeg.seal) >= 1;
  final moving =
      phase != BullPaymentPhase.failed &&
      !success &&
      surge == null &&
      !s.halted &&
      !s.waiting;

  if (flash != null) {
    _flash(c, p, center.dx, center.dy, spring, flash, p.exchange);
  }
  if (strike != null) _strikeBurst(c, p, center, strike);

  final from = down * (_glyphHalf + 4), around = down * (_sealRadius + 10);
  _exchangeLeg(
    c,
    [source + from, center - around],
    e,
    p,
    lit: payin,
    // A refunded swap broke on its way out, and its payin runs back.
    broken: s.refund == null && broke(BullExchangeLeg.payin),
    expired: x.expired,
    refund: s.refund,
    returns: true,
    moving: moving && payin < 1,
    train: surge != null
        ? payin
        : closing != null
        ? _progress(run, 0, .45)
        : null,
    rest: rest,
    cycled: cycle.payin,
    glow: cycle.glow,
  );
  _exchangeLeg(
    c,
    [center + around, end - from],
    e,
    p,
    lit: payout,
    broken: s.refund != null || broke(BullExchangeLeg.payout),
    refund: s.refund,
    due: paidIn && !success && failed == null ? time : null,
    moving: moving && paidIn && processed && payout < 1,
    train: closing == null ? null : _progress(run, .55, 1),
    rest: rest,
    cycled: cycle.payout,
    glow: cycle.glow,
  );

  final hide = _flashHide(flash);
  final wallet = switch (x.wallet) {
    BullExchangeWallet.bitcoin => p.bitcoin,
    BullExchangeWallet.liquid => p.liquid,
    BullExchangeWallet.lightning => p.lightning,
    BullExchangeWallet.ark => p.ark,
    null => p.foreground,
  };
  final (sourceGlyph, endGlyph) = _exchangeEnds(x);
  _glyph(
    c,
    source,
    sourceGlyph,
    p,
    accent: wallet,
    reached: phase != BullPaymentPhase.initiated,
    landed: 0,
    time: time,
  );
  _glyph(
    c,
    end,
    endGlyph,
    p,
    accent: wallet,
    reached: share(BullExchangeLeg.payout) >= 1,
    landed: landed * (1 - .6 * rest * (1 - cycle.landed * cycle.glow)),
    time: time,
  );
  _exchangeSeal(
    c,
    center,
    p,
    mark,
    ring: strike == null ? payin : 1,
    paidIn: paidIn,
    failed: s.refund == null && broke(BullExchangeLeg.seal),
    stopped: failed != null,
    down: down.dy,
    turn: closing == null
        ? 0
        : _ease(_progress(closing, 0, exchangeFlashAt)) * math.pi / 2,
    strike: strike,
    rest: rest,
    cycled: cycle.seal,
    glow: cycle.glow,
  );
  _faded(c, hide, () {
    for (final (i, at) in [source, end].indexed) {
      _text(
        c,
        captions.elementAtOrNull(i) ?? '',
        at + const Offset(-34, 3),
        _alpha(p.gray, .95),
        right: true,
        width: 110,
        size: 9,
      );
    }
    if (!s.tracked) return;
    _drawColumn(
      c,
      layoutExchange(
        count: s.count,
        labels: s.labels,
        paidIn: x.paidInStep,
        incoming: incoming,
      ),
      s,
      phase,
      p,
      .55 + .45 * math.sin(time * 5),
      ownEnd: x.paidInStep - 1,
      resumes: x.expired,
    );
  });
}

/// One leg of an order, along [points]: grey, then red as far as it is [lit].
///
/// [due] is the running time of a payout still to come, drawn as a dashed line
/// moving slowly to its end. [train] is how far the money has run along the
/// leg, while it runs. [cycled] and [glow] light it again in the closing cycle.
/// A leg that is [broken] because the order [expired] is stopped by a clock.
void _exchangeLeg(
  Canvas c,
  List<Offset> points,
  double e,
  PaymentAnimationPalette p, {
  required double lit,
  required bool broken,
  required bool moving,
  required double rest,
  required double cycled,
  required double glow,
  bool expired = false,
  BullPaymentRefund? refund,
  bool returns = false,
  double? due,
  double? train,
}) {
  final length = _length(points);
  if (broken && expired) {
    _timedOut(c, points, e, p);
    return;
  }
  if (broken) {
    final settled = refund == BullPaymentRefund.done;
    _snapped(c, points, length * .5, e, p, refund: refund);
    _fault(c, _point(points, length * .5), e, p, settled: settled);
    return;
  }
  if (due == null) {
    _traceTo(c, points, length, _alpha(p.foreground, .28), 2);
  } else {
    final from = _still ? 0.0 : due * 7 % 8 - 8;
    _dashed(c, points, from, length, _alpha(p.exchange, .75), 2, 4, 4);
  }
  if (lit > 0) {
    _traceTo(c, points, length * lit, _alpha(p.exchange, 1 - .6 * rest), 2.5);
  }
  final back = returns && refund != null;
  if (back) {
    if (refund == BullPaymentRefund.available) {
      _returning(c, points, length, e, p.exchange);
    } else if (e < 1.2) {
      final home = _ease(_progress(e, .1, 1.2));
      _signal(c, points.reversed.toList(), 0, length, home, p.exchange);
    }
  }
  if (moving) _signal(c, points, length * lit, length, e * .7, p.exchange);
  if (cycled > 0 && glow > 0) {
    _traceTo(c, points, length * cycled, _alpha(p.exchange, glow), 2.5 + glow);
  }
  if (train != null && train > 0 && train < 1) {
    for (var i = 0; i < 7; i++) {
      final d = length * train - i * 5;
      if (d < 0) break;
      c.drawRect(
        Rect.fromCenter(
          center: _point(points, d),
          width: 9.0 - i,
          height: 9.0 - i,
        ),
        _fill(_alpha(p.exchange, 1 - i / 7)),
      );
    }
  }
  _chevron(
    c,
    back ? points.reversed.toList() : points,
    length - 4,
    lit >= .99 ? p.exchange : _alpha(p.gray, .8),
  );
}

/// Seconds into an expired order when its clock reaches the hour.
const _timeUpAt = 1.0;

/// A leg whose time ran out: the money waits behind a clock, whose hands race to
/// the hour. Then the clock turns red, rings once and stays there.
void _timedOut(
  Canvas c,
  List<Offset> points,
  double e,
  PaymentAnimationPalette p,
) {
  const radius = 13.0;
  final length = _length(points), middle = length / 2;
  final at = _point(points, middle);
  final since = _still ? double.infinity : e - _timeUpAt;
  final up = since >= 0;
  final color = up ? p.failure : p.foreground;
  _traceTo(c, points, middle - radius, _alpha(color, .95), 2.5);
  _line(
    c,
    [_point(points, middle + radius), points.last],
    _alpha(p.foreground, .2),
    2,
  );
  final left = up ? 0.0 : 1 - _ease(_progress(e, 0, _timeUpAt));
  final ringing = up && since < .5;
  if (ringing) _burst(c, at, 10, since, p.failure);
  c.save();
  c.translate(at.dx, at.dy);
  if (ringing) c.rotate(.22 * math.sin(since * 50) * (1 - since / .5));
  c.drawCircle(Offset.zero, radius, _fill(p.background));
  c.drawCircle(Offset.zero, radius, _stroke(color, 1.8));
  for (var i = 0; i < 4; i++) {
    final direction = Offset.fromDirection(i * math.pi / 2);
    c.drawLine(
      direction * (radius - 3.5),
      direction * (radius - 1.5),
      _stroke(_alpha(color, .7), 1),
    );
  }
  void hand(double turns, double reach, double width) => c.drawLine(
    Offset.zero,
    Offset.fromDirection(-math.pi / 2 - turns * math.pi * 2, reach),
    _stroke(color, width),
  );
  // It stops at nine: at twelve the hands would hide each other.
  hand(.25 + left * .25, 5.5, 2);
  hand(left * 3, 8.5, 1.5);
  c.restore();
}

/// The Bull seal: a ring of ticks around the logo that closes with the user's
/// own part, up to [ring], and stays closed while the payout runs.
void _exchangeSeal(
  Canvas c,
  Offset center,
  PaymentAnimationPalette p,
  Image? mark, {
  required double ring,
  required bool paidIn,
  required bool failed,
  required bool stopped,
  required double down,
  required double turn,
  required double? strike,
  required double rest,
  required double cycled,
  required double glow,
}) {
  const radius = _sealRadius, ticks = 36;
  c.drawCircle(
    center,
    radius,
    _stroke(
      failed
          ? p.failure
          : paidIn
          ? _alpha(p.foreground, .9)
          : _alpha(p.gray, .6),
      1.5,
    ),
  );
  final off = _stroke(_alpha(p.foreground, .25), 1);
  final closed = stopped
      ? _alpha(p.foreground, .5)
      : paidIn
      ? _alpha(p.exchange, 1 - .6 * rest)
      : p.foreground;
  final width =
      2.4 + (strike == null ? 0 : 1 - _progress(strike, .5, _strikeRing));
  for (var i = 0; i < ticks; i++) {
    final a = turn - math.pi / 2 + i / ticks * math.pi * 2;
    final direction = Offset(math.cos(a), math.sin(a));
    final start = center + direction * (radius + 3);
    if (i >= ring * ticks - .2) {
      c.drawLine(
        start,
        center + direction * (radius + (i % 3 == 0 ? 8 : 4)),
        off,
      );
      continue;
    }
    // The cycle closes the ring from both sides, from one leg to the other.
    final along = math.acos((-down * direction.dy).clamp(-1.0, 1.0)) / math.pi;
    final near = cycled <= 0
        ? 0.0
        : glow * _progress(cycled * 1.15 - along, 0, .15);
    c.drawLine(
      start,
      center + direction * (radius + 9 + 3 * near),
      _stroke(_mix(closed, p.exchange, near), width),
    );
  }
  if (mark == null) return;
  // Struck, the bull lights up in negative and lands with a kick.
  final lit = strike == null ? 0.0 : 1 - _progress(strike, .1, .5);
  if (lit > 0) {
    c.drawCircle(center, radius - 1, _fill(_alpha(p.foreground, lit)));
  }
  final kick = strike == null
      ? 0.0
      : .18 * math.exp(-5 * strike) * math.cos(strike * 13);
  final size = 50 * (1 + kick);
  c.drawImageRect(
    mark,
    Rect.fromLTWH(0, 0, mark.width.toDouble(), mark.height.toDouble()),
    Rect.fromCenter(
      center: center + const Offset(0, 2),
      width: size,
      height: size * mark.height / mark.width,
    ),
    Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = lit > 0
          ? ColorFilter.mode(
              _mix(p.foreground, p.background, _progress(lit, .3, .6)),
              BlendMode.srcIn,
            )
          : null
      ..color = _alpha(p.foreground, paidIn ? 1 : .3),
  );
}

/// The money striking the seal, [e] seconds in: a short glow, one wave and a few
/// sparks close to it. The payout keeps the big flash.
void _strikeBurst(
  Canvas c,
  PaymentAnimationPalette p,
  Offset center,
  double e,
) {
  if (e >= _strikeRing) return;
  final t = _progress(e, 0, _strikeRing), spread = _out(t);
  final light = 1 - _progress(e, 0, .6);
  if (light > 0) {
    const reach = 105.0;
    c.drawCircle(
      center,
      reach,
      Paint()
        ..shader = Gradient.radial(center, reach, [
          _alpha(p.exchange, .5 * light),
          _alpha(p.exchange, 0),
        ]),
    );
  }
  const edge = _sealRadius + 12;
  c.drawCircle(
    center,
    edge + spread * 42,
    _stroke(_alpha(p.exchange, .8 * (1 - t)), 1.8),
  );
  for (var i = 0; i < 18; i++) {
    final a = i / 18 * math.pi * 2;
    final direction = Offset(math.cos(a), math.sin(a));
    final head = edge + spread * (i.isEven ? 34 : 20);
    c.drawLine(
      center + direction * (head - 9 * (1 - t)),
      center + direction * head,
      _stroke(_alpha(i.isEven ? p.foreground : p.exchange, .9 * (1 - t)), 1.4),
    );
  }
}

/// The closing cycle of a paid-out order, [flash] seconds after it flashed: the
/// first leg, the seal, the second leg and the end light up in turn and stay
/// lit until the whole order glows, then it all rests.
({double payin, double seal, double payout, double landed, double glow})
_exchangeCycle(double? flash) {
  if (flash == null || flash < _flashDuration) {
    return (payin: 0, seal: 0, payout: 0, landed: 0, glow: 0);
  }
  final t = (flash - _flashDuration) % _cyclePeriod;
  return (
    payin: _ease(_progress(t, 0, .6)),
    seal: _ease(_progress(t, .5, 1.5)),
    payout: _ease(_progress(t, 1.4, 2)),
    landed: _ease(_progress(t, 1.9, 2.4)),
    glow: 1 - _ease(_progress(t, 3, 4)),
  );
}

/// Translated captions of the two ends, source first.
List<String> _exchangeCaptions(BullUiLocalizations l10n, BullExchangeScene x) {
  final swap = x.kind == BullExchangeKind.orderSwap;
  final wallet = switch (x.wallet) {
    BullExchangeWallet.bitcoin =>
      swap ? l10n.paymentNodeBitcoin : l10n.paymentNodeBitcoinWallet,
    BullExchangeWallet.liquid =>
      swap ? l10n.paymentNodeLiquid : l10n.paymentNodeLiquidWallet,
    BullExchangeWallet.lightning =>
      swap ? l10n.paymentNodeLightning : l10n.paymentNodeLightningWallet,
    BullExchangeWallet.ark =>
      swap ? l10n.paymentNodeArk : l10n.paymentNodeArkWallet,
    null => '',
  };
  final fiat = x.fiatBalance
      ? l10n.paymentNodeFiatBalance
      : l10n.paymentNodeBank;
  return switch (x.kind) {
    BullExchangeKind.buy => [fiat, wallet],
    BullExchangeKind.sell => [wallet, fiat],
    BullExchangeKind.pay => [
      wallet.isEmpty ? fiat : wallet,
      l10n.paymentNodeRecipient,
    ],
    BullExchangeKind.orderSwap => [l10n.paymentNodeYourWallet, wallet],
  };
}
