import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../overview/wallet_detail_history.dart';

/// Silent Payments scan (prototype `sp-scan`). Each section owns its bottom
/// action, so the page leaves the scrolling and the footer to it.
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
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack ?? () => Navigator.maybePop(context),
    scrollable: false,
    applyHorizontalPadding: false,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (autoScan case final status?)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              BullSpacing.xs,
              BullSpacing.page,
              0,
            ),
            child: Row(
              children: [
                BullStatusDot(
                  tone: status.isEnabled
                      ? BullStatusTone.success
                      : BullStatusTone.neutral,
                ),
                const Gap(BullSpacing.xs),
                Expanded(
                  child: Text(
                    status.label,
                    style: context.bullType.caption.copyWith(
                      color: context.bull.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (warning case final card?)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              BullSpacing.sm,
              BullSpacing.page,
              0,
            ),
            child: card,
          ),
        Expanded(child: content),
      ],
    ),
  );
}

enum SpScanStatusKind { error, caughtUp, resume }

/// A scan outcome or the scan waiting to run: the status as a display heading
/// with its detail, and the action that follows from it.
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
    final colors = context.bull;
    final type = context.bullType;
    final tone = switch (kind) {
      SpScanStatusKind.error => BullStatusTone.error,
      SpScanStatusKind.caughtUp => BullStatusTone.success,
      SpScanStatusKind.resume => BullStatusTone.neutral,
    };
    final muted = type.body.copyWith(color: colors.textMuted);
    final summary = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.page,
        BullSpacing.xl,
        BullSpacing.page,
        BullSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: BullStatusDot(tone: tone),
                ),
                const Gap(BullSpacing.sm),
                Expanded(
                  child: Text(
                    title,
                    style: type.sheetTitle.copyWith(
                      color: kind == SpScanStatusKind.error
                          ? colors.error
                          : colors.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (detail case final text?) ...[
            const Gap(BullSpacing.xs),
            Text(text, style: muted),
          ],
          if (duration case final text?) ...[
            const Gap(BullSpacing.xs),
            Text(text, style: muted),
          ],
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
          _BottomAction(label: label, onPressed: onAction, primary: true),
      ],
    );
  }
}

typedef SpScanHeightTick = ({int height, String label});

/// Where the first scan starts: a slider between the earliest birthday and the
/// tip, quick picks, and the exact height.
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
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              BullSpacing.md,
              BullSpacing.page,
              BullSpacing.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.prompt,
                  style: context.bullType.body.copyWith(
                    color: colors.textMuted,
                  ),
                ),
                const Gap(BullSpacing.lg),
                Slider(
                  value: _height.toDouble().clamp(
                    widget.minBirthday.toDouble(),
                    widget.tip.toDouble(),
                  ),
                  min: widget.minBirthday.toDouble(),
                  max: widget.tip.toDouble(),
                  activeColor: colors.primary,
                  inactiveColor: colors.outlineVariant,
                  onChanged: widget.minBirthday == widget.tip
                      ? null
                      : (v) => _setHeight(v.round()),
                ),
                Wrap(
                  spacing: BullSpacing.xs,
                  runSpacing: BullSpacing.xs,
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
                const Gap(BullSpacing.lg),
                BullSectionHeader(
                  title: widget.heightLabel,
                  padding: const EdgeInsetsDirectional.only(
                    bottom: BullSpacing.xs,
                  ),
                ),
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
          primary: true,
        ),
      ],
    );
  }
}

/// A running scan (prototype `sp-scan`): the percentage as a display figure,
/// the step and block, the bar, the elapsed and remaining times, and Stop.
class SpScanProgressSection extends StatelessWidget {
  final String? phase;
  final double progress;
  final String percent;
  final String count;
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
    required this.timing,
    this.error,
    required this.stopLabel,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final detail = [?phase, count].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              28,
              BullSpacing.page,
              BullSpacing.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    percent,
                    style: type.bigAmount.copyWith(color: colors.text),
                  ),
                ),
                const Gap(BullSpacing.xs),
                Text(
                  detail,
                  style: type.body.copyWith(color: colors.textMuted),
                ),
                const Gap(BullSpacing.lg),
                ExcludeSemantics(
                  child: WalletDetailProgressTrack(
                    value: progress > 0 ? progress : null,
                  ),
                ),
                const Gap(BullSpacing.lg),
                timing,
                if (error case final message?) ...[
                  const Gap(BullSpacing.md),
                  BullText(
                    message,
                    role: BullTextRole.body,
                    fontWeight: FontWeight.w500,
                    color: colors.error,
                    textAlign: TextAlign.center,
                    maxLines: 5,
                  ),
                ],
              ],
            ),
          ),
        ),
        _BottomAction(label: stopLabel, onPressed: onStop),
      ],
    );
  }
}

/// Sits where the page shell's footer would: the same insets and safe area.
class _BottomAction extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  const _BottomAction({
    required this.label,
    required this.onPressed,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.only(bottom: BullSpacing.md),
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        BullSpacing.page,
        BullSpacing.sm,
        BullSpacing.page,
        0,
      ),
      child: primary
          ? BullButton.primary(
              label: label,
              uppercase: true,
              onPressed: onPressed,
            )
          : BullButton.secondary(
              label: label,
              uppercase: true,
              onPressed: onPressed,
            ),
    ),
  );
}
