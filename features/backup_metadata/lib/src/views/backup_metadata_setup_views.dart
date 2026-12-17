import 'package:backup_storage/backup_storage.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';

import '../../generated/l10n/backup_metadata_localizations.dart';
import '../backup_metadata_format.dart';

IconData _destinationIcon(BackupDestination destination) =>
    destination == BackupDestination.folder
    ? BullIcons.accountTree
    : BullIcons.language;

String _destinationDescription(
  BackupMetadataLocalizations l10n,
  BackupDestination destination,
) => switch (destination) {
  BackupDestination.googleDrive => l10n.driveDescription,
  BackupDestination.iCloud => l10n.iCloudDescription,
  BackupDestination.folder => l10n.folderDescription,
};

/// What the backup is, with the two ways in: create one or restore one.
class BackupMetadataIntroView extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onCreate;
  final VoidCallback onRestore;

  const BackupMetadataIntroView({
    super.key,
    required this.onBack,
    required this.onCreate,
    required this.onRestore,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    final colors = context.bull;
    return BullPageShell(
      title: l10n.metadataBackupBar,
      onBack: onBack,
      footerActions: [
        BullButton.primary(
          label: l10n.createBackup,
          uppercase: true,
          onPressed: onCreate,
        ),
        BullButton.secondary(
          label: l10n.restoreBackup,
          uppercase: true,
          onPressed: onRestore,
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.sm),
          Semantics(
            header: true,
            label: l10n.statusOff,
            excludeSemantics: true,
            child: Text(
              l10n.statusOff.toUpperCase(),
              style: context.bullType.pageTitle.copyWith(color: colors.text),
            ),
          ),
          BullSectionHeader(title: l10n.whatIsSaved),
          BullListGroup(
            children: [
              BullListRow(
                icon: BullIcons.sell,
                title: l10n.labels,
                subtitle: l10n.labelsDescription,
              ),
              BullListRow(
                icon: BullIcons.accountBalanceWallet,
                title: l10n.walletNames,
              ),
              BullListRow(
                icon: BullIcons.accountTree,
                title: l10n.derivedAccounts,
              ),
            ],
          ),
          BullSectionHeader(title: l10n.neverSaved),
          BullListRow(
            icon: BullIcons.lockOpen,
            title: l10n.recoveryPhrase,
            subtitle: l10n.keepPhysicalBackup,
          ),
          BullSectionHeader(title: l10n.whoCanRead),
          Text(l10n.privacy, style: context.bullType.body),
        ],
      ),
    );
  }
}

/// Where to save, or where to restore from. Nothing is preselected.
class BackupMetadataLocationView extends StatelessWidget {
  final bool restore;
  final List<BackupDestination> destinations;
  final BackupDestination? selected;
  final ValueChanged<BackupDestination> onSelect;
  final VoidCallback onBack;
  final VoidCallback? onContinue;

  const BackupMetadataLocationView({
    super.key,
    required this.restore,
    required this.destinations,
    required this.selected,
    required this.onSelect,
    required this.onBack,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    return BackupPage(
      title: restore ? l10n.restoreFromTitle : l10n.whereToSave,
      onBack: onBack,
      children: [
        for (final destination in destinations) ...[
          BullBackupOptionCard(
            icon: BullIcon(
              _destinationIcon(destination),
              color: context.bull.text,
            ),
            title: backupDestinationLabel(l10n, destination),
            description: _destinationDescription(l10n, destination),
            selected: selected == destination,
            onTap: () => onSelect(destination),
          ),
          const Gap(BullSpacing.sm),
        ],
        if (selected == BackupDestination.folder) ...[
          BullInfoBar(message: l10n.folderExplorerNow),
          const Gap(BullSpacing.sm),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: BullDisclosureLink(
            label: l10n.howToDecide,
            semanticLabel: l10n.howToDecide,
            title: l10n.howToDecide,
            body: l10n.howToDecideBody,
            closeLabel: l10n.close,
          ),
        ),
      ],
      footer: BullButton.primary(
        label: l10n.continueAction,
        onPressed: onContinue,
      ),
    );
  }
}

/// Waiting for the system file explorer or the Google window. Nothing here
/// can be cancelled from the app: the user cancels in the system screen.
class BackupMetadataAuthorizingView extends StatelessWidget {
  final BackupDestination destination;

  /// False when the granted location is reused and nothing opens.
  final bool choosing;

  const BackupMetadataAuthorizingView({
    super.key,
    required this.destination,
    required this.choosing,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    final folder = destination == BackupDestination.folder;
    return BackupPage(
      title: choosing && folder
          ? l10n.chooseFolderTitle
          : backupDestinationLabel(l10n, destination),
      onBack: null,
      loading: true,
      children: [
        BackupOutcome(
          icon: choosing ? _destinationIcon(destination) : BullIcons.sync,
          tint: context.bull.text,
          title: !choosing
              ? l10n.checkingAccessHeading
              : folder
              ? l10n.explorerOpenHeading
              : l10n.driveSigningHeading,
          text: !choosing
              ? l10n.checkingAccessText
              : folder
              ? l10n.explorerOpenText
              : l10n.driveSigningText,
        ),
      ],
    );
  }
}

/// The choice of a location did not complete, and nothing changed: the user
/// cancelled, or the authorization failed.
class BackupMetadataNotChangedView extends StatelessWidget {
  final bool cancelled;

  /// The location in use can no longer be reached: the user chooses it again.
  final bool accessLost;

  /// The destination that was being authorized.
  final BackupDestination attempted;

  /// The location backups still go to, when one is already in use.
  final BackupDestination? kept;
  final String? keptName;
  final VoidCallback onTryAgain;
  final VoidCallback onBack;

  const BackupMetadataNotChangedView({
    super.key,
    required this.cancelled,
    this.accessLost = false,
    required this.attempted,
    required this.kept,
    this.keptName,
    required this.onTryAgain,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    final location = kept;
    final still = location == null
        ? l10n.noLocationYet
        : l10n.backupsStillGoTo(backupPlaceLabel(l10n, location, keptName));
    final head = accessLost
        ? l10n.barAccessRemoved(
            backupPlaceLabel(l10n, location ?? attempted, keptName),
          )
        : cancelled
        ? l10n.cancelledNothing
        : l10n.authFailed(backupDestinationLabel(l10n, attempted));
    return BackupPage(
      title: l10n.whereToSave,
      onBack: onBack,
      children: [
        BullInfoBar(
          tone: cancelled ? BullInfoTone.info : BullInfoTone.warning,
          icon: cancelled ? null : BullIcons.warningAmber,
          message: accessLost ? head : '$head $still',
        ),
      ],
      footer: BackupActions([
        BullButton.primary(
          label: accessLost ? l10n.chooseLocationAgain : l10n.tryAgain,
          onPressed: onTryAgain,
        ),
        BullButton.secondary(
          label: cancelled || accessLost
              ? l10n.back
              : l10n.chooseAnotherLocation,
          onPressed: onBack,
        ),
      ]),
    );
  }
}

/// After a Google sign-in and before any wallet is chosen: the account the
/// backups would be saved in, for the user to accept or replace.
class BackupMetadataAccountView extends StatelessWidget {
  final BackupDestination destination;

  /// The account as the storage names it.
  final String account;
  final VoidCallback onBack;
  final VoidCallback onUse;
  final VoidCallback onUseAnother;

  const BackupMetadataAccountView({
    super.key,
    required this.destination,
    required this.account,
    required this.onBack,
    required this.onUse,
    required this.onUseAnother,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    return BackupPage(
      title: backupDestinationLabel(l10n, destination),
      onBack: onBack,
      children: [
        Semantics(
          header: true,
          child: Text(l10n.accountTitle, style: context.bullType.title),
        ),
        const Gap(BullSpacing.md),
        BackupFactsCard(facts: [BackupFact(l10n.factAccount, account)]),
        const Gap(BullSpacing.md),
        Text(
          l10n.accountSavedHere,
          style: context.bullType.body.copyWith(color: context.bull.textMuted),
        ),
      ],
      footer: BackupActions([
        BullButton.primary(label: l10n.accountUse, onPressed: onUse),
        BullButton.secondary(
          label: l10n.accountUseAnother,
          onPressed: onUseAnother,
        ),
      ]),
    );
  }
}

class BackupMetadataWalletRow {
  final String name;

  /// What the wallet is, under its name; null when the reason says it all.
  final String? kind;
  final bool selected;

  /// Why the wallet cannot be backed up; null when it can.
  final String? unavailableReason;
  final ValueChanged<bool>? onChanged;

  const BackupMetadataWalletRow({
    required this.name,
    this.kind,
    required this.selected,
    this.unavailableReason,
    this.onChanged,
  });
}

/// The wallets draft. Its switches edit a copy: only the confirmation saves
/// them, and Back leaves them behind.
class BackupMetadataWalletsView extends StatelessWidget {
  final List<BackupMetadataWalletRow> rows;

  /// Wallets whose physical backup has not been tested.
  final List<String> unverified;
  final int unattributedLabelCount;

  /// The location kept while the wallets change: no file explorer opens.
  final BackupDestination? keptLocation;
  final String? keptLocationName;
  final VoidCallback onBack;
  final VoidCallback? onContinue;

  const BackupMetadataWalletsView({
    super.key,
    required this.rows,
    required this.onBack,
    required this.onContinue,
    this.unverified = const [],
    this.unattributedLabelCount = 0,
    this.keptLocation,
    this.keptLocationName,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    return BackupPage(
      title: l10n.walletsTitle,
      onBack: onBack,
      children: [
        if (keptLocation case final location?) ...[
          BullInfoBar(
            message: l10n.locationKept(
              backupPlaceLabel(l10n, location, keptLocationName),
            ),
          ),
          const Gap(BullSpacing.md),
        ],
        BackupSectionTitle(l10n.chooseWhatToBackUp),
        for (final row in rows)
          BackupSwitchRow(
            title: row.name,
            subtitle: row.kind,
            note: row.unavailableReason,
            value: row.selected,
            onChanged: row.unavailableReason == null ? row.onChanged : null,
            semanticLabel: l10n.backUpWallet(row.name),
          ),
        for (final name in unverified) ...[
          const Gap(BullSpacing.md),
          BullInfoBar(
            message: l10n.unverifiedWallet(name),
            icon: BullIcons.warningAmber,
            tone: BullInfoTone.warning,
          ),
        ],
        if (unattributedLabelCount > 0) ...[
          const Gap(BullSpacing.md),
          BullInfoBar(
            message: l10n.unattributedLabels(unattributedLabelCount),
            tone: BullInfoTone.warning,
            icon: BullIcons.warningAmber,
          ),
        ],
      ],
      footer: BullButton.primary(
        label: l10n.continueAction,
        onPressed: onContinue,
      ),
    );
  }
}

/// What the user confirms before anything is sent: the location, the account
/// and the wallets.
class BackupMetadataConfirmView extends StatelessWidget {
  final BackupDestination destination;

  /// The folder's or account's name as the storage gave it, when it has one.
  final String? accountName;

  /// The account as the storage identifies it: a Google account is its email.
  final String account;
  final List<String> wallets;

  /// A backup is already on: the button saves changes instead of turning on.
  final bool editing;
  final VoidCallback onBack;
  final VoidCallback onConfirm;

  const BackupMetadataConfirmView({
    super.key,
    required this.destination,
    required this.accountName,
    required this.account,
    required this.wallets,
    required this.editing,
    required this.onBack,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    // A folder is told by its name; a provider by its label and its account.
    final place = backupPlaceLabel(l10n, destination, accountName);
    final names = wallets.join(', ');
    return BackupPage(
      title: l10n.confirmTitle,
      onBack: onBack,
      children: [
        Semantics(
          header: true,
          child: Text(
            l10n.confirmHeadline(names, place),
            style: context.bullType.title,
          ),
        ),
        const Gap(BullSpacing.md),
        BackupFactsCard(
          facts: [
            BackupFact(l10n.factLocation, place),
            if (destination != BackupDestination.folder)
              BackupFact(l10n.factAccount, accountName ?? account),
            BackupFact(l10n.factWallets, names),
          ],
        ),
        const Gap(BullSpacing.md),
        Text(
          l10n.confirmRemember,
          style: context.bullType.body.copyWith(color: context.bull.textMuted),
        ),
        const Gap(BullSpacing.sm),
        Text(
          l10n.savesWhileOpen,
          style: context.bullType.body.copyWith(color: context.bull.textMuted),
        ),
      ],
      footer: BullButton.primary(
        label: editing ? l10n.saveChanges : l10n.turnOn,
        onPressed: onConfirm,
      ),
    );
  }
}

enum BackupMetadataFirstBackupState { running, verified, failed }

/// The first backup: success appears only once a copy was written and read
/// back; a failure offers to retry or to choose another location.
class BackupMetadataFirstBackupView extends StatelessWidget {
  final BackupMetadataFirstBackupState state;
  final BackupDestination destination;
  final String? accountName;

  /// When the verified copy was made; shown on success.
  final String? verifiedAt;
  final VoidCallback onDone;
  final VoidCallback onRetry;
  final VoidCallback onChangeLocation;

  const BackupMetadataFirstBackupView({
    super.key,
    required this.state,
    required this.destination,
    this.accountName,
    required this.verifiedAt,
    required this.onDone,
    required this.onRetry,
    required this.onChangeLocation,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    final place = backupPlaceLabel(l10n, destination, accountName);
    return switch (state) {
      BackupMetadataFirstBackupState.running => BackupPage(
        title: '',
        onBack: null,
        loading: true,
        children: [
          BackupOutcome(
            icon: BullIcons.sync,
            tint: context.bull.textMuted,
            title: l10n.firstBackupProgressTitle,
            text: l10n.firstBackupProgressText(place),
          ),
        ],
      ),
      BackupMetadataFirstBackupState.verified => BackupPage(
        title: '',
        onBack: null,
        children: [
          BackupOutcome(
            icon: BullIcons.checkCircle,
            title: l10n.successTitle,
            text: l10n.successText(place, verifiedAt ?? ''),
          ),
        ],
        footer: BullButton.primary(label: l10n.done, onPressed: onDone),
      ),
      BackupMetadataFirstBackupState.failed => BackupPage(
        title: l10n.metadataBackupBar,
        onBack: onChangeLocation,
        children: [
          BullInfoBar(
            tone: BullInfoTone.warning,
            icon: BullIcons.warningAmber,
            message: l10n.firstBackupFailed(place),
          ),
        ],
        footer: BackupActions([
          BullButton.primary(label: l10n.retry, onPressed: onRetry),
          BullButton.secondary(
            label: l10n.changeLocation,
            onPressed: onChangeLocation,
          ),
        ]),
      ),
    };
  }
}
