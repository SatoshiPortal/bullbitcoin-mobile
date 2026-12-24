import 'package:backups/src/backups_l10n.dart';
import 'package:backups/src/presentation/cubit/backup_settings_cubit.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_ui/bull_ui.dart' show BullStatusTone;
import 'package:backups_pages/backups_pages.dart' show EncryptedVaultPage;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class EncryptedVaultView extends StatelessWidget {
  const EncryptedVaultView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<BackupSettingsCubit, BackupSettingsState>(
      builder: (context, state) {
        final copy = context.loc;
        final hasStatus = state.status == BackupSettingsStatus.success;
        final hasVault = hasStatus && state.lastEncryptedBackup != null;
        final tested = state.isDefaultEncryptedBackupTested;
        final historical = state.isDefaultEncryptedBackupHistorical;

        Future<void> openFlow(RecoverBullFlow flow) async {
          await RecoverBullFeature.open(context, flow);
          if (context.mounted) {
            await context.read<BackupSettingsCubit>().checkBackupStatus();
          }
        }

        return EncryptedVaultPage(
          title: copy.backupSettingsEncryptedVault,
          description: copy.backupWalletEncryptedVaultDescription,
          status: switch ((hasStatus, tested, historical)) {
            (false, _, _) => null,
            (true, true, _) => copy.backupSettingsTested,
            (true, false, true) => copy.coreScreensUnknown,
            (true, false, false) => copy.backupSettingsNotTested,
          },
          statusTone: switch ((hasStatus, tested, historical)) {
            (false, _, _) => null,
            (true, true, _) => BullStatusTone.success,
            (true, false, true) => BullStatusTone.warning,
            (true, false, false) => BullStatusTone.error,
          },
          startBackupLabel: copy.encryptedVaultCreateButton,
          testLabel: copy.encryptedVaultTestButton,
          vaultKeyLabel: copy.encryptedVaultShowKeyButton,
          settingsLabel: copy.encryptedVaultKeyServerButton,
          historicalWarning: historical
              ? const RecoverBullHistoricalWarning()
              : null,
          onBack: () => context.pop(),
          onStartBackup: () => openFlow(RecoverBullFlow.secureVault),
          onTest: hasVault ? () => openFlow(RecoverBullFlow.testVault) : null,
          onViewVaultKey: hasVault
              ? () => openFlow(RecoverBullFlow.viewVaultKey)
              : null,
          onOpenSettings: () => openFlow(RecoverBullFlow.settings),
        );
      },
    );
  }
}
