import 'dart:async';

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullButtonSize,
        BullFadingLinearProgress,
        BullShapesX,
        BullThemeX,
        BullTypographyX,
        Gap,
        bullTimeAgo;
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/widgets/sp_blindbit_behind_card.dart';
import 'package:silent/src/widgets/sp_tx_list_item.dart';
import 'package:silent/src/domain/sp_scan_policy.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/sp_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class SpWalletDetailView extends StatelessWidget {
  const SpWalletDetailView({
    super.key,
    required this.exitRedirectPath,
    required this.balanceBuilder,
    required this.settingsIconBuilder,
    this.onSend,
  });

  /// Where the back button leaves SP for; supplied by the composition root so
  /// this screen never imports another feature's router.
  final String exitRedirectPath;

  final Widget Function(BuildContext, int) balanceBuilder;
  final Widget Function(BuildContext) settingsIconBuilder;

  final VoidCallback? onSend;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SpCubit>();
    final state = context.watch<SpCubit>().state;

    final loc = context.silentLoc;
    final lag = state.blindbitLag;
    final scannedHeight = state.lastScannedHeight;
    final tip = state.chainTip;
    return SpWalletDetailPage(
      copy: (
        title: loc.silentWalletDetailTitle,
        settings: loc.silentSettingsTitle,
        receive: loc.silentReceive,
        send: loc.silentSend,
        empty: loc.silentActivityEmpty,
        loading: loc.transactionListLoadingTransactions,
        pending: loc.transactionListPending,
        today: loc.transactionListToday,
        yesterday: loc.transactionListYesterday,
      ),
      settingsIcon: settingsIconBuilder(context),
      balance: balanceBuilder(context, state.totalBalance.value.toInt()),
      isLoading: state.isLoading,
      onRefresh: cubit.pullToRefresh,
      onBack: () => context.go(exitRedirectPath),
      onSettings: () => context.pushNamed(SpRoute.spSettings.name),
      onScan: () => context.pushNamed(SpRoute.spScan.name),
      onReceive: () => context.pushNamed(SpRoute.spReceive.name),
      onSend: onSend ?? () {},
      scanProgress: state.isScanning ? _SpScanStatusStrip(state: state) : null,
      scanStatus: state.isLoading || state.minBirthdayHeight == null
          ? null
          : state.hasPendingScan
          ? loc.silentScanResumeInterrupted
          : !state.hasScannedBefore
          ? loc.silentWalletScanRequired
          : state.isCaughtUp
          ? loc.silentWalletScanUpToDate
          : state.isChainTipReliable
          ? loc.silentWalletScanBehind
          : loc.silentWalletScanUnknown,
      scanNudge:
          scannedHeight != null &&
              state.needsScanNudge &&
              !state.isScanning &&
              tip != null
          ? _SpScanNudgeCard(height: scannedHeight, chainTip: tip)
          : null,
      scanWarning: lag != null && lag.isBehind
          ? SpBlindbitBehindCard(blocksBehind: lag.blocksBehind)
          : null,
      validation: switch (state.headerValidationStatus) {
        SpHeaderValidationStatus.validating ||
        SpHeaderValidationStatus.reconnecting ||
        SpHeaderValidationStatus.failed ||
        SpHeaderValidationStatus.invalidChain => _HeaderValidationCard(
          state: state,
        ),
        _ => null,
      },
      historyByDay: {
        for (final group in state.historyByDay.entries)
          group.key: [
            for (final payment in group.value)
              (
                id: payment.txid,
                buildData: (context) => spPaymentListItemData(context, payment),
              ),
          ],
      },
      dayLabel: (key) =>
          key == spVerifyingGroupKey ? loc.silentVerifying : null,
    );
  }
}

class _HeaderValidationCard extends StatelessWidget {
  const _HeaderValidationCard({required this.state});

  final SpState state;

  @override
  Widget build(BuildContext context) {
    final invalidChain =
        state.headerValidationStatus == SpHeaderValidationStatus.invalidChain;
    final failed =
        invalidChain ||
        state.headerValidationStatus == SpHeaderValidationStatus.failed;
    final progress = state.headerValidationProgress;
    final percent = (progress * 100).round();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: InkWell(
        borderRadius: BorderRadius.circular(context.bullShapes.card),
        // The fix is another server, so go where it is changed.
        onTap: () => context.pushNamed(
          invalidChain
              ? SpRoute.spSettings.name
              : SpRoute.spHeaderValidation.name,
        ),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: failed ? context.bull.errorContainer : context.bull.surface,
            borderRadius: BorderRadius.circular(context.bullShapes.card),
          ),
          child: Row(
            children: [
              Icon(
                failed ? Icons.warning_amber_rounded : Icons.verified_outlined,
                color: failed ? context.bull.error : context.bull.primary,
              ),
              const Gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _title(context),
                            style: context.bullType.body.copyWith(
                              color: failed ? context.bull.error : null,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (!failed)
                          Text(
                            context.silentLoc.silentScanPercent('$percent'),
                            style: context.bullType.label
                                .copyWith(fontWeight: FontWeight.w400)
                                .copyWith(color: context.bull.textMuted),
                          ),
                      ],
                    ),
                    if (invalidChain) ...[
                      const Gap(4),
                      Text(
                        context
                            .silentLoc
                            .silentHeaderValidationInvalidChainDetail,
                        style: context.bullType.label
                            .copyWith(fontWeight: FontWeight.w400)
                            .copyWith(color: context.bull.error),
                      ),
                    ],
                    if (!failed) ...[
                      const Gap(6),
                      BullFadingLinearProgress(
                        trigger: true,
                        value: progress,
                        height: 3,
                        backgroundColor: context.bull.surfaceContainerHighest,
                        foregroundColor: context.bull.success,
                      ),
                      const Gap(4),
                      Text(
                        _progressLabel(context),
                        style: context.bullType.label
                            .copyWith(fontWeight: FontWeight.w400)
                            .copyWith(color: context.bull.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              const Gap(8),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }

  String _title(BuildContext context) {
    if (state.headerValidationStatus == SpHeaderValidationStatus.invalidChain) {
      return context.silentLoc.silentHeaderValidationInvalidChain;
    }
    if (state.headerValidationStatus == SpHeaderValidationStatus.failed) {
      return context.silentLoc.silentHeaderValidationFailed;
    }
    if (state.headerValidationStatus == SpHeaderValidationStatus.reconnecting) {
      return context.silentLoc.silentHeaderValidationReconnecting;
    }
    return switch (state.headerValidationPhase) {
      SpHeaderValidationPhase.replay =>
        context.silentLoc.silentHeaderValidationReplay,
      SpHeaderValidationPhase.initialSync =>
        context.silentLoc.silentHeaderValidationInitialSync,
      null => context.silentLoc.silentHeaderValidationTitle,
    };
  }

  String _progressLabel(BuildContext context) {
    final current = state.headerValidationCurrent;
    final total = state.headerValidationTo;
    if (current == null || total == null) return '';
    return context.silentLoc.silentScanBlockProgress('$current', '$total');
  }
}

class _SpScanStatusStrip extends StatelessWidget {
  const _SpScanStatusStrip({required this.state});
  final SpState state;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => context.pushNamed(SpRoute.spScan.name),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BullFadingLinearProgress(
              trigger: true,
              value: state.scanProgress,
              height:
                  Theme.of(context).progressIndicatorTheme.linearMinHeight ?? 4,
              backgroundColor: context.bull.surface,
              foregroundColor: context.bull.primary,
            ),
            const Gap(4),
            Text(
              context.silentLoc.silentScanBlockProgress(
                '${state.scanCurrent ?? state.scanFrom}',
                '${state.scanTo}',
              ),
              style: context.bullType.label
                  .copyWith(fontWeight: FontWeight.w400)
                  .copyWith(color: context.bull.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks the user to scan, with how long ago the wallet was last scanned. Shown
/// only when nothing else will catch it up, so it is always actionable.
class _SpScanNudgeCard extends StatefulWidget {
  const _SpScanNudgeCard({required this.height, required this.chainTip});

  final int height;
  final int chainTip;

  @override
  State<_SpScanNudgeCard> createState() => _SpScanNudgeCardState();
}

class _SpScanNudgeCardState extends State<_SpScanNudgeCard> {
  // The age is derived from the heights, so nothing rebuilds it while the user
  // sits on this screen and the chain is quiet. Tick it so "5 minutes ago" does
  // not stay put.
  static const Duration _tick = Duration(seconds: 30);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_tick, (_) {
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
    final estimate = SpScanPolicy(
      lastScannedHeight: widget.height,
      chainTip: widget.chainTip,
    ).lastScannedEstimate();
    final ago = bullTimeAgo(context, estimate ?? DateTime.now());
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: context.bull.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(context.bullShapes.card),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.silentLoc.silentLastScannedAgo(ago),
                  // onSurface, not outline: the card sits on a grey surface and
                  // the muted colour disappeared into it. This reads near-white
                  // in dark and dark in light, unlike a hardcoded white.
                  style: context.bullType.body.copyWith(
                    color: context.bull.onSurface,
                  ),
                ),
              ),
              const Gap(8),
              // A filled pill, deliberately unlike the outlined Receive and
              // Send actions: this is a prompt, not a peer of them. It starts
              // the scan here rather than routing away: the user stays on the
              // activity list and the card gives way to the progress strip.
              BullButton.primary(
                size: BullButtonSize.small,
                compact: true,
                label: context.silentLoc.silentScan,
                onPressed: () => context.read<SpCubit>().scan(),
                textStyle: context.bullType.label,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
