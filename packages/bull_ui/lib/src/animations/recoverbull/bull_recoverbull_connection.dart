import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/bull_typography.dart';
import '../../theme/payment_animation_palette.dart';
import '../payment_scenes.dart';

export '../payment_scenes.dart'
    show
        BullConnectionPose,
        BullConnectionRoute,
        BullConnectionStep,
        BullConnectionStepState;

/// An illustration of observed connection stages. It does not start a
/// connection, measure its deadline, or control navigation.
class BullRecoverBullConnection extends StatefulWidget {
  static const finaleDuration = Duration(milliseconds: 1900);
  // Leave time to paint the resolved pose before the owner's wall deadline,
  // even though the first ticker callback need not advance the animation.
  static const _finaleSeconds = 2.35;
  static const _finaleSpeed = 1.35;

  final BullConnectionPose pose;
  final BullConnectionRoute route;
  final List<BullConnectionStep> steps;
  final bool filterPlate;
  final String status;
  final String? explanation;
  final String? contextLabel;
  final String? transportLabel;
  final String? detail;
  final String? progressLabel;
  final String? time;
  final bool settleFinale;

  const BullRecoverBullConnection({
    super.key,
    required this.pose,
    required this.route,
    required this.steps,
    required this.status,
    this.filterPlate = false,
    this.explanation,
    this.contextLabel,
    this.transportLabel,
    this.detail,
    this.progressLabel,
    this.time,
    this.settleFinale = false,
  });

  @override
  State<BullRecoverBullConnection> createState() =>
      _BullRecoverBullConnectionState();
}

class _BullRecoverBullConnectionState extends State<BullRecoverBullConnection>
    with SingleTickerProviderStateMixin {
  final _frame = _ConnectionFrame();
  late final Ticker _ticker;
  late final AppLifecycleListener _lifecycle;
  Duration? _lastTick;
  bool _visible = false;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _syncTicker());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context);
    _syncTicker();
  }

  @override
  void didUpdateWidget(BullRecoverBullConnection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pose != oldWidget.pose) _frame.terminal = 0;
    if (widget.route != oldWidget.route && widget.route != .neutral) {
      _frame.search = 0;
    }
    _syncTicker();
  }

  void _syncTicker() {
    final appState = WidgetsBinding.instance.lifecycleState;
    final moves = switch (widget.pose) {
      BullConnectionPose.searching => widget.route != .neutral,
      BullConnectionPose.probing => true,
      BullConnectionPose.connected =>
        !widget.settleFinale &&
            _frame.terminal < BullRecoverBullConnection._finaleSeconds,
      BullConnectionPose.idle ||
      BullConnectionPose.held ||
      BullConnectionPose.failed => false,
    };
    if (_visible &&
        !_reduced &&
        (appState == null || appState == .resumed) &&
        moves) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      _ticker.stop();
      _lastTick = null;
    }
  }

  void _tick(Duration now) {
    const finaleSeconds = BullRecoverBullConnection._finaleSeconds;
    final seconds = (now - (_lastTick ?? now)).inMicroseconds / 1e6;
    _lastTick = now;
    if (widget.pose == .connected) {
      _frame.terminal =
          (_frame.terminal + seconds * BullRecoverBullConnection._finaleSpeed)
              .clamp(0.0, finaleSeconds);
    } else {
      _frame.search += seconds;
    }
    _frame.repaint();
    if (_frame.terminal >= finaleSeconds) _syncTicker();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<PaymentAnimationPalette>() ??
        PaymentAnimationPalette.standard;
    final text = context.bullType;
    return ColoredBox(
      color: palette.background,
      child: DefaultTextStyle(
        style: text.body.copyWith(color: palette.foreground),
        overflow: TextOverflow.clip,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: RepaintBoundary(
                child: AspectRatio(
                  aspectRatio: 336 / 302,
                  child: CustomPaint(
                    painter: _ConnectionPainter(
                      frame: _frame,
                      pose: widget.pose,
                      route: widget.route,
                      steps: widget.steps,
                      filterPlate: widget.filterPlate,
                      still:
                          _reduced ||
                          widget.pose == .connected && widget.settleFinale ||
                          widget.pose == .idle ||
                          widget.pose == .searching &&
                              widget.route == .neutral ||
                          widget.pose == .held ||
                          widget.pose == .failed,
                      palette: palette,
                    ),
                  ),
                ),
              ),
            ),
            if (widget.steps.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final step in widget.steps)
                    Expanded(
                      child: _ConnectionSegment(step: step, palette: palette),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                widget.status,
                style: text.headline.copyWith(color: palette.foreground),
              ),
            ),
            if (widget.contextLabel case final label?)
              Text(label, style: text.label.copyWith(color: palette.broadcast)),
            if (widget.transportLabel case final label?)
              Text(label, style: text.label.copyWith(color: palette.tor)),
            if (widget.explanation case final explanation?) Text(explanation),
            if (widget.detail case final detail?)
              Text(
                detail,
                style: text.label.copyWith(color: palette.foreground),
              ),
            if (widget.progressLabel case final label?)
              Text(
                label,
                style: text.label.copyWith(color: palette.foreground),
              ),
            if (widget.time case final time?)
              Text(time, style: text.label.copyWith(color: palette.foreground)),
          ],
        ),
      ),
    );
  }
}

class _ConnectionSegment extends StatelessWidget {
  final BullConnectionStep step;
  final PaymentAnimationPalette palette;

  const _ConnectionSegment({required this.step, required this.palette});

  @override
  Widget build(BuildContext context) {
    final (color, height) = switch (step.state) {
      BullConnectionStepState.waiting => (palette.gray, 2.0),
      BullConnectionStepState.active => (palette.tor, 5.0),
      BullConnectionStepState.held => (palette.broadcast, 3.0),
      BullConnectionStepState.done => (palette.success, 5.0),
      BullConnectionStepState.failed => (palette.failure, 8.0),
    };
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: SizedBox(
              height: 8,
              width: double.infinity,
              child: Center(
                child: SizedBox(
                  height: height,
                  width: double.infinity,
                  child: ColoredBox(color: color),
                ),
              ),
            ),
          ),
          Text(
            step.label,
            style: context.bullType.caption.copyWith(color: palette.foreground),
          ),
          Text(
            step.status,
            style: context.bullType.caption.copyWith(color: palette.foreground),
          ),
        ],
      ),
    );
  }
}

class _ConnectionFrame extends ChangeNotifier {
  double terminal = 0;
  double search = 0;

  void repaint() => notifyListeners();
}

class _ConnectionPainter extends CustomPainter {
  final _ConnectionFrame frame;
  final BullConnectionPose pose;
  final BullConnectionRoute route;
  final List<BullConnectionStep> steps;
  final bool filterPlate;
  final bool still;
  final PaymentAnimationPalette palette;

  _ConnectionPainter({
    required this.frame,
    required this.pose,
    required this.route,
    required this.steps,
    required this.filterPlate,
    required this.still,
    required this.palette,
  }) : super(repaint: frame);

  @override
  void paint(Canvas canvas, Size size) {
    const end = BullRecoverBullConnection._finaleSeconds;
    final resolved = pose == .connected && (still || frame.terminal >= end);
    paintRecoverBullConnection(
      canvas,
      size,
      pose: pose,
      route: route,
      steps: steps,
      filterPlate: filterPlate,
      still: still || resolved,
      search: still && (pose == .searching || pose == .probing)
          ? 0
          : frame.search,
      terminal: resolved ? end : frame.terminal,
      palette: palette,
    );
  }

  @override
  bool shouldRepaint(_ConnectionPainter oldDelegate) =>
      oldDelegate.pose != pose ||
      oldDelegate.route != route ||
      oldDelegate.filterPlate != filterPlate ||
      oldDelegate.still != still ||
      oldDelegate.palette != palette ||
      oldDelegate.steps.length != steps.length ||
      Iterable<int>.generate(steps.length)
          .any((i) => oldDelegate.steps[i] != steps[i]);
}
