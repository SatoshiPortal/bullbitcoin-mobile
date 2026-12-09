part of '../payment_scenes.dart';

/// Exchange order scene (Buy, Sell, Pay, order swap): a fiat, recipient or
/// wallet tile, the Bull seal, and a wallet tile, joined by two legs that light
/// as the order's own statuses are proven. Reference: `sceneExchange` of the
/// approved storyboard.
const _exchangeSealY = 321.0;
const _exchangeSealRadius = 40.0;

/// Stroke-only pictograms on a 64 × 64 grid, from the Madexerie library.
const _exchangePictos = <String, String>{
  'bank':
      'M9 25 32 11l23 14ZM14 29v17M24 29v17M40 29v17M50 29v17M10 50h44M8 54h48',
  'btc': 'M24 15h13a8 8 0 0 1 0 16H24zm0 16h15a9 9 0 0 1 0 18H24zM24 15v34M29 9v6M37 9v6M29 49v6M37 49v6M19 15h6M19 49h6',
  'bolt': 'M36 6 16 36h14l-4 22 22-32H34l4-20Z',
  'phone': 'M20 6h24v52H20ZM20 14h24M20 48h24M30 53h4',
  'transfer': 'M12 23h38M42 15l8 8-8 8M52 41H14M22 33l-8 8 8 8',
};

final _exchangePaths = <String, Path>{};

Path _exchangePicto(String key) =>
    _exchangePaths.putIfAbsent(key, () => _svgPath(_exchangePictos[key] ?? ''));

final _svgToken = RegExp(r'[MmLlHhVvAaZz]|-?(?:\d+\.?\d*|\.\d+)');

/// The few SVG path commands the pictograms use: M, L, H, V, A and Z, in both
/// cases, with implicit repeats.
Path _svgPath(String d) {
  final tokens = _svgToken.allMatches(d).map((m) => m.group(0) ?? '').toList();
  final path = Path();
  var i = 0;
  var x = 0.0, y = 0.0, startX = 0.0, startY = 0.0;
  var command = '';
  double next() => double.parse(tokens[i++]);
  bool isCommand(String t) => RegExp('[A-Za-z]').hasMatch(t);
  while (i < tokens.length) {
    if (isCommand(tokens[i])) command = tokens[i++];
    final relative = command == command.toLowerCase();
    switch (command.toLowerCase()) {
      case 'm':
        final nx = next() + (relative ? x : 0),
            ny = next() + (relative ? y : 0);
        path.moveTo(nx, ny);
        x = startX = nx;
        y = startY = ny;
        command = relative ? 'l' : 'L';
      case 'l':
        x = next() + (relative ? x : 0);
        y = next() + (relative ? y : 0);
        path.lineTo(x, y);
      case 'h':
        x = next() + (relative ? x : 0);
        path.lineTo(x, y);
      case 'v':
        y = next() + (relative ? y : 0);
        path.lineTo(x, y);
      case 'a':
        final rx = next(), ry = next(), rotation = next();
        final large = next() != 0, sweep = next() != 0;
        x = next() + (relative ? x : 0);
        y = next() + (relative ? y : 0);
        path.arcToPoint(
          Offset(x, y),
          radius: Radius.elliptical(rx, ry),
          rotation: rotation,
          largeArc: large,
          clockwise: sweep,
        );
      case 'z':
        path.close();
        x = startX;
        y = startY;
      default:
        return path;
    }
  }
  return path;
}

/// What each end of the order is: its pictogram and the order of the ends,
/// source first.
List<String> _exchangeEnds(BullExchangeScene x) {
  final wallet = switch (x.wallet) {
    BullExchangeWallet.lightning => 'bolt',
    null => '',
    _ => 'btc',
  };
  const fiat = 'bank';
  return switch (x.kind) {
    BullExchangeKind.buy => [fiat, wallet],
    BullExchangeKind.sell => [wallet, fiat],
    BullExchangeKind.pay => [wallet.isEmpty ? fiat : wallet, 'transfer'],
    BullExchangeKind.orderSwap => ['phone', wallet],
  };
}

void _exchange(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double gx,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
  BullExchangeScene? x,
  List<String> captions,
  Image? mark,
) {
  if (x == null) return;
  final success = phase == BullPaymentPhase.success;
  final pulse = .55 + .45 * math.sin(time * 5);
  final color = switch (x.wallet) {
    BullExchangeWallet.bitcoin => p.bitcoin,
    BullExchangeWallet.liquid => p.liquid,
    BullExchangeWallet.lightning => p.lightning,
    BullExchangeWallet.ark => p.ark,
    null => p.foreground,
  };
  final n = s.count;
  final legs = s.tracked ? x.legs : const <BullExchangeLeg>[];
  final cx = exchangeCenterX + gx * 6;
  // Value travels toward the user when receiving (top to bottom) and away
  // when sending (bottom to top).
  final srcY = incoming ? 206.0 : 436.0, dstY = incoming ? 436.0 : 206.0;
  final sgn = incoming ? 1.0 : -1.0;
  const seal = _exchangeSealY, radius = _exchangeSealRadius;
  final legPayin = [
    Offset(cx, srcY + sgn * 22),
    Offset(cx, seal - sgn * (radius + 10)),
  ];
  final legPayout = [
    Offset(cx, seal + sgn * (radius + 10)),
    Offset(cx, dstY - sgn * 22),
  ];
  List<int> indexOf(BullExchangeLeg leg) => [
    for (var i = 0; i < legs.length; i++)
      if (legs[i] == leg) i,
  ];
  // A leg is lit by what has moved: statuses behind us, plus a broadcast one
  // (the transaction is out); an order with no payin status starts funded.
  final held = s.currentState == BullPaymentStepState.held;
  final failed = s.failed;
  final at = failed != null ? failed - 1 : s.done;
  bool moved(int i) =>
      i < at || (i == at && x.broadcastSteps.contains(i) && !held);
  double fraction(BullExchangeLeg leg) {
    if (success) return 1;
    final ix = indexOf(leg);
    if (ix.isEmpty) return leg == BullExchangeLeg.payin ? 1 : 0;
    return phase == BullPaymentPhase.initiated
        ? 0
        : ix.where(moved).length / ix.length;
  }

  List<_NodeState> statesOf(BullExchangeLeg leg) => [
    for (final i in indexOf(leg)) s.node(i, phase),
  ];
  Color legStyle(BullExchangeLeg leg) {
    final states = statesOf(leg);
    return states.contains(_NodeState.failed)
        ? p.failure
        : states.contains(_NodeState.broadcast)
        ? p.broadcast
        : _alpha(p.foreground, .95);
  }

  final payinFull = fraction(BullExchangeLeg.payin) >= 1;
  final sealIx = indexOf(BullExchangeLeg.seal);
  final sealDone =
      success || (sealIx.isNotEmpty ? sealIx.every(moved) : payinFull);
  final sealBusy =
      s.tracked &&
      phase == BullPaymentPhase.sending &&
      s.done < legs.length &&
      legs[s.done] == BullExchangeLeg.seal &&
      s.node(s.done, phase) == _NodeState.awaited;
  final payoutFull = fraction(BullExchangeLeg.payout) >= 1;
  // The two legs: grey base, lit in white as their steps are proven, orange
  // while their transaction waits for a block.
  for (final (leg, points) in [
    (BullExchangeLeg.payin, legPayin),
    (BullExchangeLeg.payout, legPayout),
  ]) {
    final length = _length(points), lit = fraction(leg);
    final failedHere = statesOf(leg).contains(_NodeState.failed) && e > .5;
    _traceTo(c, points, length, _alpha(p.foreground, .28), 2);
    if (failedHere) {
      _dashed(
        c,
        points,
        length * lit,
        length,
        _alpha(p.gray, math.sin(e * 40) > 0 ? .25 : .08),
        2,
      );
    }
    if (lit > 0) _traceTo(c, points, length * lit, legStyle(leg), 2.5);
    final live =
        (phase == BullPaymentPhase.sending ||
            phase == BullPaymentPhase.initiated) &&
        s.failed == null &&
        !held &&
        lit < 1 &&
        (leg == BullExchangeLeg.payin || sealDone);
    if (live) _signal(c, points, length * lit, length, e * .7, color);
    _chevron(
      c,
      points,
      length - 4,
      lit >= 1 ? legStyle(leg) : _alpha(p.gray, .8),
    );
  }
  if (s.refund != null) {
    // Return trace beside the payin leg: dashed red while pending, white once
    // refunded.
    final back = [
      Offset(cx + 10, legPayin[1].dy),
      Offset(cx + 10, legPayin[0].dy),
    ];
    final length = _length(back), done = s.refund == BullPaymentRefund.done;
    if (done) {
      _traceTo(c, back, length, _alpha(p.foreground, .95), 2.5);
    } else {
      _dashed(c, back, (time * 24) % 8, length, p.failure, 2.5, 4, 4);
    }
    _chevron(c, back, length - 3, done ? _alpha(p.foreground, .95) : p.failure);
  }
  // The two ends: a tile with its pictogram and what it is.
  final pictos = _exchangeEnds(x);
  for (var k = 0; k < 2; k++) {
    final y = k == 0 ? srcY : dstY;
    final reached = k == 0 ? phase != BullPaymentPhase.initiated : payoutFull;
    c.drawRect(Rect.fromLTWH(cx - 20, y - 20, 40, 40), _fill(p.background));
    final tile = Path()
      ..moveTo(cx - 20, y - 14)
      ..lineTo(cx - 14, y - 20)
      ..lineTo(cx + 20, y - 20)
      ..lineTo(cx + 20, y + 14)
      ..lineTo(cx + 14, y + 20)
      ..lineTo(cx - 20, y + 20)
      ..close();
    c.drawPath(
      tile,
      _stroke(reached ? _alpha(p.foreground, .9) : _alpha(p.gray, .7), 1.5),
    );
    c.save();
    c.translate(cx - 13, y - 13);
    c.scale(26 / 64);
    c.drawPath(
      _exchangePicto(pictos[k]),
      _stroke(reached ? p.foreground : _alpha(p.gray, .9), 3.4),
    );
    c.restore();
    _text(
      c,
      k < captions.length ? captions[k] : '',
      Offset(cx - 28, y + 3),
      _alpha(p.gray, .95),
      right: true,
      width: 110,
      size: 9,
    );
  }
  // The Bull seal: graduated ring around the logo; it turns while Bull
  // processes the order.
  final sealFailed = sealIx.any((i) => s.node(i, phase) == _NodeState.failed);
  final center = Offset(cx, seal);
  c.drawCircle(
    center,
    radius,
    _stroke(
      sealFailed
          ? p.failure
          : sealDone || payinFull
          ? _alpha(p.foreground, .9)
          : _alpha(p.gray, .6),
      1.5,
    ),
  );
  final spin = sealBusy && !_still ? time * .8 : 0.0;
  final tick = _stroke(
    sealBusy
        ? _alpha(p.foreground, pulse)
        : sealDone || payinFull
        ? _alpha(p.foreground, .55)
        : _alpha(p.gray, .4),
    1,
  );
  for (var i = 0; i < 36; i++) {
    final a = spin + i / 36 * math.pi * 2;
    final outer = radius + (i % 3 == 0 ? 8 : 4);
    c.drawLine(
      center + Offset(math.cos(a), math.sin(a)) * (radius + 2),
      center + Offset(math.cos(a), math.sin(a)) * outer,
      tick,
    );
  }
  if (mark != null) {
    const width = 50.0;
    final height = width * mark.height / mark.width;
    c.drawImageRect(
      mark,
      Rect.fromLTWH(0, 0, mark.width.toDouble(), mark.height.toDouble()),
      Rect.fromLTWH(cx - width / 2, seal - height / 2 + 2, width, height),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(255, 255, 255, payinFull || success ? 1 : .3),
    );
  }
  final layout = layoutExchange(count: n, labels: s.labels);
  if (s.tracked) _drawColumn(c, layout, s, phase, p, color, pulse);
  _badge(
    c,
    phase,
    e,
    success ? 1.1 : 1.6,
    p,
    s,
    key:
        'ex|${x.kind.name}|${x.wallet?.name}|$n|$incoming|${s.labels.join(',')}',
    ink: () => [
      if (s.tracked) ...[
        for (final node in layout.nodes)
          Rect.fromCenter(center: node, width: 14, height: 14),
        for (final label in layout.labels)
          if (!label.isEmpty) label,
      ],
      Rect.fromLTRB(cx - 56, seal - 56, cx + 56, seal + 56),
      Rect.fromLTRB(cx - 24, 180, cx + 24, 462),
      Rect.fromLTRB(cx - 110, srcY - 8, cx, srcY + 8),
      Rect.fromLTRB(cx - 110, dstY - 8, cx, dstY + 8),
    ],
    preferred: const Offset(96, 321),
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
