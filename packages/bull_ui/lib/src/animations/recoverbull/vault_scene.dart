part of '../payment_scenes.dart';

/// Paints the RecoverBull vault scene at the playhead of [scene].
/// The authored frame is the rectangle (22, 170)-(314, 470), like the other
/// scenes; the step rail is drawn inside it.
void paintRecoverBullVault(
  Canvas canvas,
  Size size, {
  required VaultScene scene,
  required List<String> steps,
  required bool still,
  required PaymentAnimationPalette palette,
}) {
  if (size.isEmpty) return;
  _still = still;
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
    BullPaymentPhase.sending,
    0,
    palette,
    const PaymentSceneText(),
    alert: scene.terminal == VaultTerminal.failure && scene.badge,
    showLabels: false,
    framed: true,
  );
  _VaultArt(canvas, palette, scene, still, steps).paint();
  canvas.restore();
}

/// A deterministic pseudo-random number in [0, 1).
double _vaultHash(num i, num k) {
  final s = math.sin(i * 127.1 + k * 311.7) * 43758.5453;
  return s - s.floorToDouble();
}

class _VaultArt {
  static const _pi = math.pi;
  static const _sx = 194.0;
  static const _dx = 248.0;
  static const _kx = 288.0;
  static const _sy = 350.0;
  static const _mx = 228.0;
  static const _ty = 204.0;
  static const _clx = 184.0;
  static const _svx = 272.0;
  static const _zc = 1.6;
  static const _inx = 235.0;
  static const _lock = Offset(228 + 9.1 + 20.5, 350 + 4.5);

  final Canvas c;
  final PaymentAnimationPalette p;
  final VaultScene s;
  final bool still;
  final List<String> steps;
  double _ga = 1;

  _VaultArt(this.c, this.p, this.s, this.still, this.steps);

  bool get _failed => s.terminal == VaultTerminal.failure;
  bool get _done => s.terminal == VaultTerminal.success;
  bool get _create => s.flow == BullVaultFlow.create;
  bool get _test =>
      s.flow == BullVaultFlow.test || s.flow == BullVaultFlow.verifyWithKey;
  double get _pulse => still ? 1 : .55 + .45 * math.sin(s.clock * 5);

  // ---- colors and paints ----

  Color get _w1 => p.foreground;
  Color get _w8 => _alpha(p.foreground, .85);
  Color get _g6 => _alpha(p.gray, .65);
  Color _ink(double a) => _alpha(p.foreground, a);
  Color _t(Color color, [double a = 1]) =>
      color.withValues(alpha: (color.a * a * _ga).clamp(0.0, 1.0));
  Paint _f(Color color, [double a = 1]) => _fill(_t(color, a));
  Paint _s(Color color, double width, [double a = 1]) =>
      _stroke(_t(color, a), width);

  void _alphaScope(double a, void Function() fn) {
    final previous = _ga;
    _ga = a;
    fn();
    _ga = previous;
  }

  void _at(double x, double y, double z, void Function() fn) {
    c.save();
    c.translate(x, y);
    c.scale(z);
    fn();
    c.restore();
  }

  // ---- geometry ----

  Offset _blend(Offset a, Offset b, double t) => Offset.lerp(a, b, t) ?? a;

  Path _cut(double x, double y, double w, double h, double k) {
    final l = x - w / 2, t = y - h / 2, r = x + w / 2, b = y + h / 2;
    return Path()
      ..moveTo(l + k, t)
      ..lineTo(r - k, t)
      ..lineTo(r, t + k)
      ..lineTo(r, b - k)
      ..lineTo(r - k, b)
      ..lineTo(l + k, b)
      ..lineTo(l, b - k)
      ..lineTo(l, t + k)
      ..close();
  }

  void _brackets(
    double x,
    double y,
    double w,
    double h,
    double len,
    Color color,
    double width,
  ) {
    final l = x - w / 2, t = y - h / 2, r = x + w / 2, b = y + h / 2;
    for (final (px, py, sx, sy) in [
      (l, t, 1.0, 1.0),
      (r, t, -1.0, 1.0),
      (l, b, 1.0, -1.0),
      (r, b, -1.0, -1.0),
    ]) {
      c.drawPath(
        Path()
          ..moveTo(px, py + sy * len)
          ..lineTo(px, py)
          ..lineTo(px + sx * len, py),
        _s(color, width),
      );
    }
  }

  /// The canvas dash pattern: [on], [off], starting [offset] into it.
  Path _dashed2(Path source, double on, double off, double offset) {
    final out = Path();
    final period = on + off;
    for (final metric in source.computeMetrics()) {
      for (var d = -(offset % period); d < metric.length; d += period) {
        final a = math.max(d, 0.0);
        final b = math.min(d + on, metric.length);
        if (b > a) out.addPath(metric.extractPath(a, b), Offset.zero);
      }
    }
    return out;
  }

  void _seg(Offset a, Offset b, Color color, double width) =>
      c.drawLine(a, b, _s(color, width));

  void _circle(Offset center, double r, Paint paint) =>
      c.drawCircle(center, r, paint);

  void _arc(Path path, Offset center, double r, double from, double to) =>
      path.arcTo(
        Rect.fromCircle(center: center, radius: r),
        from,
        to - from,
        false,
      );

  // ---- primitives ----

  /// The recovery phrase: twelve numbered words in two columns.
  /// Words are abstract bars, never real words.
  void _phrase(
    double x,
    double y,
    double z, {
    double a = 1,
    required Color col,
    double scr = 0,
    double k = 0,
    double scan = 0,
    double lit = 0,
  }) {
    if (a <= 0) return;
    Color word(int i) => _mix(col, p.success, _progress(lit * 12 - i, 0, 1));
    _at(x, y, z, () {
      _alphaScope(a, () {
        final card = _cut(0, 0, 44, 60, 4);
        c.drawPath(card, _f(p.background));
        c.drawPath(card, _s(word(11), 1.2));
        for (var i = 0; i < 12; i++) {
          final colX = i < 6 ? -19.0 : 2.0;
          final ry = -22.5 + (i % 6) * 9;
          final len = 7 + (_vaultHash(i, 4) * 6).floorToDouble();
          if (_vaultHash(i, 9) < scr) {
            var px = colX;
            for (var b = 0; b < 4; b++) {
              final w = 1.5 + _vaultHash(i * 7 + b, k) * 3;
              if (_vaultHash(i * 3 + b, k + 5) > .25) {
                final dy = _vaultHash(i + b, k) > .5 ? 1 : -1;
                c.drawRect(Rect.fromLTWH(px, ry - 1.5 + dy, w, 2), _f(col));
              }
              px += w + 1.2;
            }
          } else {
            _text(
              c,
              '${i + 1}',
              Offset(colX + 5, ry + 2.3),
              _t(word(i), .7),
              size: 5,
              right: true,
            );
            c.drawRect(Rect.fromLTWH(colX + 7, ry - 1.5, len, 3), _f(word(i)));
          }
        }
        if (scan > 0 && scan < 1) {
          final sy = _lerp(-28, 28, scan);
          _seg(Offset(-26, sy), Offset(26, sy), col, 1);
          c.drawRect(Rect.fromLTWH(-22, sy - 8, 44, 8), _f(_ink(.12)));
        }
      });
    });
  }

  /// The encrypted vault: the phrase card inside a machined case, closed by a
  /// sight used as a lock dial.
  void _vault(
    double x,
    double y,
    double z, {
    double a = 1,
    required Color col,
    double q = 1,
    double dial = 0,
    double rot = 0,
    double open = 0,
    double scr = 0,
    double k = 0,
  }) {
    if (a <= 0) return;
    _phrase(x, y, z, a: a, col: col, scr: scr, k: k);
    _at(x, y, z, () {
      _alphaScope(a * (1 - open), () {
        if (q < 1) {
          _brackets(0, 0, _lerp(72, 54, q), _lerp(88, 70, q), 9, col, 1.4);
        } else {
          final g = open * 10;
          c.drawPath(_cut(0, 0, 54 + g, 70 + g, 7), _s(col, 1.6));
          final ticks = Path();
          for (final (i, d) in [-12.0, -6.0, 0.0, 6.0, 12.0].indexed) {
            final len = i.isOdd ? 3.0 : 5.0;
            ticks
              ..moveTo(-27 - g / 2 - 1, d)
              ..lineTo(-27 - g / 2 - 1 - len, d)
              ..moveTo(27 + g / 2 + 1, d)
              ..lineTo(27 + g / 2 + 1 + len, d);
          }
          c.drawPath(ticks, _s(col, 1));
        }
      });
      final d = dial * (1 - open);
      if (d > 0) {
        _alphaScope(a * d, () {
          c.save();
          c.rotate(rot);
          _circle(Offset.zero, 10, _f(p.background));
          _circle(Offset.zero, 10, _s(col, 1.4));
          c.drawPath(
            Path()
              ..addOval(Rect.fromCircle(center: Offset.zero, radius: 3))
              ..moveTo(0, -14)
              ..lineTo(0, -5)
              ..moveTo(0, 5)
              ..lineTo(0, 14)
              ..moveTo(-14, 0)
              ..lineTo(-5, 0)
              ..moveTo(5, 0)
              ..lineTo(14, 0),
            _s(col, 1.4),
          );
          c.drawRect(const Rect.fromLTWH(-1.5, -14, 3, 3), _f(col));
          c.restore();
        });
      }
    });
  }

  /// The password: a plate with four dots.
  void _pwPlate(double x, double y, double a, Color col) {
    if (a <= 0) return;
    _at(x, y, 1.3, () {
      _alphaScope(a, () {
        final plate = _cut(0, 0, 40, 18, 4);
        c.drawPath(plate, _f(p.background));
        c.drawPath(plate, _s(col, 1.4));
        for (var q = 0; q < 4; q++) {
          _circle(Offset(-12.0 + q * 8, 0), 2, _f(col));
        }
      });
    });
  }

  /// Derivation: diamonds with a sight, nested and counter-rotating.
  void _diamonds(double x, double y, double a, double rot, int n, Color col) {
    if (a <= 0) return;
    _alphaScope(a, () {
      for (var i = 0; i < n; i++) {
        final r = 8.0 + i * 5;
        final ro = rot * (i.isOdd ? -1 : 1) * (1 + i * .35);
        final path = Path();
        for (var k = 0; k < 4; k++) {
          final an = ro + k * _pi / 2;
          final point = Offset(x + math.cos(an) * r, y + math.sin(an) * r);
          k == 0
              ? path.moveTo(point.dx, point.dy)
              : path.lineTo(point.dx, point.dy);
        }
        path.close();
        c.drawPath(path, _s(col, 1.3));
      }
      _circle(Offset(x, y), 2.2, _s(col, 1.3));
    });
  }

  /// Keys, bits pointing left: the vault key has a diamond bow, the
  /// encryption key a round bow.
  void _keyRaw(bool vaultKind, double a, Color col, {bool dash = false}) {
    c.save();
    c.scale(-1, 1);
    _alphaScope(a, () {
      const bx = -9.0;
      final bow = Path();
      if (vaultKind) {
        bow
          ..moveTo(bx - 7, 0)
          ..lineTo(bx, -7)
          ..lineTo(bx + 7, 0)
          ..lineTo(bx, 7)
          ..close()
          ..moveTo(bx + 2, 0)
          ..lineTo(bx, -2)
          ..lineTo(bx - 2, 0)
          ..lineTo(bx, 2)
          ..close();
      } else {
        bow
          ..addOval(Rect.fromCircle(center: const Offset(bx, 0), radius: 6.5))
          ..addOval(Rect.fromCircle(center: const Offset(bx, 0), radius: 2));
      }
      final shaft = Path()
        ..moveTo(bx + 7, 0)
        ..lineTo(15, 0);
      if (vaultKind) {
        shaft
          ..moveTo(10, 0)
          ..lineTo(10, 6)
          ..moveTo(15, 0)
          ..lineTo(15, 4);
      } else {
        shaft
          ..moveTo(6, 0)
          ..lineTo(6, 4)
          ..moveTo(10, 0)
          ..lineTo(10, 6)
          ..moveTo(14, 0)
          ..lineTo(14, 4);
      }
      final paint = _s(col, 1.5);
      c.drawPath(dash ? _dashed2(bow, 2, 3, 0) : bow, paint);
      c.drawPath(dash ? _dashed2(shaft, 2, 3, 0) : shaft, paint);
    });
    c.restore();
  }

  /// The encryption key turning in a lock: its bits flip over.
  void _encKey(double x, double y, double a, double turn, bool dash) {
    if (a <= 0) return;
    _at(x, y, 1.3, () {
      c.scale(1, math.cos(turn * _pi));
      _keyRaw(false, a, _w1, dash: dash);
    });
  }

  void _key(double x, double y, double a, Color col, {double z = 1.3}) {
    if (a > 0) _at(x, y, z, () => _keyRaw(true, a, col));
  }

  /// The encrypted vault key: the key goes into an envelope, the flap closes
  /// over it and a padlock on the flap is locked by the encryption key.
  void _envelope(
    double x,
    double y,
    double z, {
    double a = 1,
    required Color col,
    double body = 1,
    double flap = 0,
    double lock = 0,
    double shut = 0,
  }) {
    if (a <= 0) return;
    _at(x, y, z, () {
      const box = Rect.fromLTWH(-26, -16, 52, 32);
      _alphaScope(a * body, () {
        c.drawRect(box, _f(p.background));
        c.drawRect(box, _s(col, 1.5));
      });
      c.save();
      c.translate(0, 4 * body);
      _keyRaw(true, a * (1 - flap), col);
      c.restore();
      _alphaScope(a * body, () {
        c.drawPath(
          Path()
            ..moveTo(-26, -16)
            ..lineTo(0, _lerp(-34, -1, flap))
            ..lineTo(26, -16),
          _s(col, 1.5),
        );
        if (flap >= 1) {
          c.drawPath(
            Path()
              ..moveTo(-26, 16)
              ..lineTo(-7, 3)
              ..moveTo(26, 16)
              ..lineTo(7, 3),
            _s(col, 1),
          );
        }
      });
      if (lock > 0) {
        final lift = 5 * (1 - shut);
        _alphaScope(a * body * lock, () {
          final shackle = Path()
            ..moveTo(-4, -2)
            ..lineTo(-4, -3 - lift);
          _arc(shackle, Offset(0, -3 - lift), 4, _pi, 2 * _pi);
          shackle.lineTo(4, shut >= 1 ? -2 : -3 - lift + 2);
          c.drawPath(shackle, _s(col, 1.6));
          const plate = Rect.fromLTWH(-7, -2, 14, 11);
          c.drawRect(plate, _f(shut >= 1 ? col : p.background));
          c.drawRect(plate, _s(col, 1.6));
          c.drawRect(
            const Rect.fromLTWH(-1, 1.5, 2, 4),
            _f(shut >= 1 ? p.background : col),
          );
        });
      }
    });
  }

  /// A place, as a tile: a cut-corner square with one symbol.
  void _tile(
    double x,
    double y,
    bool cloud,
    Color col, {
    bool held = false,
    bool blink = false,
    bool pending = false,
  }) {
    final shape = _cut(x, y, 44, 40, 6);
    c.drawPath(shape, _f(p.background));
    c.drawPath(shape, _s(col, 1.6));
    if (cloud) {
      final cy = y - 1;
      final path = Path()..moveTo(x - 9, cy + 8);
      _arc(path, Offset(x - 9, cy + 3), 5, _pi / 2, _pi * 1.5);
      _arc(path, Offset(x - 1, cy - 1), 7.5, _pi * 1.12, _pi * 1.94);
      _arc(path, Offset(x + 9, cy + 3), 5, _pi * 1.3, _pi * 2.5);
      path.close();
      c.drawPath(path, _s(col, 1.5));
      if (held) {
        c.drawRect(Rect.fromLTWH(x - 4, cy + 1, 8, 5), _f(col));
      } else if (pending) {
        c.drawRect(Rect.fromLTWH(x - 4, cy + 1, 8, 5), _s(col, 1.1));
      }
    } else {
      for (final (i, d) in [-6.0, 6.0].indexed) {
        c.drawRect(Rect.fromLTWH(x - 13, y + d - 4.5, 26, 9), _s(col, 1.5));
        final led = Rect.fromLTWH(x + 6, y + d - 2, 4, 4);
        final on = held || (blink && i == 0);
        c.drawRect(led, _f(on ? col : p.background));
        c.drawRect(led, _s(col, 1.5));
        _seg(Offset(x - 9, y + d), Offset(x + 1, y + d), col, 1.5);
      }
    }
  }

  /// A lane between the work and a place: a graduated rule; dashes march
  /// along it while something travels.
  void _lane(double x, double y0, double y1, double a, bool march, bool dirUp) {
    final path = Path()
      ..moveTo(x, y0)
      ..lineTo(x, y1);
    final top = math.min(y0, y1), bottom = math.max(y0, y1);
    var i = 0;
    for (var y = top + 6; y < bottom - 2; y += 8, i++) {
      final len = i.isOdd ? 2.5 : 5.0;
      path
        ..moveTo(x - len, y)
        ..lineTo(x + len, y);
    }
    c.drawPath(path, _s(_ink(a), 1));
    if (march) {
      final run = Path()
        ..moveTo(x, bottom)
        ..lineTo(x, top);
      c.drawPath(
        _dashed2(run, 6, 6, (dirUp ? 1 : -1) * s.clock * 30),
        _s(_ink(.9), 2),
      );
    }
  }

  /// The big dial behind the work: turns while the phone works, still
  /// otherwise.
  void _cadran(double x, double y, double rot, double a) {
    c.save();
    c.clipRect(const Rect.fromLTWH(22, 170, 336 - 44, 300));
    c.translate(x, y);
    final paint = _s(_ink(a), 1);
    _circle(Offset.zero, 80, paint);
    c.save();
    c.rotate(rot);
    c.drawPath(
      _dashed2(
        Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 90)),
        2,
        9,
        0,
      ),
      paint,
    );
    final ticks = Path();
    for (var k = 0; k < 4; k++) {
      final an = k * _pi / 2 + _pi / 4;
      ticks
        ..moveTo(math.cos(an) * 74, math.sin(an) * 74)
        ..lineTo(math.cos(an) * 86, math.sin(an) * 86);
    }
    c.drawPath(ticks, paint);
    c.restore();
    final cross = Path();
    for (final (dx, dy) in [(0, -1), (1, 0), (0, 1), (-1, 0)]) {
      cross
        ..moveTo(dx * 68.0, dy * 68.0)
        ..lineTo(dx * 96.0, dy * 96.0);
    }
    c.drawPath(cross, paint);
    c.restore();
  }

  /// How green the finished parts are, from 0 to 1.
  double get _landed {
    if (!_done) return 0;
    if (still) return 1;
    return _ease(_progress(s.since, s.landsAt, s.landsAt + .2));
  }

  Color get _doneInk => _mix(_w1, p.success, _landed);

  void _flashOn(Offset at) =>
      _glint(c, at, 110, s.since - (s.locks ? s.landsAt : .1), p);

  /// The vault shuts in the middle and its dial turns home: the backup is
  /// locked. In a test the phrase that was checked goes back in.
  void _lockUp() {
    final e = still ? 10.0 : s.since;
    final click = math.sin(_pi * _progress(e, s.landsAt, s.landsAt + .25));
    _vault(
      _mx,
      _sy,
      _zc * (1 + .07 * click),
      a: _test ? 1 : _progress(e, 0, .15),
      col: _doneInk,
      q: _ease(_progress(e, 0, .25)),
      dial: _progress(e, .12, .25),
      rot: _ease(_progress(e, .27, s.landsAt)) * _pi / 2,
      scr: _test ? _progress(e, .05, .3) : 1,
      k: 3,
    );
    _flashOn(const Offset(_mx, _sy));
  }

  void _stamp(Offset at, double size, double elapsed) {
    const phase = BullPaymentPhase.failed;
    _badge(
      c,
      phase,
      elapsed * .5 / .6,
      0,
      p,
      _Steps.of(
        phase,
        1,
        0,
        null,
        null,
        null,
        const [],
        BullPaymentStepState.active,
      ),
      key: 'vault',
      ink: () => const [],
      solved: (center: at, size: size),
    );
  }

  void _packetDots(List<Offset> path, double phase, int n, Color col) {
    final length = _length(path);
    for (var k = 0; k < n; k++) {
      final q = (phase + k / n) % 1;
      final at = _point(path, q * length);
      c.drawRect(Rect.fromLTWH(at.dx - 1.5, at.dy - 1.5, 3, 3), _f(col));
    }
  }

  void _redX(double x, double y) {
    _seg(Offset(x - 4, y - 4), Offset(x + 4, y + 4), p.failure, 2);
    _seg(Offset(x + 4, y - 4), Offset(x - 4, y + 4), p.failure, 2);
  }

  // ---- shared geometry ----

  /// Password to encryption key, on the stage: plate at the left, three
  /// nested diamonds, key at the right.
  /// Returns the encryption key's appearance.
  double _passwordAct(double tc, double t0, double tEnd, bool live) {
    const px = _sx - 8;
    final pp = _out(_progress(tc, t0, t0 + .5));
    final pwA = pp * (1 - _progress(tc, tEnd, tEnd + .4));
    final fadeD = 1 - _progress(tc, tEnd, tEnd + .3);
    final beam = [const Offset(px + 28, _sy), const Offset(_kx - 22, _sy)];
    final b = _progress(tc, t0 + .5, t0 + 1.25);
    if (b > 0 && fadeD > 0) {
      _alphaScope(fadeD, () {
        _traceTo(c, beam, _length(beam) * b, _t(_ink(.5)), 1.2);
        if (live && tc < tEnd) _packetDots(beam, s.clock * 1.3, 3, _w1);
      });
    }
    _diamonds(
      _dx,
      _sy,
      _progress(tc, t0 + .4, t0 + .6) *
          fadeD *
          (1 - _progress(tc, t0 + 1.35, t0 + 1.7) * .6),
      _ease(_progress(tc, t0 + .5, t0 + 1.4)) * _pi * 3,
      3,
      _w1,
    );
    _pwPlate(px, _sy + (1 - pp) * 12, pwA, _w1);
    return _progress(tc, t0 + 1.2, t0 + 1.55);
  }

  // ---- composition ----

  void paint() {
    if (_create) {
      _sceneCreate();
    } else {
      _sceneRecover();
    }
    _rail();
    if (_failed && s.failure == BullVaultFailure.other && s.badge) {
      _stamp(const Offset(_mx - 10, _sy - 6), 48, still ? 10 : s.since - .3);
    }
  }

  /// The step rail on a spine at the left of the frame: the first step at the
  /// bottom when the value goes up.
  void _rail() {
    final n = s.nodes.length;
    final gap = n > 5 ? 40.0 : 44.0;
    final rows = [for (var i = 0; i < n; i++) 330 + (i - (n - 1) / 2) * gap];
    final order = _create ? rows.reversed.toList() : rows;
    _line(c, [Offset(30, rows.first), Offset(30, rows.last)], _ink(.15), 1);
    for (var i = 0; i < n; i++) {
      final y = order[i];
      final state = switch (s.nodes[i]) {
        // As on a payment, the last status turns green.
        VaultNodeState.done when s.landed && i == n - 1 => _NodeState.settled,
        VaultNodeState.done => _NodeState.done,
        VaultNodeState.current => _NodeState.awaited,
        VaultNodeState.failed => _NodeState.failed,
        VaultNodeState.later => _NodeState.later,
      };
      _node(c, Offset(30, y), state, p, _pulse);
      _labelBox(
        c,
        i < steps.length ? steps[i] : '',
        Rect.fromLTRB(44, y - 6, 44 + 116, y + 3.5),
        PaymentLabelSide.right,
        state,
        p,
        _pulse,
      );
    }
  }

  /// Create, two acts.
  /// First the phrase: its vault key, its vault, the vault to your storage.
  /// Then the vault key: the encryption key from your password, the
  /// envelope, the envelope to the key server.
  void _sceneCreate() {
    final st = s.starts;
    final tc = s.tc, tf = s.since, clock = s.clock;
    final failed = _failed, done = _done;
    final live = !still && !failed;
    final failure = s.failure;
    final srvFail = failed && failure == BullVaultFailure.keyServer;
    final cloudFail = failed && failure == BullVaultFailure.storage;
    final arr1 = st[2] + 1.3;
    final up1 = tc >= st[2] && tc < arr1;
    final vaultIn = tc >= arr1;
    final arr2 = st[5] + 1.4;
    final up2 = tc >= st[5] && tc < arr2;
    final capIn = tc >= arr2 && !srvFail;
    _cadran(_mx, _sy, !still && !done && !failed ? clock * .25 : .4, .13);
    _lane(_clx, 228, 276, up1 ? .32 : .18, up1 && live, true);
    _lane(_svx, 228, 276, up2 ? .32 : .18, up2 && live, true);
    // The storage tile keeps a hollow mark once the vault is on its way, a
    // solid one once the write is confirmed.
    _tile(
      _clx,
      _ty,
      true,
      cloudFail
          ? p.failure
          : done
          ? _doneInk
          : up1 || vaultIn
          ? _w8
          : _g6,
      held: done,
      pending: vaultIn && !done && !srvFail && !cloudFail,
    );
    _tile(
      _svx,
      _ty,
      false,
      srvFail
          ? p.failure
          : capIn
          ? _doneInk
          : tc >= st[5]
          ? _w8
          : _g6,
      held: capIn,
      blink: up2 && live && math.sin(clock * 10) > 0,
    );
    if (cloudFail && tf > .2) _redX(_clx + 28, _ty - 22);
    if (done) {
      final dash = Path()
        ..moveTo(_clx + 26, _ty)
        ..lineTo(_mx - 7, _ty)
        ..moveTo(_mx + 7, _ty)
        ..lineTo(_svx - 26, _ty);
      c.drawPath(_dashed2(dash, 2, 4, 0), _s(_ink(.4), 1.2));
      _seg(
        const Offset(_mx - 3, _ty - 6),
        const Offset(_mx + 3, _ty + 6),
        _ink(.7),
        1.4,
      );
    }

    // Act 1, step 1: the phrase leaves the phone, is read, and gives the
    // vault key.
    final pS = _out(_progress(tc, 0, .7));
    final fade1 = 1 - _progress(tc, st[1], st[1] + .3);
    final beam1 = [const Offset(_sx + 35, _sy), const Offset(_kx - 22, _sy)];
    final b1 = _progress(tc, 1.05, 1.4);
    if (b1 > 0 && fade1 > 0) {
      _alphaScope(fade1, () {
        _traceTo(c, beam1, _length(beam1) * b1, _t(_ink(.5)), 1.2);
        if (live && tc < st[1]) _packetDots(beam1, clock * 1.4, 2, _w1);
      });
    }
    _diamonds(
      _dx,
      _sy,
      _progress(tc, .95, 1.15) * fade1,
      _ease(_progress(tc, 1.05, 1.65)) * _pi,
      1,
      _w1,
    );
    // Step 2: brackets close on the card, the sight becomes its dial; the
    // vault key goes in, turns it, the words scramble; the key comes back.
    final t1 = tc - st[1];
    final qBox = _ease(_progress(t1, 0, .35));
    final dialA = _progress(t1, .15, .45);
    final kIn = _ease(_progress(t1, .45, .85));
    final turn = _ease(_progress(t1, .85, 1.15));
    final scr = _progress(t1, .85, 1.25);
    final kOut = _ease(_progress(t1, 1.25, 1.6));
    // Step 3: the vault climbs to your storage; the vault key steps aside.
    final pb = _ease(_progress(tc, st[2] + .1, arr1));
    final parkK = _ease(_progress(tc, st[2] + .9, st[2] + 1.5));
    const vPath = [
      Offset(_sx, _sy),
      Offset(_clx, _sy - 58),
      Offset(_clx, _ty + 8),
    ];
    if (tc < st[1]) {
      _phrase(
        _sx,
        _sy + (1 - pS) * 14,
        _lerp(.8, _zc, pS),
        a: _progress(tc, 0, .4),
        col: _w1,
        scan: live ? _progress(tc, .65, 1.2) : 0,
      );
    } else if (tc < arr1) {
      final at = _point(vPath, _length(vPath) * pb);
      _vault(
        at.dx,
        at.dy,
        _lerp(_zc, .4, pb),
        a: 1 - _progress(tc, arr1 - .15, arr1),
        col: _w1,
        q: qBox,
        dial: dialA,
        rot: turn * _pi / 2,
        scr: scr,
        k: live && scr > 0 && scr < 1 ? (clock * 14).floorToDouble() : 7,
      );
    }

    // Act 2, step 4: the password comes up and gives the encryption key.
    final encIn = tc >= st[3] ? _passwordAct(tc, st[3], st[4], live) : 0.0;
    // Step 5: the vault key comes back to the stage; the encryption key
    // locks the envelope round it, then fades (never stored).
    final t4 = tc - st[4];
    final kDown = _ease(_progress(t4, 0, .35));
    final envA = _progress(t4, .25, .5);
    final flap = _ease(_progress(t4, .5, .8));
    final lockA = _progress(t4, .7, .9);
    final encGo = _ease(_progress(t4, .85, 1.2));
    final kturn = _ease(_progress(t4, 1.2, 1.45));
    final shut = _ease(_progress(t4, 1.35, 1.5));
    final flashP = _progress(t4, 1.45, 1.8);
    final encBack = _ease(_progress(t4, 1.55, 1.85));
    final encFade = _progress(t4, 1.6, 1.9);
    // Step 6: the envelope climbs to the key server.
    final pc = _ease(_progress(tc, st[5] + .1, arr2));
    const capPath = [
      Offset(_mx, _sy),
      Offset(_svx, _sy - 58),
      Offset(_svx, _ty + 8),
    ];
    {
      final k = kIn * (1 - kOut);
      var at = Offset(_lerp(_kx, _inx, k), _sy);
      var ka = _progress(tc, 1.35, 1.65);
      if (tc >= st[2]) {
        at = _blend(
          _blend(const Offset(_kx, _sy), const Offset(_mx, 288), parkK),
          const Offset(_mx, _sy),
          kDown,
        );
      }
      if (tc >= st[5]) {
        at = _point(capPath, _length(capPath) * pc);
        ka = 1 - _progress(tc, arr2 - .15, arr2);
      }
      final kc = srvFail ? p.failure : _w1;
      if (envA > 0) {
        _envelope(
          at.dx,
          at.dy,
          _lerp(1.3, .8, pc),
          a: ka,
          col: kc,
          body: envA,
          flap: flap,
          lock: lockA,
          shut: shut,
        );
      } else {
        _key(at.dx, at.dy, ka, kc);
      }
      if (srvFail && tf > .3) _redX(at.dx + 36, at.dy - 24);
    }
    // The encryption key stays outside: it goes into the padlock, turns, the
    // shackle drops; then it withdraws and fades.
    {
      final at = _blend(
        _blend(const Offset(_kx, _sy), _lock, encGo),
        const Offset(_kx + 6, _sy + 4.5),
        encBack,
      );
      _encKey(at.dx, at.dy, encIn * (1 - encFade), kturn, encFade > 0);
    }
    if (flashP > 0 && flashP < 1 && !still) {
      _alphaScope(1 - flashP, () {
        _brackets(_mx, _sy, 82 + 26 * flashP, 56 + 26 * flashP, 9, _w1, 1.6);
      });
    }

    if (done) {
      _lockUp();
    }
    if (srvFail) {
      _stamp(const Offset(_sx - 14, _sy), 48, still ? 10 : tf - .3);
    }
  }

  /// Recover and test: the mirror of creation, key first.
  /// Act 1, the vault key: the encryption key from your password, the
  /// padlocked envelope down from the key server, the padlock opened.
  /// Act 2, the vault: the vault down from your storage, opened by the vault
  /// key, the phrase back.
  void _sceneRecover() {
    final st = s.starts;
    final flow = s.flow;
    var tc = s.tc;
    if (flow == BullVaultFlow.revealKey) tc = math.min(tc, st[3] - .001);
    final tf = s.since, clock = s.clock;
    final failed = _failed, done = _done;
    final failure = s.failure;
    final live = !still && !failed;
    final rlFail = failed && failure == BullVaultFailure.rateLimited;
    final pwFail =
        failed &&
        (failure == BullVaultFailure.wrongPassword ||
            failure == BullVaultFailure.keyServer ||
            rlFail);
    final decFail = failed && failure == BullVaultFailure.decrypt;
    final t1 = tc - st[1], t2 = tc - st[2], t3 = tc - st[3], t4 = tc - st[4];
    final reqUp = t1 >= .1 && t1 < .7;
    final gateHeld = s.held && t1 < 1.5;
    final waiting = s.held || (t1 >= .7 && t1 < 1.0);
    final envComing = t1 >= 1.0 && t1 < 1.5;
    final vaultComing = t3 >= .1 && t3 < 1.2;
    final stopped = s.terminal != VaultTerminal.none;
    _cadran(_mx, _sy, !still && !stopped ? -clock * .25 : .4, .13);
    _lane(_clx, 228, 276, vaultComing ? .32 : .18, vaultComing && live, false);
    _lane(
      _svx,
      228,
      276,
      t1 >= 0 && t1 < 1.5 ? .32 : .18,
      (reqUp || envComing || gateHeld) && live,
      reqUp || gateHeld,
    );
    // Each place holds its half until it is fetched.
    _tile(
      _clx,
      _ty,
      true,
      done && _test
          ? _doneInk
          : t3 >= 0
          ? _w1
          : _w8,
      held: t3 < .1,
    );
    _tile(
      _svx,
      _ty,
      false,
      pwFail
          ? p.failure
          : done && _test && s.first == 0
          ? _doneInk
          : t1 >= 0
          ? _w1
          : _w8,
      held:
          t1 < 1.0 &&
          !pwFail &&
          !(waiting && !still && math.sin(clock * 10) > 0),
    );

    // Act 1, step 1: password to encryption key.
    final encIn = _passwordAct(tc, st[0], st[1], live);
    // Step 2: the request climbs to the key server; the padlocked envelope
    // comes down to the stage.
    const upPath = [
      Offset(_kx, _sy - 12),
      Offset(_svx, _sy - 58),
      Offset(_svx, _ty + 24),
    ];
    const downPath = [
      Offset(_svx, _ty + 10),
      Offset(_svx, _sy - 58),
      Offset(_mx, _sy),
    ];
    if (t1 >= .1 && (t1 < .8 || pwFail) && !(pwFail && tf > .9)) {
      var pr = _ease(_progress(t1, .1, .7));
      if (pwFail) pr = 1 - _ease(_progress(tf, .2, .9));
      final at = _point(upPath, _length(upPath) * pr);
      c.drawRect(
        Rect.fromLTWH(at.dx - 3.5, at.dy - 3.5, 7, 7),
        _f(pwFail ? p.failure : _w1),
      );
    }
    final envDown = _ease(_progress(t1, 1.0, 1.5));
    // Step 3: the encryption key goes into the padlock and turns the other
    // way: it opens, the flap too; the vault key is out.
    final encGo = _ease(_progress(t2, .1, .4));
    final kturn = _ease(_progress(t2, .4, .65));
    final unshut = _ease(_progress(t2, .55, .7));
    final lockOut = _progress(t2, .7, .84);
    final unflap = _ease(_progress(t2, .84, 1.1));
    final encBack = _ease(_progress(t2, .7, 1.0));
    final encFade = _progress(t2, .75, 1.05);
    final envOut = _progress(t2, 1.05, 1.3);
    // Act 2, step 4: the vault key steps to the right; the vault comes down
    // from your storage and takes the stage.
    var kSide = _ease(_progress(t3, 0, .5));
    if (s.first == 3) kSide = 1;
    final pv = _ease(_progress(t3, .1, 1.2));
    const vPath = [
      Offset(_clx, _ty + 8),
      Offset(_clx, _sy - 58),
      Offset(_sx, _sy),
    ];
    // Step 5: the vault key goes into the dial and turns it back; the words
    // and their numbers come back; the case opens.
    final kIn = _ease(_progress(t4, .1, .5));
    var turn = _ease(_progress(t4, .5, .85));
    var scr = 1 - _progress(t4, .5, .95);
    var open = _ease(_progress(t4, .85, 1.25));
    if (decFail) {
      turn *= 1 - _ease(_progress(tf, 0, .35));
      scr = 1;
      open = 0;
    }

    // The vault, then the card.
    if (t3 >= .1 && tc < st[5] + .1) {
      final at = _point(vPath, _length(vPath) * pv);
      final shake = decFail && tf < .5 && !still ? math.sin(tf * 60) * 2 : 0.0;
      _vault(
        at.dx + shake,
        at.dy,
        _lerp(.4, _zc, pv),
        a: _progress(t3, .1, .3),
        col: decFail ? p.failure : _w1,
        dial: 1,
        rot: _pi / 2 * (1 - turn),
        scr: scr,
        open: open,
        k: live && scr > 0 && scr < 1 ? (clock * 14).floorToDouble() : 3,
      );
    } else if (tc >= st[5] + .1) {
      // Recover: a register locks on the card and it stays: this is your
      // wallet again.
      // Test: the same register, then the card goes back into its vault.
      final t5 = tc - st[5];
      // The key is gone: the card takes the middle of the dial.
      final x = _lerp(_sx, _mx, _ease(_progress(t5, .1, .7)));
      final rq = _ease(_progress(t5, .1, .7));
      final match = _progress(t5, .7, 1.0);
      final out = done && _test ? 1 - _progress(s.since, 0, .15) : 1.0;
      _phrase(
        x,
        _sy,
        _zc,
        a: done && _test ? 0 : 1,
        col: _w1,
        scan: s.held && live ? (clock * .8) % 1 : 0,
        lit: _landed,
      );
      _alphaScope(out * rq, () {
        _brackets(
          x,
          _sy,
          _lerp(124, 88, rq),
          _lerp(150, 114, rq),
          10,
          _doneInk,
          1.4 + match * 1.2,
        );
        final ticks = Path();
        for (final (dx, dy) in [(0, -1), (0, 1), (-1, 0), (1, 0)]) {
          final r0 = dx != 0 ? 44.0 : 57.0;
          ticks
            ..moveTo(x + dx * (r0 + 2), _sy + dy * (r0 + 2))
            ..lineTo(x + dx * (r0 + 9), _sy + dy * (r0 + 9));
        }
        c.drawPath(ticks, _s(_doneInk, 1));
      });
    }
    // The envelope, then the vault key on its own.
    if (t1 >= 1.0 && !pwFail) {
      if (t2 < 1.3 && envOut < 1) {
        final at = _point(downPath, _length(downPath) * envDown);
        _envelope(
          at.dx,
          at.dy,
          _lerp(.8, 1.3, envDown),
          a: _progress(t1, 1.0, 1.15),
          col: _w1,
          body: 1 - envOut,
          flap: 1 - unflap,
          lock: 1 - lockOut,
          shut: 1 - unshut,
        );
      } else {
        _key(
          _lerp(_lerp(_mx, _kx, kSide), _inx, kIn),
          _sy,
          decFail ? 1 : 1 - _progress(t4, .9, 1.25),
          decFail
              ? p.failure
              : flow == BullVaultFlow.revealKey
              ? _doneInk
              : _w1,
        );
      }
    }
    // The encryption key: outside the envelope, in and out of the padlock,
    // then gone.
    {
      final at = _blend(
        _blend(const Offset(_kx, _sy), _lock, encGo),
        const Offset(_kx + 6, _sy + 4.5),
        encBack,
      );
      _encKey(at.dx, at.dy, encIn * (1 - encFade), kturn, encFade > 0);
    }
    // Rate limited: a hatched plate shuts the lane to the key server; no
    // cross, the password was not judged.
    if (rlFail && tf > .2) {
      const py = 252.0;
      const plate = Rect.fromLTWH(_svx - 16, py - 5, 32, 10);
      c.drawRect(plate, _f(p.background));
      c.drawRect(plate, _s(p.failure, 1.6));
      final hatch = Path();
      for (var x = -12.0; x <= 12; x += 6) {
        hatch
          ..moveTo(_svx + x - 2.5, py + 5)
          ..lineTo(_svx + x + 2.5, py - 5);
      }
      c.drawPath(hatch, _s(p.failure, 1));
    }

    if (done) {
      if (_test) {
        _lockUp();
      } else {
        _flashOn(const Offset(_mx, _sy));
      }
    }
    if (pwFail && !rlFail) {
      _stamp(const Offset(_mx - 10, _sy - 6), 48, still ? 10 : tf - .3);
    }
    if (decFail) {
      _stamp(const Offset(_svx, 284), 48, still ? 10 : tf - .3);
    }
  }
}

/// When the last word of a tested phrase has lit up, in seconds.
const phraseTestLandsAt = .9;

/// The recovery phrase test, passed: its words turn green in order, then the
/// frame closes on the card with a flash.
void paintPhraseTest(
  Canvas canvas,
  Size size, {
  required double elapsed,
  required bool still,
  required PaymentAnimationPalette palette,
}) {
  if (size.isEmpty) return;
  _still = still;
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
    BullPaymentPhase.success,
    0,
    palette,
    const PaymentSceneText(),
    alert: false,
    showLabels: false,
    framed: true,
  );
  final art = _VaultArt(
    canvas,
    palette,
    VaultTimeline(BullVaultFlow.test).scene,
    still,
    const [],
  );
  const x = 168.0, y = 320.0;
  final lit = still ? 1.0 : _progress(elapsed, .2, phraseTestLandsAt);
  final landed = still
      ? 1.0
      : _ease(
          _progress(elapsed, phraseTestLandsAt - .15, phraseTestLandsAt + .1),
        );
  final ink = _mix(palette.foreground, palette.success, landed);
  art._cadran(x, y, .4, .13);
  art._phrase(x, y, 2.6, col: palette.foreground, lit: lit);
  art._brackets(
    x,
    y,
    _lerp(190, 146, landed),
    _lerp(232, 188, landed),
    14,
    ink,
    1.6 + landed,
  );
  _glint(canvas, const Offset(x, y), 150, elapsed - phraseTestLandsAt, palette);
  canvas.restore();
}
