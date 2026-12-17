import 'package:backup_storage/backup_storage.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart'
    show BackupMetadataManagementState, TransactionDetailsViewRow;
import 'package:material_ui/material_ui.dart'
    show FilledButton, RoundedRectangleBorder, Size;

import '../../generated/l10n/backup_metadata_localizations.dart';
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
    final colors = context.bull;
    final place = backupPlaceLabel(l10n, destination, accountName);
    final when = lastVerified ?? l10n.factNone;
    final account = accountName?.trim();
    final headline = switch (state) {
      .upToDate => l10n.statusUpToDate,
      .waiting => l10n.statusWaiting(walletsWaiting),
      .backingUp => l10n.statusBackingUp,
      .unavailable => l10n.statusUnavailable,
      .accessRemoved || .sharedKey => l10n.actionNeeded,
    };
    final notice = switch (state) {
      .upToDate => null,
      .waiting => l10n.barWaiting(walletsWaiting, when),
      .backingUp => l10n.barBackingUp,
      .unavailable => l10n.barUnavailable(place, when),
      .accessRemoved => l10n.barAccessRemoved(place),
      .sharedKey => l10n.barSharedKey(sharedKeyWallet ?? ''),
    };
    final headlineColor = switch (state) {
      .upToDate => colors.success,
      .unavailable || .accessRemoved || .sharedKey => colors.warning,
      .waiting || .backingUp => colors.text,
    };
    final facts = [
      (label: l10n.factLocation, value: place),
      if (destination != BackupDestination.folder &&
          account != null &&
          account.isNotEmpty)
        (label: l10n.factAccount, value: account),
      (label: l10n.factLastVerified, value: when),
      (label: l10n.factWallets, value: wallets.join(', ')),
    ];
    final errorState = switch (state) {
      .unavailable || .accessRemoved || .sharedKey => true,
      _ => false,
    };
    final footer = switch (state) {
      .backingUp => null,
      .accessRemoved => BullButton.primary(
        label: destination == BackupDestination.folder
            ? l10n.chooseFolderAgain
            : l10n.reconnect(place),
        uppercase: true,
        onPressed: onChooseAgain,
      ),
      .sharedKey => BullButton.primary(
        label: l10n.changeWallets,
        uppercase: true,
        onPressed: onChangeWallets,
      ),
      _ => BullButton.primary(
        label: state == .upToDate ? l10n.backUpNow : l10n.retry,
        uppercase: true,
        onPressed: onBackUpNow,
      ),
    };
    return BullPageShell(
      title: l10n.metadataBackupBar,
      onBack: onBack,
      footer: footer,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.sm),
          Semantics(
            header: true,
            label: headline,
            excludeSemantics: true,
            child: Text(
              headline.toUpperCase(),
              style: context.bullType.pageTitle.copyWith(color: headlineColor),
            ),
          ),
          if (notice != null) ...[
            const Gap(BullSpacing.xs),
            Text(
              notice,
              style: context.bullType.body.copyWith(color: colors.textMuted),
            ),
          ],
          const Gap(BullSpacing.md),
          for (final fact in facts)
            TransactionDetailsViewRow(
              label: fact.label,
              value: Text(
                fact.value,
                textAlign: TextAlign.end,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (excluded > 0) ...[
            const Gap(BullSpacing.md),
            BullNotice(
              tone: BullNoticeTone.warning,
              body: l10n.excludedRecords(excluded),
            ),
          ],
          if (state != .backingUp) ...[
            const Gap(BullSpacing.md),
            if (!errorState) ...[
              BullListGroup(
                children: [
                  BullListRow(
                    icon: BullIcons.accountBalanceWallet,
                    title: l10n.changeWallets,
                    onTap: onChangeWallets,
                  ),
                  BullListRow(
                    icon: BullIcons.accountTree,
                    title: l10n.changeLocation,
                    onTap: onChangeLocation,
                  ),
                  BullListRow(
                    icon: BullIcons.history,
                    title: l10n.restore,
                    onTap: onRestore,
                  ),
                ],
              ),
              const Gap(BullSpacing.sm),
            ],
            if (state == .sharedKey) ...[
              BullDisclosureLink(
                label: l10n.learnMore,
                semanticLabel: l10n.learnMore,
                title: l10n.sharedKeyTitle,
                body: l10n.sharedKeyBody,
                closeLabel: l10n.close,
              ),
              const Gap(BullSpacing.sm),
            ],
            BullTextLink(text: l10n.turnOff, onTap: onTurnOff),
          ],
        ],
      ),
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
