import 'package:backups/src/presentation/cubit/backup_settings_cubit.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:backups_pages/backups_pages.dart'
    show BackupPageStatus, EncryptedVaultPage;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class EncryptedVaultView extends StatelessWidget {
  const EncryptedVaultView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<BackupSettingsCubit, BackupSettingsState>(
      builder: (context, state) {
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
          status: switch ((hasStatus, tested, historical)) {
            (false, _, _) => null,
            (true, true, _) => BackupPageStatus.tested,
            (true, false, true) => BackupPageStatus.unknown,
            (true, false, false) => BackupPageStatus.notTested,
          },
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
