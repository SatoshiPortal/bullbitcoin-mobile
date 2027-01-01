part of '../payment_scenes.dart';

/// When each part of a wallet setup starts to move. The app reports its steps
/// in bursts; each part still waits for the one before it.
final class WalletSetupBeats {
  final _starts = <String, double>{};
  double _free = double.negativeInfinity;

  void observe(
    BullWalletSetupScene scene,
    double time, {
    required bool finished,
  }) {
    if (!scene.secret) {
      _starts.clear();
      _free = double.negativeInfinity;
      return;
    }
    void beat(String key, double length) {
      final start = _starts.putIfAbsent(key, () => math.max(time, _free));
      _free = math.max(_free, start + length);
    }

    beat('secret', .45);
    for (final (i, account) in scene.accounts.indexed) {
      if (account.state.available) {
        final count = scene.accounts.length;
        beat(
          'ready ${account.id}',
          _pieceStart(_firstPiece(i + 1, count)) -
              _pieceStart(_firstPiece(i, count)) +
              // The success lands with the last piece.
              (i == count - 1 ? _pieceTravel - setupImpactAt : 0),
        );
      }
    }
    if (scene.backup == BullSetupBackupState.active ||
        scene.backup == BullSetupBackupState.done) {
      beat('last piece', setupImpactAt);
      beat('light backup', .1);
    }
    if (scene.backup == BullSetupBackupState.done) beat('ready backup', 0);
    if (finished) beat('end', 0);
  }

  double since(String key, double time) => time - (_starts[key] ?? time);
}

/// The pieces of the cube, three to an edge, in the order it is built: from the
/// floor up, and from the back to the front.
final _cubePieces = [
  for (final z in const [-1, 0, 1])
    for (var reach = -2; reach <= 2; reach++)
      for (final x in const [1, 0, -1])
        if ((reach - x).abs() <= 1) (x, reach - x, z),
];

/// How long the pieces take to leave, slowly and then faster, and to arrive.
const _piecesLeave = 1.6, _pieceTravel = .5;

double _pieceStart(int index) =>
    _piecesLeave *
    (1 - math.pow(1 - index / _cubePieces.length, 1.6).toDouble());

/// The first of the pieces that belong to account [index] of [count].
int _firstPiece(int index, int count) =>
    (index * _cubePieces.length / count).ceil();

const _cubeCorners = [
  (-1, -1, -1),
  (1, -1, -1),
  (-1, 1, -1),
  (1, 1, -1),
  (-1, -1, 1),
  (1, -1, 1),
  (-1, 1, 1),
  (1, 1, 1),
];

/// The wallet as a cube held inside a larger one, built like the arch of the
/// app setup: its pieces appear along the edges of the outer cube, gray, and
/// fly in one by one to turn white in their place. The accounts share the
/// pieces, however many there are, and none is named. The backup check closes
/// the outer cube.
void _walletSetup(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  PaymentAnimationPalette p,
  BullWalletSetupScene d,
  double tilt,
  WalletSetupBeats? beats,
) {
  const outer = 82.0, inner = 37.0;
  final terminal = phase == BullPaymentPhase.success;
  double since(String key) => beats?.since(key, time) ?? settledSceneElapsed;
  final entry = _still ? 1.0 : _out(time / .6);
  final lit = terminal
      ? _ease(_progress(e, setupImpactAt - .1, setupImpactAt + .1))
      : 0.0;
  // The two cubes drift against each other, and come to rest at the end.
  final drift = _still
      ? 0.0
      : math.sin(time * 1.1) *
            (terminal ? 1 - _ease(_progress(e, 0, setupImpactAt + .3)) : 1);
  Offset at(double x, double y, double z, double turn) {
    const pitch = .44, distance = 640.0;
    final yaw = .93 + turn + tilt * .05;
    final across = x * math.cos(yaw) - y * math.sin(yaw);
    final along = x * math.sin(yaw) + y * math.cos(yaw);
    final near = along * math.cos(pitch) + z * math.sin(pitch);
    final down = along * math.sin(pitch) - z * math.cos(pitch);
    return const Offset(168, 316) +
        Offset(across, down) * (distance / (distance - near));
  }

  Offset shell((int, int, int) k, [double size = outer]) =>
      at(k.$1 * size, k.$2 * size, k.$3 * size, -.07 * drift);
  Offset core(double x, double y, double z) => at(x, y, z, .11 * drift);

  final backup = d.backup;
  final backupAge =
      backup == BullSetupBackupState.active ||
          backup == BullSetupBackupState.done
      ? since('light backup')
      : -1.0;
  final sealed = backup == BullSetupBackupState.done
      ? _ease(_progress(since('ready backup'), 0, .3))
      : 0.0;

  void shellEdge(
    (int, int, int) from,
    (int, int, int) to,
    double weight, {
    // In front of the finished cube.
    bool faint = false,
  }) {
    final line = [shell(from), shell(to)];
    final middle = Offset.lerp(line[0], line[1], .5) ?? line[0];
    final half = [
      for (final end in line) [middle, end],
    ];
    final ink = backup == BullSetupBackupState.failed
        ? p.failure
        : _mix(
            _alpha(p.foreground, weight + (faint ? .1 : .5) * sealed),
            _alpha(p.success, faint ? .25 : .8),
            lit,
          );
    for (final part in half) {
      _trace(c, part, entry, ink, 1.2 + .4 * sealed);
    }
    if (backupAge > 0 && sealed < 1) {
      final length = _length(line);
      _dashed(
        c,
        line,
        _still ? 0 : (time * 30) % 12 - 12,
        length,
        _alpha(p.foreground, .8 * (1 - sealed)),
        1.4,
        5,
        7,
      );
    }
  }

  void shellEdges({required bool back}) {
    for (final from in _cubeCorners) {
      for (final to in [
        (1, from.$2, from.$3),
        (from.$1, 1, from.$3),
        (from.$1, from.$2, 1),
      ]) {
        if (to == from) continue;
        final behind = from == (-1, -1, -1);
        final before = to == (1, 1, 1);
        if (behind == back) {
          shellEdge(from, to, behind || before ? .2 : .5, faint: before);
        }
      }
    }
  }

  final secretAge = d.secret ? since('secret') : -1.0;
  final accounts = d.accounts;
  final size =
      inner *
      (terminal
          ? 1 +
                .08 *
                    math.sin(
                      math.pi *
                          _progress(e, setupImpactAt - .05, setupImpactAt + .3),
                    )
          : 1);
  final edge = size * 2 / 3;
  const wait = outer - inner / 3;
  final pieces =
      <
        ({
          (double, double, double) at,
          double shown,
          double home,
          double age,
          bool failed,
        })
      >[];
  if (d.secret && accounts.isNotEmpty) {
    for (final (i, k) in _cubePieces.indexed) {
      final at = i * accounts.length ~/ _cubePieces.length;
      final owner = accounts[at];
      final failed = owner.state == BullSetupAccountState.failed;
      final age =
          (owner.state.available ? since('ready ${owner.id}') : 0.0) -
          (_pieceStart(i) - _pieceStart(_firstPiece(at, accounts.length)));
      final home = owner.state.available
          ? _progress(age, 0, _pieceTravel)
          : 0.0;
      // The middle of a side has no edge of its own: it borrows the nearest
      // one, and appears there as it leaves.
      final middle = k.$1.abs() + k.$2.abs() + k.$3.abs() < 2;
      final from = middle
          ? (k.$1 == 0 ? 1 : k.$1, k.$2 == 0 && k.$1 == 0 ? 1 : k.$2, k.$3)
          : k;
      final shown = middle
          ? owner.state.available
                ? _progress(age, 0, .15)
                : 0.0
          : _progress(secretAge, .05 + i * .009, .25 + i * .009);
      final way = _ease(home);
      pieces.add((
        at: (
          _lerp(from.$1 * wait, k.$1 * edge, way),
          _lerp(from.$2 * wait, k.$2 * edge, way),
          _lerp(from.$3 * wait, k.$3 * edge, way),
        ),
        shown: shown,
        home: home,
        age: home < 1 ? -1 : age - _pieceTravel,
        failed: failed,
      ));
    }
    // Back to front.
    double depth((double, double, double) at) => at.$1 + at.$2 + at.$3;
    pieces.sort((a, b) => depth(a.at).compareTo(depth(b.at)));
  }

  void tie((int, int, int) k) {
    final reach = _ease(_progress(secretAge, .15, .45));
    if (reach == 0) return;
    _trace(
      c,
      [core(k.$1 * inner, k.$2 * inner, k.$3 * inner), shell(k)],
      reach,
      _mix(_alpha(p.gray, .45), _alpha(p.success, .5), lit),
      1,
    );
  }

  shellEdges(back: true);
  for (final k in _cubeCorners) {
    if (k != (1, 1, 1)) tie(k);
  }

  if (d.secretState == BullSetupSecretState.ghost ||
      d.secretState == BullSetupSecretState.failed) {
    final ink = d.secretState == BullSetupSecretState.failed
        ? p.failure
        : _alpha(p.foreground, .6);
    for (final from in _cubeCorners) {
      for (final to in [
        (1, from.$2, from.$3),
        (from.$1, 1, from.$3),
        (from.$1, from.$2, 1),
      ]) {
        if (to == from) continue;
        _dash(c, [
          core(from.$1 * inner, from.$2 * inner, from.$3 * inner),
          core(to.$1 * inner, to.$2 * inner, to.$3 * inner),
        ], ink);
      }
    }
  }

  for (final piece in pieces) {
    if (piece.shown == 0) continue;
    final half = edge / 2 * _out(piece.shown);
    final (x, y, z) = piece.at;
    // A waiting piece moves with the outer cube, a set one with the inner.
    final turn = _lerp(-.07, .11, _ease(piece.home)) * drift;
    Offset v(int i, int j, int l) =>
        at(x + i * half, y + j * half, z + l * half, turn);
    // Gray on its way, white once it is set.
    final white = _ease(_progress(piece.home, .75, 1));
    final body = _mix(p.gray, _mix(p.foreground, p.success, lit), white);
    for (final (face, light) in [
      ([v(-1, -1, 1), v(1, -1, 1), v(1, 1, 1), v(-1, 1, 1)], 1.0),
      ([v(-1, 1, -1), v(1, 1, -1), v(1, 1, 1), v(-1, 1, 1)], .78),
      ([v(1, -1, -1), v(1, 1, -1), v(1, 1, 1), v(1, -1, 1)], .55),
    ]) {
      final fill = _mix(
        p.background,
        body,
        light * (piece.failed ? .12 : _lerp(.4, 1, white)),
      );
      _face(c, face, _alpha(fill, piece.shown));
      _line(
        c,
        [...face, face.first],
        piece.failed
            ? p.failure
            : _alpha(_mix(p.gray, p.background, white), piece.shown),
        1.2,
      );
    }
  }
  // Each piece glows as it is set, over the ones around it.
  for (final piece in pieces) {
    if (_still || piece.age < 0 || piece.age >= .3) continue;
    final (x, y, z) = piece.at;
    _setupGlow(c, core(x, y, z), 22, p.foreground, .4 * (1 - piece.age / .3));
  }
  tie((1, 1, 1));
  shellEdges(back: false);

  const middle = Offset(168, 316);
  if (terminal) _glint(c, middle, 120, e - setupImpactAt, p);
  if (d.fault && backup != BullSetupBackupState.failed) {
    _cross(c, middle, p.failure, 7);
  } else if (backup == BullSetupBackupState.failed) {
    _cross(c, shell((1, 1, -1)), p.failure, 6);
  }
}
