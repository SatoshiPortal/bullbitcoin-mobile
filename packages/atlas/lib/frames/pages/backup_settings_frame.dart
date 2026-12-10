import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class BackupSettingsFrame extends StatelessWidget {
  const BackupSettingsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => BackupSettingsPage(
      title: 'Backup',
      moneySection: 'Money backup',
      dataSection: 'Data backup',
      physicalStatus: (label: 'Physical Backup', value: 'Tested', tested: true),
      encryptedStatus: (
        label: 'Encrypted Vault',
        value: 'Not Tested',
        tested: false,
      ),
      startLabel: 'Start Backup',
      testLabel: 'Test Backup',
      recoverBullLabel: 'Recoverbull',
      vaultKeyLabel: 'View Vault Key',
      labelsLabel: 'Labels',
      transactionsLabel: 'Transaction History',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      onStart: () => AtlasLink.open(context, 'backup-options'),
      onTest: () => AtlasLink.open(context, 'backup-options'),
      onRecoverBull: () => AtlasLink.open(context, 'backup-recoverbull'),
      onLabels: () => AtlasLink.open(context, 'tools-labels'),
      onTransactions: () => AtlasLink.open(context, 'activity-export'),
      automaticBackup: BullSettingsEntryItem(
        icon: Icons.cloud_upload,
        title: 'Metadata backup',
        subtitle: 'Unknown',
        onTap: () => AtlasLink.open(context, 'backup-data-backup'),
      ),
    ),
  );
}
