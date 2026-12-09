part of '../payment_scenes.dart';

void _section(Canvas c, List<Offset> quad, Color ink, double elapsed) {
  for (var i = 1; i <= 6; i++) {
    final t = i / 7;
    final start = Offset.lerp(quad[0], quad[3], t) ?? quad[0];
    final end = Offset.lerp(quad[1], quad[2], t) ?? quad[1];
    _trace(
      c,
      [start, end],
      _out(_progress(elapsed, (i - 1) * .035, (i - 1) * .035 + .17)),
      ink,
      1,
    );
  }
}

Offset _iso(double x, double y, double z) =>
    Offset(168 + .8660254 * (y - x), 362 + .5 * (x + y) - z);

void _walletSetup(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  PaymentAnimationPalette p,
  _Steps s,
  BullWalletSetupScene d,
  double tilt,
  BullSetupScene? previous,
) {
  final prior = previous is BullWalletSetupScene ? previous : null;
  final moving =
      !_still &&
      phase != BullPaymentPhase.success &&
      !d.fault &&
      s.currentState != BullPaymentStepState.held;
  final entry = moving ? _out(time / .6) : 1.0;
  final structure = _alpha(p.foreground, .7);
  Offset wall(int side, double u, double z) =>
      (side == 0 ? _iso(u, 0, z) : _iso(0, u, z)).translate(-3 * tilt, 0);
  Offset solid(double x, double y, double z) =>
      _iso(x, y, z).translate(5 * tilt, -7);
  final origin = wall(0, 0, 0);
  final terminal = phase == BullPaymentPhase.success;
  final newlyReady =
      d.wallet && prior != null && !prior.wallet && moving && !terminal;
  final post = newlyReady ? _ease(_progress(e, 0, .42)) : 1.0;
  for (var side = 0; side < 2; side++) {
    _trace(
      c,
      [wall(side, 0, 176), wall(side, 124, 176), wall(side, 124, 0)],
      entry,
      _alpha(p.foreground, .2),
      1,
    );
    _trace(
      c,
      [origin, wall(side, 124, 0)],
      entry,
      d.wallet ? structure : _alpha(p.gray, .7),
      1.4,
    );
    for (var u = 12.0; u <= 124 * entry; u += 12) {
      _line(
        c,
        [wall(side, u, 0), wall(side, u, u % 24 == 0 ? 6 : 3)],
        _alpha(p.gray, .6),
        1,
      );
    }
  }
  _trace(c, [origin, wall(0, 0, 176)], entry, p.gray, 1.3);
  if (d.wallet) _trace(c, [origin, wall(0, 0, 176)], post, p.foreground, 1.6);
  for (var z = 16.0; z < 176 * entry; z += 16) {
    _line(
      c,
      [wall(0, 4, z), wall(0, 0, z), wall(1, 4, z)],
      _alpha(p.gray, .55),
      1,
    );
  }
  final crowded =
      d.accounts.length > 2 || d.accounts.any((a) => a.label.length > 10);
  for (final (i, account) in d.accounts.indexed) {
    final side = i % 2;
    final state = account.state;
    final before = prior?.accounts
        .where((a) => a.id == account.id)
        .firstOrNull
        ?.state;
    final ready = state == BullSetupAccountState.ready,
        creating = state == BullSetupAccountState.creating;
    final failed = state == BullSetupAccountState.failed;
    final accent = account.accent.resolve(p);
    final tier = i ~/ 2;
    final z = d.accounts.length > 2 ? 145.0 - tier * 71 : 134.0;
    final h = d.accounts.length > 2 ? 27.0 : 36.0;
    final view = [
      wall(side, 82, z + h),
      wall(side, 60.8, z),
      wall(side, 82, z - h),
      wall(side, 103.2, z),
    ];
    final top = view[0], bottom = view[2];
    // Rays leave the near silhouette, never the interior of the sealed solid.
    final sourceTop = solid(60, 60, 162), sourceBottom = solid(104, 104, 118);
    if (!failed && (creating || ready) && d.secret) {
      for (final ray in [
        [sourceTop, top],
        [sourceBottom, bottom],
      ]) {
        final distance = _length(ray);
        const offset = 0.0;
        for (var start = -offset; start < distance; start += creating ? 7 : 5) {
          final end = math.min(distance, start + (creating ? 4 : 1));
          if (end > 0) {
            _line(
              c,
              [_point(ray, math.max(0, start)), _point(ray, end)],
              _alpha(accent, creating ? 0.85 : .38),
              1,
            );
          }
        }
      }
    }
    final outline = [...view, top];
    if (state == BullSetupAccountState.absent) {
      _dashed(c, outline, 0, _length(outline), _alpha(p.gray, .48), 1, 1, 4);
    } else {
      _face(c, view, p.background);
      final age = ready && before == BullSetupAccountState.creating && moving
          ? e
          : 3.0;
      _line(
        c,
        outline,
        failed
            ? p.failure
            : creating
            ? _alpha(accent, .55)
            : p.foreground,
        ready
            ? 1.5 + 1 - _out(age / .38)
            : failed
            ? 1.6
            : 1,
      );
      if (failed) {
        _cross(c, wall(side, 82, z), p.failure, 5);
      } else if (!creating) {
        _section(c, view, _alpha(accent, .75), age);
      }
    }
    final at = Offset(side == 0 ? 42 : 294, crowded ? view.first.dy - 3 : 238);
    _text(
      c,
      crowded ? '${i + 1}' : account.label,
      at,
      failed
          ? p.failure
          : creating || ready
          ? accent
          : p.gray,
      align: side == 0 ? _Align.left : _Align.right,
    );
  }
  if (crowded) {
    for (final (i, a) in d.accounts.indexed) {
      _text(
        c,
        '${i + 1} · ${a.label}',
        Offset(i.isEven ? 100 : 236, 425.0 + (i ~/ 2) * 16),
        a.state == BullSetupAccountState.failed
            ? p.failure
            : a.accent.resolve(p),
        size: 11,
        align: _Align.center,
        width: 120,
      );
    }
  }
  if (d.backup != BullSetupBackupState.none) {
    final floor = [
      _iso(61, 61, 0),
      _iso(61, 103, 0),
      _iso(103, 103, 0),
      _iso(103, 61, 0),
    ];
    final active = d.backup == BullSetupBackupState.active,
        failed = d.backup == BullSetupBackupState.failed;
    if (!failed) {
      final progress = active && moving ? _ease(_progress(e, 0, .35)) : 1.0;
      for (final ray in [
        [solid(104, 60, 118), floor[3]],
        [solid(60, 104, 118), floor[1]],
      ]) {
        _dashed(
          c,
          ray,
          0,
          _length(ray) * progress,
          _alpha(p.gray, active ? 0.85 : .45),
          1,
          active ? 4 : 1,
          4,
        );
      }
    }
    _face(c, floor, p.background);
    _line(
      c,
      [...floor, floor.first],
      failed ? p.failure : _alpha(p.foreground, active ? 0.5 : 1),
      failed || !active ? 1.5 : 1,
    );
    if (failed) {
      _cross(c, _iso(82, 82, 0), p.failure, 5);
    } else if (!active) {
      _section(c, floor, _alpha(p.gray, .7), moving ? e : 3);
    }
    _text(c, d.backupLabel, const Offset(211, 452), p.foreground, width: 83);
  }
  // All orientations retain the same three planar quadrilaterals. Tilt translates
  // the solid relative to the walls; it cannot collapse a face to an apex.
  if (d.secretState != BullSetupSecretState.absent || d.wallet) {
    const a = 60.0, b = 104.0, lo = 118.0, hi = 162.0;
    final ghost = !d.secret && !d.wallet;
    final age = d.secret && prior?.secret == false && moving ? e : 3.0;
    for (final face in [
      [solid(a, a, hi), solid(b, a, hi), solid(b, b, hi), solid(a, b, hi)],
      [solid(b, a, hi), solid(b, b, hi), solid(b, b, lo), solid(b, a, lo)],
      [solid(a, b, hi), solid(b, b, hi), solid(b, b, lo), solid(a, b, lo)],
    ]) {
      _face(c, face, p.background);
      final outline = [...face, face.first];
      if (ghost) {
        _dash(c, outline, p.gray);
      } else {
        _line(c, outline, structure, 1.5);
      }
    }
    if (!ghost) {
      for (var k = 1; k <= 6; k++) {
        final u = a + (b - a) * k / 7;
        _trace(
          c,
          [solid(b, u, hi - 4), solid(b, u, lo + 4)],
          _out(_progress(age, .18 + k * .03, .22 + k * .03)),
          _alpha(p.gray, .62),
          1,
        );
      }
    }
    if (d.secretState == BullSetupSecretState.failed) {
      _cross(c, solid(82, 82, 162), p.failure, 5);
    }
  }
  if (!d.valid) {
    _cross(c, origin, p.failure, 6);
    return;
  }
  final mark = [
    origin.translate(0, -8),
    origin.translate(8, 0),
    origin.translate(0, 8),
    origin.translate(-8, 0),
  ];
  _face(
    c,
    mark,
    d.wallet
        ? _mix(
            p.background,
            p.foreground,
            newlyReady ? _out(_progress(e, .42, .54)) : 1,
          )
        : p.background,
  );
  _line(c, [...mark, mark.first], d.wallet ? p.foreground : p.gray, 1.4);
  _text(
    c,
    d.walletLabel,
    origin.translate(0, 26),
    d.wallet ? p.foreground : p.gray,
    align: _Align.center,
  );
  if (terminal) _smallSuccess(c, const Offset(272, 198));
}
