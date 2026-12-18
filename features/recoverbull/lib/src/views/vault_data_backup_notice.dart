import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../domain/usecases/back_up_drive_vault_data_usecase.dart';
import '../l10n/context_localizations.dart';
import '../presentation/vault_flow_cubit.dart';
import '../recoverbull_flow_navigator.dart';

class VaultDataBackupNotice extends StatelessWidget {
  const VaultDataBackupNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final folder = context.read<VaultFlowCubit>().dataBackupInFolder;
    final open = RecoverBullFlowScope.of(context).onOpenDataBackup;
    return BlocSelector<VaultFlowCubit, VaultFlowState, DriveVaultDataBackup?>(
      selector: (state) => state.driveBackup,
      builder: (context, state) =>
          VaultDataBackupCallout(state: state, folder: folder, onOpen: open),
    );
  }
}

/// What became of the data backup, told for where it is kept.
class VaultDataBackupCallout extends StatelessWidget {
  final DriveVaultDataBackup? state;
  final bool folder;
  final VoidCallback? onOpen;

  const VaultDataBackupCallout({
    super.key,
    required this.state,
    required this.folder,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final open = onOpen;
    final action = open == null
        ? null
        : BullButton.ghost(
            label: loc.recoverbullDriveBackupTurnOn,
            onPressed: open,
          );
    final notOn = folder
        ? loc.recoverbullFolderBackupNotOn
        : loc.recoverbullDriveBackupNotOn;
    // Keep one stable live node when the kit's warning adds its own region.
    return MergeSemantics(
      child: Semantics(
        liveRegion: true,
        child: switch (state) {
          null => const SizedBox.shrink(),
          DriveVaultDataBackup.pending => BullNotice(
            body: loc.recoverbullDriveBackupPending,
          ),
          DriveVaultDataBackup.verified => BullNotice(
            title: loc.recoverbullDriveBackupOn,
            body: folder
                ? loc.recoverbullFolderBackupDetail
                : loc.recoverbullDriveBackupVerified,
            tone: BullNoticeTone.success,
          ),
          DriveVaultDataBackup.willRetry => BullNotice(
            title: loc.recoverbullDriveBackupRetry,
            body: loc.recoverbullDriveBackupRetryDetail,
            tone: BullNoticeTone.warning,
          ),
          DriveVaultDataBackup.notConfigured => BullNotice(
            body: notOn,
            action: action,
          ),
          DriveVaultDataBackup.changeNotApplied => BullNotice(
            body: loc.recoverbullDriveBackupChangeNotApplied,
            action: open == null
                ? null
                : BullButton.ghost(
                    label: loc.recoverbullDriveBackupSection,
                    onPressed: open,
                  ),
          ),
          DriveVaultDataBackup.elsewhere => BullNotice(
            title: loc.recoverbullDriveBackupElsewhere,
            body: notOn,
            tone: BullNoticeTone.warning,
            action: action,
          ),
          DriveVaultDataBackup.unknown => BullNotice(
            body: loc.recoverbullDriveBackupUnknown,
            action: action,
          ),
        },
      ),
    );
  }
}
