import 'package:bull_ui/bull_ui.dart';

import 'backup_metadata_layout.dart';

final class BackupMetadataIntroData {
  const BackupMetadataIntroData({
    required this.title,
    required this.whatIsSaved,
    required this.labels,
    required this.labelsDescription,
    required this.walletNames,
    required this.derivedAccounts,
    required this.neverSaved,
    required this.recoveryPhrase,
    required this.keepPhysicalBackup,
    required this.whoCanRead,
    required this.privacy,
    required this.createLabel,
    required this.restoreLabel,
  });

  final String title;
  final String whatIsSaved;
  final String labels;
  final String labelsDescription;
  final String walletNames;
  final String derivedAccounts;
  final String neverSaved;
  final String recoveryPhrase;
  final String keepPhysicalBackup;
  final String whoCanRead;
  final String privacy;
  final String createLabel;
  final String restoreLabel;
}

/// The metadata backup entry when no backup location has been configured.
class BackupMetadataIntroView extends StatelessWidget {
  const BackupMetadataIntroView({
    super.key,
    required this.data,
    required this.onBack,
    required this.onCreate,
    required this.onRestore,
  });

  final BackupMetadataIntroData data;
  final VoidCallback onBack;
  final VoidCallback onCreate;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) => BackupPage(
    title: data.title,
    onBack: onBack,
    footer: BackupActions([
      BullButton.primary(label: data.createLabel, onPressed: onCreate),
      BullButton.secondary(label: data.restoreLabel, onPressed: onRestore),
    ]),
    children: [
      BackupSectionTitle(data.whatIsSaved),
      BackupPickerRow(
        icon: BullIcons.sell,
        title: data.labels,
        subtitle: data.labelsDescription,
      ),
      BackupPickerRow(
        icon: BullIcons.accountBalanceWallet,
        title: data.walletNames,
      ),
      BackupPickerRow(icon: BullIcons.accountTree, title: data.derivedAccounts),
      const Gap(BullSpacing.md),
      BackupSectionTitle(data.neverSaved),
      BackupPickerRow(
        icon: BullIcons.lockOpen,
        title: data.recoveryPhrase,
        subtitle: data.keepPhysicalBackup,
      ),
      const Gap(BullSpacing.md),
      BackupSectionTitle(data.whoCanRead),
      Text(data.privacy, style: context.bullType.body),
    ],
  );
}
