import 'package:backup_storage/backup_storage.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show
        BackupActions,
        BackupOutcome,
        BackupPage,
        BackupPickerRow,
        BackupSectionTitle;
import 'package:labels/backup.dart';

import '../../generated/l10n/backup_metadata_localizations.dart';
import '../backup_metadata_format.dart';

/// Looking in the chosen location. Reading only: nothing is configured.
class BackupMetadataRestoreRunningView extends StatelessWidget {
  const BackupMetadataRestoreRunningView({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    return BackupPage(
      title: l10n.restoreFromTitle,
      onBack: null,
      loading: true,
      children: [
        BackupOutcome(
          icon: BullIcons.history,
          tint: context.bull.text,
          title: l10n.restoreChecking,
        ),
      ],
    );
  }
}

class BackupMetadataRestoreChoice {
  final String wallet;

  /// When the copy was stored, as the reader's locale writes it.
  final String stored;
  final bool selected;
  final VoidCallback onSelect;

  const BackupMetadataRestoreChoice({
    required this.wallet,
    required this.stored,
    required this.selected,
    required this.onSelect,
  });
}

/// The backups discovery could open with a wallet of this phone.
class BackupMetadataRestoreListView extends StatelessWidget {
  final BackupDestination destination;

  /// The name of the folder the backups were found in, when it has one.
  final String? locationName;
  final List<BackupMetadataRestoreChoice> choices;
  final bool incomplete;
  final VoidCallback onBack;
  final VoidCallback? onContinue;

  const BackupMetadataRestoreListView({
    super.key,
    required this.destination,
    this.locationName,
    required this.choices,
    this.incomplete = false,
    required this.onBack,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    return BackupPage(
      title: l10n.backupsFound,
      onBack: onBack,
      children: [
        BackupSectionTitle(
          l10n.inPlace(backupPlaceLabel(l10n, destination, locationName)),
        ),
        if (incomplete)
          BullInfoBar(message: l10n.scanIncomplete, tone: BullInfoTone.warning),
        for (final choice in choices)
          BackupPickerRow(
            icon: BullIcons.history,
            title: choice.wallet,
            subtitle: choice.stored,
            selected: choice.selected,
            onTap: choice.onSelect,
          ),
      ],
      footer: BullButton.primary(
        label: l10n.continueAction,
        onPressed: onContinue,
      ),
    );
  }
}

enum BackupMetadataRestoreProblem {
  /// Discovery found nothing it can open with a wallet of this phone.
  none,

  /// Discovery failed.
  checkFailed,

  /// The backup belongs to a wallet that shares its key with another.
  cannotRestore,

  /// Something else failed; the message is the translated failure.
  other,
}

/// A restore that ends without a backup to apply.
class BackupMetadataRestoreProblemView extends StatelessWidget {
  final BackupMetadataRestoreProblem problem;
  final BackupDestination destination;

  /// The translated failure, for [BackupMetadataRestoreProblem.other].
  final String? message;
  final VoidCallback onChooseAnother;

  const BackupMetadataRestoreProblemView({
    super.key,
    required this.problem,
    required this.destination,
    required this.onChooseAnother,
    this.message,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    final place = backupDestinationLabel(l10n, destination);
    final (title, text) = switch (problem) {
      BackupMetadataRestoreProblem.none => (
        l10n.restoreNoneTitle,
        l10n.restoreNone(place),
      ),
      BackupMetadataRestoreProblem.checkFailed => (
        l10n.restoreCheckFailedTitle,
        l10n.restoreCheckFailed,
      ),
      BackupMetadataRestoreProblem.cannotRestore => (
        l10n.restoreCantTitle,
        l10n.restoreCant,
      ),
      BackupMetadataRestoreProblem.other => (
        l10n.restoreCheckFailedTitle,
        message ?? l10n.failureUnexpected,
      ),
    };
    return BackupPage(
      title: title,
      onBack: onChooseAnother,
      children: [
        BullInfoBar(
          message: text,
          tone: problem == BackupMetadataRestoreProblem.none
              ? BullInfoTone.info
              : BullInfoTone.warning,
          icon: problem == BackupMetadataRestoreProblem.none
              ? null
              : BullIcons.warningAmber,
        ),
      ],
      footer: BullButton.primary(
        label: l10n.chooseAnotherLocation,
        onPressed: onChooseAnother,
      ),
    );
  }
}

class BackupMetadataDifference {
  final String title;
  final String localLabel;
  final String backupLabel;
  final ConflictResolution choice;
  final ValueChanged<ConflictResolution> onChoose;

  const BackupMetadataDifference({
    required this.title,
    required this.localLabel,
    required this.backupLabel,
    required this.onChoose,
    this.choice = ConflictResolution.keepLocal,
  });
}

/// What restoring would change on this phone, with a choice per difference.
class BackupMetadataRestorePreviewView extends StatelessWidget {
  final String wallet;
  final String stored;
  final List<BackupMetadataDifference> differences;
  final int labelsToAdd;
  final int coinsToFreeze;
  final int alreadySame;
  final int filteredFields;
  final VoidCallback onBack;
  final VoidCallback onRestore;

  const BackupMetadataRestorePreviewView({
    super.key,
    required this.wallet,
    required this.stored,
    required this.differences,
    required this.labelsToAdd,
    required this.coinsToFreeze,
    required this.alreadySame,
    required this.onBack,
    required this.onRestore,
    this.filteredFields = 0,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    return BackupPage(
      title: l10n.restorePreviewTitle,
      onBack: onBack,
      children: [
        Text(
          '$wallet · $stored',
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
        const Gap(BullSpacing.md),
        BackupSectionTitle(l10n.changesSection),
        // A preview with no label to add, freeze or choose says so, instead of
        // an empty section. Restore stays available: it also brings back the
        // wallet names and derived accounts, which the preview does not count.
        if (labelsToAdd == 0 && coinsToFreeze == 0 && differences.isEmpty)
          BullInfoBar(
            message: alreadySame > 0
                ? l10n.restoreNothingToChange
                : l10n.restoreEmptyBackup,
          )
        else ...[
          if (labelsToAdd > 0)
            BackupPickerRow(
              icon: BullIcons.sell,
              title: l10n.labelsToAdd(labelsToAdd),
            ),
          if (coinsToFreeze > 0)
            BackupPickerRow(
              icon: BullIcons.acUnit,
              title: l10n.coinsToFreeze(coinsToFreeze),
            ),
          if (alreadySame > 0)
            BackupPickerRow(
              icon: BullIcons.checkCircle,
              title: l10n.alreadySame(alreadySame),
            ),
          if (differences.isNotEmpty)
            BackupPickerRow(
              icon: BullIcons.callMerge,
              title: l10n.differentCount(differences.length),
            ),
        ],
        if (filteredFields > 0) ...[
          const Gap(BullSpacing.md),
          BullInfoBar(
            message: l10n.restoreFilteredFields(filteredFields),
            tone: BullInfoTone.warning,
            icon: BullIcons.warningAmber,
          ),
        ],
        for (final difference in differences) ...[
          const Gap(BullSpacing.md),
          BackupSectionTitle(difference.title),
          BackupPickerRow(
            icon: BullIcons.lock,
            title: l10n.keepLocal(difference.localLabel),
            subtitle: l10n.keepLocalNote,
            selected: difference.choice == ConflictResolution.keepLocal,
            onTap: () => difference.onChoose(ConflictResolution.keepLocal),
          ),
          BackupPickerRow(
            icon: BullIcons.history,
            title: l10n.useBackup(difference.backupLabel),
            subtitle: l10n.useBackupNote,
            selected: difference.choice == ConflictResolution.useBackup,
            onTap: () => difference.onChoose(ConflictResolution.useBackup),
          ),
        ],
        const Gap(BullSpacing.md),
        Text(
          l10n.nothingDeleted,
          style: context.bullType.label.copyWith(color: context.bull.textMuted),
        ),
      ],
      footer: BullButton.primary(label: l10n.restore, onPressed: onRestore),
    );
  }
}

/// The outcome of a restore, with every owner's step told apart.
class BackupMetadataRestoreResultView extends StatelessWidget {
  final int labelsRestored;
  final int coinsFrozen;
  final int coinsPending;
  final int coinsFailed;
  final int labelsRejected;

  /// Differences resolved by keeping the label of this phone.
  final int labelsKept;

  /// Wallet details attached and BIP85 children added: what Secrets wrote.
  final int walletsRestored;
  final int registryAdded;

  /// The Labels step as a whole failed; its counters are then unknown.
  final bool labelsStepFailed;

  /// The Secrets step as a whole failed.
  final bool secretsFailed;

  /// The BIP85 list conflicted with this phone's and was not restored.
  final bool registryRefused;

  /// Fields of the file ignored because they looked like secrets.
  final int excluded;

  /// Accounts of the archive that match no wallet on this phone.
  final int unmatchedAccounts;
  final VoidCallback onDone;

  /// Runs the restore again, writing only what is still missing.
  final VoidCallback? onRetry;

  const BackupMetadataRestoreResultView({
    super.key,
    required this.labelsRestored,
    required this.coinsFrozen,
    required this.onDone,
    this.coinsPending = 0,
    this.coinsFailed = 0,
    this.labelsRejected = 0,
    this.labelsKept = 0,
    this.walletsRestored = 0,
    this.registryAdded = 0,
    this.labelsStepFailed = false,
    this.secretsFailed = false,
    this.registryRefused = false,
    this.excluded = 0,
    this.unmatchedAccounts = 0,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    final stepFailed = labelsStepFailed || secretsFailed || registryRefused;
    final freezesOpen = coinsPending > 0 || coinsFailed > 0;
    final incomplete =
        labelsRejected > 0 ||
        freezesOpen ||
        stepFailed ||
        excluded > 0 ||
        unmatchedAccounts > 0;
    return BackupPage(
      title: '',
      onBack: null,
      children: [
        BackupOutcome(
          icon: incomplete ? BullIcons.warningAmber : BullIcons.checkCircle,
          tint: incomplete ? context.bull.warning : null,
          title: incomplete ? l10n.restoredPartialTitle : l10n.restoredTitle,
          text: coinsPending > 0 && coinsFrozen == 0
              ? l10n.pendingAmounts(labelsRestored, coinsPending)
              : l10n.restoredAmounts(labelsRestored, coinsFrozen),
          details: [
            if (labelsKept > 0) Text(l10n.differencesKept(labelsKept)),
            if (walletsRestored > 0)
              Text(l10n.walletsRestored(walletsRestored)),
            if (registryAdded > 0) Text(l10n.registryRestored(registryAdded)),
            if (secretsFailed) _warning(l10n.restoreSecretsFailed),
            if (registryRefused) _warning(l10n.restoreRegistryRefused),
            if (labelsStepFailed) _warning(l10n.restoreLabelsFailed),
            if (excluded > 0) _warning(l10n.restoreFilteredFields(excluded)),
            if (unmatchedAccounts > 0)
              _warning(l10n.restoreUnmatchedAccounts(unmatchedAccounts)),
            if (labelsRejected > 0)
              _warning(l10n.labelsRejected(labelsRejected)),
            if (coinsPending > 0) _warning(l10n.freezePending(coinsPending)),
            if (coinsFailed > 0) _warning(l10n.freezeFailed(coinsFailed)),
          ],
        ),
      ],
      footer: BackupActions([
        BullButton.primary(label: l10n.done, onPressed: onDone),
        // A generic label whenever a step other than the freezes is open: the
        // retry then reruns the whole restore, not only the freezes.
        if (onRetry case final retry? when stepFailed || freezesOpen)
          BullButton.secondary(
            label: stepFailed ? l10n.retryRestore : l10n.retryFreezes,
            onPressed: retry,
          ),
      ]),
    );
  }

  static Widget _warning(String message) => BullInfoBar(
    message: message,
    tone: BullInfoTone.warning,
    icon: BullIcons.warningAmber,
  );
}
