import 'package:bull_ui/src/feedback/bull_refresh_scope.dart';
import 'package:material_ui/material_ui.dart';

/// A thin [LinearProgressIndicator] that fades in/out on [trigger].
class BullFadingLinearProgress extends StatelessWidget {
  const BullFadingLinearProgress({
    super.key,
    required this.trigger,
    this.height = 1.5,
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

  /// Track colour (defaults to the ambient theme).
  final Color? backgroundColor;

  /// Progress colour (defaults to the ambient theme).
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
    return SizedBox(
      height: progress.height,
      child: AnimatedOpacity(
        opacity: progress.trigger ? 1.0 : 0.0,
        duration: progress.trigger && !progress.fadeIn
            ? Duration.zero
            : progress.duration,
        onEnd: () {
          if (!widget.progress.trigger && _tickerEnabled) {
            setState(() => _tickerEnabled = false);
            widget.progress.onHidden?.call();
          }
        },
        child: TickerMode(
          enabled: _tickerEnabled,
          child: LinearProgressIndicator(
            value: progress.value,
            backgroundColor: progress.backgroundColor,
            color: progress.foregroundColor,
          ),
        ),
      ),
    );
  }
}
