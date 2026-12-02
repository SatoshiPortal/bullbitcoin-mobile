import 'package:bull_ui/bull_ui.dart'
    show
        BullPullableBody,
        BullReceiveSendButtons,
        BullShapesX,
        BullThemeX,
        BullTransactionListItem,
        BullTransactionsByDayList,
        BullTypographyX,
        Gap,
        bullTimeAgo;
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/ui/widgets/sp_blindbit_behind_card.dart';
import 'package:silent/src/ui/widgets/sp_tx_list_item.dart';
import 'package:silent/src/domain/sp_scan_policy.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/scan_start_ticks.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/ui/sp_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class SpWalletDetailScreen extends StatelessWidget {
  const SpWalletDetailScreen({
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

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => context.go(exitRedirectPath)),
        title: Text(
          context.silentLoc.silentWalletDetailTitle,
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
        actions: [
          IconButton(
            icon: settingsIconBuilder(context),
            tooltip: context.silentLoc.silentSettingsTitle,
            onPressed: () => context.pushNamed(SpRoute.spSettings.name),
          ),
        ],
      ),
      body: SafeArea(
        child: BullPullableBody(
          onRefresh: cubit.pullToRefresh,
          slivers: [
            if (state.balance case final balance?)
              SliverToBoxAdapter(
                child: balanceBuilder(
                  context,
                  balance.totalUnifiedSat.value.toInt(),
                ),
              )
            else if (!state.isLoading)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    context.silentLoc.silentBalanceUnavailable,
                    style: context.bullType.body,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            if (state.isLoading)
              SliverToBoxAdapter(
                child: LinearProgressIndicator(
                  backgroundColor: context.bull.surface,
                  color: context.bull.primary,
                ),
              ),
            if (state.isScanning ||
                (!state.isLoading && state.minBirthdayHeight != null))
              SliverToBoxAdapter(child: _SpScanStatusStrip(state: state)),
            if (state.blindbitLag case final lag? when lag.isBehind)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: SpBlindbitBehindCard(blocksBehind: lag.blocksBehind),
                ),
              ),
            if (state.headerValidationStatus ==
                    SpHeaderValidationStatus.validating ||
                state.headerValidationStatus ==
                    SpHeaderValidationStatus.reconnecting ||
                state.headerValidationStatus ==
                    SpHeaderValidationStatus.failed ||
                state.headerValidationStatus ==
                    SpHeaderValidationStatus.invalidChain) ...[
              const SliverToBoxAdapter(child: Gap(16)),
              SliverToBoxAdapter(child: _HeaderValidationCard(state: state)),
              const SliverToBoxAdapter(child: Gap(16)),
            ] else
              const SliverToBoxAdapter(child: Gap(16)),
            if (state.isLoading || state.balance != null)
              _SpActivitySection(state: state),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 16),
          child: BullReceiveSendButtons(
            receiveLabel: context.silentLoc.silentReceive,
            sendLabel: context.silentLoc.silentSend,
            onReceive: () => context.pushNamed(SpRoute.spReceive.name),
            onSend: onSend ?? () {},
          ),
        ),
      ),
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
                      LinearProgressIndicator(
                        value: progress,
                        minHeight: 3,
                        backgroundColor: context.bull.surfaceContainerHighest,
                        color: context.bull.success,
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

/// The one scan status on this page. Synced is a plain line; anything else
/// opens the Scan screen, with progress while a scan runs and how long ago the
/// wallet was last scanned when it is behind.
class _SpScanStatusStrip extends StatelessWidget {
  const _SpScanStatusStrip({required this.state});
  final SpState state;

  @override
  Widget build(BuildContext context) {
    final loc = context.silentLoc;
    if (state.isCaughtUp && !state.isScanning) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.check_circle, color: context.bull.success, size: 20),
            const Gap(8),
            Text(loc.silentWalletScanUpToDate, style: context.bullType.body),
          ],
        ),
      );
    }
    final title = switch (state) {
      SpState(isStoppingScan: true) => loc.silentScanStopping,
      SpState(isReconnecting: true) => loc.silentScanReconnecting,
      SpState(isScanning: true, scanPhase: _?) => loc.silentScanInProgress,
      SpState(isScanning: true) => loc.silentScanStarting,
      SpState(isScanPaused: true) => loc.silentScanPaused,
      SpState(hasPendingScan: true) => loc.silentScanResumeInterrupted,
      SpState(hasScannedBefore: false) => loc.silentWalletScanRequired,
      SpState(isChainTipReliable: true) => loc.silentWalletScanBehind,
      _ => loc.silentWalletScanUnknown,
    };
    final eta = state.scanEtaSecs;
    return ListTile(
      title: switch (eta) {
        // Next to "Scan in progress", once the estimate has warmed up.
        final secs?
            when state.isScanning &&
                state.scanPhase != null &&
                !state.isReconnecting &&
                !state.isStoppingScan =>
          Row(
            children: [
              Text(title),
              const Gap(8),
              Flexible(
                child: Text(
                  loc.silentScanEtaRemaining(formatDuration(loc, secs)),
                  style: context.bullType.label.copyWith(
                    color: context.bull.textMuted,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        _ => Text(title),
      },
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.pushNamed(SpRoute.spScan.name),
      subtitle: state.isScanning
          ? _ScanProgress(state: state)
          : switch ((state.lastScannedHeight, state.chainTip)) {
              (final height?, final tip?) when height < tip => Text(
                loc.silentLastScannedAgo(
                  bullTimeAgo(
                    context,
                    SpScanPolicy(
                          lastScannedHeight: height,
                          chainTip: tip,
                        ).lastScannedEstimate() ??
                        DateTime.now(),
                  ),
                ),
              ),
              _ => null,
            },
    );
  }
}

class _ScanProgress extends StatelessWidget {
  const _ScanProgress({required this.state});
  final SpState state;

  @override
  Widget build(BuildContext context) {
    final current = state.scanCurrent;
    final target = state.scanTo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Gap(4),
        LinearProgressIndicator(
          value: state.hasScanProgress ? state.scanProgress : null,
          backgroundColor: context.bull.surface,
          color: context.bull.primary,
        ),
        if (current != null && target != null) ...[
          const Gap(4),
          Row(
            children: [
              Text(
                context.silentLoc.silentScanBlockProgress(
                  '$current',
                  '$target',
                ),
              ),
              if (state.hasScanProgress) ...[
                const Gap(8),
                Text(
                  context.silentLoc.silentScanPercent(
                    '${(state.scanProgress * 100).round()}',
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _SpActivitySection extends StatelessWidget {
  const _SpActivitySection({required this.state});
  final SpState state;

  @override
  Widget build(BuildContext context) {
    // The shared list draws the empty state, as on the other wallets.
    return BullTransactionsByDayList<SpPayment>(
      sliver: true,
      itemsByDay: state.history.isEmpty && state.isLoading
          ? null
          : state.historyByDay,
      dayLabel: (context, dayKey) => dayKey == spVerifyingGroupKey
          ? context.silentLoc.silentVerifying
          : null,
      itemBuilder: (context, payment) => BullTransactionListItem(
        spPaymentListItemData(context, payment),
        key: ValueKey(payment.txid),
      ),
      loadingMessage: context.silentLoc.transactionListLoadingTransactions,
      pendingLabel: context.silentLoc.transactionListPending,
      todayLabel: context.silentLoc.transactionListToday,
      yesterdayLabel: context.silentLoc.transactionListYesterday,
      emptyMessage: context.silentLoc.silentActivityNoTransactions,
    );
  }
}
