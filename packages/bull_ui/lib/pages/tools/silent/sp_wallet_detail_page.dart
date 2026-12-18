import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../overview/wallet_detail_page.dart';
import '../../overview/wallet_detail_history.dart';
import '../../overview/wallet_detail_scaffold.dart';
import '../../transactions/transaction_history_page.dart';

typedef SpWalletDetailCopy = ({
  String title,
  String settings,
  String receive,
  String send,
  String empty,
  String loading,
  String pending,
  String today,
  String yesterday,
});

typedef SpActivityRow = ({String id, WidgetBuilder build});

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
  required bool incoming,
  required int sats,
  required TransactionHistoryStatusData status,
  required bool failed,
  required VoidCallback onTap,
  VoidCallback? onOpenValidation,
}) => TransactionHistoryRow(
  TransactionHistoryRowData(
    key: ValueKey(id),
    direction: incoming
        ? TransactionHistoryDirection.incoming
        : TransactionHistoryDirection.outgoing,
    signedSats: sats,
    amount: failed
        ? BullAmount.signedSats(
            sats,
            interactive: false,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          )
        : null,
    networkLabel: '',
    networkColor: context.bull.surface,
    status: status,
    onTap: onTap,
  ),
  flatTitle: title,
  flatStatusColor: failed ? context.bull.error : null,
  onFlatStatusTap: onOpenValidation,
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
    icon: Icons.info_outline,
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
  final SpWalletScanProgress? scanProgress;
  final String? scanStatus;
  final bool scanUpToDate;
  final Widget? scanNudge;
  final Widget? scanWarning;
  final Widget? validation;
  final Map<int, List<SpActivityRow>> historyByDay;
  final String? Function(int)? dayLabel;
  final Future<void> Function() onRefresh;
  final VoidCallback onBack;
  final VoidCallback onSettings;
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
    required this.onScan,
    required this.onReceive,
    required this.onSend,
    this.scanProgress,
    this.scanStatus,
    this.scanUpToDate = false,
    this.scanNudge,
    this.scanWarning,
    this.validation,
    this.dayLabel,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    body: WalletDetailChrome(
      title: copy.title,
      tone: BullPatternTone.bitcoin,
      onBack: onBack,
      onSettings: onSettings,
      settingsTooltip: copy.settings,
      child: SafeArea(
        top: false,
        child: BullPullableBody(
          onRefresh: onRefresh,
          slowPlane: WalletDetailHero(
            tone: BullPatternTone.bitcoin,
            child: balance,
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
            if (scanStatus case final status?)
              _inset(
                _scanStatus(context, status, actionable: scanProgress == null),
              ),
            if (scanProgress case final progress?)
              _inset(_scanProgress(context, progress)),
            if (scanNudge case final nudge?) _inset(nudge),
            if (scanWarning case final warning?) _inset(warning),
            if (validation case final card?) _inset(card),
            const SliverToBoxAdapter(child: Gap(16)),
            if (historyByDay.isEmpty && !isLoading)
              SliverToBoxAdapter(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      children: [
                        Icon(
                          Icons.search_off,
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

  Widget _scanStatus(
    BuildContext context,
    String status, {
    required bool actionable,
  }) {
    final display = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Icon(
            Icons.circle,
            size: 7,
            color: scanUpToDate ? context.bull.success : context.bull.textMuted,
          ),
          const Gap(8),
          Flexible(
            child: BullText(
              status,
              role: BullTextRole.caption,
              color: context.bull.textMuted,
            ),
          ),
        ],
      ),
    );
    if (!actionable) return display;
    return Semantics(
      button: true,
      label: status,
      onTap: onScan,
      excludeSemantics: true,
      child: InkWell(onTap: onScan, child: display),
    );
  }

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
