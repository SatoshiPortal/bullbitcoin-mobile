import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../settings/settings_list_page.dart';

class BackupSettingsPage extends StatelessWidget {
  const BackupSettingsPage({
    super.key,
    required this.title,
    required this.moneySection,
    required this.notesSection,
    required this.phrase,
    required this.vault,
    required this.testLabel,
    required this.vaultKeyLabel,
    required this.requiresPin,
    required this.labelsLabel,
    required this.transactionsLabel,
    required this.onBack,
    this.onTest,
    this.onViewVaultKey,
    required this.onLabels,
    required this.onTransactions,
    this.historicalWarning,
    this.dataBackup,
  });

  final String title;
  final String moneySection;
  final String notesSection;
  final ({String label, String status, VoidCallback onOpen}) phrase;
  final ({
    String label,
    String status,
    String? destination,
    VoidCallback onOpen,
  })
  vault;
  final String testLabel;
  final String vaultKeyLabel;
  final String requiresPin;
  final String labelsLabel;
  final String transactionsLabel;
  final VoidCallback onBack;
  final VoidCallback? onTest;
  final VoidCallback? onViewVaultKey;
  final VoidCallback onLabels;
  final VoidCallback onTransactions;
  final Widget? historicalWarning;
  final Widget? dataBackup;

  @override
  Widget build(BuildContext context) => SettingsListPage(
    title: title,
    onBack: onBack,
    rows: [
      SettingsListSection(
        title: moneySection,
        rows: [
          BullListRow(
            icon: Icons.edit_note,
            title: phrase.label,
            subtitle: phrase.status,
            onTap: phrase.onOpen,
          ),
          Column(
            crossAxisAlignment: .stretch,
            children: [
              BullListRow(
                icon: Icons.lock_outline,
                title: vault.label,
                subtitle: vault.destination,
                value: vault.status,
                onTap: vault.onOpen,
              ),
              ?historicalWarning,
            ],
          ),
          ?dataBackup,
          if (onViewVaultKey case final viewVaultKey?)
            BullListRow(
              icon: Icons.vpn_key_outlined,
              title: vaultKeyLabel,
              subtitle: requiresPin,
              onTap: viewVaultKey,
            ),
          if (onTest case final test?)
            BullListRow(
              icon: Icons.verified_outlined,
              title: testLabel,
              onTap: test,
            ),
        ],
      ),
      SettingsListSection(
        title: notesSection,
        rows: [
          BullListRow(
            icon: Icons.label_outline,
            title: labelsLabel,
            subtitle: 'BIP329',
            onTap: onLabels,
          ),
          BullListRow(
            icon: Icons.file_download_outlined,
            title: transactionsLabel,
            subtitle: 'CSV',
            onTap: onTransactions,
          ),
        ],
      ),
    ],
  );
}
