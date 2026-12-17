import 'dart:async';

import 'package:backup_metadata/backup_metadata_ui.dart'
    show FolderCopyPreviewOutcome, chooseAnotherFolderCopy;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart'
    show
        AlignmentDirectional,
        EdgeInsetsDirectional,
        TextButton,
        TextButtonTheme,
        TextButtonThemeData;

import '../domain/usecases/restore_drive_vault_data_usecase.dart';
import '../l10n/context_localizations.dart';
import '../presentation/vault_flow_cubit.dart';
import '../recoverbull_flow_navigator.dart';

class VaultDataRestoreNotice extends StatelessWidget {
  const VaultDataRestoreNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final open = RecoverBullFlowScope.of(context).onOpenDataRestore;
    return BlocSelector<VaultFlowCubit, VaultFlowState, DriveVaultDataRestore?>(
      selector: (state) => state.driveRestore,
      builder: (context, result) {
        final cubit = context.read<VaultFlowCubit>();
        final source = cubit.folderRestoreSource;
        return VaultDataRestoreCallout(
          result: result,
          folderName: cubit.hasReadFolder
              ? cubit.selectedFolderName ?? context.loc.recoverbullOtherLocation
              : null,
          hasAlternatives: source?.hasAlternatives ?? false,
          copyStoredAt: source?.latestCopyStoredAt,
          onChooseCopy: source == null || !cubit.canChooseFolderCopy
              ? null
              : () async {
                  if (!cubit.canChooseFolderCopy) return;
                  final outcome = await chooseAnotherFolderCopy(
                    context,
                    source,
                  );
                  if (outcome == FolderCopyPreviewOutcome.applied ||
                      outcome == FolderCopyPreviewOutcome.partial) {
                    cubit.reportFolderCopyApplied(
                      source,
                      complete: outcome == FolderCopyPreviewOutcome.applied,
                    );
                  }
                },
          onOpenDriveRestore: open == null
              ? null
              : () => unawaited(cubit.dismissDriveRestoreAfter(open)),
        );
      },
    );
  }
}

class VaultDataRestoreCallout extends StatelessWidget {
  final DriveVaultDataRestore? result;
  final String? folderName;
  final DateTime? copyStoredAt;
  final bool hasAlternatives;
  final VoidCallback? onChooseCopy;
  final VoidCallback? onOpenDriveRestore;

  const VaultDataRestoreCallout({
    super.key,
    required this.result,
    this.folderName,
    this.copyStoredAt,
    this.hasAlternatives = false,
    this.onChooseCopy,
    this.onOpenDriveRestore,
  });

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final folder = folderName != null;
    final location = folderName ?? loc.recoverbullSelectGoogleDrive;
    final action = _link(loc.recoverbullDriveRestoreAction, onOpenDriveRestore);
    final choose = _link(loc.recoverbullChooseAnotherFolderCopy, onChooseCopy);
    final storedAt = copyStoredAt;
    final latest = folder && storedAt != null
        ? '$location (${DateFormat.MMMd(Localizations.localeOf(context).toString()).add_jm().format(storedAt.toLocal())})'
        : location;
    final notice = switch (result) {
      null => null,
      (status: DriveVaultDataRestoreStatus.pending, counts: _) => BullNotice(
        body: folder
            ? loc.recoverbullFolderRestoringData
            : loc.recoverbullDriveRestorePending,
      ),
      (status: DriveVaultDataRestoreStatus.restored, :final counts) =>
        BullNotice(
          title: loc.recoverbullDriveRestoreDone,
          body: counts == null
              ? location
              : loc.recoverbullRestoreCounts(
                  counts.labels,
                  counts.walletNames,
                  latest,
                ),
          tone: BullNoticeTone.success,
        ),
      (status: DriveVaultDataRestoreStatus.notFound, counts: _) => BullNotice(
        title: loc.recoverbullDriveRestoreAbsent,
        body: folder
            ? loc.recoverbullDriveRestoreWalletDetail
            : loc.recoverbullDriveRestoreAbsentDetail,
      ),
      (status: DriveVaultDataRestoreStatus.partial, counts: _) => BullNotice(
        title: loc.recoverbullDriveRestorePartial,
        body: folder ? location : loc.recoverbullDriveRestorePartialDetail,
        tone: BullNoticeTone.warning,
      ),
      (status: DriveVaultDataRestoreStatus.chooseCopy, counts: _) => BullNotice(
        title: loc.recoverbullChooseAnotherFolderCopy,
        body: location,
        tone: BullNoticeTone.warning,
      ),
      (status: DriveVaultDataRestoreStatus.skipped, counts: _) => BullNotice(
        title: loc.recoverbullDriveRestoreFailed,
        body: folder ? location : loc.recoverbullDriveRestoreSkipped,
      ),
      _ => BullNotice(body: loc.recoverbullDriveRestoreFailed),
    };
    if (notice == null) return const SizedBox.shrink();
    final link = switch (result?.status) {
      DriveVaultDataRestoreStatus.restored when folder && hasAlternatives =>
        choose,
      DriveVaultDataRestoreStatus.chooseCopy => choose,
      DriveVaultDataRestoreStatus.partial => folder ? choose : action,
      DriveVaultDataRestoreStatus.failed ||
      DriveVaultDataRestoreStatus.skipped when !folder => action,
      _ => null,
    };
    // Keep the changing text in one live region and give the link its own
    // hit rectangle rather than merging it into the notice.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(child: Semantics(liveRegion: true, child: notice)),
        if (link != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: BullSizes.noticeAccent + BullSpacing.sm + BullSpacing.xs,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: link,
            ),
          ),
      ],
    );
  }

  static Widget? _link(String label, VoidCallback? onPressed) =>
      onPressed == null ? null : _RestoreNoticeLink(label, onPressed);
}

class _RestoreNoticeLink extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const _RestoreNoticeLink(this.label, this.onPressed);

  @override
  Widget build(BuildContext context) {
    final foreground = context.bull.primaryText;
    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: TextButtonTheme(
        data: TextButtonThemeData(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
        ),
        child: BullInlineTextButton(
          onPressed: onPressed,
          child: Text(
            label.toUpperCase(),
            style: context.bullType.eyebrow.copyWith(
              color: foreground,
              decoration: TextDecoration.underline,
              decorationColor: foreground,
            ),
          ),
        ),
      ),
    );
  }
}
