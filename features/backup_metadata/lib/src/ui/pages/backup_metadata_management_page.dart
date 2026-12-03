import 'package:backup_storage/backup_storage.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show FilledButton, RoundedRectangleBorder, Size;

import '../../../generated/l10n/backup_metadata_localizations.dart';
import '../backup_metadata_format.dart';
import '../widgets/backup_metadata_widgets.dart';

enum BackupMetadataManagementState {
  upToDate,
  waiting,
  backingUp,

  /// The storage cannot be reached right now: the access is unchanged.
  unavailable,

  /// The grant or the account is gone: choosing the location again fixes it.
  accessRemoved,

  /// A wallet shares its key with another and is left out.
  sharedKey,
}

/// The backup as it stands: its state and the actions that change it.
class BackupMetadataManagementPage extends StatelessWidget {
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

  const BackupMetadataManagementPage({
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
    final colors = context.bull;
    final place = backupPlaceLabel(l10n, destination, accountName);
    final when = lastVerified ?? l10n.factNone;
    final (headline, icon, tint) = switch (state) {
      BackupMetadataManagementState.upToDate => (
        l10n.statusUpToDate,
        BullIcons.checkCircle,
        colors.success,
      ),
      BackupMetadataManagementState.waiting => (
        l10n.statusWaiting(walletsWaiting),
        BullIcons.sync,
        colors.textMuted,
      ),
      BackupMetadataManagementState.backingUp => (
        l10n.statusBackingUp,
        BullIcons.sync,
        colors.textMuted,
      ),
      BackupMetadataManagementState.unavailable => (
        l10n.statusUnavailable,
        BullIcons.schedule,
        colors.warning,
      ),
      BackupMetadataManagementState.accessRemoved ||
      BackupMetadataManagementState.sharedKey => (
        l10n.actionNeeded,
        BullIcons.errorOutline,
        colors.warning,
      ),
    };
    final bar = switch (state) {
      BackupMetadataManagementState.upToDate => null,
      BackupMetadataManagementState.waiting => BullInfoBar(
        tone: BullInfoTone.warning,
        message: l10n.barWaiting(walletsWaiting, when),
      ),
      BackupMetadataManagementState.backingUp => BullInfoBar(
        message: l10n.barBackingUp,
      ),
      BackupMetadataManagementState.unavailable => BullInfoBar(
        tone: BullInfoTone.warning,
        message: l10n.barUnavailable(place, when),
      ),
      BackupMetadataManagementState.accessRemoved => BullInfoBar(
        tone: BullInfoTone.warning,
        icon: BullIcons.warningAmber,
        message: l10n.barAccessRemoved(place),
      ),
      BackupMetadataManagementState.sharedKey => BullInfoBar(
        tone: BullInfoTone.warning,
        icon: BullIcons.warningAmber,
        message: l10n.barSharedKey(sharedKeyWallet ?? ''),
      ),
    };
    final busy = state == BackupMetadataManagementState.backingUp;
    final errorState =
        state == BackupMetadataManagementState.unavailable ||
        state == BackupMetadataManagementState.accessRemoved ||
        state == BackupMetadataManagementState.sharedKey;
    return BackupPage(
      title: l10n.metadataBackupBar,
      onBack: onBack,
      children: [
        BackupFactsCard(
          header: Row(
            children: [
              BullIcon(icon, color: tint),
              const Gap(BullSpacing.sm),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    headline,
                    style: context.bullType.subtitle.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
          facts: [
            BackupFact(l10n.factLocation, place),
            if (destination != BackupDestination.folder &&
                accountName?.trim().isNotEmpty == true)
              BackupFact(l10n.factAccount, accountName?.trim() ?? ''),
            BackupFact(l10n.factLastVerified, when),
            BackupFact(l10n.factWallets, wallets.join(', ')),
          ],
        ),
        if (bar != null) ...[const Gap(BullSpacing.md), bar],
        if (excluded > 0) ...[
          const Gap(BullSpacing.md),
          BullInfoBar(
            message: l10n.excludedRecords(excluded),
            tone: BullInfoTone.warning,
            icon: BullIcons.warningAmber,
          ),
        ],
        if (!busy) ...[
          const Gap(BullSpacing.md),
          if (state == BackupMetadataManagementState.accessRemoved)
            BullButton.primary(
              label: destination == BackupDestination.folder
                  ? l10n.chooseFolderAgain
                  : l10n.reconnect(place),
              onPressed: onChooseAgain,
            )
          else if (state == BackupMetadataManagementState.sharedKey) ...[
            BullButton.secondary(
              label: l10n.changeWallets,
              onPressed: onChangeWallets,
            ),
            const Gap(BullSpacing.sm),
            BullDisclosureLink(
              label: l10n.learnMore,
              semanticLabel: l10n.learnMore,
              title: l10n.sharedKeyTitle,
              body: l10n.sharedKeyBody,
              closeLabel: l10n.close,
            ),
          ] else
            BullButton.secondary(
              label: state == BackupMetadataManagementState.upToDate
                  ? l10n.backUpNow
                  : l10n.retry,
              onPressed: onBackUpNow,
            ),
          const Gap(BullSpacing.md),
          // The error states of the approved design show only their own
          // action. Turn off stays: a revoked access or an unreachable
          // storage must never trap the user in a backup they cannot leave.
          if (!errorState) ...[
            BullSettingsEntryItem(
              icon: BullIcons.accountBalanceWallet,
              title: l10n.changeWallets,
              onTap: onChangeWallets,
            ),
            BullSettingsEntryItem(
              icon: BullIcons.accountTree,
              title: l10n.changeLocation,
              onTap: onChangeLocation,
            ),
            BullSettingsEntryItem(
              icon: BullIcons.history,
              title: l10n.restore,
              onTap: onRestore,
            ),
          ],
          BullSettingsEntryItem(
            icon: BullIcons.close,
            title: l10n.turnOff,
            onTap: onTurnOff,
          ),
        ],
      ],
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
    return BullDialog(
      child: Semantics(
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
              deleteFiles
                  ? l10n.turnOffDeleted(place)
                  : l10n.turnOffKept(place),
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
      ),
    );
  }
}
