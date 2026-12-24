import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart' show BullStatusTone;
import 'package:backups_pages/backups_pages.dart' show EncryptedVaultPage;
import 'package:material_ui/material_ui.dart';

class BackupEncryptedVaultFrame extends StatelessWidget {
  const BackupEncryptedVaultFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => EncryptedVaultPage(
      title: 'Encrypted vault',
      description: 'Encrypt and store your recovery phrase with a vault key so you can recover your wallet later.',
      status: 'Not tested',
      statusTone: BullStatusTone.error,
      startBackupLabel: 'Create Vault',
      testLabel: 'Test Vault',
      vaultKeyLabel: 'Show Vault Key',
      settingsLabel: 'Key Server',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'backup-settings'),
      onStartBackup: () => AtlasLink.open(context, 'backup-recoverbull'),
      onTest: () => AtlasLink.open(context, 'backup-recoverbull'),
      onViewVaultKey: () => AtlasLink.open(context, 'backup-recoverbull'),
      onOpenSettings: () => AtlasLink.open(context, 'backup-recoverbull'),
    ),
  );
}
