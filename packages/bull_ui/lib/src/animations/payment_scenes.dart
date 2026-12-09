import 'dart:math' as math;
import 'dart:ui';

import '../../generated/l10n/bull_ui_localizations.dart';
import '../theme/payment_animation_palette.dart';
import 'bull_payment_progress.dart';
import 'payment_node_layout.dart';
import 'recoverbull/vault_timeline.dart';

part 'exchange/exchange_scene.dart';
part 'recoverbull/onion_scene.dart';
part 'recoverbull/vault_scene.dart';

/// The diagram played for a payment. [boltz] stages a swap through Boltz
/// (lockup, counter-lockup, claim); [payjoin] merges both parties' inputs.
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
  payjoin,
  arkExit,
  exchange,
  appSetup,
  walletSetup;

  bool get isSetup => this == appSetup || this == walletSetup;
}

enum BullPaymentPhase { initiated, sending, success, failed }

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

  String label(int i) => i >= 0 && i < labels.length ? labels[i] : '';

  /// Role of node [i] for the scenes that draw one node per step.
  _NodeState node(int i, BullPaymentPhase phase) {
    if (failed == i) return _NodeState.failed;
    if (skipped == i) return _NodeState.skipped;
    // The terminal status is the only green one.
    if (tracked && phase == BullPaymentPhase.success && i == count - 1) {
      return _NodeState.confirmed;
    }
    if (i < done) return _NodeState.done;
    if (i == done && failed == null && phase != BullPaymentPhase.success) {
      return switch (currentState) {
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

  /// Lit amount of stage [stage] of [stages], from 0 to 1.
  double stage(int stage, int stages) =>
      (fraction * stages - stage).clamp(0.0, 1.0);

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
              BullPaymentNetwork.payjoin => l10n.paymentNetworkPayjoin,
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

/// Renders the reference diagrams in the 336 × 696 canvas coordinate space.
class PaymentScenes {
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
    BullExchangeScene? exchange,
    Image? exchangeMark,
    PaymentSceneText text = const PaymentSceneText(),
    bool reduced = false,
    bool framed = false,
    double? sentElapsed,
  }) {
    if (size.isEmpty) return;
    _still = reduced;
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
      alert:
          setup?.fault == true ||
          phase == BullPaymentPhase.failed &&
              steps.refund != BullPaymentRefund.done,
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
            steps,
            setup,
            tilt,
            previousSetup,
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
        _lightning(canvas, phase, elapsed, gx, palette, steps, incoming);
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
        _boltz(canvas, phase, elapsed, time, gx, palette, steps, incoming);
      case BullPaymentNetwork.payjoin:
        _payjoin(canvas, phase, elapsed, time, gx, palette, steps, incoming);
      case BullPaymentNetwork.exchange:
        _exchange(
          canvas,
          phase,
          elapsed,
          time,
          gx,
          palette,
          steps,
          incoming,
          exchange,
          text.ends,
          exchangeMark,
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

/// A step node (reference `drawNode`): there is no orange and no green on a
/// node. Done and confirmed are solid white, awaited and broadcast a pulsing
/// white square with a halo, held a grey outline with a dot, later a grey
/// outline, failed red with a cross, skipped grey struck through.
void _node(
  Canvas c,
  Offset at,
  _NodeState node,
  PaymentAnimationPalette p,
  Color signal,
  double pulse, {
  double size = 10,
}) {
  final state = switch (node) {
    _NodeState.broadcast => _NodeState.awaited,
    _NodeState.confirmed => _NodeState.done,
    _ => node,
  };
  final box = Rect.fromCenter(center: at, width: size, height: size);
  c.drawRect(
    box,
    _fill(switch (state) {
      _NodeState.done => p.foreground,
      _NodeState.awaited => _alpha(p.foreground, .35 + .65 * pulse),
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
      _ => _alpha(p.gray, .9),
    }, state == _NodeState.awaited ? 2 : 1.5),
  );
  final half = size / 2 - 2;
  if (state == _NodeState.failed) {
    _line(
      c,
      [at + Offset(-half, -half), at + Offset(half, half)],
      p.failure,
      1.5,
    );
    _line(
      c,
      [at + Offset(half, -half), at + Offset(-half, half)],
      p.failure,
      1.5,
    );
  } else if (state == _NodeState.skipped) {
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
/// still available is not terminal: no badge.
_BadgeKind? _badgeKind(BullPaymentPhase phase, _Steps s) => switch (phase) {
  BullPaymentPhase.success => _BadgeKind.ok,
  BullPaymentPhase.failed => switch (s.refund) {
    BullPaymentRefund.done => _BadgeKind.refund,
    BullPaymentRefund.available => null,
    null => _BadgeKind.fail,
  },
  _ => null,
};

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
      _stroke(_alpha(light ? p.background : const Color(0xffffffff), a), 5)
        ..strokeCap = StrokeCap.square,
    );
  }
  c.restore();
}

/// Short bar across a circuit's end: a terminal, not a step node.
void _terminalBar(Canvas c, List<Offset> points, bool atEnd, Color color) {
  final a = atEnd ? points.last : points.first;
  final b = atEnd ? points[points.length - 2] : points[1];
  final d = a - b;
  if (d.distance == 0) return;
  final n = Offset(-d.dy, d.dx) / d.distance;
  _line(c, [a - n * 9, a + n * 9], color, 3);
}

/// The step column shared by the scenes whose geometry cannot host labels:
/// a spine, one node per row and its label to the right. [leaders] are
/// dotted lines from a label to the drawing element it names.
void _drawColumn(
  Canvas c,
  PaymentNodeLayout layout,
  _Steps s,
  BullPaymentPhase phase,
  PaymentAnimationPalette p,
  Color signal,
  double pulse, {
  double size = 10,
  String Function(int)? labelOf,
  _NodeState Function(int)? stateOf,
  List<Offset>? leaders,
}) {
  if (layout.nodes.length > 1) {
    _line(
      c,
      [layout.nodes.first, layout.nodes.last],
      _alpha(p.foreground, .15),
      1,
    );
  }
  for (var k = 0; k < layout.nodes.length; k++) {
    final state = stateOf?.call(k) ?? s.node(k, phase);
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
    _node(c, layout.nodes[k], state, p, signal, pulse, size: size);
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
      [_point(points, d), _point(points, math.min(d + on, to))],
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

/// A vector padlock (square-cut body, round shackle, keyhole), one stroke
/// weight. Closed and filled when [locked], open otherwise.
void _padlock(
  Canvas c,
  Offset o, {
  required bool locked,
  required Color color,
  required PaymentAnimationPalette p,
}) {
  final x0 = o.dx - 13, x1 = o.dx + 13, y0 = o.dy - 2, y1 = o.dy + 18;
  final body = Path()
    ..moveTo(x0, y0)
    ..lineTo(x1 - 4, y0)
    ..lineTo(x1, y0 + 4)
    ..lineTo(x1, y1)
    ..lineTo(x0 + 4, y1)
    ..lineTo(x0, y1 - 4)
    ..close();
  final lift = locked ? 0.0 : 6.0;
  final shackle = Path()
    ..moveTo(o.dx - 8, y0)
    ..lineTo(o.dx - 8, y0 - 6 - lift)
    ..arcTo(
      Rect.fromCircle(center: Offset(o.dx, y0 - 6 - lift), radius: 8),
      math.pi,
      math.pi,
      false,
    )
    ..lineTo(o.dx + 8, locked ? y0 : y0 - 6 - lift + 4);
  c.drawPath(body, _fill(locked ? color : p.background));
  c.drawPath(body, _stroke(color, 1.5));
  c.drawPath(shackle, _stroke(color, 1.5));
  final hole = locked ? p.background : color;
  c.drawCircle(Offset(o.dx, o.dy + 6), 2.2, _stroke(hole, 1.5));
  _line(c, [Offset(o.dx, o.dy + 8.5), Offset(o.dx, o.dy + 13)], hole, 1.5);
}

void _directionSignal(
  Canvas canvas,
  PaymentAnimationPalette palette,
  Color color,
  double elapsed,
  bool incoming,
) {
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
    _alpha(color, .9),
    2,
  );
  if (_still) return;
  final y = _lerp(incoming ? top : bottom, end, (elapsed * .8) % 1);
  canvas.drawRect(
    Rect.fromCenter(center: Offset(x, y), width: 6, height: 6),
    _fill(color),
  );
}

const bitcoinFailureBadgeAt = 1.5;

/// Bitcoin, cube V2 (reference `sceneBitcoinV2`, HTML l. 1771): white only; the
/// block breathes while broadcasting, echoes itself along the direction of
/// travel, snaps and flashes when the value is sent, then keeps a light green
/// front face that fills and locks at confirmation, without a success badge.
///
/// [sentElapsed] is the time since the observed "sent" moment, kept across
/// the success phase so the flash plays once.
void _bitcoin(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double gx,
  double spring,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
  double? sentElapsed,
) {
  final success = phase == BullPaymentPhase.success;
  final failed = phase == BullPaymentPhase.failed;
  final grey = failed ? _progress(e, 0, .6) : 0.0;
  final edgeColor = _mix(p.foreground, p.gray, grey);
  final held = s.currentState == BullPaymentStepState.held;
  final sent =
      success || (phase == BullPaymentPhase.sending && sentElapsed != null);
  final n = s.count;
  const centerX = bitcoinCubeCenterX, y = 320.0, rot = .6;
  // Bounded so the block never leaves the frame; the reference lets it travel
  // ±50 px with the device roll (HTML l. 1773: gx * 2600 / 18).
  final x =
      centerX +
      (gx * 30).clamp(-bitcoinCubeTravel, bitcoinCubeTravel).toDouble();
  _directionSignal(c, p, p.bitcoin, e, incoming);
  final rx = -.55 + spring * .3;
  Offset at(int i, double size, {double dy = 0}) {
    final vx = i < 4 ? -1.0 : 1.0,
        vy = i % 4 < 2 ? -1.0 : 1.0,
        vz = i.isEven ? -1.0 : 1.0;
    final xx = vx * math.cos(rot) + vz * math.sin(rot),
        z = -vx * math.sin(rot) + vz * math.cos(rot);
    return Offset(
      x + xx * size,
      y + dy + (vy * math.cos(rx) - z * math.sin(rx)) * size,
    );
  }

  final se = sent ? sentElapsed : null;
  // The snap right after the flash, then a gentle confirming pulse; otherwise
  // the block only breathes while broadcasting (HTML l. 1778). A settled pose
  // (reduced motion) keeps the block at rest.
  final bump = _still
      ? 1.0
      : se == null
      ? (phase == BullPaymentPhase.sending && !held
            ? 1 + .03 * math.sin(time * 4)
            : 1.0)
      : 1 +
            .05 * math.sin(((se - .5) / .35).clamp(0.0, 1.0) * math.pi) +
            (phase == BullPaymentPhase.sending
                ? .02 * math.sin(time * 3) * ((se - .9) / .5).clamp(0.0, 1.0)
                : 0.0);
  final size = 52 * bump;
  // White flash from .06 s, decaying over 1.24 s (HTML l. 1785).
  final ff = se != null && !_still && se < 1.3
      ? (se < .06 ? se / .06 : math.max(0.0, 1 - (se - .06) / 1.24))
      : 0.0;
  if (ff > 0 && se != null) _cubeFlash(c, p, x, y, size, rx, se, ff);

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

  // Broadcasting: echoes of the block itself, drifting the way value travels.
  if (phase == BullPaymentPhase.sending && !sent && !held && !_still) {
    final up = incoming ? 1.0 : -1.0;
    for (var k = 0; k < 3; k++) {
      final ph = (time * .55 + k / 3) % 1;
      final echo = size * (1 + ph * .5);
      for (final (a, b) in edges) {
        _line(
          c,
          [at(a, echo, dy: up * ph * 24), at(b, echo, dy: up * ph * 24)],
          _alpha(p.foreground, (1 - ph) * .3),
          1,
        );
      }
    }
  }

  // Faces: wire grid only; the flash washes them white, and at confirmation
  // they fill one after another (HTML l. 1832).
  double fill(int k) => math.max(
    success && !(sent && k == 0)
        ? _ease(_progress(e, .1 + k * .3, .5 + k * .3)) * .45
        : 0.0,
    ff * .85,
  );
  for (final (a, b, d, k) in [(1, 3, 5, 0), (4, 5, 6, 1), (0, 1, 4, 2)]) {
    final va = at(a, size), vb = at(b, size), vd = at(d, size);
    final cc = vb + vd - va;
    final face = Path()
      ..moveTo(va.dx, va.dy)
      ..lineTo(vb.dx, vb.dy)
      ..lineTo(cc.dx, cc.dy)
      ..lineTo(vd.dx, vd.dy)
      ..close();
    final alpha = fill(k);
    if (alpha > 0) c.drawPath(face, _fill(_alpha(p.foreground, alpha)));
    for (var g = 1; g < 3; g++) {
      final t = g / 3;
      _line(
        c,
        [Offset.lerp(va, vb, t) ?? va, Offset.lerp(vd, cc, t) ?? vd],
        _alpha(p.foreground, .45 * (1 - grey * .5)),
        1,
      );
      _line(
        c,
        [Offset.lerp(va, vd, t) ?? va, Offset.lerp(vb, cc, t) ?? vb],
        _alpha(p.foreground, .45 * (1 - grey * .5)),
        1,
      );
    }
  }

  // Edges: drawn in one sweep on entry, breathing while broadcasting, solid
  // and heavier from Sent on (HTML l. 1834).
  final draw = phase == BullPaymentPhase.initiated ? _ease(e / 1.4) : 1.0;
  final breathe = phase == BullPaymentPhase.sending && !sent && !_still
      ? .55 + .3 * (.5 + .5 * math.sin(time * 4))
      : .85 - grey * .5;
  for (var i = 0; i < edges.length; i++) {
    final (a, b) = edges[i];
    final t = (draw * edges.length - i).clamp(0.0, 1.0);
    if (t <= 0) continue;
    final va = at(a, size), vb = at(b, size);
    _line(
      c,
      [va, Offset.lerp(va, vb, t) ?? va],
      _alpha(edgeColor, breathe),
      1.5,
    );
  }
  if (sent) {
    for (var i = 0; i < edges.length; i++) {
      final (a, b) = edges[i];
      final t = se == null
          ? 1.0
          : (((se - .5) / .6) * edges.length - i).clamp(0.0, 1.0);
      if (t <= 0) continue;
      final va = at(a, size), vb = at(b, size);
      _line(
        c,
        [va, Offset.lerp(va, vb, t) ?? va],
        _alpha(p.foreground, .95),
        2.5,
      );
    }
    // Light green front face at Sent, greener and more solid at Confirmed;
    // no check mark (HTML l. 1844).
    final q = success ? 1.0 : ((se ?? 0) - 1) / .4;
    if (q > 0) {
      final alpha =
          (success ? _lerp(.14, .6, _ease(_progress(e, .1, .5))) : .14) *
          q.clamp(0.0, 1.0);
      final a = at(1, size), b = at(3, size), d = at(5, size);
      final cc = b + d - a;
      final face = Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(cc.dx, cc.dy)
        ..lineTo(d.dx, d.dy)
        ..close();
      c.drawPath(face, _fill(_alpha(p.success, alpha)));
    }
  }

  final layout = layoutBitcoin(count: n, labels: s.labels, incoming: incoming);
  if (s.tracked) {
    _drawColumn(
      c,
      layout,
      s,
      phase,
      p,
      p.bitcoin,
      .55 + .45 * math.sin(time * 5),
    );
  }
  if (failed) {
    _badge(
      c,
      phase,
      e,
      bitcoinFailureBadgeAt,
      p,
      s,
      key: 'btc|$n|$incoming|${s.labels.join(',')}',
      ink: () => [
        for (final node in layout.nodes)
          Rect.fromCenter(center: node, width: 14, height: 14),
        for (final label in layout.labels)
          if (!label.isEmpty) label,
      ],
      preferred: const Offset(centerX, y),
    );
  }
}

/// The block's own white flash (reference `cubeFlash`, HTML l. 850, and its
/// inline copy l. 1789): a burst whose wave, grid, echo outlines and green
/// corner marks follow the block's hexagonal silhouette as it flies outward.
void _cubeFlash(
  Canvas c,
  PaymentAnimationPalette p,
  double cx,
  double cy,
  double size,
  double rx,
  double e,
  double ff, {
  Color? accent,
}) {
  final signal = accent ?? p.success;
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
  // Green corner marks hug each corner of the outline as it flies out.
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

void _ark(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double gx,
  double gy,
  double spring,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
) {
  final cx = arkCenterX + gx * 12, cy = 320 + (gy - 1) * 10;
  final lock = phase == BullPaymentPhase.success
      ? _ease(_progress(e, 0, 1))
      : s.tracked && s.reached(2, 3) && phase != BullPaymentPhase.failed
      ? 1.0
      : 0.0;
  final failStage = phase == BullPaymentPhase.failed ? s.failedStage(3) : -1;
  final draw = phase == BullPaymentPhase.initiated ? _ease(e / 1.4) : 1.0;
  final mult = phase == BullPaymentPhase.initiated
      ? .4
      : phase == BullPaymentPhase.sending
      ? 1.4
      : phase == BullPaymentPhase.failed
      ? .2
      : 1 - lock;
  const radii = arkRingRadii, gaps = [6, 4, 3];
  final initial = [0.0, 1.2, 2.4], velocities = [.5, -.35, .22];
  final angles = List.generate(
    3,
    (i) => _lerp(
      initial[i] + velocities[i] * mult * time,
      -math.pi / 2 + .09,
      lock,
    ),
  );
  for (var i = 0; i < 3; i++) {
    if (phase == BullPaymentPhase.failed && i == 0 && e > .5) continue;
    final opacity = (draw * 3 - i).clamp(0.0, 1.0), seg = 2 * math.pi / gaps[i];
    // With caller steps a ring is lit only once its own step is proven
    // (outer: submitted, middle: in round, core: settled); the ring awaiting
    // its step pulses in the network colour.
    final stepLit = s.tracked && s.reached(i, 3);
    final awaited = s.tracked && !stepLit && s.reached(i - 1, 3);
    final pulse = .55 + .45 * math.sin(time * 5);
    final color = phase == BullPaymentPhase.failed
        ? (i == failStage && s.tracked
              ? _alpha(p.failure, opacity)
              : _alpha(p.gray, (stepLit ? .9 : .6) * opacity))
        : s.tracked
        ? (stepLit
              ? _alpha(p.foreground, .95 * opacity)
              : awaited && phase == BullPaymentPhase.sending
              ? _alpha(p.ark, pulse * opacity)
              : _alpha(p.foreground, .25 * opacity))
        : _alpha(
            p.foreground,
            (.35 +
                    .5 *
                        (lock > 0
                            ? lock
                            : i == 2
                            ? .3
                            : 0)) *
                opacity,
          );
    for (var j = 0; j < gaps[i]; j++) {
      c.drawArc(
        Rect.fromCircle(center: Offset(cx, cy), radius: radii[i]),
        angles[i] + j * seg + .09,
        seg - .18,
        false,
        _stroke(color, i == 0 ? 1.5 : 2),
      );
    }
  }
  for (var k = 0; k < 48; k++) {
    final a = k / 48 * math.pi * 2, end = (k % 4 == 0 ? 134 : 128) * arkScale;
    _line(
      c,
      [
        Offset(
          cx + math.cos(a) * arkTickRadius,
          cy + math.sin(a) * arkTickRadius,
        ),
        Offset(cx + math.cos(a) * end, cy + math.sin(a) * end),
      ],
      _alpha(p.foreground, .2),
      1,
    );
  }
  if (!_still &&
      (phase == BullPaymentPhase.initiated ||
          phase == BullPaymentPhase.sending)) {
    final k = (e * .35) % 1;
    if (incoming) {
      // Incoming: the payment drops from the top rim through the core, then
      // on toward the user at the bottom.
      const reach = 134.0 * arkScale;
      final lane = [Offset(cx, cy - reach), Offset(cx, cy + reach)];
      _line(c, lane, _alpha(p.foreground, .16), 1);
      c.drawRect(
        Rect.fromCenter(center: lane.last, width: 8, height: 8),
        _stroke(_alpha(p.foreground, .6), 1.5),
      );
      final point = Offset(cx, cy - reach + 2 * reach * _ease(k));
      _line(c, [Offset(cx, cy - reach), point], _alpha(p.ark, .4), 1);
      c.drawRect(
        Rect.fromCenter(center: point, width: 6, height: 6),
        _fill(p.ark),
      );
    } else {
      final r = _lerp(radii[0], 0, _ease(k)),
          a = angles[1] + k * 4,
          point = Offset(cx + math.cos(a) * r, cy + math.sin(a) * r);
      _line(c, [point, Offset(cx, cy)], _alpha(p.ark, .4), 1);
      c.drawRect(
        Rect.fromCenter(center: point, width: 6, height: 6),
        _fill(p.ark),
      );
    }
  }
  final core = Rect.fromCenter(center: Offset(cx, cy), width: 20, height: 20);
  c.drawRect(
    core,
    _fill(lock > 0 ? _alpha(p.foreground, lock * .95) : p.background),
  );
  c.drawRect(core, _stroke(_alpha(p.foreground, .7), 1.5));
  if (phase == BullPaymentPhase.failed && e > .5) {
    final t = e - .5;
    for (var i = 0; i < 6; i++) {
      final a = angles[0] + (i + .5) * math.pi / 3,
          dx = gx * 450 * t * t + math.sin(i * 7) * 40 * t,
          dy = gy * 450 * t * t - 30 * t;
      c.save();
      c.translate(cx + dx, cy + dy);
      c.rotate(math.sin(i * 3) * t);
      c.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: radii[0]),
        a - .42,
        .84,
        false,
        _stroke(_alpha(p.gray, .7), 1.5),
      );
      c.restore();
    }
  }
  final layout = layoutArk(count: s.count, labels: s.labels, gx: gx);
  if (s.tracked) {
    final steps = [
      for (var k = 0; k < 3; k++) ((k + 1) * s.count / 3).ceil() - 1,
    ];
    final ringPulse = .55 + .45 * math.sin(time * 5);
    for (var k = 0; k < 3; k++) {
      // A tick on each ring's top shows its state; the column names it.
      final state = s.node(steps[k], phase);
      c.drawRect(
        Rect.fromCenter(center: layout.extra[k], width: 4, height: 4),
        _fill(switch (state) {
          _NodeState.done => p.foreground,
          _NodeState.failed => p.failure,
          _NodeState.awaited => _alpha(p.ark, ringPulse),
          _ => _alpha(p.gray, .7),
        }),
      );
    }
    _drawColumn(
      c,
      layout,
      s,
      phase,
      p,
      p.ark,
      ringPulse,
      size: 8,
      labelOf: (k) => layout.labels[k].isEmpty ? '' : s.label(steps[k]),
      stateOf: (k) => s.node(steps[k], phase),
      leaders: layout.extra,
    );
  }
  _badge(
    c,
    phase,
    e,
    phase == BullPaymentPhase.success ? 1.1 : 1.6,
    p,
    s,
    key: 'ark|${s.count}|$incoming|${s.labels.join(',')}',
    ink: () => [
      for (final nd in layout.nodes)
        Rect.fromCenter(center: nd, width: 14, height: 14),
      for (final l in layout.labels)
        if (!l.isEmpty) l,
    ],
    preferred: const Offset(arkCenterX, 320),
  );
}

/// Lightning: a circuit whose only squares are the real steps. Bends are
/// plain mitred corners; the two ends carry a terminal bar. Pulses and lit
/// steps run from the source end.
void _lightning(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double gx,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
) {
  final points = lightningTrace(incoming: incoming, gx: gx);
  final length = _length(points);
  final base = phase == BullPaymentPhase.initiated ? _ease(e / 1.5) : 1.0;
  final success = phase == BullPaymentPhase.success;
  final layout = layoutLightning(
    count: s.count,
    incoming: incoming,
    labels: s.labels,
    gx: gx,
  );
  final litTo = success
      ? length * _ease(_progress(e, 0, .9))
      : s.tracked && s.done > 0
      ? layout.distances[s.done - 1]
      : 0.0;
  final failedIndex = s.failed;
  final broken = phase == BullPaymentPhase.failed && e > .5;
  final breakAt = s.tracked && failedIndex != null
      ? layout.distances[failedIndex]
      : length * .5;
  if (broken) {
    _traceTo(c, points, breakAt, _alpha(p.foreground, .28), 2);
    _dashed(
      c,
      points,
      breakAt,
      length,
      _alpha(p.gray, math.sin(e * 40) > 0 ? .25 : .08),
      2,
    );
  } else {
    _traceTo(c, points, length * base, _alpha(p.foreground, .28), 2);
  }
  final lit = broken ? math.min(litTo, breakAt) : litTo;
  if (lit > 0) _traceTo(c, points, lit, _alpha(p.foreground, .95), 2.5);
  _terminalBar(
    c,
    points,
    false,
    lit > 0 || success ? _alpha(p.foreground, .95) : _alpha(p.gray, .75),
  );
  _terminalBar(
    c,
    points,
    true,
    success ? _alpha(p.foreground, .95) : _alpha(p.gray, .75),
  );
  if (s.tracked) {
    final pulse = .55 + .45 * math.sin(e * 5);
    for (var k = 0; k < s.count; k++) {
      final state = s.node(k, phase);
      _node(c, layout.nodes[k], state, p, p.lightning, pulse, size: 12);
      _labelBox(
        c,
        s.label(k),
        layout.labels[k],
        layout.sides[k],
        state,
        p,
        pulse,
      );
    }
  }
  final remaining = length * base - lit;
  if ((phase == BullPaymentPhase.sending ||
          phase == BullPaymentPhase.initiated) &&
      remaining > 1 &&
      s.failed == null &&
      s.currentState != BullPaymentStepState.held) {
    final n = phase == BullPaymentPhase.sending ? 3 : 1,
        speed = n == 3 ? .55 : .3;
    for (var k = 0; k < n; k++) {
      _signal(c, points, lit, lit + remaining, e * speed + k / n, p.lightning);
    }
  }
  _badge(
    c,
    phase,
    e,
    success ? 1.0 : 1.4,
    p,
    s,
    key: 'ln|${s.count}|$incoming|${s.labels.join(',')}',
    ink: () => layout.ink,
  );
}

/// Boltz swap: source rail (bottom-left) → HTLC padlock (centre) →
/// destination rail (top-right), one node per real step. A refund returns
/// from the padlock to the source: dashed red while it can be broadcast, solid
/// white once it has been. Mirrored through the centre when incoming.
void _boltz(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double gx,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
) {
  final layout = layoutBoltz(
    count: s.count,
    incoming: incoming,
    labels: s.labels,
    refund: s.refund != null,
    gx: gx,
  );
  final pts = boltzPath(incoming: incoming, gx: gx);
  final length = _length(pts), n = s.count;
  double at(int i) => layout.distances[i];
  final base = phase == BullPaymentPhase.initiated ? _ease(e / 1.5) : 1.0;
  final success = phase == BullPaymentPhase.success;
  final failedIndex = s.failed;
  final broken = failedIndex != null && e > .5;
  final breakAt = failedIndex == null ? length : at(failedIndex);
  final litFull = success
      ? length * _ease(_progress(e, 0, .9))
      : s.done == 0
      ? 0.0
      : s.done >= n
      ? length
      : at(s.done - 1);
  final lit = broken ? math.min(litFull, breakAt) : litFull;
  final pulse = .55 + .45 * math.sin(time * 5);

  _traceTo(
    c,
    pts,
    broken ? breakAt : length * base,
    _alpha(p.foreground, .28),
    2,
  );
  if (broken) {
    _dashed(
      c,
      pts,
      breakAt,
      length,
      _alpha(p.gray, math.sin(e * 40) > 0 ? .25 : .08),
      2,
    );
  }
  if (lit > 0) _traceTo(c, pts, lit, _alpha(p.foreground, .95), 2.5);

  for (var k = 0; k < 2; k++) {
    final end = k == 0 ? pts.first : pts.last;
    final done = k == 0 ? s.done >= 1 : s.done >= n;
    final box = Rect.fromCenter(center: end, width: 16, height: 16);
    c.drawRect(box, _fill(p.background));
    c.drawRect(box, _stroke(_alpha(done ? p.foreground : p.gray, .8), 1.5));
    if (done) {
      c.drawRect(
        Rect.fromCenter(center: end, width: 6, height: 6),
        _fill(p.foreground),
      );
    }
  }

  final sailing =
      (phase == BullPaymentPhase.initiated ||
          phase == BullPaymentPhase.sending) &&
      s.skipped == null &&
      s.failed == null &&
      s.currentState != BullPaymentStepState.held;
  if (sailing) {
    final target = s.tracked ? (s.done < n ? at(s.done) : lit) : length * base;
    final limit = math.min(target, length * base);
    _signal(c, pts, lit, limit, e * .6, p.boltz);
    if (!s.tracked) _signal(c, pts, lit, limit, e * .6 + .5, p.boltz);
  }

  for (var i = 0; i < n; i++) {
    final state = s.node(i, phase);
    if (i != layout.lockIndex) {
      _node(c, layout.nodes[i], state, p, p.boltz, pulse);
    }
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
  if (s.refund case final refund?) {
    final back = boltzRefundPath(incoming: incoming, gx: gx);
    final settled = refund == BullPaymentRefund.done;
    final color = settled ? _alpha(p.foreground, .95) : p.failure;
    final backLength = _length(back);
    if (settled) {
      _traceTo(c, back, backLength, color, 2.5);
    } else {
      _dashed(c, back, (time * 24) % 8, backLength, color, 2.5, 4, 4);
    }
    _chevron(c, back, backLength - 3, color);
  }
  final lockLit = s.done * 2 >= n;
  final lockFailed = failedIndex != null && failedIndex == layout.lockIndex;
  final lockCurrent =
      layout.lockIndex >= 0 &&
      s.node(layout.lockIndex, phase) == _NodeState.awaited &&
      failedIndex == null;
  c.save();
  c.translate(pts[4].dx, 320);
  c.scale(boltzLockScale);
  _padlock(
    c,
    Offset.zero,
    locked: lockLit && !lockFailed,
    color: lockFailed
        ? p.failure
        : lockLit
        ? p.foreground
        : lockCurrent
        ? _alpha(p.boltz, pulse)
        : _alpha(p.gray, .85),
    p: p,
  );
  c.restore();
  _badge(
    c,
    phase,
    e,
    success ? 1.1 : 1.6,
    p,
    s,
    key: 'boltz|$n|$incoming|${s.refund?.name}|${s.labels.join(',')}',
    ink: () => layout.ink,
  );
}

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

/// Liquid: a graduated gauge. With caller steps the level sits exactly at
/// completed/total and each step is a labelled tick; the scale carries no
/// number.
void _liquid(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  double spring,
  PaymentAnimationPalette p,
  _Steps s,
  bool incoming,
) {
  const gauge = liquidGauge;
  final target = switch (phase) {
    BullPaymentPhase.initiated => s.tracked ? s.fraction : .22,
    BullPaymentPhase.sending when s.tracked => s.fraction,
    BullPaymentPhase.sending => .5 + .03 * math.sin(e * 1.3),
    BullPaymentPhase.success => 1.0,
    BullPaymentPhase.failed => s.tracked ? s.fraction : .04,
  };
  // A tracked level is exact, never an animation from a guessed start.
  final initial = s.tracked
      ? (phase == BullPaymentPhase.success ? (s.count - 1) / s.count : target)
      : switch (phase) {
          BullPaymentPhase.initiated => .02,
          BullPaymentPhase.sending => .22,
          BullPaymentPhase.success || BullPaymentPhase.failed => .46,
        };
  final rate = phase == BullPaymentPhase.success
      ? 1 + e * 1.5
      : phase == BullPaymentPhase.failed
      ? 1.4
      : 1.6;
  final level = target + (initial - target) * math.exp(-e * rate);
  final ampTarget = phase == BullPaymentPhase.sending
      ? 5.0
      : phase == BullPaymentPhase.initiated
      ? 2.0
      : 1.0;
  final amp =
      ampTarget +
      ((phase == BullPaymentPhase.initiated ? 1.0 : 2.0) - ampTarget) *
          math.exp(-3 * e);
  final grey = phase == BullPaymentPhase.failed ? _progress(e, 0, 1) : 0.0;
  c.drawRect(gauge.translate(.5, .5), _stroke(_alpha(p.foreground, .5), 1.5));
  final ticks = s.tracked ? s.count : 4;
  for (var k = 0; k <= ticks; k++) {
    final y = gauge.bottom - gauge.height * k / ticks;
    c.drawRect(
      Rect.fromLTWH(gauge.left - 8, y, 6, 1),
      _fill(_alpha(p.gray, .9)),
    );
  }
  final cx = (gauge.left + gauge.right) / 2;
  c.save();
  c.clipRect(
    Rect.fromLTRB(
      gauge.left + 2,
      gauge.top + 2,
      gauge.right - 1,
      gauge.bottom - 1,
    ),
  );
  c.translate(cx, gauge.bottom - level * gauge.height);
  c.rotate(spring);
  double surface(double x) =>
      amp * math.sin(x * .05 + time * 2) +
      amp * .5 * math.sin(x * .11 - time * 2.6);
  for (var y = 0.0; y < 520; y += 6) {
    final points = <Offset>[];
    for (var x = -100.0; x <= 100; x += 8) {
      points.add(Offset(x, y + (y < 18 ? surface(x) * (1 - y / 18) : 0)));
    }
    final color = y == 0
        ? (grey > 0
              ? _alpha(p.gray, .9 - grey * .4)
              : _alpha(p.foreground, .85))
        : (phase == BullPaymentPhase.success
              ? _alpha(p.foreground, _lerp(.35, .9, _progress(e, .6, 1.4)))
              : _alpha(grey > 0 ? p.gray : p.foreground, .35));
    _line(c, points, color, y == 0 ? 2 : 1);
  }
  if (phase == BullPaymentPhase.initiated ||
      phase == BullPaymentPhase.sending) {
    final points = <Offset>[];
    for (var x = -100.0; x <= 100; x += 8) {
      points.add(Offset(x, surface(x) - 3));
    }
    _line(c, points, _alpha(p.liquid, .9), 2);
  }
  c.restore();
  _directionSignal(c, p, p.liquid, e, incoming);
  final layout = layoutLiquid(count: s.count, labels: s.labels);
  if (s.tracked) {
    _drawColumn(
      c,
      layout,
      s,
      phase,
      p,
      p.liquid,
      .55 + .45 * math.sin(time * 5),
      leaders: [for (final n in layout.nodes) Offset(gauge.left - 12, n.dy)],
    );
  }
  _badge(
    c,
    phase,
    e,
    phase == BullPaymentPhase.success ? 1.2 : 1.6,
    p,
    s,
    key: 'lq|${s.count}|$incoming|${s.labels.join(',')}',
    ink: () => [
      for (final n in layout.nodes)
        Rect.fromCenter(center: n, width: 14, height: 14),
      for (final l in layout.labels)
        if (!l.isEmpty) l,
    ],
    preferred: Offset(cx, 320),
  );
}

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
    _NodeState.held || _NodeState.skipped => _alpha(p.gray, .9),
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

// Angles advance from the left springer across the crown to the right springer.
Offset _archPoint(double r, double a) =>
    Offset(168 - r * math.cos(a), 322 - r * math.sin(a));

List<Offset> _rib(double r, double from, double to, [int samples = 32]) => [
  for (var i = 0; i <= samples; i++)
    _archPoint(r, from + (to - from) * i / samples),
];

void _trace(
  Canvas c,
  List<Offset> points,
  double fraction,
  Color color,
  double width,
) => _traceTo(c, points, _length(points) * fraction, color, width);

void _dash(Canvas c, List<Offset> points, Color color, [double width = 1]) =>
    _dashed(c, points, 0, _length(points), color, width);

void _face(Canvas c, List<Offset> points, Color fill) {
  _setupPlacement[c]?.face(c, points);
  c.drawPath(Path()..addPolygon(points, true), _fill(fill));
}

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

void _cross(Canvas c, Offset at, Color color, double radius) {
  for (final y in [-radius, radius]) {
    _line(c, [at + Offset(-radius, y), at + Offset(radius, -y)], color, 1.6);
  }
}

final _setupPlacement = Expando<_SetupPlacement>();
final _setupLabelSizes = <(String, double), Size>{};
final _setupLabelSpots = <String, List<(Rect, PaymentLabelSide)>>{};
final _setupBadgeSpots = <String, ({Offset center, double size})>{};

/// Cache entry counts for setup geometry tests.
({int sizes, int labels, int badges}) get debugSetupCacheSizes => (
  sizes: _setupLabelSizes.length,
  labels: _setupLabelSpots.length,
  badges: _setupBadgeSpots.length,
);

/// Geometry of the last setup paint, populated only with assertions enabled.
({List<Rect> labels, List<Rect> obstacles, Rect? badge})? debugSetupGeometry;

class _SetupPlacement {
  final String key;
  final double unit;
  final double originX;
  final double originY;
  final obstacles = <Rect>[];
  final labels =
      <
        ({
          String text,
          Offset at,
          Color color,
          double size,
          _Align align,
          double width,
        })
      >[];
  Offset? badge;

  _SetupPlacement(Canvas canvas, this.key)
    : unit = canvas.getTransform()[0],
      originX = canvas.getTransform()[12],
      originY = canvas.getTransform()[13];

  List<Offset> logical(Canvas canvas, List<Offset> points) {
    final m = canvas.getTransform();
    return [
      for (final point in points)
        Offset(
          (m[0] * point.dx + m[4] * point.dy + m[12] - originX) / unit,
          (m[1] * point.dx + m[5] * point.dy + m[13] - originY) / unit,
        ),
    ];
  }

  void stroke(Canvas canvas, List<Offset> points, double width) {
    if (points.length < 2) return;
    obstacles.addAll(strokeBoxes(logical(canvas, points), size: width + 2));
  }

  void face(Canvas canvas, List<Offset> points) {
    if (points.isEmpty) return;
    obstacles.add(
      (Path()..addPolygon(logical(canvas, points), true)).getBounds(),
    );
  }

  void label(
    Canvas canvas,
    String text,
    Offset at,
    Color color,
    double size,
    _Align align,
    double width,
  ) {
    labels.add((
      text: text,
      at: logical(canvas, [at]).single,
      color: color,
      size: size,
      align: align,
      width: width,
    ));
  }

  Size measure(String text, double size) =>
      _setupLabelSizes.putIfAbsent((text, size), () {
        final paragraph =
            (ParagraphBuilder(
                ParagraphStyle(
                  fontFamily: 'League Spartan',
                  fontSize: size,
                  fontWeight: FontWeight.w700,
                  maxLines: 1,
                ),
              )..addText(text)).build()
              ..layout(const ParagraphConstraints(width: 1000));
        final measured = Size(paragraph.maxIntrinsicWidth, paragraph.height);
        paragraph.dispose();
        return measured;
      });

  void finish(
    Canvas canvas,
    BullPaymentPhase phase,
    double elapsed,
    PaymentAnimationPalette palette,
    _Steps steps,
  ) {
    // Scene labels are user-provided; keep only a bounded set of measurements.
    if (_setupLabelSizes.length > 256) _setupLabelSizes.clear();
    if (_setupLabelSpots.length > 128) _setupLabelSpots.clear();
    if (_setupBadgeSpots.length > 128) _setupBadgeSpots.clear();
    final layoutKey =
        '$key|${labels.map((l) => (l.text, l.size, l.width)).toList()}';
    final spots = _setupLabelSpots.putIfAbsent(
      layoutKey,
      () => placePaymentLabels(
        anchors: [for (final label in labels) label.at],
        labels: [for (final label in labels) label.text],
        preferred: [
          for (final label in labels)
            [
              switch (label.align) {
                _Align.left => PaymentLabelSide.right,
                _Align.right => PaymentLabelSide.left,
                _Align.center => PaymentLabelSide.above,
              },
            ],
        ],
        skipNodeBox: {for (var i = 0; i < labels.length; i++) i},
        measuredWidths: [
          for (final label in labels) measure(label.text, label.size).width + 2,
        ],
        measuredHeights: [
          for (final label in labels) measure(label.text, label.size).height,
        ],
        searchFrame: true,
        maxWidth: 240,
        obstacles: obstacles,
      ),
    );
    final originalObstacles = [...paymentBrackets, ...obstacles];
    for (final (index, label) in labels.indexed) {
      final rect = spots[index].$1;
      _text(
        canvas,
        label.text,
        Offset(rect.left, rect.top + label.size),
        label.color,
        size: label.size,
        width: rect.width,
      );
      obstacles.add(rect);
    }
    Rect? badgeRect;
    if (badge case final preferred?) {
      final ink = [...paymentBrackets, ...obstacles];
      final spot = _setupBadgeSpots.putIfAbsent(
        '$layoutKey|setup-small-success',
        () => placePaymentBadge(
          ink,
          preferred: preferred,
          sizes: const [36, 32, 28],
        ),
      );
      badgeRect = Rect.fromCenter(
        center: spot.center,
        width: spot.size,
        height: spot.size,
      );
      _badge(
        canvas,
        phase,
        elapsed,
        .4,
        palette,
        steps,
        key: layoutKey,
        ink: () => ink,
        solved: spot,
      );
    }
    assert(() {
      debugSetupGeometry = (
        labels: [for (final spot in spots) spot.$1],
        obstacles: originalObstacles,
        badge: badgeRect,
      );
      return true;
    }());
  }
}

void _smallSuccess(Canvas c, Offset at) => _setupPlacement[c]?.badge = at;

// Reserve a centred crown even when the two flanks have unequal counts.
(double, double) _stoneAngles(int i, int count) {
  if (count <= 4) {
    final shoulder = math.pi * (5 - count) / 18;
    if (count == 1) return (shoulder, math.pi - shoulder);
    if (count == 2) {
      return i == 0 ? (shoulder, math.pi * .4) : (math.pi * .4, math.pi * .6);
    }
    final (a, b) = _partition(i, count);
    final scale = (math.pi - 2 * shoulder) / math.pi;
    return (shoulder + a * scale, shoulder + b * scale);
  }
  return _partition(i, count);
}

(double, double) _partition(int i, int count) {
  final crown = math.pi / count;
  final flank = (math.pi - crown) / 2;
  if (i == count - 1) return (flank, math.pi - flank);
  final left = i.isEven;
  final total = left ? count ~/ 2 : (count - 1) ~/ 2;
  final width = flank / total;
  final start = (i ~/ 2) * width;
  return left
      ? (start, start + width)
      : (math.pi - start - width, math.pi - start);
}

void _appSetup(
  Canvas c,
  BullPaymentPhase phase,
  double e,
  double time,
  PaymentAnimationPalette p,
  _Steps s,
  BullAppSetupScene d,
  double tilt,
  BullSetupScene? previous,
) {
  const centre = Offset(168, 322);
  final n = d.owners.length;
  final inner = n < 5 ? 82.0 : 96.0;
  final outer = n > 24 ? 132.0 : 122.0;
  final rowCount = n > 24 ? 2 : 1;
  final split = (n + 1) ~/ 2;
  final done = phase == BullPaymentPhase.success && !d.fault;
  final finalizing = d.phases.any(
    (phase) => phase.indeterminate && phase.state == BullSetupPhaseState.active,
  );
  final prior = previous is BullAppSetupScene ? previous : null;
  final moving = !_still && !d.fault && !done;
  final entry = moving ? _out(time / .6) : 1.0;
  final structure = _alpha(
    p.foreground,
    done ? _lerp(.68, .95, _out(e / .4)) : .68,
  );
  _line(
    c,
    [const Offset(34, 440), const Offset(302, 440)],
    structure,
    1.5 + (done ? _ease(_progress(e, .28, .54)) : 0),
  );
  for (var x = 46.0; x < 302; x += 12) {
    _line(
      c,
      [Offset(x, 440), Offset(x, x % 24 == 10 ? 446 : 443)],
      _alpha(p.gray, .65),
      1,
    );
  }
  for (final x in [168 - outer, 168 + inner]) {
    final end = x + outer - inner;
    _line(
      c,
      [
        Offset(end, 440),
        Offset(end + 6, 434),
        Offset(end + 6, 316),
        Offset(end, 322),
      ],
      _alpha(p.gray, .45),
      1,
    );
    _line(
      c,
      [Offset(x, 440), Offset(x, 322), Offset(end, 322), Offset(end, 440)],
      structure,
      1.4,
    );
    for (var i = 0; i < 4; i++) {
      _line(
        c,
        [Offset(x + 2 + 6 * i, 439), Offset(x + 8 + 6 * i, 427)],
        _alpha(p.gray, .6),
        1,
      );
    }
  }
  // Built-in springers carry short manifests up to the narrower working span.
  if (n > 0 && n <= 4) {
    final left = _stoneAngles(0, n).$1;
    final right = n == 2 ? _stoneAngles(1, n).$2 : math.pi - left;
    for (final (a, b) in [(0.0, left), (right, math.pi)]) {
      final outline = [
        ..._rib(outer, a, b),
        ..._rib(inner, b, a),
        _archPoint(outer, a),
      ];
      _face(c, outline, p.background);
      _line(c, outline, structure, 1.4);
    }
  }
  final completeRing = n > 0 && d.admitted == n;
  final newlyClosed =
      completeRing && prior != null && prior.admitted < n && moving;
  final fade = newlyClosed ? _ease(_progress(e, 0, .4)) : 1.0;
  final guides = _alpha(p.gray, completeRing ? _lerp(.45, .15, fade) : .45);
  for (final r in [inner, outer]) {
    final arc = _rib(r, 0, math.pi, 48);
    _dashed(c, arc, 0, _length(arc) * entry, guides, 1, 1, 4);
  }
  for (var row = 0; row < rowCount; row++) {
    final count = rowCount == 1
        ? n
        : row == 0
        ? split
        : n - split;
    final low = row == 0 ? inner : 116.0;
    final high = rowCount == 1 || row == 1 ? outer : 113.0;
    for (var k = 0; k < count; k++) {
      final (start, end) = _stoneAngles(k, count);
      for (final a in [start, end]) {
        _trace(
          c,
          [_archPoint(low - 2, a), _archPoint(high + 4, a)],
          entry,
          guides,
          1,
        );
      }
    }
  }
  final global = d.failure == BullSetupArchFailure.centre || !d.valid;
  final centreInk = global ? p.failure : _alpha(p.gray, .8);
  _line(c, [centre.translate(-6, 0), centre.translate(6, 0)], centreInk, 1.5);
  _line(c, [centre.translate(0, -6), centre.translate(0, 6)], centreInk, 1.5);
  if (global) c.drawCircle(centre, 10, _stroke(p.failure, 1.6));
  c.save();
  c.translate(-3 * tilt, 0);
  for (final (i, item) in d.phases.indexed) {
    final r = 76.0 - 24.0 * i / math.max(1, d.phases.length - 1);
    final path = [
      Offset(168 - r, 440),
      ..._rib(r, 0, math.pi, 48),
      Offset(168 + r, 440),
    ];
    if (item.state == BullSetupPhaseState.pending) {
      _dashed(c, path, 0, _length(path), _alpha(p.gray, .32), 1, 1, 5);
    } else {
      final started =
          prior != null &&
          i < prior.phases.length &&
          prior.phases[i].state == BullSetupPhaseState.pending;
      _trace(
        c,
        path,
        moving && started ? _out(e / .45) : 1,
        item.state == BullSetupPhaseState.failed ? p.failure : structure,
        1.4,
      );
    }
  }
  c.restore();
  c.save();
  c.translate(3 * tilt, 0);
  for (var i = 0; i < n; i++) {
    final state = d.owners[i].state;
    if (state == BullSetupOwnerState.pending &&
        !(d.failure == BullSetupArchFailure.crown && i == n - 1)) {
      continue;
    }
    final second = rowCount > 1 && i >= split;
    final count = rowCount == 1
        ? n
        : second
        ? n - split
        : split;
    final inner = second
        ? 116.0
        : n < 5
        ? 82.0
        : 96.0;
    final outer = rowCount == 1
        ? 122.0
        : second
        ? 132.0
        : 113.0;
    final (left, right) = _stoneAngles(second ? i - split : i, count);
    final gap = 1.55 / inner;
    final start = left + gap, end = right - gap, mid = (start + end) / 2;
    final samples = math.max(5, ((end - start) * 20).ceil());
    final edge = [
      ..._rib(outer, start, end, samples),
      ..._rib(inner, end, start, samples),
      _archPoint(outer, start),
    ];
    final old = prior?.owners
        .where((o) => o.id == d.owners[i].id)
        .firstOrNull
        ?.state;
    final failed =
            state == BullSetupOwnerState.failed ||
            d.failure == BullSetupArchFailure.crown && i == n - 1,
        active = state == BullSetupOwnerState.inFlight;
    final decay =
        moving && old == BullSetupOwnerState.inFlight && state.isAdmitted
        ? 1 - _out(e / .28)
        : 0.0;
    final displacement = failed
        ? 5.0
        : active && old == BullSetupOwnerState.failed && moving
        ? 5 * (1 - _out(e / .2))
        : 3 * decay;
    final outward = Offset(-math.cos(mid), -math.sin(mid));
    final keystone = done && state.isAdmitted && i == n - 1;
    c.save();
    final lift = displacement + (keystone ? 9 * (1 - _out(e / .4)) : 0);
    c.translate(outward.dx * lift, outward.dy * lift);
    if (state.isAdmitted) {
      for (final r in [inner, outer]) {
        final arc = _rib(r, start, end, samples);
        _line(
          c,
          [arc.first, ...arc.map((pt) => pt.translate(6, -6)), arc.last],
          _alpha(p.gray, .36),
          1,
        );
      }
    }
    const tone = 0.0;
    _face(
      c,
      edge,
      _mix(
        p.background,
        p.foreground,
        keystone ? _lerp(tone, 1, _ease(_progress(e, .14, .5))) : tone,
      ),
    );
    final ink = failed
        ? p.failure
        : _alpha(p.foreground, active ? 0.45 : .92 + .08 * decay);
    _line(c, edge, ink, active ? 1 : 1.5 + decay);
    if (failed) _cross(c, _archPoint((inner + outer) / 2, mid), p.failure, 5);
    c.restore();
  }
  c.restore();
  if (finalizing ||
      done &&
          d.phases.any(
            (p) => p.indeterminate && p.state == BullSetupPhaseState.done,
          )) {
    final top = centre.translate(0, -inner);
    final drop = moving && finalizing ? _out(e / .35) : 1.0;
    final swing = moving && finalizing
        ? 4.2 * math.pi / 180 * math.sin(time * 2.6)
        : done
        ? 4.2 * math.pi / 180 * math.sin(time * 2.6) * (1 - _out(e / .28))
        : 0.0;
    if (!done) _dash(c, [top, centre], _alpha(p.gray, .4));
    c.save();
    c.translate(top.dx, top.dy);
    c.rotate(-swing);
    final y = (inner - 6) * drop;
    _line(c, [Offset.zero, Offset(0, y)], p.foreground, 1);
    final bob = [
      Offset(0, y),
      Offset(4, y + 5),
      Offset(0, y + 14),
      Offset(-4, y + 5),
    ];
    _face(c, bob, p.background);
    _line(c, [...bob, bob.first], p.foreground, 1.4);
    c.restore();
  }
  if (global) {
    _text(
      c,
      s.label(0),
      const Offset(168, 458),
      p.foreground,
      align: _Align.center,
      width: 240,
    );
    _text(
      c,
      d.caption,
      const Offset(168, 470),
      d.fault ? p.foreground : p.gray,
      size: 9,
      align: _Align.center,
      width: 240,
    );
  }
  if (done) _smallSuccess(c, const Offset(276, 198));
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
