import 'package:backup_storage/backup_storage.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show
        BackupMetadataLocalizations,
        BackupMetadataManagementData,
        BackupMetadataManagementPage,
        BackupMetadataManagementState;
import 'package:material_ui/material_ui.dart'
    show FilledButton, RoundedRectangleBorder, Size;

import '../backup_metadata_format.dart';

/// The backup as it stands: its state and the actions that change it.
class BackupMetadataManagementView extends StatelessWidget {
  final BackupMetadataManagementState state;
  final BackupDestination destination;

  /// The folder's or account's name from the journal, when it has one.
  final String? accountName;

  /// When the last verified copy was made; null when there is none yet.
  final String? lastVerified;
  final List<String> wallets;
  final int walletsWaiting;

  /// The wallet left out because it shares its key; for the shared-key state.
  final String? sharedKeyWallet;

  /// Text fields left out because they looked like secrets: a count only.
  final int excluded;
  final VoidCallback onBack;
  final VoidCallback onBackUpNow;
  final VoidCallback onChooseAgain;
  final VoidCallback onChangeWallets;
  final VoidCallback onChangeLocation;
  final VoidCallback onRestore;
  final VoidCallback onTurnOff;

  const BackupMetadataManagementView({
    super.key,
    required this.state,
    required this.destination,
    required this.lastVerified,
    required this.wallets,
    required this.onBack,
    required this.onBackUpNow,
    required this.onChooseAgain,
    required this.onChangeWallets,
    required this.onChangeLocation,
    required this.onRestore,
    required this.onTurnOff,
    this.accountName,
    this.walletsWaiting = 0,
    this.sharedKeyWallet,
    this.excluded = 0,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    return BackupMetadataManagementPage(
      data: BackupMetadataManagementData(
        state: state,
        place: backupPlaceLabel(l10n, destination, accountName),
        folder: destination == BackupDestination.folder,
        accountName: accountName,
        lastVerified: lastVerified,
        wallets: wallets,
        walletsWaiting: walletsWaiting,
        sharedKeyWallet: sharedKeyWallet,
        excluded: excluded,
      ),
      onBack: onBack,
      onBackUpNow: onBackUpNow,
      onChooseAgain: onChooseAgain,
      onChangeWallets: onChangeWallets,
      onChangeLocation: onChangeLocation,
      onRestore: onRestore,
      onTurnOff: onTurnOff,
    );
  }
}

/// Asks before turning off. The files stay unless the user ticks the box; only
/// the confirming button is destructive.
class BackupMetadataTurnOffDialog extends StatelessWidget {
  final BackupDestination destination;
  final String? accountName;
  final bool deleteFiles;
  final ValueChanged<bool> onDeleteFilesChanged;
  final VoidCallback onCancel;
  final VoidCallback onTurnOff;

  const BackupMetadataTurnOffDialog({
    super.key,
    required this.destination,
    this.accountName,
    required this.deleteFiles,
    required this.onDeleteFilesChanged,
    required this.onCancel,
    required this.onTurnOff,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    final colors = context.bull;
    final place = backupPlaceLabel(l10n, destination, accountName);
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            namesRoute: true,
            header: true,
            child: Text(l10n.turnOffTitle, style: context.bullType.subtitle),
          ),
          const Gap(BullSpacing.sm),
          Text(
            deleteFiles ? l10n.turnOffDeleted(place) : l10n.turnOffKept(place),
            style: context.bullType.label.copyWith(color: colors.textMuted),
          ),
          const Gap(BullSpacing.md),
          MergeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onDeleteFilesChanged(!deleteFiles),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    BullCheckbox(
                      checked: deleteFiles,
                      onChanged: onDeleteFilesChanged,
                    ),
                    const Gap(BullSpacing.sm),
                    Expanded(
                      child: Text(
                        l10n.alsoDeleteFiles,
                        style: context.bullType.label,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Gap(BullSpacing.md),
          Row(
            children: [
              Expanded(
                child: BullButton.secondary(
                  size: BullButtonSize.small,
                  label: l10n.cancel,
                  onPressed: onCancel,
                ),
              ),
              const Gap(BullSpacing.sm),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    backgroundColor: colors.error,
                    foregroundColor: colors.onError,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        context.bullShapes.button,
                      ),
                    ),
                    textStyle: context.bullType.subtitle.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: onTurnOff,
                  child: Text(l10n.turnOff),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
