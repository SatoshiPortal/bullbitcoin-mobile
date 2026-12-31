import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../generated/l10n/bull_ui_localizations.dart';
import '../../generated/l10n/bull_ui_localizations_en.dart';
import '../theme/payment_animation_palette.dart';
import 'bull_payment_progress.dart';
import 'exchange/exchange_mark.dart';
import 'payment_node_layout.dart' show followSystemFontsForPaymentLabels;
import 'payment_scenes.dart';

export 'payment_scenes.dart' show BullPaymentNetwork, BullPaymentPhase;

/// Past the end of every scene's announcement, the swap pump's the longest.
const _settledSentElapsed = 10.0;

/// Decorative payment scene. Only the caller decides the payment outcome.
class BullPaymentAnimation extends StatefulWidget {
  final BullPaymentNetwork network;
  final BullPaymentPhase phase;
  final BullPaymentDirection direction;

  /// Proven protocol steps drawn by the scene, or null for the decorative
  /// default.
  final BullPaymentProgress? progress;

  /// Translated real status of the tracked object, shown top right. Falls
  /// back to a direction-aware word for the phase.
  final String? statusTag;

  /// Translated top-left descriptor replacing the network's own, for a flow
  /// that borrows another network's scene.
  final String? descriptor;
  final VoidCallback? onImpact;
  final VoidCallback? onDone;

  /// Draw only the illustration frame; the transition supplies the text.
  final bool framed;

  const BullPaymentAnimation({
    super.key,
    required this.network,
    required this.phase,
    this.direction = BullPaymentDirection.outgoing,
    this.progress,
    this.statusTag,
    this.descriptor,
    this.onImpact,
    this.onDone,
    this.framed = false,
  });

  @override
  State<BullPaymentAnimation> createState() => _BullPaymentAnimationState();
}

class _BullPaymentAnimationState extends State<BullPaymentAnimation>
    with SingleTickerProviderStateMixin {
  final _frame = _PaymentFrame();
  late final Ticker _ticker;
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<AccelerometerEvent>? _motion;
  bool _visible = false;
  bool _reduced = false;
  ui.Image? _mark;

  /// Whether this network already tried the mark, so a permanently failing
  /// asset is not reloaded on every parent rebuild.
  bool _markTried = false;
  bool _impacted = false;
  bool _done = false;
  Duration? _lastTick;
  double _targetRoll = 0;
  double _springVelocity = 0;

  /// The uninterrupted frame time of broadcast or detection.
  double? _sentAt;

  double? get _terminalAt => switch ((widget.network, widget.phase)) {
    (
      BullPaymentNetwork.bitcoin ||
          BullPaymentNetwork.ark ||
          BullPaymentNetwork.arkExit ||
          BullPaymentNetwork.boltz,
      BullPaymentPhase.success,
    ) =>
      1.1,
    (
      BullPaymentNetwork.appSetup || BullPaymentNetwork.walletSetup,
      BullPaymentPhase.success,
    ) =>
      setupImpactAt,
    (BullPaymentNetwork.exchange, BullPaymentPhase.success) => exchangeFlashAt,
    (BullPaymentNetwork.lightning, BullPaymentPhase.success) => 1,
    (BullPaymentNetwork.liquid, BullPaymentPhase.success) => 1.2,
    (
      BullPaymentNetwork.bitcoin ||
          BullPaymentNetwork.lightning ||
          BullPaymentNetwork.boltz,
      BullPaymentPhase.failed,
    ) =>
      paymentFailureAt,
    (_, BullPaymentPhase.failed) => 1.6,
    _ => null,
  };

  bool get _hasTerminalImpact =>
      widget.network != BullPaymentNetwork.bitcoin ||
      (widget.phase == BullPaymentPhase.failed &&
          widget.progress?.refund != BullPaymentRefund.available);

  @override
  void initState() {
    super.initState();
    followSystemFontsForPaymentLabels();
    _ticker = createTicker(_tick);
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _updateActivity());
    if (widget.network == BullPaymentNetwork.exchange) unawaited(_loadMark());
    final setup = widget.progress?.setup;
    if (setup is BullWalletSetupScene &&
        widget.phase == BullPaymentPhase.success) {
      // Opened once everything is ready: only the end is left to show.
      _frame.setupBeats.observe(
        setup,
        double.negativeInfinity,
        finished: false,
      );
    }
    _observeSetup();
  }

  void _observeSetup() {
    final setup = widget.progress?.setup;
    if (setup is! BullWalletSetupScene) return;
    _frame.setupBeats.observe(
      setup,
      _frame.time,
      finished: widget.phase == BullPaymentPhase.success,
    );
    // The end waits for the parts that are still moving.
    if (widget.phase == BullPaymentPhase.success && !_impacted) {
      _frame.elapsed = _frame.setupBeats.since('end', _frame.time);
    }
  }

  Future<void> _loadMark() async {
    _markTried = true;
    final mark = await loadExchangeMark();
    if (mounted && mark != null) setState(() => _mark = mark);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context);
    if (_reduced != reduced) {
      _reduced = reduced;
      _frame.resetPose();
      _springVelocity = 0;
    }
    _updateActivity();
  }

  @override
  void didUpdateWidget(BullPaymentAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    final setup = widget.progress?.setup;
    final previous = oldWidget.progress?.setup;
    if (setup != null && setup != previous) {
      _frame.previousSetup = previous;
      if (widget.phase != BullPaymentPhase.success) _frame.elapsed = 0;
    }
    if (widget.network != oldWidget.network &&
        (widget.network == BullPaymentNetwork.exchange ||
            oldWidget.network == BullPaymentNetwork.exchange)) {
      _markTried = false;
    }
    if (widget.network == BullPaymentNetwork.exchange &&
        _mark == null &&
        !_markTried) {
      unawaited(_loadMark());
    }
    // A Lightning payment strikes when it completes, unless it already did. One
    // opened after the fact has nothing new to announce.
    if (widget.network == BullPaymentNetwork.lightning &&
        widget.phase == BullPaymentPhase.success &&
        oldWidget.phase == BullPaymentPhase.sending &&
        widget.network == oldWidget.network) {
      _sentAt ??= _frame.time;
    }
    // A refundable swap keeps sending, but the moment it broke is its own.
    final broke =
        widget.progress?.failedAt != null &&
        oldWidget.progress?.failedAt == null;
    if (broke ||
        widget.phase != oldWidget.phase ||
        widget.network != oldWidget.network ||
        widget.direction != oldWidget.direction) {
      _frame.elapsed = 0;
      _impacted = false;
      _done = false;
      _observeSetup();
      _updateActivity();
    } else {
      _observeSetup();
    }
    if (widget.network != oldWidget.network ||
        widget.direction != oldWidget.direction ||
        widget.phase == BullPaymentPhase.initiated) {
      _sentAt = null;
    }
  }

  /// Whether the payment is on the network: the moment its scene flashes.
  bool get _hasReachedNetwork {
    final progress = widget.progress;
    if (progress == null) return false;
    return switch (widget.network) {
      BullPaymentNetwork.bitcoin ||
      BullPaymentNetwork.liquid => progress.hasReachedSent,
      // The claim broadcast.
      BullPaymentNetwork.boltz =>
        progress.completed >= 3 &&
            progress.failedAt == null &&
            progress.currentState != BullPaymentStepState.held,
      // The money is in: it strikes the seal.
      BullPaymentNetwork.exchange => progress.isPaidIn,
      _ => false,
    };
  }

  /// How long after its moment, and after success, a scene keeps moving.
  ({double moment, double success}) get _settleTime => switch (widget.network) {
    BullPaymentNetwork.lightning => (moment: 1.7, success: 0),
    BullPaymentNetwork.boltz => (moment: 7.5, success: 3),
    BullPaymentNetwork.exchange => (moment: 0, success: 2.5),
    _ => (moment: 0, success: 0),
  };

  void _updateSentTime() {
    if (widget.phase == BullPaymentPhase.sending && _hasReachedNetwork) {
      _sentAt ??= _frame.time;
    } else if (widget.phase != BullPaymentPhase.success) {
      _sentAt = null;
    }
    final progress = widget.progress;
    if (_sentAt == _frame.time &&
        progress != null &&
        progress.completed >
            (progress.exchange?.paidInStep ?? progress.total)) {
      // An order opened after its money went in has nothing new to announce.
      _sentAt = _frame.time - _settledSentElapsed;
    }
    if (_reduced && _sentAt != null) {
      // Once shown in its settled pose, this observation must not flash on resume.
      _sentAt = _frame.time - _settledSentElapsed;
    }
  }

  /// Whether the scene keeps moving after its payment went through.
  bool get _loops =>
      (widget.network == BullPaymentNetwork.lightning ||
          widget.network == BullPaymentNetwork.exchange) &&
      widget.phase == BullPaymentPhase.success;

  bool get _setupFailure =>
      widget.network.isSetup && widget.phase == BullPaymentPhase.failed;

  void _updateActivity() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final active =
        _visible &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
    if (!active || _reduced || (_done && !_loops) || _setupFailure) {
      _ticker.stop();
      _lastTick = null;
      unawaited(_motion?.cancel());
      _motion = null;
      _targetRoll = 0;
      if (active &&
          (_reduced || _setupFailure) &&
          !_done &&
          _terminalAt != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              (_reduced || _setupFailure) &&
              _terminalAt != null &&
              !_done) {
            _finish();
          }
        });
      }
      return;
    }
    if (!_ticker.isActive) _ticker.start();
    if (_done) {
      // Only the closing loop is left: it does not need the tilt sensor.
      unawaited(_motion?.cancel());
      _motion = null;
      _targetRoll = 0;
      return;
    }
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      _motion ??=
          accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval)
              .listen((event) {
                final angle = math.atan2(event.x, event.y.abs());
                if (angle.isFinite) _targetRoll = angle.clamp(-0.35, 0.35);
              }, onError: (Object _) => _targetRoll = 0);
    }
  }

  void _tick(Duration timestamp) {
    final delta = timestamp - (_lastTick ?? timestamp);
    _lastTick = timestamp;
    final elapsed = delta.inMicroseconds / 1e6;
    final dt = math.min(0.04, elapsed);
    _frame.elapsed += elapsed;
    _frame.time += elapsed;
    _frame.roll += (_targetRoll - _frame.roll) * math.min(1, dt * 9);
    _springVelocity +=
        ((-_frame.roll - _frame.springRoll) * 40 - _springVelocity * 9) * dt;
    _frame.springRoll += _springVelocity * dt;
    _frame.repaint();
    final terminalAt = _terminalAt;
    if (terminalAt == null) return;
    if (_hasTerminalImpact && !_impacted && _frame.elapsed >= terminalAt) {
      _impacted = true;
      widget.onImpact?.call();
    }
    final finished = widget.network.isSetup
        ? setupSettled(widget.network, widget.phase, _frame.elapsed)
        : _frame.elapsed >= terminalAt + .5 &&
              (widget.phase != BullPaymentPhase.success || _hasSettled);
    if (finished && !_done) _finish();
  }

  bool get _hasSettled {
    final settle = _settleTime, sentAt = _sentAt;
    return _frame.elapsed >= settle.success &&
        (sentAt == null || _frame.time - sentAt >= settle.moment);
  }

  void _finish() {
    _done = true;
    _updateActivity();
    if (widget.network.isSetup && widget.phase == BullPaymentPhase.success) {
      _frame.elapsed = settledSceneElapsed;
      _frame.repaint();
    }
    widget.onDone?.call();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(_motion?.cancel());
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  PaymentSceneText _text(BuildContext context) => PaymentSceneText.resolve(
    Localizations.of<BullUiLocalizations>(context, BullUiLocalizations) ??
        BullUiLocalizationsEn(),
    network: widget.network,
    phase: widget.phase,
    direction: widget.direction,
    statusTag: widget.statusTag,
    descriptor: widget.descriptor,
    steps: widget.progress?.steps ?? const [],
    exchange: widget.progress?.exchange,
  );

  @override
  Widget build(BuildContext context) {
    _updateSentTime();
    assert(
      widget.network.isSetup == (widget.progress?.setup != null),
      'Only setup networks take setup details.',
    );
    assert(
      (widget.network == BullPaymentNetwork.exchange) ==
          (widget.progress?.exchange != null),
      'Only the exchange network takes exchange details.',
    );
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _PaymentPainter(
              _frame,
              widget.network,
              widget.phase,
              widget.direction,
              widget.progress,
              _text(context),
              _reduced,
              widget.framed,
              _sentAt,
              _mark,
              Theme.of(context).extension<PaymentAnimationPalette>() ??
                  PaymentAnimationPalette.standard,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class _PaymentFrame extends ChangeNotifier {
  final scenes = PaymentScenes();
  BullSetupScene? previousSetup;
  final setupBeats = WalletSetupBeats();
  double elapsed = 0;
  double time = 0;
  double roll = 0;
  double springRoll = 0;

  void repaint() => notifyListeners();

  void resetPose() {
    roll = 0;
    springRoll = 0;
  }
}

class _PaymentPainter extends CustomPainter {
  final _PaymentFrame frame;
  final BullPaymentNetwork network;
  final BullPaymentPhase phase;
  final BullPaymentDirection direction;
  final BullPaymentProgress? progress;
  final PaymentSceneText text;
  final bool reduced;
  final bool framed;
  final double? sentAt;
  final ui.Image? mark;
  final PaymentAnimationPalette palette;

  _PaymentPainter(
    this.frame,
    this.network,
    this.phase,
    this.direction,
    this.progress,
    this.text,
    this.reduced,
    this.framed,
    this.sentAt,
    this.mark,
    this.palette,
  ) : super(repaint: frame);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final settled = reduced || setupSettled(network, phase, frame.elapsed);
    frame.scenes.paint(
      canvas,
      size,
      network: network,
      phase: phase,
      elapsed: settled ? settledSceneElapsed : frame.elapsed,
      time: settled ? 0 : frame.time,
      roll: settled ? 0 : frame.roll,
      springRoll: settled ? 0 : frame.springRoll,
      palette: palette,
      direction: direction,
      stepCount: progress?.total ?? 0,
      completed: progress?.completed ?? 0,
      failedAt: progress?.failedAt,
      skippedAt: progress?.skippedAt,
      refund: progress?.refund,
      currentState: progress?.currentState ?? BullPaymentStepState.active,
      currentFraction: progress?.currentFraction,
      setup: progress?.setup,
      previousSetup: frame.previousSetup,
      setupBeats: settled ? null : frame.setupBeats,
      exchange: progress?.exchange,
      swapRoute: progress?.swapRoute,
      exchangeMark: mark,
      // Framed scenes keep the step labels and the captions of the diagram's
      // own ends; the header above the frame already carries the descriptor
      // and the tag.
      text: framed
          ? PaymentSceneText(steps: text.steps, ends: text.ends)
          : text,
      reduced: settled,
      framed: framed,
      sentElapsed: switch (sentAt) {
        final sent? => settled ? _settledSentElapsed : frame.time - sent,
        null => null,
      },
    );
  }

  @override
  bool shouldRepaint(_PaymentPainter oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.network != network ||
      oldDelegate.phase != phase ||
      oldDelegate.direction != direction ||
      oldDelegate.progress != progress ||
      oldDelegate.text != text ||
      oldDelegate.reduced != reduced ||
      oldDelegate.framed != framed ||
      oldDelegate.sentAt != sentAt ||
      oldDelegate.mark != mark ||
      oldDelegate.palette != palette;
}
