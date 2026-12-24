import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart' show BullStatusTone, SettingsListRow;
import 'package:backups_pages/backups_pages.dart' show BackupSettingsPage;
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
      dataSection: 'Data backup',
      phrase: (
        label: 'Recovery phrase',
        status: 'Tested',
        statusTone: BullStatusTone.success,
        onOpen: () => AtlasLink.open(context, 'backup-options'),
      ),
      vault: (
        label: 'Encrypted vault',
        status: hasVault ? 'Not tested' : 'Not set up',
        statusTone: BullStatusTone.error,
        onOpen: () => AtlasLink.open(context, 'backup-encrypted-vault'),
      ),
      testLabel: 'Test backup',
      vaultKeyLabel: 'Vault key',
      labelsLabel: 'Labels',
      transactionsLabel: 'Transactions',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      onLabels: () => AtlasLink.open(context, 'tools-labels'),
      onTransactions: () => AtlasLink.open(context, 'activity-export'),
      metadata: dataAvailable
          ? SettingsListRow(
              icon: Icons.cloud_sync_outlined,
              title: 'Metadata',
              status: 'On',
              subtitle: 'Google Drive · Last backup 4:43 PM',
              onTap: () => AtlasLink.open(context, 'backup-data-backup'),
            )
          : null,
    ),
  );
}
