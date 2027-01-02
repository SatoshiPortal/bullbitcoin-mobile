import '../generated/l10n/silent_localizations.dart' show SilentLocalizations;

import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// One labelled stop on the scan-start ruler.
typedef SpScanHeightTick = ({int height, String label});

enum _TickUnit { year, month, week }

int _unitDays(_TickUnit unit) => switch (unit) {
  _TickUnit.year => 365,
  _TickUnit.month => 30,
  _TickUnit.week => 7,
};

/// Builds the ruler stops for the first-scan start chooser, ordered leftmost
/// (oldest) to rightmost (newest).
List<SpScanHeightTick> spScanStartTicks({
  required SilentLocalizations loc,
  required int tip,
  required int minBirthday,
  required int blocksPerDay,
}) {
  final offsets = <({_TickUnit unit, int count})>[
    (unit: _TickUnit.year, count: 1),
    for (var months = 6; months >= 1; months--)
      (unit: _TickUnit.month, count: months),
    for (var weeks = 3; weeks >= 1; weeks--)
      (unit: _TickUnit.week, count: weeks),
  ];

  final ticks = <SpScanHeightTick>[
    (label: loc.silentScanTickEarliest, height: minBirthday),
  ];
  final seen = <int>{minBirthday};
  for (final o in offsets) {
    final height = tip - o.count * _unitDays(o.unit) * blocksPerDay;
    if (height <= minBirthday || height > tip || seen.contains(height)) {
      continue;
    }
    seen.add(height);
    final label = switch (o.unit) {
      _TickUnit.year => loc.silentDurationYears(o.count),
      _TickUnit.month => loc.silentDurationMonths(o.count),
      _TickUnit.week => loc.silentDurationWeeks(o.count),
    };
    ticks.add((label: label, height: height));
  }
  return ticks;
}

/// Approximate a block count as a human-readable duration.
String spBlocksToApproxDuration(
  SilentLocalizations loc,
  int blocks, {
  required int blocksPerDay,
}) {
  const hoursPerYear = 365 * 24;
  const hoursPerMonth = 30 * 24;
  var hours = blocks * 24 ~/ blocksPerDay;
  final years = hours ~/ hoursPerYear;
  hours %= hoursPerYear;
  final months = hours ~/ hoursPerMonth;
  hours %= hoursPerMonth;
  final days = hours ~/ 24;
  hours %= 24;

  final units = <String>[
    if (years > 0) loc.silentDurationYears(years),
    if (months > 0) loc.silentDurationMonths(months),
    if (days > 0) loc.silentDurationDays(days),
    if (hours > 0) loc.silentDurationHours(hours),
  ];
  if (units.isEmpty) return loc.silentDurationLessThanHour;
  return units.take(2).join(' ');
}

/// Compact human duration: "Xh Ym" / "Xm Ys" / "Xs".
String spFormatDuration(SilentLocalizations loc, int secs) {
  final s = secs < 0 ? 0 : secs;
  final hours = s ~/ 3600;
  final mins = (s % 3600) ~/ 60;
  final rem = s % 60;
  if (hours > 0) return loc.silentDurationHoursMinutes('$hours', '$mins');
  if (mins > 0) return loc.silentDurationMinutesSeconds('$mins', '$rem');
  return loc.silentDurationSeconds('$rem');
}

/// Silent Payments scan (prototype `sp-scan`). Each section owns its bottom
/// action, so the page leaves the scrolling and the footer to it.
class SpScanPage extends StatelessWidget {
  final Widget content;
  final bool? autoScanEnabled;
  final int? blindbitBlocksBehind;
  final VoidCallback? onBack;

  const SpScanPage({
    super.key,
    required this.content,
    this.autoScanEnabled,
    this.blindbitBlocksBehind,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final loc = SilentLocalizations.of(context);
    return BullPageShell(
      title: loc.silentScan,
      onBack: onBack ?? () => Navigator.maybePop(context),
      scrollable: false,
      applyHorizontalPadding: false,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (autoScanEnabled case final isEnabled?)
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
                    tone: isEnabled
                        ? BullStatusTone.success
                        : BullStatusTone.neutral,
                  ),
                  const Gap(BullSpacing.xs),
                  Expanded(
                    child: Text(
                      isEnabled ? loc.silentScanAutoScanOn : loc.silentScanOff,
                      style: context.bullType.caption.copyWith(
                        color: context.bull.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (blindbitBlocksBehind case final blocks?)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                BullSpacing.sm,
                BullSpacing.page,
                0,
              ),
              child: BullNotice(
                body: loc.silentBlindbitBehindWarning(blocks),
                tone: BullNoticeTone.warning,
              ),
            ),
          Expanded(child: content),
        ],
      ),
    );
  }
}

enum SpScanStatusKind { error, caughtUp, resume, retrying }

enum SpScanPhaseDisplay { receiving, checkingSpends }

/// A scan outcome or the scan waiting to run: the status as a display heading
/// with its detail, and the action that follows from it.
class SpScanStatusSection extends StatelessWidget {
  final SpScanStatusKind kind;
  final String? errorMessage;
  final bool isTipUnavailable;
  final bool isAutoScanEnabled;
  final int? blocksBehind;
  final int blocksPerDay;
  final int? lastDurationSecs;
  final VoidCallback? onAction;
  final VoidCallback? onDismiss;

  /// Turns scanning off. While scanning is on, the bottom action is Stop when
  /// this is given, and absent otherwise.
  final VoidCallback? onStop;

  const SpScanStatusSection.error({
    super.key,
    required String message,
    required VoidCallback onRetry,
  }) : kind = SpScanStatusKind.error,
       errorMessage = message,
       isTipUnavailable = false,
       isAutoScanEnabled = false,
       blocksBehind = null,
       blocksPerDay = 144,
       lastDurationSecs = null,
       onAction = onRetry,
       onDismiss = null,
       onStop = null;

  const SpScanStatusSection.tipUnavailable({
    super.key,
    required VoidCallback onRetry,
  }) : kind = SpScanStatusKind.error,
       errorMessage = null,
       isTipUnavailable = true,
       isAutoScanEnabled = false,
       blocksBehind = null,
       blocksPerDay = 144,
       lastDurationSecs = null,
       onAction = onRetry,
       onDismiss = null,
       onStop = null;

  const SpScanStatusSection.caughtUp({
    super.key,
    required this.isAutoScanEnabled,
    required this.lastDurationSecs,
    required VoidCallback this.onDismiss,
    required VoidCallback onScan,
    this.onStop,
  }) : kind = SpScanStatusKind.caughtUp,
       errorMessage = null,
       isTipUnavailable = false,
       blocksBehind = null,
       blocksPerDay = 144,
       onAction = onScan;

  const SpScanStatusSection.resume({
    super.key,
    required this.blocksBehind,
    this.blocksPerDay = 144,
    this.lastDurationSecs,
    this.isAutoScanEnabled = false,
    required VoidCallback onScan,
    this.onStop,
  }) : kind = SpScanStatusKind.resume,
       errorMessage = null,
       isTipUnavailable = false,
       onAction = onScan,
       onDismiss = null;

  /// The scanner lost its server with no pass under way and is started again
  /// by itself: there is no progress to show, only [message] and Stop.
  const SpScanStatusSection.retrying({
    super.key,
    required String message,
    required VoidCallback this.onStop,
  }) : kind = SpScanStatusKind.retrying,
       errorMessage = message,
       isTipUnavailable = false,
       isAutoScanEnabled = true,
       blocksBehind = null,
       blocksPerDay = 144,
       lastDurationSecs = null,
       onAction = null,
       onDismiss = null;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final loc = SilentLocalizations.of(context);
    final tone = switch (kind) {
      SpScanStatusKind.error => BullStatusTone.error,
      SpScanStatusKind.caughtUp => BullStatusTone.success,
      SpScanStatusKind.resume => BullStatusTone.neutral,
      SpScanStatusKind.retrying => BullStatusTone.warning,
    };
    final title = switch (kind) {
      SpScanStatusKind.error =>
        isTipUnavailable
            ? loc.silentScanTipUnavailable
            : (errorMessage ?? loc.oopsSomethingWentWrong),
      SpScanStatusKind.caughtUp =>
        isAutoScanEnabled
            ? loc.silentScanSyncedAutoOn
            : loc.silentScanSyncedManual,
      SpScanStatusKind.resume =>
        blocksBehind != null
            ? loc.silentScanBlocksBehind(blocksBehind ?? 0)
            : loc.silentWalletScanUnknown,
      SpScanStatusKind.retrying => errorMessage ?? loc.silentScanRetrying,
    };
    final detail = switch (kind) {
      SpScanStatusKind.resume when blocksBehind != null =>
        loc.silentScanApproxDuration(
          spBlocksToApproxDuration(
            loc,
            blocksBehind ?? 0,
            blocksPerDay: blocksPerDay,
          ),
        ),
      _ => null,
    };
    final duration = lastDurationSecs == null
        ? null
        : loc.silentScanScannedIn(spFormatDuration(loc, lastDurationSecs ?? 0));
    // While scanning is on there is nothing to start: the action turns it off.
    final stops = isAutoScanEnabled && kind != SpScanStatusKind.error;
    final actionLabel = switch (kind) {
      _ when stops => onStop == null ? null : loc.silentScanStopButton,
      SpScanStatusKind.error => loc.retry,
      SpScanStatusKind.caughtUp ||
      SpScanStatusKind.resume => loc.silentScanStartButton,
      // Always on, so the action above already is Stop.
      SpScanStatusKind.retrying => null,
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
    final dismiss = onDismiss;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: switch (dismiss) {
            final callback? => Semantics(
              container: true,
              explicitChildNodes: true,
              button: true,
              enabled: true,
              label: loc.silentScanDismissSummary,
              onTap: callback,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) => callback(),
                child: summary,
              ),
            ),
            null => summary,
          },
        ),
        if (actionLabel case final label?)
          _BottomAction(
            label: label,
            onPressed: stops ? onStop : onAction,
            primary: !stops,
          ),
      ],
    );
  }
}

/// Where the first scan starts: a slider between the earliest birthday and the
/// tip, quick picks, and the exact height.
class SpScanStartSection extends StatefulWidget {
  final int minBirthday;
  final int tip;

  /// The height selected at first, kept within the slider's range. Null
  /// selects the earliest.
  final int? initialHeight;
  final int blocksPerDay;
  final ValueChanged<int> onStart;

  const SpScanStartSection({
    super.key,
    required this.minBirthday,
    required this.tip,
    this.initialHeight,
    this.blocksPerDay = 144,
    required this.onStart,
  });

  @override
  State<SpScanStartSection> createState() => _SpScanStartSectionState();
}

class _SpScanStartSectionState extends State<SpScanStartSection> {
  late int _height = (widget.initialHeight ?? widget.minBirthday).clamp(
    widget.minBirthday,
    widget.tip,
  );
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
    final loc = SilentLocalizations.of(context);
    final ticks = spScanStartTicks(
      loc: loc,
      tip: widget.tip,
      minBirthday: widget.minBirthday,
      blocksPerDay: widget.blocksPerDay,
    );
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
                  loc.silentScanChooseStartMessage,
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
                    for (final tick in ticks)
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
                BullInputText(
                  label: loc.silentScanBlockHeightLabel,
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
          label: loc.silentScanStartFromButton('$_height'),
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
  final SpScanPhaseDisplay? phase;
  final double progress;
  final int? currentBlock;
  final int? targetBlock;
  final DateTime? startTime;
  final int? etaSecs;
  final String? error;
  final VoidCallback onStop;

  const SpScanProgressSection({
    super.key,
    required this.phase,
    required this.progress,
    required this.currentBlock,
    required this.targetBlock,
    required this.startTime,
    required this.etaSecs,
    this.error,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final loc = SilentLocalizations.of(context);
    final phaseText = switch (phase) {
      SpScanPhaseDisplay.receiving => loc.silentScanStep(
        1,
        2,
        loc.silentScanPhaseReceiving,
      ),
      SpScanPhaseDisplay.checkingSpends => loc.silentScanStep(
        2,
        2,
        loc.silentScanPhaseCheckingSpends,
      ),
      null => null,
    };
    final current = currentBlock;
    final target = targetBlock;
    final count = current != null && target != null
        ? loc.silentScanBlockProgress('$current', '$target')
        : loc.silentScanScanning;
    final detail = [?phaseText, count].join(' · ');
    final percent = loc.silentScanPercent('${(progress * 100).round()}');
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
                  child: BullFadingLinearProgress(
                    trigger: true,
                    value: progress > 0 ? progress : null,
                  ),
                ),
                const Gap(BullSpacing.lg),
                _ScanTimings(startTime: startTime, etaSecs: etaSecs),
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
        _BottomAction(label: loc.silentScanStopButton, onPressed: onStop),
      ],
    );
  }
}

/// Live elapsed timer (ticks every second) plus the ETA, shown under the scan
/// progress. It stops when the scan ends and this widget is disposed.
class _ScanTimings extends StatefulWidget {
  const _ScanTimings({required this.startTime, required this.etaSecs});
  final DateTime? startTime;
  final int? etaSecs;

  @override
  State<_ScanTimings> createState() => _ScanTimingsState();
}

class _ScanTimingsState extends State<_ScanTimings> {
  static const _elapsedTick = Duration(seconds: 1);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_elapsedTick, (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.startTime;
    final eta = widget.etaSecs;
    final loc = SilentLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (start != null)
          BullSummaryRow.text(
            label: loc.silentScanElapsedLabel,
            value: spFormatDuration(
              loc,
              DateTime.now().difference(start).inSeconds,
            ),
            divider: eta != null,
          ),
        if (eta != null)
          BullSummaryRow.text(
            label: loc.silentScanRemainingLabel,
            value: loc.silentScanApproxDuration(spFormatDuration(loc, eta)),
            divider: false,
          ),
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
