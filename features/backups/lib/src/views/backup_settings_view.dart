import 'package:backups/src/backups_feature.dart';
import 'package:backups/src/backups_l10n.dart';
import 'package:backups/src/presentation/cubit/backup_settings_cubit.dart';
import 'package:backups/src/presentation/test_wallet_backup_failure_l10n.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:label_editor/label_editor.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

class BackupSettingsView extends StatelessWidget {
  final VoidCallback onExportTransactions;
  final VoidCallback? onOpenAutomaticBackup;
  final ({String status, String? detail}) Function(BuildContext)?
  automaticBackupSummary;

  /// Rebuilds the automatic backup entry when its status changes.
  final Listenable? automaticBackupChanges;

  /// Whether the host offers the data backup entry at all. Absent means yes.
  final ValueListenable<bool>? dataBackupAvailable;

  const BackupSettingsView({
    super.key,
    required this.onExportTransactions,
    this.onOpenAutomaticBackup,
    this.automaticBackupSummary,
    this.automaticBackupChanges,
    this.dataBackupAvailable,
  });

  @override
  Widget build(BuildContext context) {
    return BlocListener<BackupSettingsCubit, BackupSettingsState>(
      listenWhen: (p, c) => p.failure != c.failure && c.failure != null,
      listener: (context, state) {
        BullSnackBar.show(
          context,
          message: switch (state.failure) {
            final failure? => failure.toTranslated(context),
            null => context.loc.oopsSomethingWentWrong,
          },
        );
      },
      child: ListenableBuilder(
        listenable: dataBackupAvailable ?? Listenable.merge([]),
        builder: (context, _) =>
            BlocBuilder<BackupSettingsCubit, BackupSettingsState>(
              builder: (context, state) {
                final copy = context.loc;
                final physicalTested = state.isDefaultPhysicalBackupTested;
                final encryptedTested = state.isDefaultEncryptedBackupTested;
                final historical = state.isDefaultEncryptedBackupHistorical;
                final hasStatus = state.status == BackupSettingsStatus.success;
                final openAutomatic = (dataBackupAvailable?.value ?? true)
                    ? onOpenAutomaticBackup
                    : null;
                return BackupSettingsPage(
                  title: copy.settingsBackupTitle,
                  moneySection: copy.backupSettingsMoneySection,
                  dataSection: copy.backupSettingsDataSection,
                  phrase: (
                    label: copy.backupSettingsPhysicalBackup,
                    status: switch ((hasStatus, physicalTested)) {
                      (false, _) => null,
                      (true, true) => copy.backupSettingsTested,
                      (true, false) => copy.backupSettingsNotTested,
                    },
                    onOpen: () async {
                      await BackupsNavigation.openPhysical(context);
                      if (context.mounted) {
                        await context
                            .read<BackupSettingsCubit>()
                            .checkBackupStatus();
                      }
                    },
                  ),
                  vault: (
                    label: copy.backupSettingsEncryptedVault,
                    status: switch ((hasStatus, encryptedTested, historical)) {
                      (false, _, _) => null,
                      (true, true, _) => copy.backupSettingsTested,
                      (true, false, true) => copy.coreScreensUnknown,
                      (true, false, false) => copy.backupSettingsNotTested,
                    },
                    onOpen: () async {
                      await RecoverBullFeature.open(
                        context,
                        hasStatus && state.lastEncryptedBackup == null
                            ? RecoverBullFlow.secureVault
                            : RecoverBullFlow.settings,
                      );
                      if (context.mounted) {
                        await context
                            .read<BackupSettingsCubit>()
                            .checkBackupStatus();
                      }
                    },
                  ),
                  historicalWarning: historical
                      ? const RecoverBullHistoricalWarning()
                      : null,
                  testLabel: copy.backupSettingsTestBackup,
                  vaultKeyLabel: copy.backupSettingsViewVaultKey,
                  labelsLabel: copy.backupSettingsLabelsButton,
                  transactionsLabel: copy.backupSettingsTransactionsTitle,
                  onBack: () => context.pop(),
                  onTest:
                      state.lastEncryptedBackup != null ||
                          state.lastPhysicalBackup != null
                      ? () => BackupsNavigation.verify(context)
                      : null,
                  onViewVaultKey: state.lastEncryptedBackup != null
                      ? () => RecoverBullFeature.open(
                          context,
                          RecoverBullFlow.viewVaultKey,
                        )
                      : null,
                  onLabels: () => LabelEditor.open(context),
                  onTransactions: onExportTransactions,
                  metadata: openAutomatic == null
                      ? null
                      : ListenableBuilder(
                          listenable:
                              automaticBackupChanges ?? Listenable.merge([]),
                          builder: (context, _) {
                            final summary = automaticBackupSummary?.call(
                              context,
                            );
                            return SettingsListRow(
                              icon: Icons.cloud_sync_outlined,
                              title: copy.backupSettingsMetadataTitle,
                              status:
                                  summary?.status ??
                                  context.loc.coreScreensUnknown,
                              subtitle: summary?.detail,
                              onTap: openAutomatic,
                            );
                          },
                        ),
                );
              },
            ),
      ),
    );
  }
}
