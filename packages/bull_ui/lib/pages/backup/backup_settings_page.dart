import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../settings/settings_list_page.dart';

class BackupSettingsPage extends StatelessWidget {
  const BackupSettingsPage({
    super.key,
    required this.title,
    required this.moneySection,
    required this.dataSection,
    required this.phrase,
    required this.vault,
    required this.testLabel,
    required this.vaultKeyLabel,
    required this.labelsLabel,
    required this.transactionsLabel,
    required this.onBack,
    this.onTest,
    this.onViewVaultKey,
    required this.onLabels,
    required this.onTransactions,
    this.historicalWarning,
    this.metadata,
  });

  final String title;
  final String moneySection;
  final String dataSection;
  final ({
    String label,
    String? status,
    BullStatusTone? statusTone,
    VoidCallback onOpen,
  })
  phrase;
  final ({
    String label,
    String? status,
    BullStatusTone? statusTone,
    VoidCallback onOpen,
  })
  vault;
  final String testLabel;
  final String vaultKeyLabel;
  final String labelsLabel;
  final String transactionsLabel;
  final VoidCallback onBack;
  final VoidCallback? onTest;
  final VoidCallback? onViewVaultKey;
  final VoidCallback onLabels;
  final VoidCallback onTransactions;
  final Widget? historicalWarning;
  final Widget? metadata;

  @override
  Widget build(BuildContext context) => SettingsListPage(
    title: title,
    onBack: onBack,
    rows: [
      SettingsListSection(
        title: moneySection,
        rows: [
          SettingsListRow(
            icon: Icons.edit_note,
            title: phrase.label,
            status: phrase.status,
            statusColor: phrase.statusTone?.textColor(context),
            onTap: phrase.onOpen,
          ),
          SettingsListRow(
            icon: Icons.lock_outline,
            title: vault.label,
            status: vault.status,
            statusColor: vault.statusTone?.textColor(context),
            onTap: vault.onOpen,
          ),
          ?historicalWarning,
          if (onViewVaultKey case final viewVaultKey?)
            SettingsListRow(
              icon: Icons.key_outlined,
              title: vaultKeyLabel,
              onTap: viewVaultKey,
            ),
          if (onTest case final test?)
            SettingsListRow(
              icon: Icons.fact_check_outlined,
              title: testLabel,
              onTap: test,
            ),
        ],
      ),
      SettingsListSection(
        title: dataSection,
        rows: [
          ?metadata,
          SettingsListRow(
            icon: Icons.label_outline,
            title: labelsLabel,
            onTap: onLabels,
          ),
          SettingsListRow(
            icon: Icons.file_download_outlined,
            title: transactionsLabel,
            onTap: onTransactions,
          ),
        ],
      ),
    ],
  );
}
