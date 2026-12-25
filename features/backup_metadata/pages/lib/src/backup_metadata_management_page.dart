import 'package:bull_ui/bull_ui.dart';

import 'package:transactions_pages/transactions_pages.dart'
    show TransactionDetailsViewRow;

import '../generated/l10n/backup_metadata_localizations.dart';

enum BackupMetadataManagementState {
  upToDate,
  waiting,
  backingUp,
  unavailable,
  accessRemoved,
  sharedKey,
}

final class BackupMetadataManagementData {
  const BackupMetadataManagementData({
    required this.state,
    required this.place,
    required this.folder,
    required this.accountName,
    required this.lastVerified,
    required this.wallets,
    required this.walletsWaiting,
    required this.sharedKeyWallet,
    required this.excluded,
  });

  final BackupMetadataManagementState state;
  final String place;
  final bool folder;
  final String? accountName;
  final String? lastVerified;
  final List<String> wallets;
  final int walletsWaiting;
  final String? sharedKeyWallet;
  final int excluded;
}

/// The metadata backup entry when a backup location is already configured.
class BackupMetadataManagementPage extends StatelessWidget {
  const BackupMetadataManagementPage({
    super.key,
    required this.data,
    required this.onBack,
    required this.onBackUpNow,
    required this.onChooseAgain,
    required this.onChangeWallets,
    required this.onChangeLocation,
    required this.onRestore,
    required this.onTurnOff,
  });

  final BackupMetadataManagementData data;
  final VoidCallback onBack;
  final VoidCallback onBackUpNow;
  final VoidCallback onChooseAgain;
  final VoidCallback onChangeWallets;
  final VoidCallback onChangeLocation;
  final VoidCallback onRestore;
  final VoidCallback onTurnOff;

  Widget _sharedKeyHelp(BackupMetadataLocalizations copy) => BullDisclosureLink(
    label: copy.learnMore,
    semanticLabel: copy.learnMore,
    title: copy.sharedKeyTitle,
    body: copy.sharedKeyBody,
    closeLabel: copy.close,
  );

  @override
  Widget build(BuildContext context) {
    final state = data.state;
    final copy = BackupMetadataLocalizations.of(context);
    final when = data.lastVerified ?? copy.factNone;
    final account = data.accountName?.trim();
    final headline = switch (state) {
      .upToDate => copy.statusUpToDate,
      .waiting => copy.statusWaiting(data.walletsWaiting),
      .backingUp => copy.statusBackingUp,
      .unavailable => copy.statusUnavailable,
      .accessRemoved || .sharedKey => copy.actionNeeded,
    };
    final notice = switch (state) {
      .upToDate => null,
      .waiting => copy.barWaiting(data.walletsWaiting, when),
      .backingUp => copy.barBackingUp,
      .unavailable => copy.barUnavailable(data.place, when),
      .accessRemoved => copy.barAccessRemoved(data.place),
      .sharedKey => copy.barSharedKey(data.sharedKeyWallet ?? ''),
    };
    final facts = [
      (label: copy.factLocation, value: data.place),
      if (!data.folder && account != null && account.isNotEmpty)
        (label: copy.factAccount, value: account),
      (label: copy.factLastVerified, value: when),
      (label: copy.factWallets, value: data.wallets.join(', ')),
    ];
    final colors = context.bull;
    final headlineColor = switch (state) {
      .upToDate => colors.success,
      .unavailable || .accessRemoved || .sharedKey => colors.warning,
      .waiting || .backingUp => colors.text,
    };
    final errorState = switch (state) {
      .unavailable || .accessRemoved || .sharedKey => true,
      _ => false,
    };
    final footer = switch (state) {
      .backingUp => null,
      .accessRemoved => BullButton.primary(
        label: data.folder
            ? copy.chooseFolderAgain
            : copy.reconnect(data.place),
        uppercase: true,
        onPressed: onChooseAgain,
      ),
      .sharedKey => BullButton.primary(
        label: copy.changeWallets,
        uppercase: true,
        onPressed: onChangeWallets,
      ),
      _ => BullButton.primary(
        label: state == .upToDate ? copy.backUpNow : copy.retry,
        uppercase: true,
        onPressed: onBackUpNow,
      ),
    };
    return BullPageShell(
      title: copy.metadataBackupBar,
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
          if (data.excluded > 0) ...[
            const Gap(BullSpacing.md),
            BullNotice(
              tone: BullNoticeTone.warning,
              body: copy.excludedRecords(data.excluded),
            ),
          ],
          if (state != .backingUp) ...[
            const Gap(BullSpacing.md),
            if (!errorState) ...[
              BullListGroup(
                children: [
                  BullListRow(
                    icon: BullIcons.accountBalanceWallet,
                    title: copy.changeWallets,
                    onTap: onChangeWallets,
                  ),
                  BullListRow(
                    icon: BullIcons.accountTree,
                    title: copy.changeLocation,
                    onTap: onChangeLocation,
                  ),
                  BullListRow(
                    icon: BullIcons.history,
                    title: copy.restore,
                    onTap: onRestore,
                  ),
                ],
              ),
              const Gap(BullSpacing.sm),
            ],
            if (state == .sharedKey) ...[
              _sharedKeyHelp(copy),
              const Gap(BullSpacing.sm),
            ],
            BullTextLink(text: copy.turnOff, onTap: onTurnOff),
          ],
        ],
      ),
    );
  }
}
