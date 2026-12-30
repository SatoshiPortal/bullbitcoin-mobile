import '../generated/l10n/silent_localizations.dart' show SilentLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'package:coins_pages/coins_pages.dart' show CoinsEntryCard;
import 'package:overview_pages/overview_pages.dart'
    show
        WalletDetailChrome,
        WalletDetailHero,
        WalletPaymentActions,
        walletDetailInset;
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionHistoryDirection,
        TransactionHistoryRow,
        TransactionHistoryRowData,
        TransactionHistoryStatusData;

import 'sp_header_validation_page.dart';
import 'sp_transaction_page.dart';

enum SpWalletScanStatusDisplay {
  resumeInterrupted,
  scanRequired,
  scanning,
  upToDate,
  behind,
  unknown,
  off;

  String label(SilentLocalizations loc) => switch (this) {
    resumeInterrupted => loc.silentScanResumeInterrupted,
    scanRequired => loc.silentWalletScanRequired,
    scanning => loc.silentScanScanning,
    upToDate => loc.silentWalletScanUpToDate,
    behind => loc.silentWalletScanBehind,
    unknown => loc.silentWalletScanUnknown,
    off => loc.silentScanOff,
  };

  BullStatusTone get tone => switch (this) {
    resumeInterrupted || scanRequired || behind => BullStatusTone.warning,
    upToDate => BullStatusTone.success,
    scanning || unknown || off => BullStatusTone.neutral,
  };
}

/// The one-line status under the balance (prototype `sp-wallet` hero
/// `.status`), with where tapping it leads.
sealed class SpWalletHeroStatus {
  const SpWalletHeroStatus();
}

final class SpWalletHeroHeaderStatus extends SpWalletHeroStatus {
  final SpHeaderValidationDisplay status;
  const SpWalletHeroHeaderStatus(this.status);
}

final class SpWalletHeroScanStatus extends SpWalletHeroStatus {
  final SpWalletScanStatusDisplay status;
  const SpWalletHeroScanStatus(this.status);
}

typedef SpWalletScanProgress = ({
  int? currentBlock,
  int? totalBlock,
  double? fraction,
});

typedef SpActivityItem = ({
  String id,
  SpTransactionDirectionDisplay direction,
  SpTransactionStatusDisplay status,
  bool hasSpOutput,
  int amountSat,
  DateTime? timestamp,
  VoidCallback onTap,
});

class SpScanNudgeCard extends StatelessWidget {
  final DateTime lastScannedAt;
  final DateTime? clock;
  final VoidCallback onScan;

  const SpScanNudgeCard({
    super.key,
    required this.lastScannedAt,
    this.clock,
    required this.onScan,
  });

  @override
  Widget build(BuildContext context) {
    final loc = SilentLocalizations.of(context);
    final ago = bullTimeAgo(context, lastScannedAt, clock: clock);
    return BullNotice(
      body: loc.silentLastScannedAgo(ago),
      tone: BullNoticeTone.info,
      action: TextButton(
        onPressed: onScan,
        style: TextButton.styleFrom(
          foregroundColor: context.bull.primaryText,
          minimumSize: const Size.square(48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
        child: Text(loc.silentScan),
      ),
    );
  }
}

class SpWalletDetailPage extends StatelessWidget {
  final Widget balance;
  final bool isLoading;
  final SpWalletHeroStatus? status;
  final SpWalletScanProgress? scanProgress;
  final Widget? scanNudge;
  final int? blindbitBlocksBehind;
  final Map<int, List<SpActivityItem>> historyByDay;
  final int? verifyingGroupKey;
  final DateTime? clock;
  final Future<void> Function() onRefresh;
  final VoidCallback onBack;
  final VoidCallback onSettings;
  final VoidCallback onCoins;
  final VoidCallback onScan;
  final VoidCallback onHeaderValidation;
  final VoidCallback onReceive;
  final VoidCallback? onSend;

  const SpWalletDetailPage({
    super.key,
    required this.balance,
    required this.isLoading,
    required this.historyByDay,
    required this.onRefresh,
    required this.onBack,
    required this.onSettings,
    required this.onCoins,
    required this.onScan,
    required this.onHeaderValidation,
    required this.onReceive,
    required this.onSend,
    this.status,
    this.scanProgress,
    this.scanNudge,
    this.blindbitBlocksBehind,
    this.verifyingGroupKey,
    this.clock,
  });

  static const _tone = BullPatternTone.ark;

  @override
  Widget build(BuildContext context) {
    final loc = SilentLocalizations.of(context);
    return Scaffold(
      body: WalletDetailChrome(
        title: loc.silentWalletDetailTitle,
        tone: _tone,
        onBack: onBack,
        onSettings: onSettings,
        settingsTooltip: loc.silentSettingsTitle,
        child: SafeArea(
          top: false,
          child: BullPullableBody(
            onRefresh: onRefresh,
            showProgress: false,
            slowPlane: WalletDetailHero(
              tone: _tone,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  balance,
                  if (status case final line?) _heroStatus(context, loc, line),
                  const Gap(BullSpacing.xs),
                ],
              ),
            ),
            slivers: [
              if (isLoading)
                const SliverToBoxAdapter(
                  child: BullFadingLinearProgress(trigger: true),
                ),
              SliverToBoxAdapter(
                child: CoinsEntryCard(
                  label: loc.coinsTitle,
                  subtitle: null,
                  onOpen: onCoins,
                ),
              ),
              if (scanProgress case final progress?)
                _inset(_scanProgress(context, loc, progress)),
              if (scanNudge case final nudge?) _inset(nudge),
              if (blindbitBlocksBehind case final blocks?)
                _inset(
                  BullNotice(
                    body: loc.silentBlindbitBehindWarning(blocks),
                    tone: BullNoticeTone.warning,
                  ),
                ),
              const SliverToBoxAdapter(child: Gap(16)),
              if (historyByDay.isEmpty && !isLoading)
                SliverToBoxAdapter(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        children: [
                          BullIcon(
                            BullIcons.searchOff,
                            size: 48,
                            color: context.bull.textMuted,
                          ),
                          const Gap(8),
                          Text(
                            loc.silentActivityNoTransactions,
                            style: context.bullType.body.copyWith(
                              color: context.bull.textMuted,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                BullTransactionsByDayList<SpActivityItem>(
                  sliver: true,
                  flat: true,
                  itemsByDay: historyByDay.isEmpty ? null : historyByDay,
                  dayLabel: (_, key) =>
                      verifyingGroupKey != null && key == verifyingGroupKey
                      ? loc.silentVerifying
                      : null,
                  itemBuilder: (context, item) =>
                      _activityItem(context, loc, item),
                  loadingMessage: loc.transactionListLoadingTransactions,
                  pendingLabel: loc.transactionListPending,
                  todayLabel: loc.transactionListToday,
                  yesterdayLabel: loc.transactionListYesterday,
                  emptyMessage: loc.silentActivityNoTransactions,
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: walletDetailInset,
            vertical: 16,
          ),
          child: WalletPaymentActions(
            receiveLabel: loc.silentReceive,
            sendLabel: loc.silentSend,
            onReceive: onReceive,
            onSend: onSend,
            sendIcon: BullIcons.arrowUpward,
          ),
        ),
      ),
    );
  }

  Widget _heroStatus(
    BuildContext context,
    SilentLocalizations loc,
    SpWalletHeroStatus line,
  ) {
    final (label, tone, onTap) = switch (line) {
      SpWalletHeroHeaderStatus(:final status) => (
        status.label(loc),
        status.tone,
        status == SpHeaderValidationDisplay.invalidChain
            ? onSettings
            : onHeaderValidation,
      ),
      SpWalletHeroScanStatus(:final status) => (
        status.label(loc),
        status.tone,
        onScan,
      ),
    };
    final colors = context.bull;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BullSizes.touchTarget),
      child: Row(
        children: [
          BullStatusDot(tone: tone),
          const Gap(BullSpacing.xs),
          Flexible(
            child: Text(
              label,
              style: context.bullType.walletDetailNoticeCaption.copyWith(
                color: colors.walletHeroMuted,
              ),
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: walletDetailInset),
      child: Semantics(
        button: true,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: InkWell(onTap: onTap, child: row),
      ),
    );
  }

  Widget _activityItem(
    BuildContext context,
    SilentLocalizations loc,
    SpActivityItem item,
  ) {
    final (title, direction) = switch (item.direction) {
      SpTransactionDirectionDisplay.receive => (
        loc.silentReceived,
        TransactionHistoryDirection.incoming,
      ),
      SpTransactionDirectionDisplay.send => (
        loc.silentSent,
        TransactionHistoryDirection.outgoing,
      ),
      SpTransactionDirectionDisplay.selfSend => (
        loc.silentSelfSend,
        TransactionHistoryDirection.transfer,
      ),
    };
    final time = item.timestamp;
    final statusLabel = switch (item.status) {
      SpTransactionStatusDisplay.unconfirmed => loc.transactionStatusPending,
      SpTransactionStatusDisplay.confirmedUnverified =>
        time != null
            ? '${bullTimeAgo(context, time, clock: clock)} (${loc.silentVerifying})'
            : loc.silentVerifying,
      SpTransactionStatusDisplay.verified =>
        time == null ? loc.silentConfirmed : bullTimeOfDay(context, time),
      SpTransactionStatusDisplay.verifyFailed => loc.silentVerificationFailed,
    };
    final failed = item.status == SpTransactionStatusDisplay.verifyFailed;
    final canInspectValidation =
        failed || item.status == SpTransactionStatusDisplay.confirmedUnverified;
    return TransactionHistoryRow(
      TransactionHistoryRowData(
        key: ValueKey(item.id),
        direction: direction,
        signedSats: item.amountSat.abs(),
        networkLabel: '',
        labels: [
          BullText(
            item.hasSpOutput
                ? loc.silentPaymentSourceSp
                : loc.silentPaymentSourceTaproot,
            role: BullTextRole.caption,
            color: context.bull.textMuted,
          ),
        ],
        status: TransactionHistoryStatusData(
          statusLabel,
          isFailed: failed,
          stateLabel:
              item.status == SpTransactionStatusDisplay.verified && time != null
              ? loc.silentConfirmed
              : null,
        ),
        onTap: item.onTap,
      ),
      key: ValueKey(item.id),
      title: title,
      showFailedAmountSign: direction == TransactionHistoryDirection.outgoing,
      onStatusTap: canInspectValidation ? onHeaderValidation : null,
    );
  }

  Widget _inset(Widget child) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        walletDetailInset,
        12,
        walletDetailInset,
        0,
      ),
      child: child,
    ),
  );

  Widget _scanProgress(
    BuildContext context,
    SilentLocalizations loc,
    SpWalletScanProgress progress,
  ) {
    final colors = context.bull;
    final current = progress.currentBlock;
    final total = progress.totalBlock;
    final hasRange = current != null && total != null;
    final blockLabel = hasRange
        ? loc.silentScanBlockProgress('$current', '$total')
        : null;
    final fraction = progress.fraction;
    final percentLabel = hasRange && fraction != null
        ? loc.silentScanPercent('${(fraction * 100).round()}')
        : null;
    return Semantics(
      button: true,
      label: blockLabel == null
          ? loc.silentScan
          : '${loc.silentScan}\n$blockLabel',
      value: percentLabel,
      onTap: onScan,
      excludeSemantics: true,
      child: InkWell(
        onTap: onScan,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BullFadingLinearProgress(
                trigger: true,
                value: hasRange ? fraction : null,
              ),
              if (blockLabel != null) ...[
                const Gap(6),
                BullText(
                  blockLabel,
                  role: BullTextRole.caption,
                  color: colors.textMuted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
