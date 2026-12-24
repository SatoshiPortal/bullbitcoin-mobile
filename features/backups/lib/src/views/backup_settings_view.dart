import 'package:backups/src/backups_l10n.dart';
import 'package:backups/src/backups_feature.dart';
import 'package:backups/src/presentation/cubit/backup_settings_cubit.dart';
import 'package:backups/src/presentation/test_wallet_backup_failure_l10n.dart';
import 'package:backups_pages/backups_pages.dart'
    show BackupMetadataSettingsRow, BackupPageStatus, BackupSettingsPage;
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:label_editor/label_editor.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

class BackupSettingsView extends StatelessWidget {
  final VoidCallback onExportTransactions;
  final VoidCallback? onOpenAutomaticBackup;
  final ({String status, String? detail})? Function(BuildContext)?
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
                final physicalTested = state.isDefaultPhysicalBackupTested;
                final encryptedTested = state.isDefaultEncryptedBackupTested;
                final historical = state.isDefaultEncryptedBackupHistorical;
                final hasStatus = state.status == BackupSettingsStatus.success;
                final openAutomatic = (dataBackupAvailable?.value ?? true)
                    ? onOpenAutomaticBackup
                    : null;
                return BackupSettingsPage(
                  phrase: (
                    status: switch ((hasStatus, physicalTested)) {
                      (false, _) => null,
                      (true, true) => BackupPageStatus.tested,
                      (true, false) => BackupPageStatus.notTested,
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
                    status: switch ((hasStatus, encryptedTested, historical)) {
                      (false, _, _) => null,
                      (true, true, _) => BackupPageStatus.tested,
                      (true, false, true) => BackupPageStatus.unknown,
                      (true, false, false) => BackupPageStatus.notTested,
                    },
                    onOpen: () async {
                      await BackupsNavigation.openEncryptedVault(context);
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
                  onBack: () => context.pop(),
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
                            return BackupMetadataSettingsRow(
                              status: summary?.status,
                              detail: summary?.detail,
                              onOpen: openAutomatic,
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
