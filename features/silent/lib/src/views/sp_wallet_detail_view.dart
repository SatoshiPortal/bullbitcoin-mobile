import 'dart:async';

import 'package:silent_pages/silent_pages.dart'
    show
        SpHeaderValidationDisplay,
        SpScanNudgeCard,
        SpTransactionDirectionDisplay,
        SpTransactionStatusDisplay,
        SpWalletDetailPage,
        SpWalletHeroHeaderStatus,
        SpWalletHeroScanStatus,
        SpWalletHeroStatus,
        SpWalletScanStatusDisplay;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/domain/sp_scan_policy.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/sp_router.dart';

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
    final lag = state.blindbitLag;
    final scannedHeight = state.lastScannedHeight;
    final tip = state.chainTip;
    final scanCurrent = state.scanCurrent ?? state.scanFrom;
    final scanTo = state.scanTo;
    return SpWalletDetailPage(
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
      onHeaderValidation: () =>
          context.pushNamed(SpRoute.spHeaderValidation.name),
      onReceive: () => context.pushNamed(SpRoute.spReceive.name),
      onSend: onSend,
      scanProgress: state.isScanning
          ? (
              currentBlock: scanCurrent,
              totalBlock: scanTo,
              fraction: state.scanProgress,
            )
          : null,
      status: _heroStatus(state),
      // Only while scanning is off: on, the scanner catches up by itself.
      scanNudge:
          scannedHeight != null &&
              !state.isAutoScanEnabled &&
              !state.isCaughtUp &&
              !state.isScanning &&
              tip != null
          ? _SpScanNudgeCard(height: scannedHeight, chainTip: tip)
          : null,
      blindbitBlocksBehind: lag != null && lag.isBehind
          ? lag.blocksBehind
          : null,
      verifyingGroupKey: spVerifyingGroupKey,
      clock: DateTime.now(),
      historyByDay: {
        for (final group in state.historyByDay.entries)
          group.key: [
            for (final payment in group.value)
              (
                id: payment.txid,
                direction: switch (payment.direction) {
                  SpPaymentDirection.receive =>
                    SpTransactionDirectionDisplay.receive,
                  SpPaymentDirection.send => SpTransactionDirectionDisplay.send,
                  SpPaymentDirection.selfSend =>
                    SpTransactionDirectionDisplay.selfSend,
                },
                status: switch (payment.status) {
                  SpPaymentStatus.unconfirmed =>
                    SpTransactionStatusDisplay.unconfirmed,
                  SpPaymentStatus.confirmedUnverified =>
                    SpTransactionStatusDisplay.confirmedUnverified,
                  SpPaymentStatus.verified =>
                    SpTransactionStatusDisplay.verified,
                  SpPaymentStatus.verifyFailed =>
                    SpTransactionStatusDisplay.verifyFailed,
                },
                hasSpOutput: payment.hasSpOutput,
                amountSat: payment.amountSat.value.toInt(),
                timestamp: payment.timestamp == null
                    ? null
                    : DateTime.fromMillisecondsSinceEpoch(
                        (payment.timestamp ?? BigInt.zero).toInt() * 1000,
                      ),
                onTap: () => context.pushNamed(
                  SpRoute.spTransactionDetails.name,
                  extra: payment,
                ),
              ),
          ],
      },
    );
  }
}

/// The hero's status line, which opens what explains or fixes it. A wrong
/// chain leads, since nothing works until the server changes. A scan the user
/// still has to start or resume comes next, so a long-running or failed header
/// validation never hides it. Then header validation while it is not valid,
/// since payments stay in Verifying until it ends, and last the scan status.
SpWalletHeroStatus? _heroStatus(SpState state) {
  final headerStatus = state.headerValidationStatus;
  final invalidChain = headerStatus == SpHeaderValidationStatus.invalidChain;
  final SpWalletHeroStatus? header = switch (headerStatus) {
    SpHeaderValidationStatus.idle || SpHeaderValidationStatus.valid => null,
    SpHeaderValidationStatus.validating => SpWalletHeroHeaderStatus(
      switch (state.headerValidationPhase) {
        SpHeaderValidationPhase.replay =>
          SpHeaderValidationDisplay.checkingSavedHeaders,
        SpHeaderValidationPhase.initialSync =>
          SpHeaderValidationDisplay.syncingHeaders,
        null => SpHeaderValidationDisplay.validatingIdle,
      },
    ),
    SpHeaderValidationStatus.reconnecting => const SpWalletHeroHeaderStatus(
      SpHeaderValidationDisplay.reconnecting,
    ),
    SpHeaderValidationStatus.failed => const SpWalletHeroHeaderStatus(
      SpHeaderValidationDisplay.failed,
    ),
    SpHeaderValidationStatus.invalidChain => const SpWalletHeroHeaderStatus(
      SpHeaderValidationDisplay.invalidChain,
    ),
  };
  if (invalidChain) return header;

  final scanKnown =
      !state.isScanning && !state.isLoading && state.minBirthdayHeight != null;
  if (scanKnown && !state.hasScannedBefore) {
    return const SpWalletHeroScanStatus(SpWalletScanStatusDisplay.scanRequired);
  }
  if (header != null) return header;

  if (state.isScanning) {
    return const SpWalletHeroScanStatus(SpWalletScanStatusDisplay.scanning);
  }
  if (!scanKnown) return null;
  // Synced only says something while scanning is on: off, the wallet falls
  // behind with the next block.
  if (!state.isAutoScanEnabled) {
    return const SpWalletHeroScanStatus(SpWalletScanStatusDisplay.off);
  }
  return state.isCaughtUp
      ? const SpWalletHeroScanStatus(SpWalletScanStatusDisplay.upToDate)
      : state.isChainTipReliable
      ? const SpWalletHeroScanStatus(SpWalletScanStatusDisplay.behind)
      : const SpWalletHeroScanStatus(SpWalletScanStatusDisplay.unknown);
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
    final now = DateTime.now();
    return SpScanNudgeCard(
      lastScannedAt: estimate ?? now,
      clock: now,
      // Scanning from here turns scanning on.
      onScan: () => unawaited(
        context.read<SpCubit>().setAutoScanEnabled(isEnabled: true),
      ),
    );
  }
}
