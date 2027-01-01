import 'dart:math' as math;
import 'dart:ui';

import '../../generated/l10n/bull_ui_localizations.dart';
import '../theme/payment_animation_palette.dart';
import 'bull_payment_progress.dart';
import 'payment_node_layout.dart';
import 'recoverbull/vault_timeline.dart';

part 'ark/ark_exit_scene.dart';
part 'ark/ark_scene.dart';
part 'exchange/exchange_glyphs.dart';
part 'exchange/exchange_scene.dart';
part 'onboarding/app_setup_scene.dart';
part 'onboarding/setup_placement.dart';
part 'onboarding/wallet_setup_scene.dart';
part 'payment/bitcoin_scene.dart';
part 'payment/lightning_scene.dart';
part 'payment/liquid_scene.dart';
part 'payment/swap_scene.dart';
part 'recoverbull/onion_scene.dart';
part 'recoverbull/vault_scene.dart';

/// The diagram played for a payment. [boltz] stages a swap through Boltz
/// (lockup, counter-lockup, claim).
///
/// [arkExit] draws an Ark unilateral exit: the round tree unrolls to the
/// chain, a timelock runs, then the claim lands on the base line.
///
/// [exchange] draws an Exchange order (Buy, Sell, Pay or order swap) through
/// Bull; it takes a [BullExchangeScene] in its progress.
enum BullPaymentNetwork {
  bitcoin,
  lightning,
  liquid,
  ark,
  boltz,
  arkExit,
  exchange,
  appSetup,
  walletSetup;

  bool get isSetup => this == appSetup || this == walletSetup;
}

enum BullPaymentPhase { initiated, sending, success, failed }

// The ticker, live painter and catalogue all stop at the same setup pose.
const settledSceneElapsed = 3.0;
const setupImpactAt = .4;

bool setupSettled(
  BullPaymentNetwork network,
  BullPaymentPhase phase,
  double elapsed,
) {
  if (!network.isSetup) return false;
  if (phase == BullPaymentPhase.failed) return true;
  final end = network == BullPaymentNetwork.appSetup
      ? _appSetupSuccessDuration
      : setupImpactAt + .5;
  return phase == BullPaymentPhase.success && elapsed >= end;
}

/// Step progress as seen by the painter. Without caller steps ([tracked]
/// false) the scenes keep their decorative behaviour over three nominal steps.
class _Steps {
  final int count;
  final int done;
  final int? failed;
  final int? skipped;
  final BullPaymentRefund? refund;
  final List<String> labels;
  final bool tracked;
  final BullPaymentStepState currentState;

  const _Steps._(
    this.count,
    this.done,
    this.failed,
    this.skipped,
    this.refund,
    this.labels,
    this.tracked,
    this.currentState,
  );

  factory _Steps.of(
    BullPaymentPhase phase,
    int stepCount,
    int completed,
    int? failedAt,
    int? skippedAt,
    BullPaymentRefund? refund,
    List<String> labels,
    BullPaymentStepState currentState,
  ) {
    final tracked = stepCount > 0;
    final count = tracked ? stepCount : 3;
    final success = phase == BullPaymentPhase.success;
    final done = success
        ? count
        : tracked
        ? completed.clamp(0, count)
        : 0;
    // A failed step is marked in any phase: a swap whose funds are refundable
    // stays in progress but shows where it failed.
    final failed = failedAt != null
        ? failedAt.clamp(0, count - 1)
        : phase == BullPaymentPhase.failed
        ? done.clamp(0, count - 1)
        : null;
    final skipped = skippedAt == null || skippedAt >= count ? null : skippedAt;
    return _Steps._(
      count,
      done,
      failed,
      skipped,
      refund,
      labels,
      tracked,
      currentState,
    );
  }

  /// Whether the payment stopped, or waits on something else.
  bool get halted =>
      failed != null || currentState == BullPaymentStepState.held;

  /// Nothing of the payment has been seen yet.
  bool get waiting => currentState == BullPaymentStepState.waiting;

  String label(int i) => i >= 0 && i < labels.length ? labels[i] : '';

  /// Role of node [i] for the scenes that draw one node per step.
  _NodeState node(int i, BullPaymentPhase phase) {
    if (failed == i) return _NodeState.failed;
    // Two statuses follow a failure that is refunded: under way, then done.
    if (failed case final at? when refund != null && i > at) {
      return refund == BullPaymentRefund.done
          ? (i == at + 1 ? _NodeState.done : _NodeState.settled)
          : i == at + 1
          ? _NodeState.awaited
          : _NodeState.later;
    }
    if (skipped == i) return _NodeState.skipped;
    // The terminal status is the only green one.
    if (tracked && phase == BullPaymentPhase.success && i == count - 1) {
      return _NodeState.confirmed;
    }
    if (i < done) return _NodeState.done;
    if (i == done && failed == null && phase != BullPaymentPhase.success) {
      return switch (currentState) {
        BullPaymentStepState.waiting => _NodeState.later,
        BullPaymentStepState.active => _NodeState.awaited,
        BullPaymentStepState.broadcast => _NodeState.broadcast,
        BullPaymentStepState.held => _NodeState.held,
      };
    }
    return _NodeState.later;
  }

  double get fraction => done / count;

  /// Whether stage [stage] (0-based) of [stages] equal stages is complete.
  bool reached(int stage, int stages) => done * stages >= (stage + 1) * count;

  /// The stage of [stages] holding the failed step.
  int failedStage(int stages) {
    final index = failed;
    if (index == null) return 0;
    return (index * stages ~/ count).clamp(0, stages - 1);
  }
}

enum _NodeState {
  done,
  awaited,
  broadcast,
  held,
  confirmed,
  later,
  failed,
  settled,
  skipped,
}

/// Texts the painter draws: the network descriptor (top left), the status tag
/// (top right) and the per-step labels. All translated by the caller.
class PaymentSceneText {
  final String descriptor;
  final String tag;
  final List<String> steps;

  /// Captions of the two ends of an Exchange order scene, source first.
  final List<String> ends;

  const PaymentSceneText({
    this.descriptor = '',
    this.tag = '',
    this.steps = const [],
    this.ends = const [],
  });

  /// Resolves the descriptor and the status tag: a caller [descriptor]
  /// overrides the network's own (for example "EXCHANGE // ORDER" on a
  /// destination-network scene); the caller's [statusTag]
  /// when given, otherwise a direction-aware word for [phase] (Receiving,
  /// never Sending, when incoming).
  factory PaymentSceneText.resolve(
    BullUiLocalizations l10n, {
    required BullPaymentNetwork network,
    required BullPaymentPhase phase,
    required BullPaymentDirection direction,
    String? statusTag,
    String? descriptor,
    List<String> steps = const [],
    BullExchangeScene? exchange,
  }) {
    final incoming = direction == BullPaymentDirection.incoming;
    final exiting = network == BullPaymentNetwork.arkExit;
    final fallback = network.isSetup
        ? ''
        : switch (phase) {
            BullPaymentPhase.initiated => l10n.paymentTagPreparing,
            BullPaymentPhase.sending =>
              exiting
                  ? l10n.paymentTagExiting
                  : incoming
                  ? l10n.paymentTagReceiving
                  : l10n.paymentTagSending,
            BullPaymentPhase.success =>
              exiting
                  ? l10n.paymentTagExited
                  : incoming
                  ? l10n.paymentTagReceived
                  : l10n.paymentTagSent,
            BullPaymentPhase.failed => l10n.paymentTagFailed,
          };
    return PaymentSceneText(
      descriptor: network.isSetup
          ? ''
          : descriptor != null && descriptor.isNotEmpty
          ? descriptor
          : switch (network) {
              BullPaymentNetwork.appSetup ||
              BullPaymentNetwork.walletSetup => '',
              BullPaymentNetwork.bitcoin => l10n.paymentNetworkBitcoin,
              BullPaymentNetwork.lightning => l10n.paymentNetworkLightning,
              BullPaymentNetwork.liquid => l10n.paymentNetworkLiquid,
              BullPaymentNetwork.ark => l10n.paymentNetworkArk,
              BullPaymentNetwork.arkExit => l10n.paymentNetworkArkExit,
              BullPaymentNetwork.boltz => l10n.paymentNetworkBoltz,
              BullPaymentNetwork.exchange => l10n.paymentNetworkExchange,
            },
      tag: network.isSetup
          ? ''
          : statusTag == null || statusTag.isEmpty
          ? fallback
          : statusTag,
      steps: steps,
      ends: exchange == null ? const [] : _exchangeCaptions(l10n, exchange),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PaymentSceneText &&
      other.descriptor == descriptor &&
      other.tag == tag &&
      other.steps.length == steps.length &&
      [for (var i = 0; i < steps.length; i++) steps[i] == other.steps[i]]
          .every((same) => same) &&
      other.ends.length == ends.length &&
      [for (var i = 0; i < ends.length; i++) ends[i] == other.ends[i]]
          .every((same) => same);

  @override
  int get hashCode =>
      Object.hash(descriptor, tag, Object.hashAll(steps), Object.hashAll(ends));
}

/// Set while painting the still (reduced-motion) pose: no travelling comets or
/// dots, whose frozen position would read as an unexplained mark.
bool _still = false;

/// Values that ease between observed steps, kept from one frame to the next. A
/// first frame, a still pose or a jump in time shows the settled value.
class _SceneMotion {
  final _values = <String, double>{};
  double? _time;
  double _dt = 0;
  bool _settle = true;

  void advance(double time) {
    final last = _time;
    _time = time;
    _dt = last == null ? 0 : time - last;
    _settle = _still || last == null || _dt < 0 || _dt > .5;
  }

  /// Moves the value of [key] toward [target], [rate] per second.
  double ease(String key, double target, double rate) {
    final from = _values[key];
    return _values[key] = _settle || from == null
        ? target
        : from + (target - from) * (1 - math.exp(-_dt * rate));
  }
}

/// Renders the reference diagrams in the 336 × 696 canvas coordinate space.
class PaymentScenes {
  final _motion = _SceneMotion();

  void paint(
    Canvas canvas,
    Size size, {
    required BullPaymentNetwork network,
    required BullPaymentPhase phase,
    required double elapsed,
    required double time,
    required double roll,
    required double springRoll,
    required PaymentAnimationPalette palette,
    BullPaymentDirection direction = BullPaymentDirection.outgoing,
    int stepCount = 0,
    int completed = 0,
    int? failedAt,
    int? skippedAt,
    BullPaymentRefund? refund,
    BullPaymentStepState currentState = BullPaymentStepState.active,
    double? currentFraction,
    BullSetupScene? setup,
    BullSetupScene? previousSetup,
    WalletSetupBeats? setupBeats,
    BullExchangeScene? exchange,
    BullSwapRoute? swapRoute,
    Image? exchangeMark,
    PaymentSceneText text = const PaymentSceneText(),
    bool reduced = false,
    bool framed = false,
    double? sentElapsed,
  }) {
    if (size.isEmpty) return;
    _still = reduced;
    _motion.advance(time);
    final steps = _Steps.of(
      phase,
      stepCount,
      completed,
      failedAt,
      skippedAt,
      refund,
      text.steps,
      currentState,
    );
    final incoming = direction == BullPaymentDirection.incoming;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawColor(palette.background, BlendMode.srcOver);
    final sceneHeight = framed ? 302.0 : 696.0;
    final scale = math.min(size.width / 336, size.height / sceneHeight);
    canvas.translate(
      (size.width - 336 * scale) / 2,
      (size.height - sceneHeight * scale) / 2 - (framed ? 169 * scale : 0),
    );
    canvas.scale(scale);
    final gx = math.sin(roll);
    final gy = math.cos(roll);
    _chrome(
      canvas,
      phase,
      gx,
      palette,
      text,
      showLabels: !framed && !network.isSetup,
      framed: framed,
      alert: setup?.fault == true,
    );
    switch (network) {
      case BullPaymentNetwork.appSetup:
      case BullPaymentNetwork.walletSetup:
        canvas.save();
        final placement = _SetupPlacement(
          canvas,
          '$network|${size.width}|${size.height}|${setup.hashCode}',
        );
        _setupPlacement[canvas] = placement;
        final tilt =
            reduced ||
                setup?.fault == true ||
                currentState == BullPaymentStepState.held
            ? 0.0
            : gx.clamp(-.35, .35);
        if (network == BullPaymentNetwork.appSetup &&
            setup is BullAppSetupScene) {
          _appSetup(
            canvas,
            phase,
            elapsed,
            time,
            palette,
            steps,
            setup,
            tilt,
            previousSetup,
          );
        } else if (network == BullPaymentNetwork.walletSetup &&
            setup is BullWalletSetupScene) {
          _walletSetup(
            canvas,
            phase,
            elapsed,
            time,
            palette,
            setup,
            tilt,
            setupBeats,
          );
        } else {
          assert(false, 'Setup network requires matching setup scene details.');
          _cross(canvas, const Offset(168, 322), palette.failure, 6);
        }
        _setupPlacement[canvas] = null;
        placement.finish(canvas, phase, elapsed, palette, steps);
        canvas.restore();
      case BullPaymentNetwork.bitcoin:
        _bitcoin(
          canvas,
          phase,
          elapsed,
          time,
          gx,
          springRoll,
          palette,
          steps,
          incoming,
          sentElapsed,
        );
      case BullPaymentNetwork.lightning:
        _lightning(
          canvas,
          phase,
          elapsed,
          time,
          gx,
          springRoll,
          palette,
          steps,
          incoming,
          sentElapsed,
        );
      case BullPaymentNetwork.liquid:
        _liquid(
          canvas,
          phase,
          elapsed,
          time,
          springRoll,
          palette,
          steps,
          incoming,
          sentElapsed,
        );
      case BullPaymentNetwork.ark:
        _ark(
          canvas,
          phase,
          elapsed,
          time,
          gx,
          gy,
          springRoll,
          palette,
          steps,
          incoming,
        );
      case BullPaymentNetwork.boltz:
        if (swapRoute != null) {
          _swap(
            canvas,
            phase,
            elapsed,
            time,
            gx,
            springRoll,
            palette,
            steps,
            incoming,
            swapRoute,
            sentElapsed,
            _motion,
          );
        }
      case BullPaymentNetwork.exchange:
        _exchange(
          canvas,
          phase,
          elapsed,
          time,
          gx,
          springRoll,
          palette,
          steps,
          incoming,
          exchange,
          text.ends,
          exchangeMark,
          sentElapsed,
          _motion,
        );
      case BullPaymentNetwork.arkExit:
        _arkExit(
          canvas,
          phase,
          elapsed,
          time,
          gx,
          palette,
          steps,
          currentFraction,
        );
    }
    canvas.restore();
  }
}

double _progress(double v, double a, double b) =>
    ((v - a) / (b - a)).clamp(0.0, 1.0);
double _ease(double t) {
  t = t.clamp(0.0, 1.0);
  return t < .5 ? 2 * t * t : 1 - math.pow(-2 * t + 2, 2) / 2;
}

double _out(double t) => 1 - math.pow(1 - t.clamp(0.0, 1.0), 3).toDouble();
double _lerp(double a, double b, double t) => a + (b - a) * t;
Color _alpha(Color c, double a) => c.withValues(alpha: a.clamp(0.0, 1.0));
Paint _fill(Color c) => Paint()..color = c;
Paint _stroke(Color c, double width) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.butt
  ..strokeJoin = StrokeJoin.miter;
void _line(Canvas c, List<Offset> points, Color color, double width) {
  if (points.isEmpty) return;
  _setupPlacement[c]?.stroke(c, points, width);
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (final p in points.skip(1)) {
    path.lineTo(p.dx, p.dy);
  }
  c.drawPath(path, _stroke(color, width));
}

enum _Align { left, right, center }

void _text(
  Canvas c,
  String text,
  Offset at,
  Color color, {
  double size = 10,
  bool right = false,
  _Align align = _Align.left,
  double width = 120,
}) {
  if (text.isEmpty) return;
  final setup = _setupPlacement[c];
  if (setup != null) {
    setup.label(c, text, at, color, size, right ? _Align.right : align, width);
    return;
  }
  final builder =
      ParagraphBuilder(
          ParagraphStyle(
            fontFamily: 'League Spartan',
            fontSize: size,
            fontWeight: FontWeight.w700,
            maxLines: 1,
            ellipsis: '…',
          ),
        )
        ..pushStyle(TextStyle(color: color))
        ..addText(text);
  final paragraph = builder.build()..layout(ParagraphConstraints(width: width));
  final mode = right ? _Align.right : align;
  final dx = switch (mode) {
    _Align.left => 0.0,
    _Align.right => paragraph.longestLine,
    _Align.center => paragraph.longestLine / 2,
  };
  c.drawParagraph(paragraph, Offset(at.dx - dx, at.dy - size));
}

/// A step node: done is solid white, the status that ends a payment well solid
/// green, awaited and broadcast a pulsing white square with a halo, held a grey
/// outline with a dot, later a grey outline, failed solid red, skipped grey
/// struck through.
void _node(
  Canvas c,
  Offset at,
  _NodeState node,
  PaymentAnimationPalette p,
  double pulse, {
  double size = 10,
}) {
  final state = switch (node) {
    _NodeState.broadcast => _NodeState.awaited,
    _NodeState.confirmed => _NodeState.settled,
    _ => node,
  };
  final box = Rect.fromCenter(center: at, width: size, height: size);
  c.drawRect(
    box,
    _fill(switch (state) {
      _NodeState.done => p.foreground,
      _NodeState.awaited => _alpha(p.foreground, .35 + .65 * pulse),
      _NodeState.failed => p.failure,
      _NodeState.settled => p.success,
      _ => p.background,
    }),
  );
  if (state == _NodeState.awaited) {
    c.drawRect(box.inflate(3.5), _stroke(_alpha(p.foreground, pulse * .5), 1));
  }
  if (state == _NodeState.held) {
    c.drawRect(
      Rect.fromCenter(center: at, width: 3, height: 3),
      _fill(_alpha(p.gray, .95)),
    );
  }
  c.drawRect(
    box,
    _stroke(switch (state) {
      _NodeState.done || _NodeState.awaited => p.foreground,
      _NodeState.later => _alpha(p.gray, .7),
      _NodeState.failed => p.failure,
      _NodeState.settled => p.success,
      _ => _alpha(p.gray, .9),
    }, state == _NodeState.awaited ? 2 : 1.5),
  );
  if (state == _NodeState.skipped) {
    _line(
      c,
      [
        at + Offset(-size / 2 - 3, size / 2 + 3),
        at + Offset(size / 2 + 3, -size / 2 - 3),
      ],
      _alpha(p.gray, .95),
      1.5,
    );
  }
}

/// Draws a label into a box chosen by the layout (see `payment_node_layout`).
void _labelBox(
  Canvas c,
  String label,
  Rect box,
  PaymentLabelSide side,
  _NodeState state,
  PaymentAnimationPalette p,
  double pulse,
) {
  if (box.isEmpty) return;
  // reference-oled.html lblBox: done, confirmed, failed and held are white,
  // the current step pulses white between .45 and 1, the rest is grey.
  final breathing = _still
      ? 1.0
      : .45 + .55 * (.5 + .5 * ((pulse - .55) / .45).clamp(-1.0, 1.0));
  final color = switch (state) {
    _NodeState.done ||
    _NodeState.confirmed ||
    _NodeState.held ||
    _NodeState.settled ||
    _NodeState.failed => p.foreground,
    _NodeState.broadcast ||
    _NodeState.awaited => _alpha(p.foreground, breathing),
    _NodeState.later || _NodeState.skipped => _alpha(p.gray, .9),
  };
  final (x, align) = switch (side) {
    PaymentLabelSide.above ||
    PaymentLabelSide.below => (box.center.dx, _Align.center),
    PaymentLabelSide.right => (box.left, _Align.left),
    PaymentLabelSide.left => (box.right, _Align.right),
  };
  final upper = label.toUpperCase();
  // A label that does not fit its box shrinks to a floor of 6.5 px before it
  // is ellipsized.
  var size = 9.0;
  while (size > 6.5 && paymentTextWidth(upper, size) > box.width + 2) {
    size -= .5;
  }
  _text(
    c,
    upper,
    Offset(x, box.bottom),
    color,
    size: size,
    align: align,
    width: box.width + 2,
  );
}

void _chrome(
  Canvas c,
  BullPaymentPhase phase,
  double gx,
  PaymentAnimationPalette p,
  PaymentSceneText text, {
  required bool alert,
  bool showLabels = true,
  bool framed = false,
}) {
  final grid = Path();
  for (var x = gx * 10; x < 336; x += 24) {
    grid.moveTo(x + .5, 0);
    grid.lineTo(x + .5, 696);
  }
  for (var y = 0.0; y < 696; y += 24) {
    grid.moveTo(0, y + .5);
    grid.lineTo(336, y + .5);
  }
  final left = framed ? 22.0 : 34.0;
  final right = 336 - left;
  // The grid fills the frame between the corners, whichever the scene draws.
  c.save();
  c.clipRect(Rect.fromLTRB(left, 170, right, 470));
  c.drawPath(grid, _stroke(p.grid, 1));
  c.restore();
  final corners = [
    (left, 170.0, 1.0, 1.0),
    (right, 170.0, -1.0, 1.0),
    (left, 470.0, 1.0, -1.0),
    (right, 470.0, -1.0, -1.0),
  ];
  for (var i = 0; i < corners.length; i++) {
    final (x, y, sx, sy) = corners[i];
    _line(
      c,
      [Offset(x, y + sy * 18), Offset(x, y), Offset(x + sx * 18, y)],
      i == 3 && alert ? p.failure : _alpha(p.foreground, .55),
      2,
    );
  }
  if (!showLabels) return;
  _text(
    c,
    text.descriptor.toUpperCase(),
    const Offset(34, 162),
    _alpha(p.gray, .9),
    width: 150,
  );
  _text(
    c,
    text.tag.toUpperCase(),
    const Offset(302, 162),
    _alpha(p.gray, .9),
    align: _Align.right,
    width: 130,
  );
}

enum _BadgeKind { ok, refund, fail }

/// A success is a green tick; a refunded swap a white return arrow (nothing
/// was lost); a failure with nothing to recover a red cross. A refund that is
/// still available is not terminal: no badge. Only the Ark scenes stamp one,
/// and the vault scene for a failure.
_BadgeKind? _badgeKind(BullPaymentPhase phase, _Steps s) => switch (phase) {
  BullPaymentPhase.success => _BadgeKind.ok,
  BullPaymentPhase.failed => switch (s.refund) {
    BullPaymentRefund.done => _BadgeKind.refund,
    BullPaymentRefund.available => null,
    null => _BadgeKind.fail,
  },
  _ => null,
};

/// When a payment that stopped is marked, in every network's drawing.
const paymentFailureAt = 1.4;

/// When a payment that failed gives way, after its last attempt.
const _faultAt = .35;

/// The point where a payment broke: sparks fly off once, two short relapses
/// follow, and four red corners close in on it, as the frame's do around the
/// scene. [settled] shows the corners only.
void _fault(
  Canvas c,
  Offset at,
  double e,
  PaymentAnimationPalette p, {
  bool settled = false,
  double reach = 13,
}) {
  final still = _still || settled;
  final since = e - _faultAt;
  if (since < 0 && !still) return;
  final closing = still ? 1.0 : _out(_progress(since, 0, .35));
  final half = _lerp(reach * 2, reach, closing);
  for (final sx in [-1.0, 1.0]) {
    for (final sy in [-1.0, 1.0]) {
      final corner = at + Offset(sx * half, sy * half);
      _line(
        c,
        [corner - Offset(sx * 5, 0), corner, corner - Offset(0, sy * 5)],
        _alpha(p.failure, closing),
        1.5,
      );
    }
  }
  if (still) return;
  for (final (k, start) in const [0.0, .3, .75].indexed) {
    final age = since - start;
    if (age < 0 || age >= .3) continue;
    _burst(c, at, 5 + k * 4, age, p.failure);
    if (k == 0) _burst(c, at, 23, age, p.foreground);
  }
}

/// A line that carried the payment up to [breakAt] and snapped there: red to
/// the break, then a gap, then a dead end hanging loose. In a refund only the
/// last stretch is red, the rest being the way home.
void _snapped(
  Canvas c,
  List<Offset> points,
  double breakAt,
  double e,
  PaymentAnimationPalette p, {
  BullPaymentRefund? refund,
}) {
  final still = _still || refund == BullPaymentRefund.done;
  final t = still ? 1.0 : _progress(e, _faultAt, _faultAt + .25);
  final length = _length(points);
  final flicker = still || t <= 0 || t >= 1 || math.sin(e * 60) > 0 ? 1.0 : .3;
  final redFrom = refund == null ? 0.0 : math.max(0.0, breakAt - 30);
  if (redFrom > 0) {
    _traceTo(c, points, redFrom, _alpha(p.foreground, _lerp(.95, .4, t)), 2);
  }
  _line(
    c,
    [
      for (var d = redFrom; d < breakAt; d += 3) _point(points, d),
      _point(points, breakAt),
    ],
    _alpha(t > 0 ? p.failure : p.foreground, .95 * flicker),
    2.5,
  );
  final gap = 12 * t;
  final rest = [
    for (var d = math.min(length, breakAt + gap); d < length; d += 4)
      _point(points, d),
    points.last,
  ];
  if (rest.length < 2) return;
  // The far piece sags away from where it was joined.
  c.save();
  c.translate(rest.last.dx, rest.last.dy);
  c.rotate(.07 * _out(t));
  c.translate(-rest.last.dx, -rest.last.dy);
  _line(c, rest, _alpha(p.foreground, _lerp(.28, .16, t)), 2);
  c.restore();
}

/// A refunded coin, back at rest where the payment started.
void _coinHome(
  Canvas c,
  Offset at,
  double landed,
  PaymentAnimationPalette p,
  Color color,
) {
  c.drawRect(Rect.fromCenter(center: at, width: 11, height: 11), _fill(color));
  // One ring spreads as it lands and stays as a thin frame around it.
  final ring = _ease(landed);
  if (ring <= 0) return;
  final size = 11 + 8 * ring + 6 * math.sin(ring * math.pi);
  c.drawRect(
    Rect.fromCenter(center: at, width: size, height: size),
    _stroke(_alpha(p.foreground, .7), 1.2),
  );
}

/// The value of a refund travelling back along [points] from [distance] to
/// their start, again and again, once the break has been seen.
void _returning(
  Canvas c,
  List<Offset> points,
  double distance,
  double e,
  Color color,
) {
  final length = _length(points);
  final since = e - _faultAt - .5;
  if (since < 0) return;
  final run = (since % _loopPeriod) / _loopTravel;
  if (run >= 1) return;
  _signal(c, points.reversed.toList(), length - distance, length, run, color);
}

/// Badge spots already solved, by scene and state.
final _badgeSpots = <String, ({Offset center, double size})>{};

/// The terminal badge, placed where it covers no node, label or stroke.
/// [ink] is evaluated once per [key]; [preferred] is where it would sit if
/// the diagram left the room.
void _badge(
  Canvas c,
  BullPaymentPhase phase,
  double elapsed,
  double start,
  PaymentAnimationPalette p,
  _Steps s, {
  required String key,
  required List<Rect> Function() ink,
  Offset preferred = const Offset(168, 320),
  ({Offset center, double size})? solved,
}) {
  final kind = _badgeKind(phase, s);
  if (kind == null) return;
  final t = _progress(elapsed, start, start + .5);
  if (t <= 0) return;
  final spot =
      solved ??
      _badgeSpots.putIfAbsent(
        '$key|${kind.name}',
        () => placePaymentBadge(ink(), preferred: preferred),
      );
  final a = _out(t), light = kind != _BadgeKind.fail;
  c.save();
  c.translate(spot.center.dx, spot.center.dy);
  c.scale(_lerp(.94, 1, a) * spot.size / 64);
  c.drawRect(
    const Rect.fromLTWH(-32, -32, 64, 64),
    _fill(
      _alpha(switch (kind) {
        _BadgeKind.ok => p.success,
        _BadgeKind.refund => p.foreground,
        _BadgeKind.fail => p.failure,
      }, a),
    ),
  );
  final path = Path();
  switch (kind) {
    case _BadgeKind.ok:
      path
        ..moveTo(-14, 1)
        ..lineTo(-4, 11)
        ..lineTo(15, -10);
    case _BadgeKind.refund:
      path
        ..moveTo(14, 12)
        ..lineTo(14, -6)
        ..lineTo(-12, -6)
        ..moveTo(-4, -14)
        ..lineTo(-12, -6)
        ..lineTo(-4, 2);
    case _BadgeKind.fail:
      path
        ..moveTo(-12, -12)
        ..lineTo(12, 12)
        ..moveTo(12, -12)
        ..lineTo(-12, 12);
  }
  final q = _progress(t, .25, .9);
  for (final metric in path.computeMetrics()) {
    c.drawPath(
      metric.extractPath(0, math.min(metric.length, 80 * q)),
      _stroke(_alpha(light ? p.background : p.foreground, a), 5)
        ..strokeCap = StrokeCap.square,
    );
  }
  c.restore();
}

/// The step column shared by the scenes whose geometry cannot host labels:
/// a spine, one node per row and its label to the right. [leaders] are
/// dotted lines from a label to the drawing element it names. The step [ownEnd]
/// ends the user's own part of an order: it reads green once done. A payment
/// that [resumes] can still go on from the status it failed at.
void _drawColumn(
  Canvas c,
  PaymentNodeLayout layout,
  _Steps s,
  BullPaymentPhase phase,
  PaymentAnimationPalette p,
  double pulse, {
  double size = 10,
  String Function(int)? labelOf,
  _NodeState Function(int)? stateOf,
  List<Offset>? leaders,
  int? ownEnd,
  bool resumes = false,
}) {
  // A payment that stopped has no later statuses, but its refund's.
  final stopped = stateOf == null && s.refund == null && !resumes
      ? s.failed
      : null;
  // Ark's rings outnumber the statuses of a short payment: no box without one.
  final last =
      stopped ??
      (leaders == null
          ? layout.nodes.length - 1
          : layout.labels.lastIndexWhere((label) => !label.isEmpty));
  if (last > 0) {
    _line(
      c,
      [layout.nodes.first, layout.nodes[last]],
      _alpha(p.foreground, .15),
      1,
    );
  }
  for (var k = 0; k <= last; k++) {
    final observed = stateOf?.call(k) ?? s.node(k, phase);
    final state = k == ownEnd && observed == _NodeState.done
        ? _NodeState.settled
        : observed;
    final box = layout.labels[k];
    if (leaders != null && !box.isEmpty) {
      final from = Offset(box.right + 6, leaders[k].dy);
      if (leaders[k].dx - from.dx > 10) {
        _dashed(
          c,
          [from, leaders[k]],
          0,
          leaders[k].dx - from.dx,
          _alpha(p.foreground, .22),
          1,
          2,
          4,
        );
      }
    }
    _node(c, layout.nodes[k], state, p, pulse, size: size);
    _labelBox(
      c,
      labelOf?.call(k) ?? s.label(k),
      box,
      layout.sides[k],
      state,
      p,
      pulse,
    );
  }
}

/// A dashed stretch of [points] between the distances [from] and [to].
void _dashed(
  Canvas c,
  List<Offset> points,
  double from,
  double to,
  Color color,
  double width, [
  double on = 3,
  double off = 5,
]) {
  for (var d = from; d < to; d += on + off) {
    _line(
      c,
      [_point(points, math.max(0, d)), _point(points, (d + on).clamp(0, to))],
      color,
      width,
    );
  }
}

double _length(List<Offset> points) {
  var length = 0.0;
  for (var i = 1; i < points.length; i++) {
    length += (points[i] - points[i - 1]).distance;
  }
  return length;
}

Offset _point(List<Offset> points, double distance) {
  for (var i = 1; i < points.length; i++) {
    final len = (points[i] - points[i - 1]).distance;
    if (distance <= len) {
      return Offset.lerp(points[i - 1], points[i], distance / len) ?? points[i];
    }
    distance -= len;
  }
  return points.last;
}

void _traceTo(
  Canvas c,
  List<Offset> points,
  double distance,
  Color color,
  double width,
) {
  final result = <Offset>[points.first];
  for (var i = 1; i < points.length; i++) {
    final len = (points[i] - points[i - 1]).distance;
    if (distance >= len) {
      result.add(points[i]);
      distance -= len;
    } else {
      result.add(
        Offset.lerp(points[i - 1], points[i], distance / len) ?? points[i],
      );
      break;
    }
  }
  _line(c, result, color, width);
}

/// The part of [points] between the distances [from] and [to].
List<Offset> _stretch(List<Offset> points, double from, double to) {
  final corners = <Offset>[];
  var distance = 0.0;
  for (var i = 1; i < points.length; i++) {
    distance += (points[i] - points[i - 1]).distance;
    if (distance >= to) break;
    if (distance > from) corners.add(points[i]);
  }
  return [_point(points, from), ...corners, _point(points, to)];
}

Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t) ?? a;

/// A short comet travelling along [points] between the distances [from] and
/// [to]; [phase] loops from 0 to 1.
void _signal(
  Canvas c,
  List<Offset> points,
  double from,
  double to,
  double phase,
  Color color,
) {
  final span = to - from;
  if (span <= 1 || _still) return;
  final d = from + (phase % 1) * span;
  final a = _point(points, math.max(from, d - 26)), b = _point(points, d);
  if ((b - a).distance > 0) {
    c.drawLine(
      a,
      b,
      _stroke(color, 3)
        ..shader = Gradient.linear(a, b, [_alpha(color, 0), _alpha(color, .9)]),
    );
  }
  c.drawRect(Rect.fromCenter(center: b, width: 6, height: 6), _fill(color));
}

/// A flow chevron on [points] at distance [d], pointing along the path.
void _chevron(Canvas c, List<Offset> points, double d, Color color) {
  final at = _point(points, d);
  final dir = _point(points, d + 2) - _point(points, math.max(0, d - 2));
  if (dir.distance == 0) return;
  final u = dir / dir.distance, n = Offset(-u.dy, u.dx);
  _line(c, [at - u * 3 + n * 4, at + u * 3, at - u * 3 - n * 4], color, 1.5);
}

void _directionSignal(
  Canvas canvas,
  PaymentAnimationPalette palette,
  Color color,
  double elapsed,
  bool incoming, {
  required bool moving,
}) {
  const x = 316.0, top = 230.0, bottom = 410.0;
  final end = incoming ? bottom : top;
  _line(
    canvas,
    [const Offset(x, top), const Offset(x, bottom)],
    _alpha(palette.foreground, .35),
    1,
  );
  final tail = end + (incoming ? -7 : 7);
  _line(
    canvas,
    [Offset(x - 5, tail), Offset(x, end), Offset(x + 5, tail)],
    moving ? _alpha(color, .9) : _alpha(palette.gray, .7),
    2,
  );
  if (_still || !moving) return;
  final y = _lerp(incoming ? top : bottom, end, (elapsed * .8) % 1);
  canvas.drawRect(
    Rect.fromCenter(center: Offset(x, y), width: 6, height: 6),
    _fill(color),
  );
}

/// How long the flash of an observed broadcast or completion lasts.
const _flashDuration = 1.3;

/// How much of the scene the flash hides, [e] seconds after its moment.
double _flashHide(double? e) =>
    e == null || e >= _flashDuration ? 0 : 1 - _progress(e, .7, _flashDuration);

/// The Bitcoin flash, centred on another network's drawing with [accent].
void _flash(
  Canvas c,
  PaymentAnimationPalette p,
  double cx,
  double cy,
  double spring,
  double e,
  Color accent,
) {
  final hide = _flashHide(e);
  if (hide <= 0) return;
  c.drawRect(
    const Rect.fromLTRB(0, -200, 336, 896),
    _fill(_alpha(p.background, hide)),
  );
  if (e < 0) return;
  final burst = e < .06 ? e / .06 : math.max(0.0, 1 - (e - .06) / 1.24);
  _cubeFlash(c, p, cx, cy, 52, -.55 + spring * .3, e, burst, signal: accent);
}

/// The small flash of a finished step, [e] seconds after it: a burst of light
/// on what was finished, at [center] and as far as [reach].
void _glint(
  Canvas c,
  Offset center,
  double reach,
  double e,
  PaymentAnimationPalette p,
) {
  const duration = .55;
  if (_still || e < 0 || e >= duration) return;
  final burst = e < .05 ? e / .05 : 1 - (e - .05) / (duration - .05);
  c.drawRect(
    Rect.fromCircle(center: center, radius: reach),
    Paint()
      ..shader = Gradient.radial(
        center,
        reach,
        [
          _alpha(p.foreground, .9 * burst),
          _alpha(p.foreground, .35 * burst),
          _alpha(p.foreground, 0),
        ],
        const [0, .35, 1],
      ),
  );
}

/// Runs [draw] with [hide] of its opacity removed, from 0 to 1.
void _faded(Canvas c, double hide, void Function() draw) {
  if (hide >= 1) return;
  if (hide <= 0) return draw();
  c.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, 1 - hide));
  draw();
  c.restore();
}

/// The block's own white flash (reference `cubeFlash`, HTML l. 850, and its
/// inline copy l. 1789): a burst whose wave, grid, echo outlines and
/// [signal] corner marks follow the block's hexagonal silhouette as it flies outward.
void _cubeFlash(
  Canvas c,
  PaymentAnimationPalette p,
  double cx,
  double cy,
  double size,
  double rx,
  double e,
  double ff, {
  required Color signal,
}) {
  final ph = (e / 1.2).clamp(0.0, 1.0), fade = 1 - ph;
  const radius = 380.0, rot = .6;
  c.drawRect(
    const Rect.fromLTRB(0, -200, 336, 896),
    _fill(_alpha(p.foreground, .4 * ff)),
  );
  c.drawRect(
    Rect.fromCircle(center: Offset(cx, cy), radius: radius),
    Paint()
      ..shader = Gradient.radial(
        Offset(cx, cy),
        radius,
        [
          _alpha(p.foreground, ff),
          _alpha(p.foreground, .75 * ff),
          _alpha(p.foreground, 0),
        ],
        const [0, .3, 1],
      ),
  );
  Offset vertex(int i, double k) {
    final vx = i < 4 ? -1.0 : 1.0,
        vy = i % 4 < 2 ? -1.0 : 1.0,
        vz = i.isEven ? -1.0 : 1.0;
    final xx = vx * math.cos(rot) + vz * math.sin(rot),
        z = -vx * math.sin(rot) + vz * math.cos(rot);
    return Offset(
      cx + xx * size * k,
      cy + (vy * math.cos(rx) - z * math.sin(rx)) * size * k,
    );
  }

  List<Offset> outline(double k) =>
      _hull([for (var i = 0; i < 8; i++) vertex(i, k)]);
  final wave = Path()..addPolygon(outline(1 + ph * 3.4), true);
  c.save();
  c.clipPath(wave);
  final grid = _stroke(_alpha(p.foreground, .55 * fade), 1);
  for (var x = cx - 384; x <= cx + 384; x += 24) {
    c.drawLine(Offset(x, cy - 400), Offset(x, cy + 400), grid);
  }
  for (var y = cy - 384; y <= cy + 384; y += 24) {
    c.drawLine(Offset(cx - 400, y), Offset(cx + 400, y), grid);
  }
  c.restore();
  c.drawPath(wave, _stroke(_alpha(p.foreground, .95 * fade), 2));
  c.drawPath(
    Path()..addPolygon(outline(1 + ph * 3.4 * .72), true),
    _stroke(_alpha(signal, .55 * fade), 1.5),
  );
  for (final (i, (k, alpha)) in [(1.5, 1.0), (2.4, .6)].indexed) {
    final echo = Path()..addPolygon(outline(1 + ph * k), true);
    if (i == 0) c.drawPath(echo, _fill(_alpha(p.foreground, .3 * ff)));
    c.drawPath(
      echo,
      _stroke(_alpha(p.foreground, alpha * fade), i == 0 ? 2.5 : 1),
    );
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
  for (final (a, b) in edges) {
    c.drawLine(
      vertex(a, 1 + ph * 1.1),
      vertex(b, 1 + ph * 1.1),
      _stroke(_alpha(p.foreground, .8 * fade), 1.5),
    );
  }
  // Corner marks hug each corner of the outline as it flies out.
  final box = outline(1.3 + ph * 2.2), blade = 14 + ph * 10;
  for (var i = 0; i < box.length; i++) {
    final q = box[i],
        before = box[(i + box.length - 1) % box.length],
        after = box[(i + 1) % box.length];
    Offset to(Offset from) {
      final d = (from - q).distance;
      if (d == 0) return q;
      return q + (from - q) / d * blade;
    }

    _line(c, [to(before), q, to(after)], _alpha(signal, .75 * fade), 2);
  }
}

/// Convex hull of [points] (monotone chain, as in the reference flash).
List<Offset> _hull(List<Offset> points) {
  if (points.length < 3) return points;
  final sorted = [
    ...points,
  ]..sort((a, b) => a.dx == b.dx ? a.dy.compareTo(b.dy) : a.dx.compareTo(b.dx));
  double cross(Offset o, Offset a, Offset b) =>
      (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);
  final lower = <Offset>[];
  for (final q in sorted) {
    while (lower.length > 1 &&
        cross(lower[lower.length - 2], lower.last, q) <= 0) {
      lower.removeLast();
    }
    lower.add(q);
  }
  final upper = <Offset>[];
  for (final q in sorted.reversed) {
    while (upper.length > 1 &&
        cross(upper[upper.length - 2], upper.last, q) <= 0) {
      upper.removeLast();
    }
    upper.add(q);
  }
  return [...lower.take(lower.length - 1), ...upper.take(upper.length - 1)];
}

void _cross(Canvas c, Offset at, Color color, double radius) {
  for (final y in [-radius, radius]) {
    _line(c, [at + Offset(-radius, y), at + Offset(radius, -y)], color, 1.6);
  }
}
