import 'package:backup_storage/backup_storage.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:labels/backup.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder, showDialog;

import '../../generated/l10n/backup_metadata_localizations.dart';
import '../domain/backup_metadata_failure.dart';
import '../domain/entities/backup_status.dart';
import '../domain/entities/discovered_backup.dart';
import '../presentation/backup_metadata_failure_l10n.dart';
import '../presentation/backup_metadata_restore_cubit.dart';
import '../presentation/backup_metadata_settings_cubit.dart';
import '../domain/entities/restore_report.dart';
import 'backup_metadata_restore_views.dart';
import 'backup_metadata_views.dart';
import 'widgets/backup_metadata_widgets.dart';

enum _Step { intro, wallets, status, restore }

/// The whole data backup journey: turn on, status, restore, turn off.
///
/// It talks only to the two cubits of the member and renders the member's
/// own views, so every control is named, localized and reachable through the
/// semantics tree.
class BackupMetadataFlow extends StatefulWidget {
  final BackupMetadataSettingsCubit settings;
  final BackupMetadataRestoreCubit restore;
  final List<BackupDestination> destinations;
  final VoidCallback onClose;

  const BackupMetadataFlow({
    super.key,
    required this.settings,
    required this.restore,
    required this.destinations,
    required this.onClose,
  });

  @override
  State<BackupMetadataFlow> createState() => _BackupMetadataFlowState();
}

class _BackupMetadataFlowState extends State<BackupMetadataFlow> {
  _Step? _step;

  /// Nothing is preselected: the user picks the provider.
  BackupDestination? _selected;
  Set<String> _chosen = {};

  /// The user asked to change the destination: the next turn on asks them to
  /// choose again, even for the destination already in use.
  bool _changeDestination = false;

  @override
  void initState() {
    super.initState();
    widget.settings.refresh();
  }

  BackupRunStatus? _statusOf(BackupMetadataSettingsState state) =>
      switch (state) {
        BackupMetadataSettingsReady(:final status) => status,
        BackupMetadataSettingsLoading(:final previous) => previous,
        BackupMetadataSettingsFailed(:final previous) => previous,
        BackupMetadataSettingsConfirming(:final status) => status,
        BackupMetadataSettingsInitial() => null,
      };

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<
      BackupMetadataSettingsCubit,
      BackupMetadataSettingsState
    >(
      bloc: widget.settings,
      listenWhen: (_, current) =>
          current is BackupMetadataSettingsReady ||
          current is BackupMetadataSettingsConfirming ||
          current is BackupMetadataSettingsFailed,
      listener: (context, state) {
        if (state is BackupMetadataSettingsFailed && _step != null) {
          BullSnackBar.show(
            context,
            message: state.failure.toTranslated(context),
          );
        }
        if (state is BackupMetadataSettingsConfirming) {
          _confirm(context, state);
          return;
        }
        if (state is BackupMetadataSettingsReady && _step == null) {
          final destination = state.status.destination;
          setState(() {
            _step = destination == null ? _Step.intro : _Step.status;
            _selected = destination;
          });
        }
      },
      builder: (context, state) {
        final status = _statusOf(state);
        final step = _step;
        if (status == null || step == null) {
          return _Waiting(
            failure: state is BackupMetadataSettingsFailed
                ? state.failure
                : null,
            onBack: widget.onClose,
          );
        }
        return switch (step) {
          _Step.intro => BackupMetadataIntroView(
            destinations: widget.destinations,
            selected: _selected,
            onSelect: (destination) => setState(() => _selected = destination),
            onBack: status.destination == null
                ? widget.onClose
                : () => setState(() => _step = _Step.status),
            onContinue: _selected == null
                ? null
                : () => setState(() => _step = _Step.wallets),
            // Restoring needs no activation and sends nothing: the discovery
            // only reads.
            onRestore: status.destination != null || _restoreSource == null
                ? null
                : _startRestore,
          ),
          _Step.wallets => _wallets(context, status),
          _Step.status => _statusView(context, status),
          _Step.restore => _restore(context, status),
        };
      },
    );
  }

  // ---------------------------------------------------------------- wallets

  BackupDestination? get _restoreSource =>
      _selected ??
      (widget.destinations.length == 1 ? widget.destinations.first : null);

  void _startRestore() {
    final source = _restoreSource;
    if (source == null) return;
    widget.restore.discover(source);
    setState(() => _step = _Step.restore);
  }

  Future<void> _confirm(
    BuildContext context,
    BackupMetadataSettingsConfirming state,
  ) async {
    final names = [
      for (final entry in state.status.groups)
        if (state.groups.contains(entry.group.id)) entry.group.displayName,
    ];
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => BackupMetadataConfirmDialog(
        destination: state.destination,
        account: state.confirmation.accountName ?? state.confirmation.account,
        wallets: names,
        onCancel: () => Navigator.of(dialog).pop(false),
        onConfirm: () => Navigator.of(dialog).pop(true),
      ),
    );
    if (!mounted) return;
    if (confirmed == true) {
      await widget.settings.confirm();
      if (mounted) setState(() => _step = _Step.status);
    } else {
      await widget.settings.decline();
      if (mounted) setState(() => _step = _Step.intro);
    }
  }

  Widget _wallets(BuildContext context, BackupRunStatus status) {
    final l10n = BackupMetadataLocalizations.of(context);
    final destination = _selected ?? status.destination;
    final included = {
      for (final group in status.groups)
        if (group.included) group.group.id,
    };
    final chosen = _chosen.isEmpty && included.isNotEmpty ? included : _chosen;
    return BackupMetadataWalletsView(
      rows: [
        for (final entry in status.groups)
          BackupMetadataWalletRow(
            name: entry.group.displayName,
            subtitle: l10n.labelCount(entry.group.bitcoinWalletIds.length),
            color: chosen.contains(entry.group.id)
                ? context.bull.primary
                : context.bull.textMuted,
            included: chosen.contains(entry.group.id),
            seedBackupVerified: entry.group.seedBackupVerified,
            watchOnly: entry.group.isWatchOnly,
            onChanged: (value) => setState(() {
              _chosen = {...chosen};
              value
                  ? _chosen.add(entry.group.id)
                  : _chosen.remove(entry.group.id);
            }),
          ),
        for (final wallet in status.unsupported)
          BackupMetadataWalletRow(
            name: wallet.walletId,
            subtitle: l10n.unsupported,
            color: context.bull.textMuted,
            included: false,
            supported: false,
          ),
      ],
      unattributedLabelCount: status.unattributedCount,
      onBack: () => setState(
        () => _step = status.destination == null ? _Step.intro : _Step.status,
      ),
      onTurnOn: chosen.isEmpty || destination == null
          ? null
          : () async {
              final reselect =
                  _changeDestination || destination != status.destination;
              await widget.settings.turnOn(
                destination: destination,
                groups: chosen,
                reselect: reselect,
              );
              // The intent to choose again is spent only once a choice was
              // made: after a cancelled or failed picker the next try asks
              // again instead of silently reusing the old destination.
              if (widget.settings.state is BackupMetadataSettingsConfirming) {
                _changeDestination = false;
              }
            },
    );
  }

  // ----------------------------------------------------------------- status

  Widget _statusView(BuildContext context, BackupRunStatus status) {
    final l10n = BackupMetadataLocalizations.of(context);
    final destination =
        status.destination ?? _selected ?? widget.destinations.first;
    final provider = backupDestinationLabel(l10n, destination);
    final groups = [
      for (final group in status.groups)
        if (group.included) group,
    ];
    final needsAction = groups.any(
      (group) => group.failure != null || group.actionNeeded != null,
    );
    // Only what choosing the destination again fixes: an ambiguous or
    // incompatible wallet, a full quota or a network error stay as they are.
    final reconnectable = groups.any(
      (group) => switch (group.actionNeeded) {
        BackupActionReason.accountChanged ||
        BackupActionReason.authorizationRequired ||
        BackupActionReason.permissionRevoked => true,
        _ => false,
      },
    );
    final waiting = groups.where((group) => group.pendingChanges).length;
    final latest = groups
        .map((group) => group.lastDurableBackup)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    final date = latest == null
        ? ''
        : DateFormat.yMMMd(Localizations.localeOf(context).toString())
              .add_jm()
              .format(latest.toLocal());
    final failure = groups
        .map((group) => group.failure)
        .whereType<BackupMetadataFailure>()
        .firstOrNull;
    final detail = needsAction
        ? (failure?.toTranslated(context) ??
              l10n.reconnectStatus(provider, waiting))
        : waiting > 0
        ? l10n.pendingStatus(date)
        : l10n.recentStatus(date);
    return BackupMetadataStatusView(
      status: needsAction
          ? BackupMetadataStatus.actionNeeded
          : waiting > 0
          ? BackupMetadataStatus.changesWaiting
          : BackupMetadataStatus.upToDate,
      detail: detail,
      changesWaiting: waiting,
      excluded: status.excluded,
      groups: [
        for (final group in groups)
          BackupMetadataGroupStatus(
            color: group.failure == null
                ? context.bull.success
                : context.bull.warning,
            name: group.group.displayName,
            detail: group.lastDurableBackup == null
                ? l10n.off
                : group.previousVersionKept
                ? l10n.previousVersionKept(l10n.latestVersion(date))
                : l10n.latestVersion(date),
          ),
      ],
      walletTotal: status.groups.length,
      destination: destination,
      onBack: widget.onClose,
      // Reconnecting is a new choice: the provider, the account and the wallets
      // are confirmed again before anything is sent.
      onReconnect: reconnectable
          ? () => widget.settings.turnOn(
              destination: destination,
              groups: {for (final group in groups) group.group.id},
              reselect: true,
            )
          : null,
      onBackUpNow: widget.settings.backupNow,
      onWallets: () => setState(() {
        _chosen = {for (final group in groups) group.group.id};
        _step = _Step.wallets;
      }),
      onDestination: () => setState(() {
        _changeDestination = true;
        _step = _Step.intro;
      }),
      onRestore: () {
        widget.restore.discover(destination);
        setState(() => _step = _Step.restore);
      },
      onTurnOff: () => _turnOff(context),
    );
  }

  Future<void> _turnOff(BuildContext context) async {
    var deleteBackups = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialog) => BackupMetadataTurnOffDialog(
          deleteBackups: deleteBackups,
          onDeleteBackupsChanged: (value) =>
              setDialog(() => deleteBackups = value),
          onCancel: () => Navigator.of(dialog).pop(false),
          onTurnOff: () => Navigator.of(dialog).pop(true),
        ),
      ),
    );
    if (confirmed != true) return;
    await widget.settings.configure(
      destination: null,
      groups: const {},
      deleteOwnedFiles: deleteBackups,
    );
    if (mounted) setState(() => _step = _Step.intro);
  }

  // ---------------------------------------------------------------- restore

  Widget _restore(BuildContext context, BackupRunStatus status) {
    final l10n = BackupMetadataLocalizations.of(context);
    return BlocBuilder<BackupMetadataRestoreCubit, BackupMetadataRestoreState>(
      bloc: widget.restore,
      builder: (context, state) {
        void back() => setState(
          () => _step = status.destination == null ? _Step.intro : _Step.status,
        );
        return switch (state) {
          BackupMetadataRestoreInitial() ||
          BackupMetadataRestoreLoading() => _Waiting(onBack: back),
          BackupMetadataRestoreFailed(:final failure) => _Waiting(
            failure: failure,
            onBack: back,
          ),
          BackupMetadataRestoreDiscovered(:final backups) =>
            backups.isEmpty
                ? _Waiting(message: l10n.nothingDeleted, onBack: back)
                : _Picker(
                    backups: backups,
                    onPick: widget.restore.preview,
                    onBack: back,
                  ),
          BackupMetadataRestorePreview(
            :final backup,
            :final plan,
            :final choices,
          ) =>
            BackupMetadataRestorePreviewView(
              groupName: backup.group.displayName,
              destination: backup.destination,
              versions: [
                BackupMetadataVersionRow(
                  title: l10n.latestVersion(_date(context, backup.storedAt)),
                  selected: true,
                  onSelect: () {},
                ),
              ],
              differences: [
                for (final conflict in plan.conflicts)
                  BackupMetadataDifference(
                    title: conflict.ref,
                    localLabel: conflict.localLabel,
                    backupLabel: conflict.incomingLabel,
                    choice:
                        choices.resolutions[conflict] ??
                        ConflictResolution.keepLocal,
                    onChoose: (resolution) =>
                        widget.restore.choose(conflict, resolution),
                  ),
              ],
              labelsToAdd: plan.additions.length,
              coinsToFreeze: plan.freezes.length,
              alreadySame: plan.unchanged,
              filteredFields: backup.content.excluded,
              onBack: back,
              onRestore: widget.restore.apply,
            ),
          BackupMetadataRestoreReported(:final report) => _result(
            context,
            report,
            back,
          ),
        };
      },
    );
  }

  Widget _result(
    BuildContext context,
    RestoreReport report,
    VoidCallback back,
  ) {
    final freezes = report.labels?.freezes.values ?? const <FreezeOutcome>[];
    int count(bool Function(FreezeOutcome) test) => freezes.where(test).length;
    final secrets = report.secrets;
    return BackupMetadataRestoreResultView(
      labelsRestored: report.labels?.labelsApplied ?? 0,
      coinsFrozen: count((outcome) => outcome == FreezeOutcome.applied),
      coinsPending: count(
        (outcome) => outcome == FreezeOutcome.pendingDiscovery,
      ),
      coinsFailed: count(
        (outcome) =>
            outcome == FreezeOutcome.failed ||
            outcome == FreezeOutcome.notOwned,
      ),
      labelsRejected:
          report.labels?.labelsRejected.values.fold<int>(0, (a, b) => a + b) ??
          0,
      walletsRestored:
          (secrets?.walletLabelsApplied ?? 0) +
          (secrets?.walletBirthdaysApplied ?? 0),
      registryAdded:
          (secrets?.derivationsAdded ?? 0) + (secrets?.derivationsUpdated ?? 0),
      // Each owner's state is its own: a failed Secrets step is never counted
      // as a failed freeze, and a refused registry is never a full success.
      secretsFailed: report.secretsFailure != null,
      registryRefused: secrets?.derivationsRefused ?? false,
      labelsStepFailed: report.labelsFailure != null,
      excluded: report.excluded,
      onDone: back,
      onRetry: report.isPartial || count((o) => o != FreezeOutcome.applied) > 0
          ? widget.restore.apply
          : null,
    );
  }

  String _date(BuildContext context, DateTime? value) => value == null
      ? ''
      : DateFormat.yMMMd(Localizations.localeOf(context).toString())
            .format(value.toLocal());
}

class _Waiting extends StatelessWidget {
  final BackupMetadataFailure? failure;
  final String? message;
  final VoidCallback onBack;

  const _Waiting({this.failure, this.message, required this.onBack});

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    final text = message ?? failure?.toTranslated(context);
    return BackupPage(
      title: l10n.dataBackup,
      onBack: onBack,
      loading: text == null,
      children: [if (text != null) Text(text, style: context.bullType.body)],
    );
  }
}

class _Picker extends StatelessWidget {
  final List<DiscoveredBackup> backups;
  final ValueChanged<DiscoveredBackup> onPick;
  final VoidCallback onBack;

  const _Picker({
    required this.backups,
    required this.onPick,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    return BackupPage(
      title: l10n.restoreFromBackup,
      onBack: onBack,
      children: [
        for (final backup in backups)
          BackupPickerRow(
            icon: BullIcons.history,
            title: backup.group.displayName,
            subtitle: l10n.foundIn(
              backupDestinationLabel(l10n, backup.destination),
            ),
            onTap: () => onPick(backup),
          ),
      ],
    );
  }
}
