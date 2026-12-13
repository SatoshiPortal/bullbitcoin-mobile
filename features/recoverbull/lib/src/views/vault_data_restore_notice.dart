import 'dart:async';

import 'package:backup_metadata/backup_metadata_ui.dart'
    show FolderCopyPreviewOutcome, chooseAnotherFolderCopy;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../domain/usecases/restore_drive_vault_data_usecase.dart';
import '../l10n/context_localizations.dart';
import '../presentation/vault_flow_cubit.dart';
import '../recoverbull_flow_navigator.dart';

class VaultDataRestoreNotice extends StatelessWidget {
  const VaultDataRestoreNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final open = RecoverBullFlowScope.of(context).onOpenDataRestore;
    final action = open == null
        ? null
        : BullButton.ghost(
            label: loc.recoverbullDriveRestoreAction,
            onPressed: () {
              final cubit = context.read<VaultFlowCubit>();
              unawaited(cubit.dismissDriveRestoreAfter(open));
            },
          );
    // Merge the warning's built-in live region and its single named action.
    return MergeSemantics(
      child: Semantics(
        liveRegion: true,
        child:
            BlocSelector<
              VaultFlowCubit,
              VaultFlowState,
              DriveVaultDataRestore?
            >(
              selector: (state) => state.driveRestore,
              builder: (context, result) {
                final cubit = context.read<VaultFlowCubit>();
                final folder = cubit.hasReadFolder;
                final folderName =
                    cubit.selectedFolderName ?? loc.recoverbullOtherLocation;
                final source = cubit.folderRestoreSource;
                final choose = source == null || !source.hasCopies
                    ? null
                    : BullButton.ghost(
                        label: loc.recoverbullChooseAnotherFolderCopy,
                        onPressed: () async {
                          final outcome = await chooseAnotherFolderCopy(
                            context,
                            source,
                          );
                          if (outcome == FolderCopyPreviewOutcome.applied ||
                              outcome == FolderCopyPreviewOutcome.partial) {
                            cubit.reportFolderCopyApplied(
                              source,
                              complete:
                                  outcome == FolderCopyPreviewOutcome.applied,
                            );
                          }
                        },
                      );
                return switch (result) {
                  null => const SizedBox.shrink(),
                  (status: DriveVaultDataRestoreStatus.pending, counts: _) =>
                    BullNotice(
                      body: folder
                          ? loc.recoverbullFolderRestoringData
                          : loc.recoverbullDriveRestorePending,
                    ),
                  (status: DriveVaultDataRestoreStatus.restored, counts: _)
                      when folder =>
                    BullNotice(
                      title: loc.recoverbullDriveRestoreDone,
                      body: folderName,
                      tone: BullNoticeTone.success,
                      action: source?.hasAlternatives == true ? choose : null,
                    ),
                  (
                    status: DriveVaultDataRestoreStatus.restored,
                    counts: final counts?,
                  ) =>
                    BullNotice(
                      title: loc.recoverbullDriveRestoreDone,
                      body: loc.recoverbullDriveRestoreCounts(
                        counts.labels,
                        counts.walletNames,
                      ),
                      tone: BullNoticeTone.success,
                    ),
                  (status: DriveVaultDataRestoreStatus.notFound, counts: _) =>
                    BullNotice(
                      title: loc.recoverbullDriveRestoreAbsent,
                      body: folder
                          ? loc.recoverbullDriveRestoreWalletDetail
                          : loc.recoverbullDriveRestoreAbsentDetail,
                    ),
                  (status: DriveVaultDataRestoreStatus.partial, counts: _) =>
                    BullNotice(
                      title: loc.recoverbullDriveRestorePartial,
                      body: folder
                          ? folderName
                          : loc.recoverbullDriveRestorePartialDetail,
                      tone: BullNoticeTone.warning,
                      action: folder ? choose : action,
                    ),
                  (status: DriveVaultDataRestoreStatus.chooseCopy, counts: _) =>
                    BullNotice(
                      title: loc.recoverbullChooseAnotherFolderCopy,
                      body: folderName,
                      tone: BullNoticeTone.warning,
                      action: choose,
                    ),
                  (status: DriveVaultDataRestoreStatus.skipped, counts: _) =>
                    BullNotice(
                      title: loc.recoverbullDriveRestoreFailed,
                      body: folder
                          ? folderName
                          : loc.recoverbullDriveRestoreSkipped,
                      action: folder ? null : action,
                    ),
                  _ => BullNotice(
                    body: loc.recoverbullDriveRestoreFailed,
                    action: folder ? null : action,
                  ),
                };
              },
            ),
      ),
    );
  }
}
