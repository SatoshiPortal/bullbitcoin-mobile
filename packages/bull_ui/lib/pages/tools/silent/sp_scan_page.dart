import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SpScanPage extends StatelessWidget {
  final String title;
  final Widget content;
  final ({bool isEnabled, String label})? autoScan;
  final Widget? warning;
  final VoidCallback? onBack;

  const SpScanPage({
    super.key,
    required this.title,
    required this.content,
    this.autoScan,
    this.warning,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: BackButton(onPressed: onBack),
      title: Text(
        title,
        style: context.bullType.subtitle.copyWith(fontWeight: FontWeight.w500),
      ),
    ),
    body: SafeArea(
      child: switch (autoScan) {
        final status? => Column(
          children: [
            Container(
              width: double.infinity,
              color: context.bull.surfaceContainerHighest,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    status.isEnabled
                        ? Icons.autorenew
                        : Icons.pan_tool_alt_outlined,
                    size: 16,
                    color: context.bull.textMuted,
                  ),
                  const Gap(8),
                  Expanded(
                    child: Text(
                      status.label,
                      style: context.bullType.label.copyWith(
                        fontWeight: FontWeight.w400,
                        color: context.bull.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (warning case final card?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: card,
              ),
            Expanded(child: content),
          ],
        ),
        null => content,
      },
    ),
  );
}

enum SpScanStatusKind { error, caughtUp, resume }

class SpScanStatusSection extends StatelessWidget {
  final SpScanStatusKind kind;
  final String title;
  final String? detail;
  final String? duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final ({String label, VoidCallback onDismiss})? dismiss;

  const SpScanStatusSection({
    super.key,
    required this.kind,
    required this.title,
    this.detail,
    this.duration,
    this.actionLabel,
    this.onAction,
    this.dismiss,
  });

  @override
  Widget build(BuildContext context) {
    final (icon, iconColor, titleColor) = switch (kind) {
      SpScanStatusKind.error => (
        Icons.error,
        context.bull.error,
        context.bull.error,
      ),
      SpScanStatusKind.caughtUp => (
        Icons.check_circle,
        context.bull.success,
        context.bull.success,
      ),
      SpScanStatusKind.resume => (Icons.search, context.bull.primary, null),
    };
    final caption = context.bullType.label.copyWith(
      fontWeight: FontWeight.w400,
      color: context.bull.textMuted,
    );
    final titleWidget = Text(
      title,
      style: context.bullType.body.copyWith(
        color: titleColor,
        fontWeight: kind == SpScanStatusKind.error ? null : FontWeight.w500,
      ),
      textAlign: kind == SpScanStatusKind.caughtUp ? null : TextAlign.center,
    );
    final summary = Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: iconColor, size: 72),
          const Gap(24),
          if (kind == SpScanStatusKind.error)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: titleWidget,
            )
          else
            titleWidget,
          if (kind == SpScanStatusKind.resume) const Gap(4),
          if (detail case final text?)
            Text(text, style: caption, textAlign: TextAlign.center),
          if (duration case final text?) ...[
            const Gap(8),
            Text(text, style: caption),
          ],
        ],
      ),
    );
    return Column(
      children: [
        Expanded(
          child: switch (dismiss) {
            final action? => Semantics(
              container: true,
              explicitChildNodes: true,
              button: true,
              enabled: true,
              label: action.label,
              onTap: action.onDismiss,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) => action.onDismiss(),
                child: summary,
              ),
            ),
            null => summary,
          },
        ),
        if (actionLabel case final label?)
          _BottomAction(label: label, onPressed: onAction),
      ],
    );
  }
}

typedef SpScanHeightTick = ({int height, String label});

class SpScanStartSection extends StatefulWidget {
  final int minBirthday;
  final int tip;
  final List<SpScanHeightTick> ticks;
  final String prompt;
  final String heightLabel;
  final String Function(int) startLabel;
  final ValueChanged<int> onStart;

  const SpScanStartSection({
    super.key,
    required this.minBirthday,
    required this.tip,
    required this.ticks,
    required this.prompt,
    required this.heightLabel,
    required this.startLabel,
    required this.onStart,
  });

  @override
  State<SpScanStartSection> createState() => _SpScanStartSectionState();
}

class _SpScanStartSectionState extends State<SpScanStartSection> {
  late int _height = widget.minBirthday;
  late final _controller = TextEditingController(text: '$_height');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setHeight(int height, {bool syncField = true}) {
    final clamped = height.clamp(widget.minBirthday, widget.tip);
    setState(() => _height = clamped);
    if (syncField) _controller.text = '$clamped';
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.prompt, style: context.bullType.body),
              const Gap(24),
              Slider(
                value: _height.toDouble().clamp(
                  widget.minBirthday.toDouble(),
                  widget.tip.toDouble(),
                ),
                min: widget.minBirthday.toDouble(),
                max: widget.tip.toDouble(),
                activeColor: context.bull.secondary,
                inactiveColor: context.bull.surfaceContainer,
                onChanged: widget.minBirthday == widget.tip
                    ? null
                    : (v) => _setHeight(v.round()),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final tick in widget.ticks)
                    BullButton.secondary(
                      size: BullButtonSize.small,
                      compact: true,
                      label: tick.label,
                      onPressed: () => _setHeight(tick.height),
                      textStyle: context.bullType.caption,
                    ),
                ],
              ),
              const Gap(24),
              Text(widget.heightLabel, style: context.bullType.body),
              const Gap(8),
              BullInputText(
                controller: _controller,
                value: _controller.text,
                digitsOnly: true,
                onChanged: (value) {
                  final parsed = int.tryParse(value);
                  if (parsed != null) _setHeight(parsed, syncField: false);
                },
              ),
            ],
          ),
        ),
      ),
      _BottomAction(
        label: widget.startLabel(_height),
        onPressed: () => widget.onStart(_height),
      ),
    ],
  );
}

class SpScanProgressSection extends StatelessWidget {
  final String? phase;
  final double progress;
  final String percent;
  final String count;
  final String blocksLabel;
  final Widget timing;
  final String? error;
  final String stopLabel;
  final VoidCallback onStop;

  const SpScanProgressSection({
    super.key,
    this.phase,
    required this.progress,
    required this.percent,
    required this.count,
    required this.blocksLabel,
    required this.timing,
    this.error,
    required this.stopLabel,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    final emphasis = context.bullType.body.copyWith(
      fontWeight: FontWeight.w500,
    );
    return Column(
      children: [
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (phase case final step?) ...[
                  Text(step, style: emphasis, textAlign: TextAlign.center),
                  const Gap(12),
                ],
                Text(percent, style: emphasis),
                const Gap(8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: LinearProgressIndicator(
                    value: progress > 0 ? progress : null,
                    minHeight: 6,
                    backgroundColor: context.bull.surface,
                    color: context.bull.primary,
                  ),
                ),
                const Gap(16),
                Text(count, style: emphasis, textAlign: TextAlign.center),
                const Gap(4),
                Text(
                  blocksLabel,
                  style: context.bullType.label.copyWith(
                    fontWeight: FontWeight.w400,
                    color: context.bull.textMuted,
                  ),
                ),
                const Gap(8),
                timing,
              ],
            ),
          ),
        ),
        if (error case final message?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              message,
              style: context.bullType.body.copyWith(color: context.bull.error),
              textAlign: TextAlign.center,
            ),
          ),
        _BottomAction(label: stopLabel, onPressed: onStop),
      ],
    );
  }
}

class _BottomAction extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;

  const _BottomAction({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
    child: BullButton.secondary(label: label, onPressed: onPressed),
  );
}
