import 'dart:async';

import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullButtonSize,
        BullFadingLinearProgress,
        BullInputText,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/domain/sp_config.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_failure_l10n.dart';
import 'package:silent/src/presentation/scan_start_ticks.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/ui/widgets/sp_blindbit_behind_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class SpScanScreen extends StatelessWidget {
  const SpScanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: Text(
          context.silentLoc.silentScan,
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      body: SafeArea(
        child: BlocBuilder<SpCubit, SpState>(
          builder: (context, state) {
            if (state.isScanning) return _ScanningView(state: state);
            if (state.error case final error? when !state.isScanPaused) {
              return _ErrorView(
                message: error.toTranslated(context),
                retry: state.minBirthdayHeight == null
                    ? context.read<SpCubit>().load
                    : context.read<SpCubit>().retryScan,
              );
            }
            // Caught up states both facts in its own message, so it needs no
            // strip above it. The other views say nothing about whether
            // scanning continues on its own, so they do. A server behind the
            // chain means the wallet is not synced, whatever the cursor says.
            if (state.isCaughtUp && !state.isBlindbitBehind) {
              return _CaughtUpView(
                lastDurationSecs: state.scanLastDurationSecs,
                isAutoScanEnabled: state.isAutoScanEnabled,
              );
            }
            return Column(
              children: [
                if (!state.isScanPaused)
                  _AutoScanStatus(isEnabled: state.isAutoScanEnabled),
                if (state.error case final error? when state.isScanPaused)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      error.toTranslated(context),
                      style: context.bullType.body.copyWith(
                        color: context.bull.error,
                      ),
                    ),
                  ),
                if (state.blindbitLag case final lag? when lag.isBehind)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: SpBlindbitBehindCard(blocksBehind: lag.blocksBehind),
                  ),
                Expanded(
                  child: state.hasScannedBefore || state.hasPendingScan
                      ? _ResumeView(state: state)
                      : _FirstScanView(state: state),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ScanningView extends StatelessWidget {
  const _ScanningView({required this.state});
  final SpState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: Center(child: _ScanProgressCard(state: state)),
        ),
        if (state.error case final error?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              error.toTranslated(context),
              style: context.bullType.body.copyWith(color: context.bull.error),
              textAlign: TextAlign.center,
            ),
          ),
        _BottomAction(
          label: state.isStoppingScan
              ? context.silentLoc.silentScanStopping
              : context.silentLoc.silentScanStopButton,
          onPressed: state.canStopScan
              ? () => unawaited(context.read<SpCubit>().stopScan())
              : null,
        ),
      ],
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.retry});
  final String message;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error, color: context.bull.error, size: 72),
                const Gap(24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    message,
                    style: context.bullType.body.copyWith(
                      color: context.bull.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
        _BottomAction(label: context.silentLoc.retry, onPressed: retry),
      ],
    );
  }
}

class _CaughtUpView extends StatelessWidget {
  const _CaughtUpView({required this.isAutoScanEnabled, this.lastDurationSecs});
  final int? lastDurationSecs;

  /// With automatic scanning off the wallet is caught up right now but will not
  /// stay that way on its own, so the screen must not claim it will.
  final bool isAutoScanEnabled;

  @override
  Widget build(BuildContext context) {
    final duration = lastDurationSecs;
    // No scan button here: the wallet is caught up, so the sync tick keeps it
    // that way without a tap.
    return Column(
      children: [
        Expanded(
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => context.read<SpCubit>().dismissScanCaughtUp(),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.check_circle,
                    color: context.bull.success,
                    size: 72,
                  ),
                  const Gap(24),
                  Text(
                    isAutoScanEnabled
                        ? context.silentLoc.silentScanSyncedAutoOn
                        : context.silentLoc.silentScanSyncedManual,
                    style: context.bullType.body
                        .copyWith(fontWeight: FontWeight.w500)
                        .copyWith(color: context.bull.success),
                  ),
                  if (duration != null) ...[
                    const Gap(8),
                    Text(
                      context.silentLoc.silentScanScannedIn(
                        formatDuration(context.silentLoc, duration),
                      ),
                      style: context.bullType.label
                          .copyWith(fontWeight: FontWeight.w400)
                          .copyWith(color: context.bull.textMuted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        // Nothing resumes on its own with the toggle off, so the user needs a
        // way to pick the wallet back up as new blocks arrive.
        if (!isAutoScanEnabled)
          _BottomAction(
            label: context.silentLoc.silentScanStartButton,
            onPressed: () => context.read<SpCubit>().scan(),
          ),
      ],
    );
  }
}

class _ResumeView extends StatelessWidget {
  const _ResumeView({required this.state});
  final SpState state;

  @override
  Widget build(BuildContext context) {
    final last = state.lastScannedHeight;
    final tip = state.chainTip;
    final gap = (last != null && tip != null && tip > last) ? tip - last : 0;
    return Column(
      children: [
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.search, color: context.bull.primary, size: 72),
                const Gap(24),
                Text(
                  state.isScanPaused
                      ? context.silentLoc.silentScanPaused
                      : state.hasPendingScan
                      ? context.silentLoc.silentScanResumeInterrupted
                      : state.isChainTipReliable
                      ? context.silentLoc.silentScanBlocksBehind(gap)
                      : context.silentLoc.silentWalletScanUnknown,
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                  textAlign: TextAlign.center,
                ),
                const Gap(4),
                if (!state.hasPendingScan && state.isChainTipReliable)
                  Text(
                    context.silentLoc.silentScanApproxDuration(
                      blocksToApproxDuration(
                        context.silentLoc,
                        gap,
                        blocksPerDay: SpConfig.blocksPerDay,
                      ),
                    ),
                    style: context.bullType.label
                        .copyWith(fontWeight: FontWeight.w400)
                        .copyWith(color: context.bull.textMuted),
                    textAlign: TextAlign.center,
                  ),
                if (state.scanLastDurationSecs != null) ...[
                  const Gap(8),
                  Text(
                    context.silentLoc.silentScanScannedIn(
                      formatDuration(
                        context.silentLoc,
                        state.scanLastDurationSecs!,
                      ),
                    ),
                    style: context.bullType.label
                        .copyWith(fontWeight: FontWeight.w400)
                        .copyWith(color: context.bull.textMuted),
                  ),
                ],
              ],
            ),
          ),
        ),
        _BottomAction(
          label: state.hasPendingScan
              ? context.silentLoc.silentScanResumeButton
              : context.silentLoc.silentScanStartButton,
          onPressed: () => context.read<SpCubit>().scan(),
        ),
      ],
    );
  }
}

class _FirstScanView extends StatefulWidget {
  const _FirstScanView({required this.state});
  final SpState state;

  @override
  State<_FirstScanView> createState() => _FirstScanViewState();
}

class _FirstScanViewState extends State<_FirstScanView> {
  late Future<int?> _tip = context.read<SpCubit>().scanServerTip();

  @override
  Widget build(BuildContext context) {
    final min = widget.state.minBirthdayHeight;
    if (min == null) return const _LoadingLine();
    final tip = widget.state.chainTip;
    if (widget.state.isChainTipReliable && tip != null && tip >= min) {
      return _ScanStartChooser(
        minBirthday: min,
        tip: tip,
        onStart: (h) => context.read<SpCubit>().scan(startHeight: h),
      );
    }
    return FutureBuilder<int?>(
      future: _tip,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _LoadingLine();
        }
        final tip = snapshot.data;
        if (tip != null && tip >= min) {
          return _ScanStartChooser(
            minBirthday: min,
            tip: tip,
            onStart: (h) => context.read<SpCubit>().scan(startHeight: h),
          );
        }
        return _ErrorView(
          message: context.silentLoc.silentScanTipUnavailable,
          retry: () => setState(() {
            _tip = context.read<SpCubit>().scanServerTip();
          }),
        );
      },
    );
  }
}

/// The slider and presets select a height. Manual input must be within the
/// displayed range before it can start the scan.
class _ScanStartChooser extends StatefulWidget {
  const _ScanStartChooser({
    required this.minBirthday,
    required this.tip,
    required this.onStart,
  });

  final int minBirthday;
  final int tip;
  final void Function(int height) onStart;

  @override
  State<_ScanStartChooser> createState() => _ScanStartChooserState();
}

class _ScanStartChooserState extends State<_ScanStartChooser> {
  late int _height = widget.minBirthday;
  late final TextEditingController _controller = TextEditingController(
    text: '$_height',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int? _validHeight(String text) {
    final parsed = int.tryParse(text);
    return parsed != null &&
            parsed >= widget.minBirthday &&
            parsed <= widget.tip
        ? parsed
        : null;
  }

  void _selectHeight(int height) {
    _controller.text = '$height';
    setState(() => _height = height);
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.silentLoc;
    final validHeight = _validHeight(_controller.text);
    final ticks = scanStartTicks(
      loc: loc,
      tip: widget.tip,
      minBirthday: widget.minBirthday,
      blocksPerDay: SpConfig.blocksPerDay,
    );
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  loc.silentScanChooseStartMessage,
                  style: context.bullType.body,
                ),
                const Gap(24),
                Slider(
                  label: loc.silentScanBlockHeightLabel,
                  value: _height.toDouble().clamp(
                    widget.minBirthday.toDouble(),
                    widget.tip.toDouble(),
                  ),
                  min: widget.minBirthday.toDouble(),
                  max: widget.tip.toDouble(),
                  activeColor: context.bull.secondary,
                  inactiveColor: context.bull.surfaceContainer,
                  semanticFormatterCallback: (value) => '${value.round()}',
                  onChanged: widget.minBirthday == widget.tip
                      ? null
                      : (v) => _selectHeight(v.round()),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final t in ticks)
                      BullButton.secondary(
                        size: BullButtonSize.small,
                        compact: true,
                        label: t.label,
                        onPressed: () => _selectHeight(t.height),
                        textStyle: context.bullType.caption,
                      ),
                  ],
                ),
                const Gap(24),
                Text(
                  loc.silentScanBlockHeightLabel,
                  style: context.bullType.body,
                ),
                const Gap(8),
                BullInputText(
                  controller: _controller,
                  value: _controller.text,
                  semanticLabel: loc.silentScanBlockHeightLabel,
                  digitsOnly: true,
                  maxLines: 1,
                  onChanged: (v) {
                    setState(() => _height = _validHeight(v) ?? _height);
                  },
                ),
              ],
            ),
          ),
        ),
        // Outside the scroll view so the keyboard cannot hide it.
        if (validHeight == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                loc.silentScanHeightRange(
                  '${widget.minBirthday}',
                  '${widget.tip}',
                ),
                style: context.bullType.body.copyWith(
                  color: context.bull.error,
                ),
              ),
            ),
          ),
        _BottomAction(
          label: validHeight == null
              ? loc.silentScanStartButton
              : loc.silentScanStartFromButton('$validHeight'),
          onPressed: validHeight == null
              ? null
              : () => widget.onStart(validHeight),
        ),
      ],
    );
  }
}

class _ScanProgressCard extends StatelessWidget {
  const _ScanProgressCard({required this.state});
  final SpState state;

  @override
  Widget build(BuildContext context) {
    final progress = state.scanProgress;
    final current = state.scanCurrent ?? state.scanFrom;
    final target = state.scanTo;
    final phase = state.scanPhase;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          state.isReconnecting
              ? context.silentLoc.silentScanReconnecting
              : phase == null
              ? context.silentLoc.silentScanStarting
              : context.silentLoc.silentScanInProgress,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
          textAlign: TextAlign.center,
        ),
        // The second pass only runs over blocks after a coin the wallet holds,
        // and its bar starts again from zero: say what it is doing.
        if (phase == SpScanPhase.spend && !state.isReconnecting) ...[
          const Gap(4),
          Text(
            context.silentLoc.silentScanCheckingSpentCoins,
            style: context.bullType.label.copyWith(
              color: context.bull.textMuted,
            ),
            textAlign: TextAlign.center,
          ),
        ],
        if (state.hasScanProgress) ...[
          const Gap(12),
          Text(
            context.silentLoc.silentScanPercent('${(progress * 100).round()}'),
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
          ),
        ],
        const Gap(8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: LinearProgressIndicator(
            value: state.hasScanProgress ? progress : null,
            minHeight: 6,
            backgroundColor: context.bull.surface,
            color: context.bull.primary,
          ),
        ),
        if (current != null && target != null) ...[
          const Gap(16),
          Text(
            context.silentLoc.silentScanProgressCount('$current', '$target'),
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
            textAlign: TextAlign.center,
          ),
          const Gap(4),
          Text(
            context.silentLoc.silentScanBlocksLabel,
            style: context.bullType.label
                .copyWith(fontWeight: FontWeight.w400)
                .copyWith(color: context.bull.textMuted),
          ),
        ],
        const Gap(8),
        _ScanTimings(
          startTime: state.scanStartTime,
          etaSecs: state.scanEtaSecs,
        ),
      ],
    );
  }
}

/// Live elapsed timer (ticks every second) plus the ETA, shown under the scan
/// progress. A local timer keeps the elapsed value moving without churning the
/// cubit; it stops when the scan ends and this widget is disposed.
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
    final muted = context.bullType.label
        .copyWith(fontWeight: FontWeight.w400)
        .copyWith(color: context.bull.textMuted);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (start != null)
          Text(
            context.silentLoc.silentScanElapsed(
              formatDuration(
                context.silentLoc,
                DateTime.now().difference(start).inSeconds,
              ),
            ),
            style: muted,
          ),
        if (eta != null)
          Text(
            context.silentLoc.silentScanEtaRemaining(
              formatDuration(context.silentLoc, eta),
            ),
            style: muted,
          ),
      ],
    );
  }
}

class _LoadingLine extends StatelessWidget {
  const _LoadingLine();

  @override
  Widget build(BuildContext context) {
    return const Align(
      alignment: Alignment.topCenter,
      child: BullFadingLinearProgress(trigger: true),
    );
  }
}

/// The bottom-pinned secondary action shared by every scan-page view.
class _BottomAction extends StatelessWidget {
  const _BottomAction({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
      child: BullButton.secondary(label: label, onPressed: onPressed),
    );
  }
}

/// Whether scanning continues on its own, shown on every scan-page state so the
/// answer does not depend on how far behind the wallet happens to be.
class _AutoScanStatus extends StatelessWidget {
  const _AutoScanStatus({required this.isEnabled});

  final bool isEnabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: context.bull.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(
            isEnabled ? Icons.autorenew : Icons.pan_tool_alt_outlined,
            size: 16,
            color: context.bull.textMuted,
          ),
          const Gap(8),
          Expanded(
            child: Text(
              isEnabled
                  ? context.silentLoc.silentScanAutoScanOn
                  : context.silentLoc.silentScanCaughtUpManualDetail,
              style: context.bullType.label
                  .copyWith(fontWeight: FontWeight.w400)
                  .copyWith(color: context.bull.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}
