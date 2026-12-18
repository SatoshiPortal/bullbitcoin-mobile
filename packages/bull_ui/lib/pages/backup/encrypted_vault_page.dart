import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings_list_page.dart';

/// Hub page for the encrypted vault backup: shows backup status, lets the user
/// start/create an encrypted backup, open RecoverBull key server settings,
/// test an existing vault or view its decryption key.
class EncryptedVaultPage extends StatelessWidget {
  const EncryptedVaultPage({
    super.key,
    required this.title,
    required this.description,
    required this.startBackupLabel,
    required this.settingsLabel,
    required this.onBack,
    required this.onStartBackup,
    required this.onOpenSettings,
    this.status,
    this.tested = false,
    this.testLabel,
    this.onTest,
    this.vaultKeyLabel,
    this.onViewVaultKey,
    this.historicalWarning,
  });

  final String title;
  final String description;
  final String? status;
  final bool tested;
  final String startBackupLabel;
  final String settingsLabel;
  final String? testLabel;
  final String? vaultKeyLabel;
  final VoidCallback onBack;
  final VoidCallback onStartBackup;
  final VoidCallback onOpenSettings;
  final VoidCallback? onTest;
  final VoidCallback? onViewVaultKey;
  final Widget? historicalWarning;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final statusLabel = status;
    final rows = <Widget>[
      SettingsListRow(
        icon: Icons.add_circle_outline,
        title: startBackupLabel,
        onTap: onStartBackup,
      ),
      if (onTest case final test? when testLabel != null)
        SettingsListRow(
          icon: Icons.fact_check_outlined,
          title: testLabel ?? '',
          onTap: test,
        ),
      if (onViewVaultKey case final viewKey? when vaultKeyLabel != null)
        SettingsListRow(
          icon: Icons.key_outlined,
          title: vaultKeyLabel ?? '',
          onTap: viewKey,
        ),
      SettingsListRow(
        icon: Icons.dns_outlined,
        title: settingsLabel,
        onTap: onOpenSettings,
      ),
    ];

    return BullScaffold(
      appBar: SettingsPageBar(title: title, onBack: onBack),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: BullSpacing.page,
            vertical: BullSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (statusLabel != null) ...[
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: tested ? colors.success : colors.warning,
                        borderRadius: BorderRadius.circular(
                          context.bullShapes.dot,
                        ),
                      ),
                    ),
                    const Gap(BullSpacing.xs),
                    Expanded(
                      child: BullText(
                        statusLabel,
                        style: context.bullType.caption.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colors.text,
                        ),
                      ),
                    ),
                  ],
                ),
                const Gap(BullSpacing.sm),
              ],
              BullText(
                description,
                style: context.bullType.body.copyWith(color: colors.textMuted),
              ),
              if (historicalWarning case final warning?) ...[
                const Gap(BullSpacing.md),
                warning,
              ],
              const Gap(BullSpacing.lg),
              BullListGroup(children: rows),
            ],
          ),
        ),
      ),
    );
  }
}
