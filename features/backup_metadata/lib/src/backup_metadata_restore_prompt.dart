import 'package:bull_ui/bull_ui.dart';
import 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show BackupMetadataLocalizations, BackupInlineAction;

/// Offers to restore the labels of a wallet that has just been recovered.
class BackupMetadataRestorePromptSheet extends StatelessWidget {
  final VoidCallback? onLookInDrive;
  final VoidCallback? onLookInICloud;
  final VoidCallback onChooseFile;
  final VoidCallback onNotNow;

  const BackupMetadataRestorePromptSheet({
    super.key,
    this.onLookInDrive,
    this.onLookInICloud,
    required this.onChooseFile,
    required this.onNotNow,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    return BullBottomSheet(
      child: BullSheetContent(
        title: l10n.restorePrompt,
        namesRoute: true,
        close: BullSheetCloseAction(tooltip: l10n.close, onPressed: onNotNow),
        body: Padding(
          padding: const EdgeInsets.only(
            top: BullSpacing.sm,
            bottom: BullSpacing.md,
          ),
          child: Text(l10n.restorePromptMessage, style: context.bullType.body),
        ),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (onLookInDrive case final lookInDrive?) ...[
              BullButton.primary(
                label: l10n.lookInDrive,
                onPressed: lookInDrive,
              ),
              const Gap(BullSpacing.sm),
            ],
            if (onLookInICloud case final lookInICloud?) ...[
              BullButton.secondary(
                label: l10n.lookInICloud,
                onPressed: lookInICloud,
              ),
              const Gap(BullSpacing.sm),
            ],
            if (onLookInDrive == null)
              BullButton.primary(
                label: l10n.chooseFile,
                onPressed: onChooseFile,
              )
            else
              BullButton.secondary(
                label: l10n.chooseFile,
                onPressed: onChooseFile,
              ),
            const Gap(BullSpacing.sm),
            Center(
              child: BackupInlineAction(label: l10n.notNow, onTap: onNotNow),
            ),
            Text(
              l10n.restoreLater,
              textAlign: TextAlign.center,
              style: context.bullType.label.copyWith(
                color: context.bull.textMuted,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
