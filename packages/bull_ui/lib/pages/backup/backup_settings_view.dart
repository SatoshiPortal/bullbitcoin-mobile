import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class BackupSettingsView extends StatelessWidget {
  const BackupSettingsView({
    super.key,
    required this.title,
    required this.moneySection,
    required this.dataSection,
    required this.physicalStatus,
    required this.encryptedStatus,
    required this.startLabel,
    required this.testLabel,
    required this.recoverBullLabel,
    required this.vaultKeyLabel,
    required this.labelsLabel,
    required this.transactionsLabel,
    required this.onBack,
    required this.onStart,
    this.onTest,
    required this.onRecoverBull,
    this.onViewVaultKey,
    required this.onLabels,
    required this.onTransactions,
    this.historicalWarning,
    this.automaticBackup,
  });

  final String title;
  final String moneySection;
  final String dataSection;
  final ({String label, String value, bool tested}) physicalStatus;
  final ({String label, String value, bool tested}) encryptedStatus;
  final String startLabel;
  final String testLabel;
  final String recoverBullLabel;
  final String vaultKeyLabel;
  final String labelsLabel;
  final String transactionsLabel;
  final VoidCallback onBack;
  final VoidCallback onStart;
  final VoidCallback? onTest;
  final VoidCallback onRecoverBull;
  final VoidCallback? onViewVaultKey;
  final VoidCallback onLabels;
  final VoidCallback onTransactions;
  final Widget? historicalWarning;
  final Widget? automaticBackup;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(title: title, onBack: onBack),
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              _section(context, moneySection),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    _status(context, physicalStatus),
                    const Gap(15),
                    _status(context, encryptedStatus),
                    ?historicalWarning,
                  ],
                ),
              ),
              const Gap(16),
              BullSettingsEntryItem(
                icon: Icons.save_as,
                iconColor: context.bull.primary,
                title: startLabel,
                onTap: onStart,
              ),
              if (onTest case final test?)
                BullSettingsEntryItem(
                  icon: Icons.verified,
                  title: testLabel,
                  onTap: test,
                ),
              BullSettingsEntryItem(
                icon: Icons.cloud_circle,
                iconColor: context.bull.secondary,
                textColor: context.bull.secondary,
                title: recoverBullLabel,
                onTap: onRecoverBull,
              ),
              if (onViewVaultKey case final viewVaultKey?)
                BullSettingsEntryItem(
                  icon: Icons.vpn_key,
                  title: vaultKeyLabel,
                  onTap: viewVaultKey,
                ),
              const Gap(16),
              _section(context, dataSection),
              ?automaticBackup,
              BullSettingsEntryItem(
                icon: Icons.sell,
                title: labelsLabel,
                onTap: onLabels,
              ),
              BullSettingsEntryItem(
                icon: Icons.file_download,
                title: transactionsLabel,
                onTap: onTransactions,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _section(BuildContext context, String label) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Text(
        label,
        style: context.bullType.label.copyWith(color: context.bull.textMuted),
      ),
    ),
  );

  Widget _status(
    BuildContext context,
    ({String label, String value, bool tested}) status,
  ) => Row(
    children: [
      Text(status.label, style: context.bullType.body),
      const Spacer(),
      Text(
        status.value,
        style: context.bullType.body.copyWith(
          color: status.tested ? context.bull.success : context.bull.error,
        ),
      ),
    ],
  );
}
