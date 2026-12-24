import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../generated/l10n/backups_localizations.dart';

import 'backup_status.dart';

class BackupSettingsPage extends StatelessWidget {
  const BackupSettingsPage({
    super.key,
    required this.phrase,
    required this.vault,
    required this.onBack,
    this.onTest,
    this.onViewVaultKey,
    required this.onLabels,
    required this.onTransactions,
    this.historicalWarning,
    this.metadata,
  });

  final ({BackupPageStatus? status, VoidCallback onOpen}) phrase;
  final ({BackupPageStatus? status, VoidCallback onOpen}) vault;
  final VoidCallback onBack;
  final VoidCallback? onTest;
  final VoidCallback? onViewVaultKey;
  final VoidCallback onLabels;
  final VoidCallback onTransactions;
  final Widget? historicalWarning;
  final Widget? metadata;

  @override
  Widget build(BuildContext context) {
    final copy = BackupsLocalizations.of(context);
    return SettingsListPage(
      title: copy.settingsBackupTitle,
      onBack: onBack,
      rows: [
        SettingsListSection(
          title: copy.backupSettingsMoneySection,
          rows: [
            SettingsListRow(
              icon: Icons.edit_note,
              title: copy.backupSettingsPhysicalBackup,
              status: phrase.status?.label(copy),
              statusColor: phrase.status?.tone.textColor(context),
              onTap: phrase.onOpen,
            ),
            SettingsListRow(
              icon: Icons.lock_outline,
              title: copy.backupSettingsEncryptedVault,
              status: vault.status?.label(copy),
              statusColor: vault.status?.tone.textColor(context),
              onTap: vault.onOpen,
            ),
            ?historicalWarning,
            if (onViewVaultKey case final viewVaultKey?)
              SettingsListRow(
                icon: Icons.key_outlined,
                title: copy.backupSettingsViewVaultKey,
                onTap: viewVaultKey,
              ),
            if (onTest case final test?)
              SettingsListRow(
                icon: Icons.fact_check_outlined,
                title: copy.backupSettingsTestBackup,
                onTap: test,
              ),
          ],
        ),
        SettingsListSection(
          title: copy.backupSettingsDataSection,
          rows: [
            ?metadata,
            SettingsListRow(
              icon: Icons.label_outline,
              title: copy.backupSettingsLabelsButton,
              onTap: onLabels,
            ),
            SettingsListRow(
              icon: Icons.file_download_outlined,
              title: copy.backupSettingsTransactionsTitle,
              onTap: onTransactions,
            ),
          ],
        ),
      ],
    );
  }
}

/// Metadata entry shared by the asynchronous app summary and Atlas fixtures.
class BackupMetadataSettingsRow extends StatelessWidget {
  const BackupMetadataSettingsRow({
    super.key,
    this.status,
    this.detail,
    required this.onOpen,
  });

  final String? status;
  final String? detail;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => SettingsListRow(
    icon: BullIcons.cloudSync,
    title: BackupsLocalizations.of(context).backupSettingsMetadataTitle,
    status: status,
    subtitle: detail,
    onTap: onOpen,
  );
}
