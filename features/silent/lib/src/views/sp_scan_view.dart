import 'dart:async';

import 'package:bull_ui/bull_ui.dart'
    show BullFadingLinearProgress, BullShimmerBox, BullShimmerLine;
import 'package:silent_pages/silent_pages.dart'
    show
        SpScanPage,
        SpScanPhaseDisplay,
        SpScanProgressSection,
        SpScanStartSection,
        SpScanStatusSection,
        SilentLocalizations;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/sp_config.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_failure_l10n.dart';
import 'package:silent/src/presentation/sp_state.dart';

class SpScanView extends StatelessWidget {
  const SpScanView({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<SpCubit>();
    final state = cubit.state;
    void turnOn() => unawaited(cubit.setAutoScanEnabled(isEnabled: true));
    void turnOff() => unawaited(cubit.setAutoScanEnabled(isEnabled: false));
    if (state.isScanning) {
      final loc = SilentLocalizations.of(context);
      // The scanner restarts by itself: say that, not the failure.
      final retrying = !state.isRetryingScan
          ? null
          : state.scan.failure is SilentBackendUnreachable
          ? loc.silentScanReconnecting
          : loc.silentScanRetrying;
      // No pass under way: there is no progress to show.
      if (retrying != null && state.scanPhase == null) {
        return SpScanPage(
          content: SpScanStatusSection.retrying(
            message: retrying,
            onStop: turnOff,
          ),
        );
      }
      return SpScanPage(
        content: SpScanProgressSection(
          phase: switch (state.scanPhase) {
            SpScanPhase.receive => SpScanPhaseDisplay.receiving,
            SpScanPhase.spend => SpScanPhaseDisplay.checkingSpends,
            null => null,
          },
          progress: state.scanProgress,
          currentBlock: state.scanCurrent ?? state.scanFrom,
          targetBlock: state.scanTo,
          startTime: state.scanStartTime,
          etaSecs: state.scanEtaSecs,
          error: retrying ?? state.error?.toTranslated(context),
          onStop: turnOff,
        ),
      );
    }
    if (state.error case final error?) {
      return SpScanPage(
        content: SpScanStatusSection.error(
          message: error.toTranslated(context),
          onRetry: state.minBirthdayHeight == null ? cubit.load : turnOn,
        ),
      );
    }
    // A lagging server still needs attention, even if the cursor says the
    // wallet is caught up. The synced message already includes auto-scan status.
    if (state.isCaughtUp && !state.isBlindbitBehind) {
      return SpScanPage(
        content: SpScanStatusSection.caughtUp(
          isAutoScanEnabled: state.isAutoScanEnabled,
          lastDurationSecs: state.scanLastDurationSecs,
          onDismiss: cubit.dismissScanCaughtUp,
          onScan: turnOn,
          onStop: turnOff,
        ),
      );
    }

    final last = state.lastScannedHeight;
    final tip = state.chainTip;
    final gap = (last != null && tip != null && tip > last) ? tip - last : 0;
    final lag = state.blindbitLag;
    return SpScanPage(
      autoScanEnabled: state.isAutoScanEnabled,
      blindbitBlocksBehind: lag != null && lag.isBehind
          ? lag.blocksBehind
          : null,
      // A wallet that was never scanned is asked where to start, whether
      // scanning is on or not.
      content: state.hasScannedBefore
          ? SpScanStatusSection.resume(
              blocksBehind: state.isChainTipReliable ? gap : null,
              blocksPerDay: SpConfig.blocksPerDay,
              lastDurationSecs: state.scanLastDurationSecs,
              isAutoScanEnabled: state.isAutoScanEnabled,
              onScan: turnOn,
              onStop: turnOff,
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
        return SpScanStatusSection.tipUnavailable(
          onRetry: () => setState(() {
            _tip = context.read<SpCubit>().scanServerTip();
          }),
        );
      },
    );
  }

  static const _loading = Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullFadingLinearProgress(trigger: true),
      BullShimmerBox(height: 120),
      BullShimmerLine(),
      BullShimmerLine(width: 180),
    ],
  );

  Widget _chooser(BuildContext context, int min, int tip) => SpScanStartSection(
    minBirthday: min,
    tip: tip,
    initialHeight: widget.state.birthdayHeight,
    blocksPerDay: SpConfig.blocksPerDay,
    onStart: (height) => unawaited(
      context.read<SpCubit>().setAutoScanEnabled(
        isEnabled: true,
        startHeight: height,
      ),
    ),
  );
}
