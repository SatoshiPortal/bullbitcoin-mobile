import 'dart:async';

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
              builder: (context, result) => switch (result) {
                null => const SizedBox.shrink(),
                (status: DriveVaultDataRestoreStatus.pending, counts: _) =>
                  BullNotice(body: loc.recoverbullDriveRestorePending),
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
                    body: loc.recoverbullDriveRestoreAbsentDetail,
                  ),
                (status: DriveVaultDataRestoreStatus.partial, counts: _) =>
                  BullNotice(
                    title: loc.recoverbullDriveRestorePartial,
                    body: loc.recoverbullDriveRestorePartialDetail,
                    tone: BullNoticeTone.warning,
                    action: action,
                  ),
                (status: DriveVaultDataRestoreStatus.skipped, counts: _) =>
                  BullNotice(
                    title: loc.recoverbullDriveRestoreFailed,
                    body: loc.recoverbullDriveRestoreSkipped,
                    action: action,
                  ),
                _ => BullNotice(
                  body: loc.recoverbullDriveRestoreFailed,
                  action: action,
                ),
              },
            ),
      ),
    );
  }
}
