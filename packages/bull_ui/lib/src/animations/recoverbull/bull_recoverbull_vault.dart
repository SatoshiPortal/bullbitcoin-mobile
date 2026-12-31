import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/bull_typography.dart';
import '../../theme/payment_animation_palette.dart';
import '../payment_scenes.dart';
import '../scene_status.dart';
import 'vault_timeline.dart';

export 'vault_timeline.dart'
    show BullVaultFailure, BullVaultFlow, BullVaultProgress;

/// The RecoverBull vault story: what is encrypted, what travels where.
/// It does not do the work: the owner reports what the real work has
/// confirmed, and the scene plays from beginning to end at its own pace
/// without ever passing a confirmation that has not come.
class BullRecoverBullVault extends StatefulWidget {
  /// Time the reduced-motion pose stays before [onFinished] is called.
  static const reducedFinishDelay = Duration(milliseconds: 600);

  /// The same after a restore, which leaves its page by itself.
  static const reducedRestoredDelay = Duration(milliseconds: 1600);

  final BullVaultFlow flow;
  final BullVaultProgress progress;
  final BullVaultFailure? failure;

  /// One label per step, already localized; the scene draws them uppercase.
  /// The length must equal the flow's step count (6 or 3).
  final List<String> steps;

  /// Headline and explanation per step while it plays, localized, same length
  /// as [steps].
  final List<({String title, String description})> captions;

  /// Headline and explanation once the scene has reached its terminal pose.
  /// Shown only after the playhead got there.
  final ({String title, String description})? outcome;

  /// Called once, after the terminal pose has been shown.
  final VoidCallback? onFinished;

  /// Shown under the explanation once the terminal pose is reached.
  final List<Widget> actions;

  /// Starts at the last confirmation with every earlier step done, when the
  /// owner only retries the final write (create: saving the vault again).
  final bool resume;

  BullRecoverBullVault({
    super.key,
    required this.flow,
    this.progress = BullVaultProgress.working,
    this.failure,
    required this.steps,
    required this.captions,
    this.outcome,
    this.onFinished,
    this.actions = const [],
    this.resume = false,
  }) : assert(
         steps.length ==
             switch (flow) {
               BullVaultFlow.create ||
               BullVaultFlow.recover ||
               BullVaultFlow.test => 6,
               _ => 3,
             },
         'steps must have one label per step of the flow',
       ),
       assert(
         captions.length == steps.length,
         'captions must have one entry per step',
       );

  @override
  State<BullRecoverBullVault> createState() => _BullRecoverBullVaultState();
}

class _BullRecoverBullVaultState extends State<BullRecoverBullVault>
    with SingleTickerProviderStateMixin {
  final _frame = _VaultFrame();
  late final Ticker _ticker;
  late final AppLifecycleListener _lifecycle;
  late VaultTimeline _timeline;
  Duration? _lastTick;
  Timer? _timer;
  bool _visible = false;
  bool _reduced = false;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _timeline = _frame.timeline = VaultTimeline(
      widget.flow,
      resume: widget.resume,
    );
    _ticker = createTicker(_tick);
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _syncTicker());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context);
    final wasReduced = _reduced;
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _reduced = reduced;
    if (wasReduced && !reduced) _restart();
    if (reduced) _settle();
    _syncTicker();
  }

  @override
  void didUpdateWidget(BullRecoverBullVault oldWidget) {
    super.didUpdateWidget(oldWidget);
    final retry =
        oldWidget.failure != null &&
        widget.failure == null &&
        _timeline.terminal == VaultTerminal.failure;
    if (widget.flow != oldWidget.flow || retry) _restart();
    if (_reduced) _settle();
    _syncTicker();
  }

  void _restart() {
    _timer?.cancel();
    _timer = null;
    _finished = false;
    _lastTick = null;
    _timeline = _frame.timeline = VaultTimeline(
      widget.flow,
      resume: widget.resume,
    );
    if (_reduced) _settle();
    _frame.repaint();
  }

  void _settle() {
    _timeline.settle(widget.progress, widget.failure);
    _frame.repaint();
    if (_timeline.terminal != VaultTerminal.none &&
        !_finished &&
        _timer == null) {
      _timer = Timer(
        _timeline.isRestore && _timeline.terminal == VaultTerminal.success
            ? BullRecoverBullVault.reducedRestoredDelay
            : BullRecoverBullVault.reducedFinishDelay,
        _finish,
      );
    }
  }

  bool get _landed => _timeline.scene.landed;

  void _finish() {
    _timer = null;
    if (_finished) return;
    _finished = true;
    widget.onFinished?.call();
  }

  void _syncTicker() {
    final appState = WidgetsBinding.instance.lifecycleState;
    final moves = !_timeline.settled || _timeline.since < 1.5;
    if (_visible &&
        !_reduced &&
        (appState == null || appState == AppLifecycleState.resumed) &&
        moves) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      _ticker.stop();
      _lastTick = null;
    }
  }

  void _tick(Duration now) {
    final seconds = math.min(
      (now - (_lastTick ?? now)).inMicroseconds / 1e6,
      .25,
    );
    _lastTick = now;
    final before = (_timeline.terminal, _timeline.step, _landed);
    _timeline.advance(seconds, widget.progress, widget.failure);
    _frame.repaint();
    if (!before.$3 && _landed) unawaited(HapticFeedback.mediumImpact());
    if (before != (_timeline.terminal, _timeline.step, _landed)) {
      setState(() {});
    }
    if (_timeline.settled && !_finished) _finish();
    _syncTicker();
  }

  @override
  void dispose() {
    _timer?.cancel();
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
    final terminal = _timeline.terminal != VaultTerminal.none;
    final landed = _landed;
    final completed = landed && widget.outcome != null;
    final index = _timeline.step;
    final ended =
        terminal && (landed || _timeline.terminal != VaultTerminal.success);
    final caption = ended && widget.outcome != null
        ? widget.outcome
        : index < widget.captions.length
        ? widget.captions[index]
        : null;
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
                    painter: _VaultPainter(
                      frame: _frame,
                      steps: widget.steps,
                      still: _reduced,
                      palette: palette,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            ExcludeSemantics(
              child: SizedBox(
                height: 10,
                child: CustomPaint(
                  painter: _VaultBarPainter(
                    frame: _frame,
                    still: _reduced,
                    palette: palette,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (caption != null) ...[
              if (completed)
                SceneStatus(caption.title, color: palette.success)
              else
                Semantics(
                  header: true,
                  liveRegion: true,
                  label: caption.title,
                  child: ExcludeSemantics(
                    child: Text(
                      caption.title,
                      style: text.headline.copyWith(color: palette.foreground),
                    ),
                  ),
                ),
              if (caption.description.isNotEmpty) Text(caption.description),
            ],
            if (ended && widget.actions.isNotEmpty) ...[
              const SizedBox(height: 16),
              ...widget.actions,
            ],
          ],
        ),
      ),
    );
  }
}

class _VaultFrame extends ChangeNotifier {
  late VaultTimeline timeline;

  void repaint() => notifyListeners();
}

class _VaultPainter extends CustomPainter {
  final _VaultFrame frame;
  final List<String> steps;
  final bool still;
  final PaymentAnimationPalette palette;

  _VaultPainter({
    required this.frame,
    required this.steps,
    required this.still,
    required this.palette,
  }) : super(repaint: frame);

  @override
  void paint(Canvas canvas, Size size) => paintRecoverBullVault(
    canvas,
    size,
    scene: frame.timeline.scene,
    steps: steps,
    still: still,
    palette: palette,
  );

  @override
  bool shouldRepaint(_VaultPainter oldDelegate) =>
      oldDelegate.still != still ||
      oldDelegate.palette != palette ||
      oldDelegate.steps != steps;
}

/// The segmented progress bar: one segment per step.
class _VaultBarPainter extends CustomPainter {
  final _VaultFrame frame;
  final bool still;
  final PaymentAnimationPalette palette;

  _VaultBarPainter({
    required this.frame,
    required this.still,
    required this.palette,
  }) : super(repaint: frame);

  @override
  void paint(Canvas canvas, Size size) {
    final scene = frame.timeline.scene;
    final n = scene.nodes.length;
    const gap = 4.0;
    final width = (size.width - gap * (n - 1)) / n;
    final pulse = still ? 1.0 : .55 + .45 * math.sin(scene.clock * 5);
    final mid = size.height / 2;
    final success = scene.landed;
    for (var i = 0; i < n; i++) {
      final x = i * (width + gap);
      final (color, height, outline) = switch (scene.nodes[i]) {
        _ when success => (palette.success, 6.0, false),
        VaultNodeState.done => (palette.foreground, 6.0, false),
        VaultNodeState.current => (
          palette.foreground.withValues(alpha: .45 + .55 * pulse),
          6.0,
          false,
        ),
        VaultNodeState.failed => (palette.failure, 10.0, false),
        VaultNodeState.later => (palette.gray.withValues(alpha: .7), 3.0, true),
      };
      final rect = Rect.fromLTWH(x, mid - height / 2, width, height);
      if (outline) {
        canvas.drawRect(
          rect.deflate(.5),
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke,
        );
      } else {
        canvas.drawRect(rect, Paint()..color = color);
      }
    }
  }

  @override
  bool shouldRepaint(_VaultBarPainter oldDelegate) =>
      oldDelegate.still != still || oldDelegate.palette != palette;
}
