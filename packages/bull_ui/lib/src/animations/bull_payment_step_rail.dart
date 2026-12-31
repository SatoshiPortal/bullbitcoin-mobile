import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../generated/l10n/bull_ui_localizations.dart';
import '../theme/payment_animation_palette.dart';
import 'bull_payment_progress.dart';
import 'payment_scenes.dart';

/// Sets the user's own part of an order apart from its payout.
const _partGap = 14.0;

/// One segment per observed status; the step name and count remain in a spoken live region.
/// Held steps are dashed; a refund follows its red failure and ends green, and
/// a payment that stopped for good ends on it.
class BullPaymentStepRail extends StatefulWidget {
  final BullPaymentProgress progress;
  final BullPaymentNetwork network;
  final BullPaymentPhase phase;
  final PaymentAnimationPalette palette;
  final bool reduced;

  const BullPaymentStepRail({
    super.key,
    required this.progress,
    required this.network,
    required this.phase,
    required this.palette,
    required this.reduced,
  });

  @override
  State<BullPaymentStepRail> createState() => _BullPaymentStepRailState();
}

class _BullPaymentStepRailState extends State<BullPaymentStepRail>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(BullPaymentStepRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPulse();
  }

  int? get _failedIndex {
    final failed = widget.progress.failedAt;
    if (failed != null) return failed;
    if (widget.phase != BullPaymentPhase.failed) return null;
    final current = widget.progress.current;
    return current ?? widget.progress.total - 1;
  }

  int get _visualCurrent {
    final progress = widget.progress;
    final sent = progress.sentStep;
    if (widget.phase == BullPaymentPhase.sending &&
        sent != null &&
        progress.current == sent &&
        progress.hasReachedSent) {
      return sent + 1;
    }
    return progress.completed;
  }

  bool get _pulsing =>
      !widget.reduced &&
      widget.progress.setup == null &&
      (_failedIndex == null ||
          widget.progress.refund == BullPaymentRefund.available) &&
      widget.phase != BullPaymentPhase.success &&
      _visualCurrent < widget.progress.total &&
      widget.progress.currentState != BullPaymentStepState.held &&
      widget.progress.currentState != BullPaymentStepState.waiting;

  void _syncPulse() {
    if (_pulsing) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
      _pulse.value = 1;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.progress;
    final palette = widget.palette;
    final l10n = BullUiLocalizations.of(context);
    final failed = _failedIndex;
    final success = widget.phase == BullPaymentPhase.success;
    final visualCurrent = _visualCurrent;
    final segments =
        failed == null ||
            progress.refund != null ||
            progress.setup != null ||
            progress.exchange?.expired == true
        ? progress.total
        : failed + 1;
    final refundAt = switch (progress.refund) {
      _ when failed == null => null,
      BullPaymentRefund.available => failed + 1,
      BullPaymentRefund.done => progress.total - 1,
      null => null,
    };
    // Lighting the next segment does not mean the chain has reached it.
    final shown = success
        ? progress.total - 1
        : refundAt?.clamp(0, progress.total - 1) ??
              failed ??
              progress.current ??
              progress.total - 1;
    final label = progress.steps[shown];
    final stepText = progress.setup != null && failed != null
        ? label
        : failed == null || refundAt != null
        ? l10n.paymentStepOf(shown + 1, progress.total, label)
        : l10n.paymentStepFailed(shown + 1, progress.total, label);
    final leftText = failed == null && progress.setup == null
        ? l10n.paymentStepsLeft(
            // Statuses still ahead of the current one. A payment sitting in
            // its last status without the success phase is not complete yet.
            success || progress.isComplete
                ? 0
                : (progress.total - 1 - shown).clamp(1, progress.total),
          )
        : null;
    return Semantics(
      container: true,
      liveRegion: true,
      label: leftText == null ? stepText : '$stepText. $leftText',
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) => Row(
            children: [
              for (var i = 0; i < segments; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: i == segments - 1
                          ? 0
                          : i + 1 == progress.exchange?.paidInStep
                          ? _partGap
                          : 4,
                    ),
                    child: SizedBox(
                      height: 12,
                      child: Center(
                        child: _segment(i, visualCurrent, failed, palette),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _segment(int i, int current, int? failed, PaymentAnimationPalette p) {
    final progress = widget.progress;
    if (i == failed) {
      return Container(height: 6, color: p.failure);
    }
    if (failed != null && progress.refund != null && i > failed) {
      if (progress.refund == BullPaymentRefund.done) {
        return Container(height: 6, color: p.success);
      }
      if (i > failed + 1) return _pending(p);
      final alpha = widget.reduced ? 1.0 : .45 + .55 * _pulse.value;
      return Container(height: 6, color: p.foreground.withValues(alpha: alpha));
    }
    if (i == progress.skippedAt) {
      return Container(height: 6, color: p.gray);
    }
    if (failed != null && i > failed) return _pending(p);
    if (widget.phase == BullPaymentPhase.success || i < current) {
      return Container(height: 6, color: p.success);
    }
    if (i == current) {
      final alpha = widget.reduced ? 1.0 : .45 + .55 * _pulse.value;
      return switch (progress.currentState) {
        BullPaymentStepState.waiting => _pending(p),
        BullPaymentStepState.active || BullPaymentStepState.broadcast =>
          Container(height: 6, color: p.foreground.withValues(alpha: alpha)),
        BullPaymentStepState.held => SizedBox(
          height: 6,
          width: double.infinity,
          child: CustomPaint(painter: _HeldRailSegment(p.gray)),
        ),
      };
    }
    return _pending(p);
  }

  Widget _pending(PaymentAnimationPalette p) => Container(
    height: 4,
    decoration: BoxDecoration(
      border: Border.all(color: p.gray.withValues(alpha: .7)),
    ),
  );
}

class _HeldRailSegment extends CustomPainter {
  final Color color;

  const _HeldRailSegment(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var x = 0.0; x < size.width; x += 8) {
      canvas.drawRect(
        Rect.fromLTWH(x, 0, math.min(4, size.width - x), size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_HeldRailSegment oldDelegate) =>
      oldDelegate.color != color;
}
