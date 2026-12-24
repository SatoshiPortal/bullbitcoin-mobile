import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/backup_metadata_localizations.dart';

/// The metadata backup entry when no backup location has been configured.
class BackupMetadataIntroPage extends StatelessWidget {
  const BackupMetadataIntroPage({
    super.key,
    required this.onBack,
    required this.onCreate,
    required this.onRestore,
  });

  final VoidCallback onBack;
  final VoidCallback onCreate;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final data = BackupMetadataLocalizations.of(context);
    return BullPageShell(
      title: data.metadataBackupBar,
      onBack: onBack,
      footerActions: [
        BullButton.primary(
          label: data.createBackup,
          uppercase: true,
          onPressed: onCreate,
        ),
        BullButton.secondary(
          label: data.restoreBackup,
          uppercase: true,
          onPressed: onRestore,
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.sm),
          Semantics(
            header: true,
            label: data.statusOff,
            excludeSemantics: true,
            child: Text(
              data.statusOff.toUpperCase(),
              style: context.bullType.pageTitle.copyWith(
                color: context.bull.text,
              ),
            ),
          ),
          BullSectionHeader(title: data.whatIsSaved),
          BullListGroup(
            children: [
              BullListRow(
                icon: BullIcons.sell,
                title: data.labels,
                subtitle: data.labelsDescription,
              ),
              BullListRow(
                icon: BullIcons.accountBalanceWallet,
                title: data.walletNames,
              ),
              BullListRow(
                icon: BullIcons.accountTree,
                title: data.derivedAccounts,
              ),
            ],
          ),
          BullSectionHeader(title: data.neverSaved),
          BullListRow(
            icon: BullIcons.lockOpen,
            title: data.recoveryPhrase,
            subtitle: data.keepPhysicalBackup,
          ),
          BullSectionHeader(title: data.whoCanRead),
          Text(data.privacy, style: context.bullType.body),
        ],
      ),
    );
  }
}
