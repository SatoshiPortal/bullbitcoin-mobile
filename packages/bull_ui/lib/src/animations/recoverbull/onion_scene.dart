part of '../payment_scenes.dart';

enum BullConnectionPose { idle, searching, held, probing, connected, failed }

enum BullConnectionRoute { neutral, direct, snowflake }

enum BullConnectionStepState { waiting, active, held, done, failed }

typedef BullConnectionStep = ({
  String label,
  BullConnectionStepState state,
  String status,
});

void paintRecoverBullConnection(
  Canvas canvas,
  Size size, {
  required BullConnectionPose pose,
  required BullConnectionRoute route,
  required List<BullConnectionStep> steps,
  required bool filterPlate,
  required bool still,
  required double search,
  required double terminal,
  required PaymentAnimationPalette palette,
}) {
  if (size.isEmpty) return;
  final failed = steps.indexWhere((s) => s.state == .failed);
  final phase = switch (pose) {
    BullConnectionPose.idle => BullPaymentPhase.initiated,
    BullConnectionPose.searching ||
    BullConnectionPose.held ||
    BullConnectionPose.probing => BullPaymentPhase.sending,
    BullConnectionPose.connected => BullPaymentPhase.success,
    BullConnectionPose.failed =>
      failed == -1 ? BullPaymentPhase.initiated : BullPaymentPhase.failed,
  };
  final nodes = _Steps.of(
    phase,
    steps.length,
    steps.where((step) => step.state == .done).length,
    failed == -1 ? null : failed,
    null,
    null,
    [for (final step in steps) step.label],
    pose == .held ? .held : .active,
  );
  final scale = math.min(size.width / 336, size.height / 302);
  canvas.save();
  canvas.clipRect(Offset.zero & size);
  canvas.drawColor(palette.background, BlendMode.srcOver);
  canvas.translate(
    (size.width - 336 * scale) / 2,
    (size.height - 302 * scale) / 2 - 169 * scale,
  );
  canvas.scale(scale);
  _chrome(
    canvas,
    phase,
    0,
    palette,
    const PaymentSceneText(),
    alert: false,
    showLabels: false,
    framed: true,
  );
  _recoverBullOnion(
    canvas,
    phase,
    terminal,
    search,
    palette,
    nodes,
    states: [for (final step in steps) step.state],
    route: route,
    still: still,
    filtered: filterPlate,
  );
  canvas.restore();
}

const _onionRings = [78.0, 66.5, 55.0, 43.5, 32.0, 21.0];
const _onionChannels = [87.0, 73.5, 62.0, 50.5, 39.0, 27.75, 13.25];
const _onionSpeeds = [-.15, .2, -.18, .22, -.21, .24];
const _probeSpeed = .73125;
const _crossingTime = .47;
const _turn = 2 * math.pi;
const _down = math.pi / 2;
const _up = -_down;

double _onionWrap(double angle) => (angle + math.pi) % _turn - math.pi;
double _onionSmooth(double t) => t * t * (3 - 2 * t);

typedef _OnionProbe = ({int layer, double angle, double radius, bool crossing});

// The HTML integrates the search frame by frame. Solving each lap and radial
// crossing from elapsed time gives the same choreography even when seeking,
// frames are skipped, or displays run at different refresh rates.
final _onionPlan = () {
  var time = 0.0;
  var angle = _down;
  return [
    for (final speed in _onionSpeeds)
      () {
        final lap = (_turn - .5) / (_probeSpeed - speed);
        final item = (
          start: time,
          angle: angle,
          lap: lap,
          opening: angle - .5 - speed * time,
        );
        time += lap + _crossingTime;
        angle += _probeSpeed * lap + speed * _crossingTime;
        return item;
      }(),
    (start: time, angle: angle, lap: 0.0, opening: 0.0),
  ];
}();

_OnionProbe _onionProbe(double time) {
  for (var i = 0; i < _onionRings.length; i++) {
    final leg = _onionPlan[i];
    final elapsed = time - leg.start;
    if (elapsed < leg.lap) {
      return (
        layer: i,
        angle: leg.angle + _probeSpeed * elapsed,
        radius: _onionChannels[i],
        crossing: false,
      );
    }
    final radial = (elapsed - leg.lap) / _crossingTime;
    if (radial < 1) {
      return (
        layer: i,
        angle: leg.opening + _onionSpeeds[i] * time,
        radius: _lerp(
          _onionChannels[i],
          _onionChannels[i + 1],
          _onionSmooth(radial),
        ),
        crossing: true,
      );
    }
  }
  final core = _onionPlan.last;
  return (
    layer: _onionRings.length,
    angle: core.angle + _probeSpeed * (time - core.start),
    radius: _onionChannels.last,
    crossing: false,
  );
}

/// HTML `sceneOnion` (l. 1598–1734): both transports use the same gear train,
/// probe, and key return. Only the feed below the onion takes a detour.
void _recoverBullOnion(
  Canvas c,
  BullPaymentPhase phase,
  double terminal,
  double search,
  PaymentAnimationPalette p,
  _Steps steps, {
  required List<BullConnectionStepState> states,
  required BullConnectionRoute route,
  required bool still,
  required bool filtered,
}) {
  final snowflake = route == BullConnectionRoute.snowflake;
  final neutral = route == BullConnectionRoute.neutral;
  final success = phase == BullPaymentPhase.success;
  final idle = phase == BullPaymentPhase.initiated;
  final live = phase == BullPaymentPhase.sending;
  final serverFailure = steps.failed == 1;
  final torFailure = steps.failed == 0;
  const cy = 334.0, serverY = 204.0, deviceY = 448.0, hub = 8.0;
  const run = .5, band = 2.5, tooth = 2.5, gap = 12.0;
  const x = 224.0;
  const center = Offset(x, cy);
  Offset at(double radius, double angle) =>
      center + Offset(math.cos(angle), math.sin(angle)) * radius;
  Color ink(double alpha) => _alpha(p.foreground, alpha);
  Color gray(double alpha) => _alpha(p.gray, alpha);
  void line(Offset a, Offset b, Color color, double width) =>
      c.drawLine(a, b, _stroke(color, width));
  void square(Offset at, double size, Paint paint) =>
      c.drawRect(Rect.fromCenter(center: at, width: size, height: size), paint);

  final probe = _onionProbe(search);
  // Make an early Tor failure legible even if the probe has not yet entered.
  final k = torFailure && probe.layer == 0
      ? (layer: 1, angle: 1.1, radius: _onionChannels[1], crossing: false)
      : probe;
  final original = [
    for (var i = 0; i < _onionRings.length; i++)
      _onionPlan[i].opening + _onionSpeeds[i] * search,
  ];
  final alignProbe = _onionSmooth((terminal / .3).clamp(0.0, 1.0));
  final alignServer = _onionSmooth(
    ((terminal - run - .15) / .6).clamp(0.0, 1.0),
  );
  final openings = [
    for (final a in original)
      success
          ? a +
                _onionWrap(k.angle - a) * alignProbe +
                _onionWrap(_up - k.angle) * alignServer
          : a,
  ];

  List<Offset> probePath() {
    final pts = [at(_onionChannels.first, _down)];
    void arc(double r, double start, double end) {
      final sweep = _onionWrap(end - start);
      final n = math.max(1, (sweep.abs() / .06).ceil());
      for (var j = 1; j <= n; j++) {
        pts.add(at(r, start + sweep * j / n));
      }
    }

    var angle = _down;
    for (var i = 0; i < k.layer; i++) {
      final opening = openings[i];
      arc(_onionChannels[i], angle, opening);
      pts.add(at(_onionChannels[i + 1], opening));
      angle = opening;
    }
    if (k.crossing) {
      final opening = openings[k.layer];
      arc(_onionChannels[k.layer], angle, opening);
      pts.add(at(k.radius, opening));
    } else {
      arc(_onionChannels[k.layer], angle, k.angle);
    }
    return pts;
  }

  // Keep the burst on the diagram side of the frame, behind all scene ink.
  // Unlike the HTML, neither the step labels nor the chassis fade out.
  final flash = terminal - run;
  if (success && !still && flash > 0 && flash < 1.3) {
    final strength = flash < .06 ? flash / .06 : 1 - (flash - .06) / 1.24;
    c.save();
    c.clipRect(const Rect.fromLTRB(144, 170, 314, 470));
    _cubeFlash(c, p, x, cy, 52, -.55, flash, strength, accent: p.tor);
    c.restore();
  }

  final entry = at(_onionChannels.first, _down);
  final plateY = (deviceY - 2 + entry.dy) / 2;
  final bend = Offset(x + 44, plateY);
  final feed = [
    const Offset(x, deviceY - 2),
    if (snowflake) ...[
      Offset(x, plateY + 10),
      bend + const Offset(0, 10),
      bend - const Offset(0, 10),
      Offset(x, plateY - 10),
    ],
    entry,
  ];
  if (snowflake) {
    _dashed(
      c,
      [Offset(x, plateY + 10), Offset(x, plateY - 10)],
      0,
      20,
      gray(.4),
      1.5,
      2,
      4,
    );
  }
  _line(c, feed, idle || neutral ? gray(.5) : ink(.85), 2);
  if (filtered) {
    final plate = Rect.fromCenter(
      center: Offset(x, plateY),
      width: 28,
      height: 8,
    );
    final color = ink(.95);
    c.drawRect(plate, _fill(p.background));
    c.drawRect(plate, _stroke(color, 1.6));
    for (var i = -10; i <= 10; i += 5) {
      line(
        Offset(x + i - 2, plate.bottom),
        Offset(x + i + 2, plate.top),
        color,
        1,
      );
    }
  }
  if (live && !still && !neutral) {
    final length = _length(feed);
    for (var i = 0; i < 2; i++) {
      final cycle = (search * .8 + i / 2) % 1;
      if (filtered && !snowflake) {
        final rising = cycle < .5;
        final q = rising ? cycle * 2 : 2 - cycle * 2;
        square(
          _point(feed, q * (deviceY - 2 - plateY - 6)),
          4,
          _fill(ink(rising ? 1 : .4 * q)),
        );
      } else {
        square(_point(feed, cycle * length), 3, _fill(ink(.8)));
      }
    }
  }
  if (snowflake) {
    c.drawCircle(bend, 11, _fill(p.background));
    final rotation = live && !still ? search * .8 : 0.0;
    final color = idle ? gray(.6) : p.foreground;
    Offset arm(double r, double a) => Offset(math.cos(a), math.sin(a)) * r;
    for (var i = 0; i < 6; i++) {
      final a = rotation + i * _turn / 6;
      line(bend, bend + arm(9, a), color, 1.5);
      final b = bend + arm(5.5, a);
      for (final branch in [-.9, .9]) {
        line(b, b + arm(3, a + branch), color, 1.5);
      }
    }
  }
  const device = Rect.fromLTWH(x - 8, deviceY - 2, 16, 22);
  c.drawRect(device, _fill(p.background));
  c.drawRect(device, _stroke(idle ? gray(.75) : ink(.95), 1.6));

  for (var i = 0; i < _onionRings.length; i++) {
    final r = _onionRings[i], a = openings[i], gh = gap / r;
    final red = torFailure && i == k.layer.clamp(0, _onionRings.length - 1);
    final color = red
        ? p.failure
        : success
        ? ink(.95)
        : idle
        ? gray(.45)
        : ink(.6);
    for (final edge in [r - band, r + band]) {
      c.drawArc(
        Rect.fromCircle(center: center, radius: edge),
        a + gh,
        _turn - 2 * gh,
        false,
        _stroke(color, success ? 1.8 : 1.3),
      );
    }
    final teeth = Path();
    for (var t = gh + .14; t < _turn - gh - .07; t += 10 / r) {
      final a1 = at(r + band, a + t), b = at(r + band + tooth, a + t);
      teeth
        ..moveTo(a1.dx, a1.dy)
        ..lineTo(b.dx, b.dy);
    }
    c.drawPath(
      teeth,
      _stroke(
        red
            ? p.failure
            : success
            ? ink(.6)
            : gray(.5),
        2,
      ),
    );
    for (var t = gh + .3; t < _turn - gh; t += .6) {
      square(at(r, a + t), 2, _fill(success ? ink(.7) : gray(.5)));
    }
    for (final jamb in [a + gh, a - gh]) {
      line(
        at(r - band - .5, jamb),
        at(r + band + tooth, jamb),
        success ? p.foreground : color,
        1.8,
      );
    }
    final halo = success
        ? .55 * ((terminal - run - .5) / .4).clamp(0.0, 1.0)
        : 0.0;
    if (halo > 0) {
      c.drawCircle(
        center,
        r + band + tooth + 1.5,
        _stroke(_alpha(p.tor, halo), 1),
      );
    }
  }

  final home = success && terminal >= run;
  final hubColor = home
      ? p.foreground
      : idle
      ? gray(.5)
      : ink(.6);
  c.drawCircle(center, hub, _fill(p.background));
  c.drawCircle(center, hub, _stroke(hubColor, 1.5));
  for (var i = 0; i < 6; i++) {
    final angle = (live && !still ? search * 1.6 : 0) + i * _turn / 6;
    line(at(3.5, angle), at(hub - 2, angle), hubColor, 1);
  }
  square(center, 4, _fill(home ? p.foreground : gray(.7)));

  void glow(Offset at) {
    c.drawCircle(
      at,
      16,
      Paint()
        ..shader = Gradient.radial(at, 16, [
          _alpha(p.tor, .7),
          _alpha(p.tor, 0),
        ]),
    );
    square(at, 6, _fill(p.foreground));
    square(at, 12, _stroke(_alpha(p.tor, .9), 1));
  }

  const coreTop = Offset(x, cy - hub);
  const serverBottom = Offset(x, serverY + 13);
  if (success) {
    final go = 1 - ((terminal - run) / .5).clamp(0.0, 1.0);
    final dive = ((terminal - .1) / (run - .1)).clamp(0.0, 1.0);
    if (go > 0) {
      _line(c, probePath(), ink(.85 * go), 2);
      final from = at(k.radius, k.angle);
      final head = at(k.radius * (1 - dive * dive), k.angle);
      if (from != head) {
        c.drawLine(
          from,
          head,
          _stroke(ink(.9 * go), 2)
            ..shader = Gradient.linear(from, head, [ink(0), ink(.9 * go)]),
        );
      }
      if (dive < 1) glow(head);
    }
    final uplink = ((terminal - run - .8) / .5).clamp(0.0, 1.0);
    if (uplink > 0) {
      final tip = Offset(x, _lerp(coreTop.dy, serverBottom.dy, _ease(uplink)));
      line(coreTop, tip, ink(.95), 2.5);
      if (uplink < 1) glow(tip);
    }
  } else {
    final guide = Offset(x, cy - _onionRings.first - band - tooth - 4);
    _dashed(
      c,
      [guide, serverBottom],
      0,
      guide.dy - serverBottom.dy,
      ink(.16),
      1.5,
      2,
      5,
    );
    if (!idle && (!neutral || torFailure)) {
      final failed = torFailure || serverFailure;
      _line(c, probePath(), ink(failed ? .45 : .85), 2);
      final head = at(k.radius, k.angle);
      square(head, 5, _fill(torFailure ? p.failure : ink(failed ? .5 : 1)));
      square(head, 10, _stroke(torFailure ? p.failure : _alpha(p.tor, .9), 1));
      if (torFailure) {
        for (final dx in [-1, 1]) {
          for (final dy in [-1, 1]) {
            final d = Offset(dx.toDouble(), dy.toDouble());
            line(head + d * 4, head + d * 9, p.failure, 2);
          }
        }
      }
    }
  }

  final server = Rect.fromCenter(
    center: const Offset(x, serverY),
    width: 56,
    height: 26,
  );
  final serverColor = serverFailure
      ? p.failure
      : success
      ? p.foreground
      : idle
      ? gray(.65)
      : ink(.8);
  c.drawRect(server, _fill(p.background));
  c.drawRect(server, _stroke(serverColor, 1.8));
  for (final sx in [-1, 1]) {
    for (final sy in [-1, 1]) {
      final corner = server.center + Offset(sx * 32, sy * 17);
      _line(
        c,
        [corner - Offset(0, sy * 5), corner, corner - Offset(sx * 5, 0)],
        ink(.45),
        1.5,
      );
    }
  }
  for (final dy in [-6, 0, 6]) {
    line(
      Offset(server.left + 7, serverY + dy),
      Offset(x + 4, serverY + dy),
      idle ? gray(.4) : ink(.5),
      1.2,
    );
  }
  const led = Offset(x + 17, serverY);
  final lit = success || live && !still && math.sin(search * 5) > 0;
  if (lit) square(led, 8, _fill(p.foreground));
  square(led, 8, _stroke(serverColor, 1.4));

  if (success) {
    final key = ((terminal - run - 1.4) / .44).clamp(0.0, 1.0);
    if (key > 0) {
      final at = key == 1
          ? center
          : Offset(x, _lerp(serverBottom.dy, coreTop.dy, _ease(key)));
      square(at, key == 1 ? 8 : 7, _fill(p.foreground));
      square(at, key == 1 ? 14 : 13, _stroke(_alpha(p.tor, .9), 1));
    }
  }

  if (steps.tracked) {
    final rows = paymentColumnRows(steps.count).reversed;
    _drawColumn(
      c,
      PaymentNodeLayout(
        nodes: [for (final y in rows) Offset(30, y)],
        distances: const [],
        labels: [for (final y in rows) Rect.fromLTWH(46, y - 4, 94, 9)],
        sides: [for (final _ in rows) PaymentLabelSide.right],
        obstacles: const [Rect.fromLTRB(144, 176, 304, 466)],
      ),
      steps,
      phase,
      p,
      p.foreground,
      still ? 1 : .55 + .45 * math.sin(search * 5),
      stateOf: (index) => switch (states[index]) {
        BullConnectionStepState.waiting => _NodeState.later,
        BullConnectionStepState.active => _NodeState.awaited,
        BullConnectionStepState.held => _NodeState.held,
        BullConnectionStepState.done
            when success && index == states.length - 1 =>
          _NodeState.confirmed,
        BullConnectionStepState.done => _NodeState.done,
        BullConnectionStepState.failed => _NodeState.failed,
      },
    );
  }
}
