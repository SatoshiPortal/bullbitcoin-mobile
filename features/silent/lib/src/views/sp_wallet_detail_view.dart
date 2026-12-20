import 'dart:async';

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullStatusTone, bullTimeAgo;
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/widgets/sp_blindbit_behind_card.dart';
import 'package:silent/src/widgets/sp_tx_list_item.dart';
import 'package:silent/src/domain/sp_scan_policy.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_header_validation_l10n.dart';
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
    this.onSend,
  });

  /// Where the back button leaves SP for; supplied by the composition root so
  /// this screen never imports another feature's router.
  final String exitRedirectPath;

  final Widget Function(BuildContext, int) balanceBuilder;

  final VoidCallback? onSend;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SpCubit>();
    final state = context.watch<SpCubit>().state;

    final loc = context.silentLoc;
    final lag = state.blindbitLag;
    final scannedHeight = state.lastScannedHeight;
    final tip = state.chainTip;
    final scanCurrent = state.scanCurrent ?? state.scanFrom;
    final scanTo = state.scanTo;
    final hasScanRange = scanCurrent != null && scanTo != null;
    return SpWalletDetailPage(
      copy: (
        title: loc.silentWalletDetailTitle,
        settings: loc.silentSettingsTitle,
        coins: loc.coinsTitle,
        receive: loc.silentReceive,
        send: loc.silentSend,
        empty: loc.silentActivityEmpty,
        loading: loc.transactionListLoadingTransactions,
        pending: loc.transactionListPending,
        today: loc.transactionListToday,
        yesterday: loc.transactionListYesterday,
      ),
      balance: balanceBuilder(context, state.totalBalance.value.toInt()),
      isLoading: state.isLoading,
      onRefresh: cubit.pullToRefresh,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(exitRedirectPath);
        }
      },
      onSettings: () => context.pushNamed(SpRoute.spSettings.name),
      onCoins: () => context.pushNamed(SpRoute.spCoins.name),
      onScan: () => context.pushNamed(SpRoute.spScan.name),
      onReceive: () => context.pushNamed(SpRoute.spReceive.name),
      onSend: onSend,
      scanProgress: state.isScanning
          ? (
              actionLabel: loc.silentScan,
              blockLabel: hasScanRange
                  ? loc.silentScanBlockProgress('$scanCurrent', '$scanTo')
                  : null,
              percentLabel: hasScanRange
                  ? loc.silentScanPercent(
                      '${(state.scanProgress * 100).round()}',
                    )
                  : null,
              fraction: hasScanRange ? state.scanProgress : null,
            )
          : null,
      status: _heroStatus(context, state),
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
      historyByDay: {
        for (final group in state.historyByDay.entries)
          group.key: [
            for (final payment in group.value)
              (
                id: payment.txid,
                build: (context) => spPaymentListItem(context, payment),
              ),
          ],
      },
      dayLabel: (key) =>
          key == spVerifyingGroupKey ? loc.silentVerifying : null,
    );
  }
}

/// The hero's status line, which opens what explains or fixes it. A wrong
/// chain leads, since nothing works until the server changes. A scan the user
/// still has to start or resume comes next, so a long-running or failed header
/// validation never hides it. Then header validation while it is not valid,
/// since payments stay in Verifying until it ends, and last the scan status.
SpWalletHeroStatus? _heroStatus(BuildContext context, SpState state) {
  final loc = context.silentLoc;
  void open(SpRoute route) => context.pushNamed(route.name);
  SpWalletHeroStatus scan(String label, BullStatusTone tone) =>
      (label: label, tone: tone, onTap: () => open(SpRoute.spScan));

  final headerStatus = state.headerValidationStatus;
  final invalidChain = headerStatus == SpHeaderValidationStatus.invalidChain;
  final SpWalletHeroStatus? header = switch (headerStatus) {
    SpHeaderValidationStatus.idle || SpHeaderValidationStatus.valid => null,
    _ => (
      label: state.headerValidationLabel(context),
      tone: state.headerValidationTone,
      // A wrong chain is fixed by another server, so go where it is changed.
      onTap: () =>
          open(invalidChain ? SpRoute.spSettings : SpRoute.spHeaderValidation),
    ),
  };
  if (invalidChain) return header;

  final scanKnown =
      !state.isScanning && !state.isLoading && state.minBirthdayHeight != null;
  if (scanKnown && state.hasPendingScan) {
    return scan(loc.silentScanResumeInterrupted, BullStatusTone.warning);
  }
  if (scanKnown && !state.hasScannedBefore) {
    return scan(loc.silentWalletScanRequired, BullStatusTone.warning);
  }
  if (header != null) return header;

  if (state.isScanning) {
    return scan(loc.silentScanScanning, BullStatusTone.neutral);
  }
  if (!scanKnown) return null;
  return state.isCaughtUp
      ? scan(loc.silentWalletScanUpToDate, BullStatusTone.success)
      : state.isChainTipReliable
      ? scan(loc.silentWalletScanBehind, BullStatusTone.warning)
      : scan(loc.silentWalletScanUnknown, BullStatusTone.neutral);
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
    return SpScanNudgeCard(
      description: context.silentLoc.silentLastScannedAgo(ago),
      scanLabel: context.silentLoc.silentScan,
      onScan: () => context.read<SpCubit>().scan(),
    );
  }
}
