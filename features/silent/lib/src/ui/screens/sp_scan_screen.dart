import 'dart:async';

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullFadingLinearProgress, BullThemeX, BullTypographyX;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silent/src/domain/sp_config.dart';
import 'package:silent/src/presentation/scan_start_ticks.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_failure_l10n.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/ui/widgets/sp_blindbit_behind_card.dart';

class SpScanScreen extends StatelessWidget {
  const SpScanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<SpCubit>();
    final state = cubit.state;
    final loc = context.silentLoc;
    final title = loc.silentScan;
    final lastDuration = state.scanLastDurationSecs;
    final duration = lastDuration == null
        ? null
        : loc.silentScanScannedIn(formatDuration(loc, lastDuration));
    if (state.isScanning) {
      final progress = state.scanProgress;
      final current = state.scanCurrent ?? state.scanFrom;
      final target = state.scanTo;
      final phase = state.scanPhase;
      return SpScanPage(
        title: title,
        content: SpScanProgressSection(
          phase: phase == null
              ? null
              : loc.silentScanStep(
                  phase == SpScanPhase.spend ? 2 : 1,
                  2,
                  switch (phase) {
                    SpScanPhase.receive => loc.silentScanPhaseReceiving,
                    SpScanPhase.spend => loc.silentScanPhaseCheckingSpends,
                  },
                ),
          progress: progress,
          percent: loc.silentScanPercent('${(progress * 100).round()}'),
          count: current != null && target != null
              ? loc.silentScanProgressCount('$current', '$target')
              : loc.silentScanScanning,
          blocksLabel: loc.silentScanBlocksLabel,
          timing: _ScanTimings(
            startTime: state.scanStartTime,
            etaSecs: state.scanEtaSecs,
          ),
          error: state.error?.toTranslated(context),
          stopLabel: loc.silentScanStopButton,
          onStop: () => unawaited(cubit.stopScan()),
        ),
      );
    }
    if (state.error case final error?) {
      return SpScanPage(
        title: title,
        content: SpScanStatusSection(
          kind: SpScanStatusKind.error,
          title: error.toTranslated(context),
          actionLabel: loc.retry,
          onAction: state.minBirthdayHeight == null
              ? cubit.load
              : cubit.retryScan,
        ),
      );
    }
    // A lagging server still needs attention, even if the cursor says the
    // wallet is caught up. The synced message already includes auto-scan status.
    if (state.isCaughtUp && !state.isBlindbitBehind) {
      return SpScanPage(
        title: title,
        content: SpScanStatusSection(
          kind: SpScanStatusKind.caughtUp,
          title: state.isAutoScanEnabled
              ? loc.silentScanSyncedAutoOn
              : loc.silentScanSyncedManual,
          duration: duration,
          dismiss: (
            label: loc.silentScanDismissSummary,
            onDismiss: cubit.dismissScanCaughtUp,
          ),
          actionLabel: state.isAutoScanEnabled
              ? null
              : loc.silentScanStartButton,
          onAction: () => cubit.scan(),
        ),
      );
    }

    final last = state.lastScannedHeight;
    final tip = state.chainTip;
    final gap = (last != null && tip != null && tip > last) ? tip - last : 0;
    final lag = state.blindbitLag;
    return SpScanPage(
      title: title,
      autoScan: (
        isEnabled: state.isAutoScanEnabled,
        label: state.isAutoScanEnabled
            ? loc.silentScanAutoScanOn
            : loc.silentScanCaughtUpManualDetail,
      ),
      warning: lag != null && lag.isBehind
          ? SpBlindbitBehindCard(blocksBehind: lag.blocksBehind)
          : null,
      content: state.hasScannedBefore || state.hasPendingScan
          ? SpScanStatusSection(
              kind: SpScanStatusKind.resume,
              title: state.hasPendingScan
                  ? loc.silentScanResumeInterrupted
                  : state.isChainTipReliable
                  ? loc.silentScanBlocksBehind(gap)
                  : loc.silentWalletScanUnknown,
              detail: !state.hasPendingScan && state.isChainTipReliable
                  ? loc.silentScanApproxDuration(
                      blocksToApproxDuration(
                        loc,
                        gap,
                        blocksPerDay: SpConfig.blocksPerDay,
                      ),
                    )
                  : null,
              duration: duration,
              actionLabel: state.hasPendingScan
                  ? loc.silentScanResumeButton
                  : loc.silentScanStartButton,
              onAction: () => cubit.scan(),
            )
          : _FirstScanView(state: state),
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
    if (min == null) return _loading;
    final tip = widget.state.chainTip;
    if (widget.state.isChainTipReliable && tip != null && tip >= min) {
      return _chooser(context, min, tip);
    }
    return FutureBuilder<int?>(
      future: _tip,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _loading;
        }
        final tip = snapshot.data;
        if (tip != null && tip >= min) return _chooser(context, min, tip);
        return SpScanStatusSection(
          kind: SpScanStatusKind.error,
          title: context.silentLoc.silentScanTipUnavailable,
          actionLabel: context.silentLoc.retry,
          onAction: () => setState(() {
            _tip = context.read<SpCubit>().scanServerTip();
          }),
        );
      },
    );
  }

  static const _loading = Align(
    alignment: Alignment.topCenter,
    child: BullFadingLinearProgress(trigger: true),
  );

  Widget _chooser(BuildContext context, int min, int tip) {
    final loc = context.silentLoc;
    return SpScanStartSection(
      minBirthday: min,
      tip: tip,
      ticks: scanStartTicks(
        loc: loc,
        tip: tip,
        minBirthday: min,
        blocksPerDay: SpConfig.blocksPerDay,
      ),
      prompt: loc.silentScanChooseStartMessage,
      heightLabel: loc.silentScanBlockHeightLabel,
      startLabel: (height) => loc.silentScanStartFromButton('$height'),
      onStart: (height) => context.read<SpCubit>().scan(startHeight: height),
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
    final loc = context.silentLoc;
    final muted = context.bullType.label
        .copyWith(fontWeight: FontWeight.w400)
        .copyWith(color: context.bull.textMuted);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (start != null)
          Text(
            loc.silentScanElapsed(
              formatDuration(loc, DateTime.now().difference(start).inSeconds),
            ),
            style: muted,
          ),
        if (eta != null)
          Text(
            loc.silentScanEtaRemaining(formatDuration(loc, eta)),
            style: muted,
          ),
      ],
    );
  }
}
