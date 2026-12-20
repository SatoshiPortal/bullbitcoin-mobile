import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../coins/coins_entry_card.dart';
import '../../overview/wallet_detail_page.dart';
import '../../overview/wallet_detail_history.dart';
import '../../overview/wallet_detail_scaffold.dart';
import '../../transactions/transaction_history_page.dart';

typedef SpWalletDetailCopy = ({
  String title,
  String settings,
  String coins,
  String receive,
  String send,
  String empty,
  String loading,
  String pending,
  String today,
  String yesterday,
});

typedef SpActivityRow = ({String id, WidgetBuilder build});

/// The one-line status under the balance (prototype `sp-wallet` hero
/// `.status`), with where tapping it leads.
typedef SpWalletHeroStatus = ({
  String label,
  BullStatusTone tone,
  VoidCallback? onTap,
});

typedef SpWalletScanProgress = ({
  String actionLabel,
  String? blockLabel,
  String? percentLabel,
  double? fraction,
});

Widget spActivityItem(
  BuildContext context, {
  required String id,
  required String title,
  required String provenance,
  required TransactionHistoryDirection direction,
  required int sats,
  required TransactionHistoryStatusData status,
  required VoidCallback onTap,
  VoidCallback? onOpenValidation,
}) => TransactionHistoryRow(
  TransactionHistoryRowData(
    key: ValueKey(id),
    direction: direction,
    signedSats: sats.abs(),
    networkLabel: '',
    labels: [
      BullText(
        provenance,
        role: BullTextRole.caption,
        color: context.bull.textMuted,
      ),
    ],
    status: status,
    onTap: onTap,
  ),
  key: ValueKey(id),
  title: title,
  showFailedAmountSign: direction == TransactionHistoryDirection.outgoing,
  onStatusTap: onOpenValidation,
);

class SpScanNudgeCard extends StatelessWidget {
  final String description;
  final String scanLabel;
  final VoidCallback onScan;

  const SpScanNudgeCard({
    super.key,
    required this.description,
    required this.scanLabel,
    required this.onScan,
  });

  @override
  Widget build(BuildContext context) => BullNotice(
    body: description,
    tone: BullNoticeTone.info,
    icon: BullIcons.infoOutline,
    action: TextButton(
      onPressed: onScan,
      style: TextButton.styleFrom(
        foregroundColor: context.bull.primaryText,
        minimumSize: const Size.square(48),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      child: Text(scanLabel),
    ),
  );
}

class SpWalletDetailPage extends StatelessWidget {
  final SpWalletDetailCopy copy;
  final Widget balance;
  final bool isLoading;
  final SpWalletHeroStatus? status;
  final SpWalletScanProgress? scanProgress;
  final Widget? scanNudge;
  final Widget? scanWarning;
  final Map<int, List<SpActivityRow>> historyByDay;
  final String? Function(int)? dayLabel;
  final Future<void> Function() onRefresh;
  final VoidCallback onBack;
  final VoidCallback onSettings;
  final VoidCallback onCoins;
  final VoidCallback onScan;
  final VoidCallback onReceive;
  final VoidCallback? onSend;

  const SpWalletDetailPage({
    super.key,
    required this.copy,
    required this.balance,
    required this.isLoading,
    required this.historyByDay,
    required this.onRefresh,
    required this.onBack,
    required this.onSettings,
    required this.onCoins,
    required this.onScan,
    required this.onReceive,
    required this.onSend,
    this.status,
    this.scanProgress,
    this.scanNudge,
    this.scanWarning,
    this.dayLabel,
  });

  static const _tone = BullPatternTone.ark;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: WalletDetailChrome(
      title: copy.title,
      tone: _tone,
      onBack: onBack,
      onSettings: onSettings,
      settingsTooltip: copy.settings,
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
                if (status case final line?) _HeroStatus(line),
                const Gap(BullSpacing.xs),
              ],
            ),
          ),
          slivers: [
            if (isLoading)
              SliverToBoxAdapter(
                child: BullFadingLinearProgress(
                  trigger: true,
                  height:
                      Theme.of(context)
                          .progressIndicatorTheme
                          .linearMinHeight ??
                      4,
                  backgroundColor: context.bull.surface,
                  foregroundColor: context.bull.primary,
                ),
              ),
            SliverToBoxAdapter(
              child: CoinsEntryCard(
                label: copy.coins,
                subtitle: null,
                onOpen: onCoins,
              ),
            ),
            if (scanProgress case final progress?)
              _inset(_scanProgress(context, progress)),
            if (scanNudge case final nudge?) _inset(nudge),
            if (scanWarning case final warning?) _inset(warning),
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
                          copy.empty,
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
              BullTransactionsByDayList<SpActivityRow>(
                sliver: true,
                flat: true,
                itemsByDay: historyByDay.isEmpty ? null : historyByDay,
                dayLabel: (_, key) => dayLabel?.call(key),
                itemBuilder: (context, row) => row.build(context),
                loadingMessage: copy.loading,
                pendingLabel: copy.pending,
                todayLabel: copy.today,
                yesterdayLabel: copy.yesterday,
                emptyMessage: copy.empty,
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
          receiveLabel: copy.receive,
          sendLabel: copy.send,
          onReceive: onReceive,
          onSend: onSend,
          sendIcon: BullIcons.arrowUpward,
        ),
      ),
    ),
  );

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

  Widget _scanProgress(BuildContext context, SpWalletScanProgress progress) {
    final colors = context.bull;
    final blockLabel = progress.blockLabel;
    return Semantics(
      button: true,
      label: blockLabel == null
          ? progress.actionLabel
          : '${progress.actionLabel}\n$blockLabel',
      value: progress.percentLabel,
      onTap: onScan,
      excludeSemantics: true,
      child: InkWell(
        onTap: onScan,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WalletDetailProgressTrack(value: progress.fraction),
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

/// The hero's status line (prototype `.hero .status`): a dot in the status
/// tone and one muted line on the pattern.
class _HeroStatus extends StatelessWidget {
  const _HeroStatus(this.status);

  final SpWalletHeroStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final onTap = status.onTap;
    final line = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BullSizes.touchTarget),
      child: Row(
        children: [
          BullStatusDot(tone: status.tone),
          const Gap(BullSpacing.xs),
          Flexible(
            child: Text(
              status.label,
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
        button: onTap != null,
        label: status.label,
        onTap: onTap,
        excludeSemantics: true,
        child: onTap == null ? line : InkWell(onTap: onTap, child: line),
      ),
    );
  }
}
