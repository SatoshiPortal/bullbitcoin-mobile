import 'package:backups/src/backups_feature.dart';
import 'package:backups/src/backups_l10n.dart';
import 'package:backups/src/presentation/cubit/backup_settings_cubit.dart';
import 'package:backups/src/presentation/test_wallet_backup_failure_l10n.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_ui/bull_ui.dart' show BullSettingsEntryItem, BullSnackBar;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:label_editor/label_editor.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

class BackupSettingsView extends StatelessWidget {
  final VoidCallback onExportTransactions;
  final VoidCallback? onOpenAutomaticBackup;
  final String? Function(BuildContext)? automaticBackupStatus;

  /// Rebuilds the automatic backup entry when its status changes.
  final Listenable? automaticBackupChanges;

  /// Whether the host offers the data backup entry at all. Absent means yes.
  final ValueListenable<bool>? dataBackupAvailable;

  const BackupSettingsView({
    super.key,
    required this.onExportTransactions,
    this.onOpenAutomaticBackup,
    this.automaticBackupStatus,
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
                final openAutomatic = (dataBackupAvailable?.value ?? true)
                    ? onOpenAutomaticBackup
                    : null;
                return BackupSettingsPage(
                  title: copy.settingsBackupTitle,
                  moneySection: copy.backupSettingsMoneySection,
                  dataSection: copy.backupSettingsDataSection,
                  physicalStatus: (
                    label: copy.backupSettingsPhysicalBackup,
                    value: physicalTested
                        ? copy.backupSettingsTested
                        : copy.backupSettingsNotTested,
                    tested: physicalTested,
                  ),
                  encryptedStatus: (
                    label: copy.backupSettingsEncryptedVault,
                    value: encryptedTested
                        ? copy.backupSettingsTested
                        : historical
                        ? copy.coreScreensUnknown
                        : copy.backupSettingsNotTested,
                    tested: encryptedTested,
                  ),
                  historicalWarning: historical
                      ? const RecoverBullHistoricalWarning()
                      : null,
                  startLabel: copy.backupSettingsStartBackup,
                  testLabel: copy.backupSettingsTestBackup,
                  recoverBullLabel: copy.backupSettingsRecoverBullSettings,
                  vaultKeyLabel: copy.backupSettingsViewVaultKey,
                  labelsLabel: copy.backupSettingsLabelsButton,
                  transactionsLabel: copy.transactionHistoryTitle,
                  onBack: () => context.pop(),
                  onStart: () => BackupsNavigation.start(context),
                  onTest:
                      state.lastEncryptedBackup != null ||
                          state.lastPhysicalBackup != null
                      ? () => BackupsNavigation.verify(context)
                      : null,
                  onRecoverBull: () => RecoverBullFeature.open(
                    context,
                    RecoverBullFlow.settings,
                  ),
                  onViewVaultKey: state.lastEncryptedBackup != null
                      ? () => RecoverBullFeature.open(
                          context,
                          RecoverBullFlow.viewVaultKey,
                        )
                      : null,
                  onLabels: () => LabelEditor.open(context),
                  onTransactions: onExportTransactions,
                  automaticBackup: openAutomatic == null
                      ? null
                      : ListenableBuilder(
                          listenable:
                              automaticBackupChanges ?? Listenable.merge([]),
                          builder: (context, _) => BullSettingsEntryItem(
                            icon: Icons.cloud_upload,
                            title: context.loc.backupSettingsAutomaticBackup,
                            subtitle:
                                automaticBackupStatus?.call(context) ??
                                context.loc.coreScreensUnknown,
                            onTap: openAutomatic,
                          ),
                        ),
                );
              },
            ),
      ),
    );
  }
}
