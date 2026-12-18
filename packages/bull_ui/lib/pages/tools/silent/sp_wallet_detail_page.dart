import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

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

typedef SpActivityRow = ({
  String id,
  BullTransactionListItemData Function(BuildContext) buildData,
});

BullTransactionListItemData spActivityItemData(
  BuildContext context, {
  required bool incoming,
  required int signedSats,
  required String networkLabel,
  required bool isSilentPayment,
  required Widget status,
  required VoidCallback onTap,
}) => BullTransactionListItemData(
  icon: incoming ? Icons.arrow_downward : Icons.arrow_upward,
  iconBackgroundColor: context.bull.surface,
  iconBorderColor: context.bull.border,
  amount: BullAmount.signedSats(
    signedSats,
    interactive: true,
    style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
  ),
  labels: const [],
  networkLabel: networkLabel,
  networkColor: isSilentPayment ? context.bull.success : context.bull.tertiary,
  status: status,
  onTap: onTap,
);

class SpActivityStatus extends StatelessWidget {
  final String label;
  final bool failed;
  final bool showConfirmedIcon;
  final VoidCallback? onOpenValidation;

  const SpActivityStatus({
    super.key,
    required this.label,
    required this.failed,
    required this.showConfirmedIcon,
    required this.onOpenValidation,
  });

  @override
  Widget build(BuildContext context) {
    final open = onOpenValidation;
    final status = BullTransactionStatusRow(
      label: label,
      icon: showConfirmedIcon ? Icons.check_circle : null,
      textColor: failed ? context.bull.error : context.bull.textMuted,
      decoration: open == null ? null : TextDecoration.underline,
    );
    return open == null ? status : InkWell(onTap: open, child: status);
  }
}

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
  Widget build(BuildContext context) => Padding(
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
                description,
                style: context.bullType.body.copyWith(
                  color: context.bull.onSurface,
                ),
              ),
            ),
            const Gap(8),
            BullButton.primary(
              size: BullButtonSize.small,
              compact: true,
              label: scanLabel,
              onPressed: onScan,
              textStyle: context.bullType.label,
            ),
          ],
        ),
      ),
    ),
  );
}

class SpWalletDetailPage extends StatelessWidget {
  final SpWalletDetailCopy copy;
  final Widget balance;
  final bool isLoading;
  final Widget? scanProgress;
  final String? scanStatus;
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
  final VoidCallback onSend;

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
    this.scanNudge,
    this.scanWarning,
    this.validation,
    this.dayLabel,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: BackButton(onPressed: onBack),
      title: Text(
        copy.title,
        style: context.bullType.subtitle.copyWith(fontWeight: FontWeight.w500),
      ),
      actions: [
        IconButton(
          icon: Image(
            image: BullBrandAssets.settings,
            width: 24,
            height: 24,
            color: context.bull.onSurface,
          ),
          tooltip: copy.settings,
          onPressed: onSettings,
        ),
      ],
    ),
    body: SafeArea(
      child: BullPullableBody(
        onRefresh: onRefresh,
        slowPlane: balance,
        slivers: [
          if (isLoading)
            SliverToBoxAdapter(
              child: BullFadingLinearProgress(
                trigger: true,
                height:
                    Theme.of(context).progressIndicatorTheme.linearMinHeight ??
                    4,
                backgroundColor: context.bull.surface,
                foregroundColor: context.bull.primary,
              ),
            ),
          if (scanProgress case final progress?)
            SliverToBoxAdapter(child: progress)
          else if (scanStatus case final status?)
            SliverToBoxAdapter(
              child: ListTile(
                title: Text(status),
                trailing: const Icon(Icons.chevron_right),
                onTap: onScan,
              ),
            ),
          if (scanNudge case final nudge?) SliverToBoxAdapter(child: nudge),
          if (scanWarning case final warning?)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: warning,
              ),
            ),
          const SliverToBoxAdapter(child: Gap(16)),
          if (validation case final card?) ...[
            SliverToBoxAdapter(child: card),
            const SliverToBoxAdapter(child: Gap(16)),
          ],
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
              itemsByDay: historyByDay.isEmpty ? null : historyByDay,
              dayLabel: (_, key) => dayLabel?.call(key),
              itemBuilder: (context, row) => BullTransactionListItem(
                row.buildData(context),
                key: ValueKey(row.id),
              ),
              loadingMessage: copy.loading,
              pendingLabel: copy.pending,
              todayLabel: copy.today,
              yesterdayLabel: copy.yesterday,
              emptyMessage: copy.empty,
            ),
        ],
      ),
    ),
    bottomNavigationBar: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 16),
        child: BullReceiveSendButtons(
          receiveLabel: copy.receive,
          sendLabel: copy.send,
          onReceive: onReceive,
          onSend: onSend,
        ),
      ),
    ),
  );
}
