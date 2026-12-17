import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class BackupSettingsFrame extends StatelessWidget {
  const BackupSettingsFrame({
    required this.entry,
    super.key,
    this.hasVault = true,
    this.dataAvailable = true,
  });

  final AtlasEntry entry;
  final bool hasVault;
  final bool dataAvailable;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => BackupSettingsPage(
      title: 'Backup',
      moneySection: 'Money backup',
      notesSection: 'Notes & history',
      phrase: (
        label: 'Recovery phrase',
        status: 'Tested',
        onOpen: () => AtlasLink.open(context, 'backup-options'),
      ),
      vault: (
        label: 'Encrypted vault',
        status: hasVault ? 'Not tested' : 'Not set up',
        destination: hasVault ? 'Google Drive' : null,
        onOpen: () => AtlasLink.open(context, 'backup-recoverbull'),
      ),
      testLabel: 'Test backup',
      vaultKeyLabel: 'Vault key',
      requiresPin: 'Requires PIN',
      labelsLabel: 'Labels',
      transactionsLabel: 'Transaction history',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      onTest: () => AtlasLink.open(context, 'backup-options'),
      onViewVaultKey: hasVault
          ? () => showAtlasNotice(
              context,
              'Vault key is sealed and requires a PIN.',
            )
          : null,
      onLabels: () => AtlasLink.open(context, 'tools-labels'),
      onTransactions: () => AtlasLink.open(context, 'activity-export'),
      dataBackup: dataAvailable
          ? SettingsListRow(
              icon: Icons.cloud_sync_outlined,
              title: 'Data backup',
              status: 'On',
              subtitle: 'Google Drive · Last backup 4:43 PM',
              onTap: () => AtlasLink.open(context, 'backup-data-backup'),
            )
          : null,
    ),
  );
}
