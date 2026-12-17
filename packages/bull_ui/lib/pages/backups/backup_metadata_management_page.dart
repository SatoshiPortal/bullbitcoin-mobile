import 'package:bull_ui/bull_ui.dart';

import '../transactions/transaction_details_view_page.dart'
    show TransactionDetailsViewRow;

enum BackupMetadataManagementState {
  upToDate,
  waiting,
  backingUp,
  unavailable,
  accessRemoved,
  sharedKey,
}

typedef BackupMetadataFactData = ({String label, String value});

final class BackupMetadataManagementData {
  const BackupMetadataManagementData({
    required this.title,
    required this.state,
    required this.headline,
    required this.facts,
    this.notice,
    this.excludedNotice,
  });

  final String title;
  final BackupMetadataManagementState state;
  final String headline;
  final List<BackupMetadataFactData> facts;
  final String? notice;
  final String? excludedNotice;
}

/// The metadata backup entry when a backup location is already configured.
class BackupMetadataManagementPage extends StatelessWidget {
  const BackupMetadataManagementPage({
    super.key,
    required this.data,
    required this.backUpLabel,
    required this.reconnectLabel,
    required this.changeWalletsLabel,
    required this.changeLocationLabel,
    required this.restoreLabel,
    required this.turnOffLabel,
    required this.onBack,
    required this.onBackUpNow,
    required this.onChooseAgain,
    required this.onChangeWallets,
    required this.onChangeLocation,
    required this.onRestore,
    required this.onTurnOff,
    this.sharedKeyHelp,
  });

  final BackupMetadataManagementData data;
  final String backUpLabel;
  final String reconnectLabel;
  final String changeWalletsLabel;
  final String changeLocationLabel;
  final String restoreLabel;
  final String turnOffLabel;
  final VoidCallback onBack;
  final VoidCallback onBackUpNow;
  final VoidCallback onChooseAgain;
  final VoidCallback onChangeWallets;
  final VoidCallback onChangeLocation;
  final VoidCallback onRestore;
  final VoidCallback onTurnOff;
  final Widget? sharedKeyHelp;

  @override
  Widget build(BuildContext context) {
    final state = data.state;
    final colors = context.bull;
    final headlineColor = switch (state) {
      .upToDate => colors.success,
      .unavailable || .accessRemoved || .sharedKey => colors.warning,
      .waiting || .backingUp => colors.text,
    };
    final errorState = switch (state) {
      .unavailable || .accessRemoved || .sharedKey => true,
      _ => false,
    };
    final footer = switch (state) {
      .backingUp => null,
      .accessRemoved => BullButton.primary(
        label: reconnectLabel,
        uppercase: true,
        onPressed: onChooseAgain,
      ),
      .sharedKey => BullButton.primary(
        label: changeWalletsLabel,
        uppercase: true,
        onPressed: onChangeWallets,
      ),
      _ => BullButton.primary(
        label: backUpLabel,
        uppercase: true,
        onPressed: onBackUpNow,
      ),
    };
    return BullPageShell(
      title: data.title,
      onBack: onBack,
      footer: footer,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.sm),
          Semantics(
            header: true,
            label: data.headline,
            excludeSemantics: true,
            child: Text(
              data.headline.toUpperCase(),
              style: context.bullType.pageTitle.copyWith(color: headlineColor),
            ),
          ),
          if (data.notice case final notice?) ...[
            const Gap(BullSpacing.xs),
            Text(
              notice,
              style: context.bullType.body.copyWith(color: colors.textMuted),
            ),
          ],
          const Gap(BullSpacing.md),
          for (final fact in data.facts)
            TransactionDetailsViewRow(
              label: fact.label,
              value: Text(
                fact.value,
                textAlign: TextAlign.end,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (data.excludedNotice case final notice?) ...[
            const Gap(BullSpacing.md),
            BullNotice(tone: BullNoticeTone.warning, body: notice),
          ],
          if (state != .backingUp) ...[
            const Gap(BullSpacing.md),
            if (!errorState) ...[
              BullListGroup(
                children: [
                  BullListRow(
                    icon: BullIcons.accountBalanceWallet,
                    title: changeWalletsLabel,
                    onTap: onChangeWallets,
                  ),
                  BullListRow(
                    icon: BullIcons.accountTree,
                    title: changeLocationLabel,
                    onTap: onChangeLocation,
                  ),
                  BullListRow(
                    icon: BullIcons.history,
                    title: restoreLabel,
                    onTap: onRestore,
                  ),
                ],
              ),
              const Gap(BullSpacing.sm),
            ],
            if (state == .sharedKey) ...[
              ?sharedKeyHelp,
              const Gap(BullSpacing.sm),
            ],
            BullTextLink(text: turnOffLabel, onTap: onTurnOff),
          ],
        ],
      ),
    );
  }
}
