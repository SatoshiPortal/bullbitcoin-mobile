import 'package:bull_ui/bull_ui.dart';

import 'backup_metadata_layout.dart';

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
    final (icon, tint) = switch (state) {
      .upToDate => (BullIcons.checkCircle, colors.success),
      .waiting || .backingUp => (BullIcons.sync, colors.textMuted),
      .unavailable => (BullIcons.schedule, colors.warning),
      .accessRemoved || .sharedKey => (BullIcons.errorOutline, colors.warning),
    };
    final errorState = switch (state) {
      .unavailable || .accessRemoved || .sharedKey => true,
      _ => false,
    };
    return BackupPage(
      title: data.title,
      onBack: onBack,
      children: [
        BackupFactsCard(
          header: Row(
            children: [
              BullIcon(icon, color: tint),
              const Gap(BullSpacing.sm),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    data.headline,
                    style: context.bullType.subtitle.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
          facts: [
            for (final fact in data.facts) BackupFact(fact.label, fact.value),
          ],
        ),
        if (data.notice case final notice?) ...[
          const Gap(BullSpacing.md),
          if (state == .backingUp)
            BullInfoBar(message: notice)
          else
            BullInfoBar(
              message: notice,
              tone: BullInfoTone.warning,
              icon: state == .accessRemoved || state == .sharedKey
                  ? BullIcons.warningAmber
                  : null,
            ),
        ],
        if (data.excludedNotice case final notice?) ...[
          const Gap(BullSpacing.md),
          BullInfoBar(
            message: notice,
            tone: BullInfoTone.warning,
            icon: BullIcons.warningAmber,
          ),
        ],
        if (state != .backingUp) ...[
          const Gap(BullSpacing.md),
          if (state == .accessRemoved)
            BullButton.primary(label: reconnectLabel, onPressed: onChooseAgain)
          else if (state == .sharedKey) ...[
            BullButton.secondary(
              label: changeWalletsLabel,
              onPressed: onChangeWallets,
            ),
            const Gap(BullSpacing.sm),
            ?sharedKeyHelp,
          ] else
            BullButton.secondary(label: backUpLabel, onPressed: onBackUpNow),
          const Gap(BullSpacing.md),
          // Error states show just their own action and the way to turn off.
          if (!errorState) ...[
            BullSettingsEntryItem(
              icon: BullIcons.accountBalanceWallet,
              title: changeWalletsLabel,
              onTap: onChangeWallets,
            ),
            BullSettingsEntryItem(
              icon: BullIcons.accountTree,
              title: changeLocationLabel,
              onTap: onChangeLocation,
            ),
            BullSettingsEntryItem(
              icon: BullIcons.history,
              title: restoreLabel,
              onTap: onRestore,
            ),
          ],
          BullSettingsEntryItem(
            icon: BullIcons.close,
            title: turnOffLabel,
            onTap: onTurnOff,
          ),
        ],
      ],
    );
  }
}
