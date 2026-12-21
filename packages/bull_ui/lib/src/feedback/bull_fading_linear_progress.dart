import 'package:bull_ui/src/feedback/bull_refresh_scope.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// A thin [LinearProgressIndicator] that fades in/out on [trigger].
class BullFadingLinearProgress extends StatelessWidget {
  /// Default thickness of the unified progress track.
  static const double defaultHeight = 3.0;

  const BullFadingLinearProgress({
    super.key,
    required this.trigger,
    this.height = defaultHeight,
    this.backgroundColor,
    this.foregroundColor,
    this.value,
    this.duration = const Duration(milliseconds: 1000),
    this.fadeIn = true,
    this.onHidden,
  });

  /// When true the bar is shown; when false it fades out.
  final bool trigger;

  /// Bar thickness.
  final double height;

  /// Track colour (defaults to `context.bull.surfaceContainerHighest`).
  final Color? backgroundColor;

  /// Progress colour (defaults to `primaryText` in dark mode, `primary` in light mode).
  final Color? foregroundColor;

  /// The filled proportion, or `null` for indeterminate motion.
  final double? value;

  /// Fade animation duration.
  final Duration duration;

  /// Whether the line fades in rather than appearing at full opacity.
  final bool fadeIn;

  /// Called when a previously shown bar has faded out.
  final VoidCallback? onHidden;

  @override
  Widget build(BuildContext context) =>
      BullRefreshScope.of(context)?.suppressProgress == true
      ? SizedBox(height: height)
      : _FadingLine(progress: this);
}

class _FadingLine extends StatefulWidget {
  final BullFadingLinearProgress progress;

  const _FadingLine({required this.progress});

  @override
  State<_FadingLine> createState() => _FadingLineState();
}

class _FadingLineState extends State<_FadingLine> {
  late bool _tickerEnabled;

  @override
  void initState() {
    super.initState();
    _tickerEnabled = widget.progress.trigger;
  }

  @override
  void didUpdateWidget(_FadingLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.progress.trigger && !oldWidget.progress.trigger) {
      setState(() => _tickerEnabled = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.progress;
    final theme = Theme.of(context);
    final colors = theme.extension<BullTheme>();
    final dark = theme.brightness == Brightness.dark;
    final foregroundColor =
        progress.foregroundColor ??
        (colors == null ? null : (dark ? colors.primaryText : colors.primary));
    final backgroundColor =
        progress.backgroundColor ?? colors?.surfaceContainerHighest;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      height: progress.height,
      child: AnimatedOpacity(
        opacity: progress.trigger ? 1.0 : 0.0,
        duration: progress.trigger && !progress.fadeIn
            ? Duration.zero
            : progress.duration,
        onEnd: () {
          void finish() {
            if (!mounted || widget.progress.trigger || !_tickerEnabled) return;
            setState(() => _tickerEnabled = false);
            widget.progress.onHidden?.call();
          }

          if (SchedulerBinding.instance.schedulerPhase ==
              SchedulerPhase.persistentCallbacks) {
            WidgetsBinding.instance.addPostFrameCallback((_) => finish());
          } else {
            finish();
          }
        },
        child: TickerMode(
          enabled: _tickerEnabled && !disableAnimations,
          child: ProgressIndicatorTheme(
            data: ProgressIndicatorTheme.of(context).copyWith(
              color: foregroundColor,
              linearTrackColor: backgroundColor,
              borderRadius: BorderRadius.zero,
              stopIndicatorRadius: 0,
              trackGap: 0,
            ),
            child: LinearProgressIndicator(
              value: progress.value,
              backgroundColor: backgroundColor,
              color: foregroundColor,
            ),
          ),
        ),
      ),
    );
  }
}
