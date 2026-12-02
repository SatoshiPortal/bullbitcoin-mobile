import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../generated/l10n/bull_ui_localizations.dart';
import '../theme/bull_shapes.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import '../theme/payment_animation_palette.dart';
import 'bull_payment_animation.dart';
import 'bull_payment_progress.dart';
import 'bull_payment_step_rail.dart';

/// Hosts the presentation of one payment attempt. Dismissing it only hides the
/// presentation; no callback starts, cancels, or settles a payment.
class BullPaymentTransition extends StatefulWidget {
  final BullPaymentNetwork network;
  final BullPaymentPhase phase;
  final BullPaymentDirection direction;
  final BullPaymentProgress? progress;

  /// Translated real status of the tracked payment, shown as the scene tag.
  final String? statusTag;

  /// Translated top-left descriptor replacing the network's own.
  final String? descriptor;
  final String status;

  /// Owner supplied control shown under the step rail (for example the
  /// Status | Details switch).
  final Widget? bottom;
  final VoidCallback? onBackdropTap;
  final VoidCallback? onBack;
  final VoidCallback onDone;

  const BullPaymentTransition({
    super.key,
    required this.network,
    required this.phase,
    this.direction = BullPaymentDirection.outgoing,
    this.progress,
    this.statusTag,
    this.descriptor,
    required this.status,
    this.bottom,
    this.onBackdropTap,
    this.onBack,
    required this.onDone,
  });

  @override
  State<BullPaymentTransition> createState() => _BullPaymentTransitionState();
}

class _BullPaymentTransitionState extends State<BullPaymentTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro;
  late final AppLifecycleListener _lifecycle;
  late final String _initialStatus;
  bool _canAdvance = false;
  bool _reduced = false;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _initialStatus = widget.status;
    _intro = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..addStatusListener(_introStatus);
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _updateIntro());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context);
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _updateIntro();
  }

  void _updateIntro() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (widget.network.isSetup ||
        _reduced ||
        _canAdvance ||
        !_visible ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      _intro.stop();
    } else if (!_intro.isAnimating) {
      _intro.forward();
    }
  }

  void _introStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      setState(() => _canAdvance = true);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showIntro =
        widget.progress?.setup == null && !_reduced && !_canAdvance;
    final palette =
        Theme.of(context).extension<PaymentAnimationPalette>() ??
        PaymentAnimationPalette.standard;
    final setup = widget.network.isSetup;
    final successful = !showIntro && widget.phase == BullPaymentPhase.success;
    final headline = successful && !setup
        ? widget.progress?.steps.last ?? widget.status
        : showIntro
        ? _initialStatus
        : widget.status;
    // The rail text turns orange for a broadcast current step; the headline
    // follows it (success stays green, failure keeps the foreground).
    final broadcast =
        !successful &&
        widget.phase != BullPaymentPhase.failed &&
        widget.progress?.failedAt == null &&
        widget.progress?.currentState == BullPaymentStepState.broadcast;
    return Listener(
      behavior: HitTestBehavior.opaque,
      child: Material(
        color: palette.background,
        child: Stack(
          fit: StackFit.expand,
          children: [
            BullPaymentAnimation(
              network: widget.network,
              phase: showIntro ? BullPaymentPhase.initiated : widget.phase,
              direction: widget.direction,
              progress: widget.progress,
              statusTag: widget.statusTag,
              descriptor: widget.descriptor,
              onImpact: HapticFeedback.mediumImpact,
              onDone: widget.onDone,
            ),
            if (setup)
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 44, 22, 0),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            BullUiLocalizations.of(context).setupHeader,
                            style: context.bullType.body.copyWith(
                              color: palette.foreground,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(color: palette.gray),
                            borderRadius: BorderRadius.circular(
                              context.bullShapes.chip,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ColoredBox(
                                color: palette.gray,
                                child: const SizedBox.square(dimension: 6),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                widget.network == BullPaymentNetwork.appSetup
                                    ? BullUiLocalizations.of(context)
                                          .setupStorageChip
                                    : BullUiLocalizations.of(context)
                                          .setupWalletChip,
                                style: context.bullType.body.copyWith(
                                  color: palette.foreground,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (widget.onBackdropTap case final onBackdropTap?)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: onBackdropTap,
              ),
            if (widget.onBack case final onBack?)
              SafeArea(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: BackButton(
                    color: palette.foreground,
                    onPressed: onBack,
                  ),
                ),
              ),
            SafeArea(
              minimum: const EdgeInsets.fromLTRB(
                BullSpacing.lg,
                64,
                BullSpacing.lg,
                BullSpacing.lg,
              ),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: SingleChildScrollView(
                  reverse: true,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          palette.background.withValues(alpha: 0),
                          palette.background,
                        ],
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(BullSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              headline,
                              style: context.bullType.display.copyWith(
                                fontFamily: BullTypography.brandFamily,
                                color: successful
                                    ? palette.success
                                    : broadcast
                                    ? palette.broadcast
                                    : palette.foreground,
                              ),
                            ),
                          ),
                          if (successful && headline != widget.status)
                            Text(
                              widget.status,
                              style: context.bullType.body.copyWith(
                                color: palette.foreground,
                              ),
                            ),
                          if (widget.progress case final progress?)
                            BullPaymentStepRail(
                              progress: progress,
                              network: widget.network,
                              phase: widget.phase,
                              palette: palette,
                              reduced: _reduced,
                            ),
                          ?widget.bottom,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
