import 'package:backup_storage/backup_storage.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show BackupMetadataManagementState, BackupPage;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:labels/backup.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

import '../generated/l10n/backup_metadata_localizations.dart';
import 'domain/backup_metadata_failure.dart';
import 'domain/entities/backup_status.dart';
import 'domain/entities/backup_inventory.dart';
import 'domain/entities/discovered_backup.dart';
import 'domain/entities/restore_report.dart';
import 'presentation/backup_metadata_failure_l10n.dart';
import 'presentation/backup_metadata_restore_cubit.dart';
import 'presentation/backup_metadata_settings_cubit.dart';
import 'presentation/backup_wallet_draft.dart';
import 'backup_metadata_format.dart';
import 'views/backup_metadata_management_view.dart';
import 'views/backup_metadata_restore_views.dart';
import 'views/backup_metadata_setup_views.dart';

enum _Step {
  intro,
  location,
  wallets,
  authorizing,
  account,
  notChanged,
  confirm,
  firstBackup,
  management,
  restoreLocation,
  restore,
}

enum _RestoreAction { discover, preview, apply }

/// The whole metadata backup journey as separate pages: turn on, manage,
/// restore, turn off.
///
/// It talks only to the two cubits of the member and renders the member's own
/// pages, so every control is named, localized and reachable through the
/// semantics tree. Back always leaves the page it is on: an unconfirmed
/// choice of wallets or location is dropped, and nothing is sent or changed
/// before the user confirms.
class BackupMetadataFlow extends StatefulWidget {
  final BackupMetadataSettingsCubit settings;
  final BackupMetadataRestoreCubit restore;
  final List<BackupDestination> destinations;
  final VoidCallback onClose;
  final bool startInRestore;
  final VoidCallback? onRestoreCompleted;
  final List<DiscoveredBackup>? folderCopies;
  final ValueChanged<bool>? onFolderRestoreCompleted;

  const BackupMetadataFlow({
    super.key,
    required this.settings,
    required this.restore,
    required this.destinations,
    required this.onClose,
    this.startInRestore = false,
    this.onRestoreCompleted,
    this.folderCopies,
    this.onFolderRestoreCompleted,
  });

  @override
  State<BackupMetadataFlow> createState() => _BackupMetadataFlowState();
}

class _BackupMetadataFlowState extends State<BackupMetadataFlow> {
  final List<_Step> _stack = [];

  /// The location being chosen for a backup, until the user confirms it.
  BackupDestination? _choice;

  /// The wallets being chosen; null outside the wallet pages.
  BackupWalletDraft? _draft;

  /// The next authorization asks the user to choose again, even for the
  /// location already in use.
  bool _reselect = false;

  /// The authorization in progress opens a picker or a sign-in.
  bool _choosing = true;
  BackupDestination? _authorizing;

  /// The location was authorized before the wallets were chosen: the wallets
  /// are bound to that authorization instead of asking again.
  bool _locationFirst = false;

  /// The location authorized before the wallets: shown for the account step.
  BackupMetadataSettingsAuthorized? _authorized;

  /// What the user is asked to confirm.
  BackupMetadataSettingsConfirming? _pending;

  /// Why the last authorization did not complete.
  BackupMetadataFailure? _authorizationFailure;

  /// The confirmed first backup is running.
  bool _running = false;

  BackupDestination? _restoreFrom;
  List<DiscoveredBackup> _found = const [];
  DiscoveredBackup? _picked;
  bool _previewOpen = false;
  _RestoreAction _restoreAction = _RestoreAction.discover;

  @override
  void initState() {
    super.initState();
    if (widget.folderCopies case final copies?) {
      _stack.add(_Step.restore);
      _restoreFrom = BackupDestination.folder;
      _found = copies;
      widget.restore.showFolderCopies(copies);
      return;
    }
    if (widget.startInRestore) _stack.add(_Step.restoreLocation);
    widget.settings.refresh();
  }

  BackupRunStatus? _statusOf(BackupMetadataSettingsState state) =>
      switch (state) {
        BackupMetadataSettingsReady(:final status) => status,
        BackupMetadataSettingsLoading(:final previous) => previous,
        BackupMetadataSettingsFailed(:final previous) => previous,
        BackupMetadataSettingsConfirming(:final status) => status,
        BackupMetadataSettingsAuthorized(:final status) => status,
        BackupMetadataSettingsInitial() => null,
      };

  // ------------------------------------------------------------- navigation

  _Step? get _top => _stack.lastOrNull;

  void _push(_Step step) => setState(() => _stack.add(step));

  void _replaceTop(_Step step) => setState(() {
    if (_stack.isNotEmpty) _stack.removeLast();
    _stack.add(step);
  });

  void _reset(_Step step) => setState(() {
    _stack
      ..clear()
      ..add(step);
  });

  void _pop() {
    if (_stack.length <= 1) {
      widget.onClose();
      return;
    }
    setState(() => _stack.removeLast());
  }

  /// Leaving or declining waits for the cubit: the page stays until the staged
  /// intent is dropped, and nothing else can start meanwhile.
  bool _leaving = false;

  /// Whether a step that changes what is staged may start now.
  bool get _canAct => !_leaving && !widget.settings.isBusy;

  Future<void> _discardStaged() async {
    setState(() => _leaving = true);
    try {
      await widget.settings.decline();
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  Future<void> _back() async {
    if (_leaving) return;
    switch (_top) {
      case null:
        widget.onClose();
      case _Step.authorizing:
        // Busy: the choice is made in the system screen.
        return;
      case _Step.firstBackup:
        if (!_running && !widget.settings.isBusy) _changeLocation();
      case _Step.account:
        if (widget.settings.isBusy) return;
        await _discardStaged();
        if (!mounted || widget.settings.hasStaged) return;
        setState(() => _locationFirst = false);
        _pop();
      case _Step.wallets:
        if (widget.settings.isBusy) return;
        // Leaving the wallets drops the unconfirmed edits, and the location
        // authorized for them.
        if (_locationFirst) await _discardStaged();
        // A discard that failed leaves the choice staged: the user stays here,
        // with the failure shown, and Back tries the discard again.
        if (!mounted || widget.settings.hasStaged) return;
        setState(() {
          _draft = null;
          _locationFirst = false;
        });
        _pop();
      case _Step.confirm:
        if (widget.settings.isBusy) return;
        // The authorization stays for the wallets page to bind again.
        if (!_locationFirst) {
          await _discardStaged();
          if (widget.settings.hasStaged) return;
        }
        if (!mounted) return;
        _pop();
      case _Step.restore:
        if (_previewOpen &&
            widget.restore.state is BackupMetadataRestorePreview) {
          setState(() => _previewOpen = false);
        } else {
          _pop();
        }
      case _Step.notChanged:
        if (widget.settings.isBusy) return;
        // A choice that was staged before the failure is dropped with it.
        if (widget.settings.hasStaged) await _discardStaged();
        if (!mounted || widget.settings.hasStaged) return;
        _pop();
      case _:
        if (widget.settings.isBusy &&
            (_top == _Step.notChanged || _top == _Step.location)) {
          return;
        }
        _pop();
    }
  }

  // --------------------------------------------------------------- building

  @override
  Widget build(BuildContext context) {
    if (widget.folderCopies != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          switch (widget.restore.state) {
            case BackupMetadataRestoreLoading():
              return;
            case BackupMetadataRestoreReported(:final report):
              _finishRestore(null, report);
            default:
              _back();
          }
        },
        child: _restorePage(context, null),
      );
    }
    return BlocConsumer<
      BackupMetadataSettingsCubit,
      BackupMetadataSettingsState
    >(
      bloc: widget.settings,
      listenWhen: (_, current) =>
          current is BackupMetadataSettingsReady ||
          current is BackupMetadataSettingsConfirming ||
          current is BackupMetadataSettingsAuthorized ||
          current is BackupMetadataSettingsFailed,
      listener: _onSettings,
      builder: (context, state) {
        final status = _statusOf(state);
        final step = _top;
        if (status == null || step == null) {
          return _Waiting(
            failure: state is BackupMetadataSettingsFailed
                ? state.failure
                : null,
            onBack: widget.onClose,
          );
        }
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: switch (step) {
            _Step.intro => BackupMetadataIntroView(
              onBack: widget.onClose,
              onCreate: () => _startCreate(status),
              onRestore: _startRestore,
            ),
            _Step.location => _location(restore: false),
            _Step.restoreLocation => _location(restore: true),
            _Step.wallets => _wallets(context, status),
            _Step.authorizing => _authorizingPage(),
            _Step.account => _accountPage(),
            _Step.notChanged => BackupMetadataNotChangedView(
              cancelled:
                  _authorizationFailure is BackupMetadataCancelledFailure,
              accessLost:
                  _authorizationFailure is BackupMetadataAccessLostFailure,
              attempted: _authorizing ?? _choice ?? widget.destinations.first,
              kept: status.destination,
              keptName: status.accountName,
              // A lost access is repaired by an explicit new choice of the
              // location, never by a picker the user did not ask for.
              onTryAgain: () =>
                  _authorizationFailure is BackupMetadataAccessLostFailure
                  ? _changeLocation()
                  : _locationFirst
                  ? _authorizeLocation()
                  : _authorize(status),
              onBack: _back,
            ),
            _Step.confirm => _confirm(context, status),
            _Step.firstBackup => _firstBackup(context, state),
            _Step.management => _management(context, status, state),
            _Step.restore => _restorePage(context, status),
          },
        );
      },
    );
  }

  void _onSettings(BuildContext context, BackupMetadataSettingsState state) {
    switch (state) {
      case BackupMetadataSettingsReady(:final status) when _stack.isEmpty:
        _reset(status.destination == null ? _Step.intro : _Step.management);
      case BackupMetadataSettingsAuthorized() when _top == _Step.authorizing:
        // The location is granted; a Google account is confirmed before the
        // wallets come next.
        _reselect = false;
        _authorized = state;
        _replaceTop(
          state.destination == BackupDestination.googleDrive
              ? _Step.account
              : _Step.wallets,
        );
      case BackupMetadataSettingsConfirming() when _top == _Step.authorizing:
        _reselect = false;
        _pending = state;
        _replaceTop(_Step.confirm);
      case BackupMetadataSettingsConfirming()
          when _top == _Step.wallets && _locationFirst:
        _pending = state;
        _push(_Step.confirm);
      case BackupMetadataSettingsFailed(:final failure)
          when _top == _Step.authorizing:
        _authorizationFailure = failure;
        _replaceTop(_Step.notChanged);
      case BackupMetadataSettingsFailed(:final failure)
          when _top != null && _top != _Step.firstBackup:
        BullSnackBar.show(context, message: failure.toTranslated(context));
      case _:
        return;
    }
  }

  // ----------------------------------------------------------------- set up

  void _startCreate(BackupRunStatus status) {
    setState(() {
      _choice = null;
      _locationFirst = false;
      _draft = BackupWalletDraft.from(status);
    });
    _push(_Step.location);
  }

  void _changeLocation() {
    final status = _statusOf(widget.settings.state);
    if (status == null) return;
    setState(() {
      _choice = null;
      _locationFirst = false;
      _reselect = true;
      _draft = BackupWalletDraft.from(status);
    });
    _reset(_Step.management);
    _push(_Step.location);
  }

  Widget _location({required bool restore}) {
    final chosen = restore ? _restoreFrom : _choice;
    return BackupMetadataLocationView(
      restore: restore,
      destinations: widget.destinations,
      selected: chosen,
      onSelect: (destination) => setState(() {
        if (restore) {
          _restoreFrom = destination;
        } else {
          _choice = destination;
        }
      }),
      onBack: _back,
      onContinue: chosen == null
          ? null
          : restore
          ? _discover
          : _authorizeLocation,
    );
  }

  String _networkName(
    BackupMetadataLocalizations l10n,
    BitcoinNetwork network,
  ) => switch (network) {
    BitcoinNetwork.mainnet => l10n.networkBitcoin,
    BitcoinNetwork.testnet => l10n.networkBitcoinTestnet,
    BitcoinNetwork.signet => l10n.networkBitcoinSignet,
    BitcoinNetwork.regtest => l10n.networkBitcoinRegtest,
  };

  Widget _wallets(BuildContext context, BackupRunStatus status) {
    final l10n = BackupMetadataLocalizations.of(context);
    final draft = _draft ?? BackupWalletDraft.from(status);
    final editing = status.destination != null && !_reselect && !_locationFirst;
    return BackupMetadataWalletsView(
      keptLocation: editing ? status.destination : null,
      keptLocationName: status.accountName,
      rows: [
        for (final entry in status.groups)
          BackupMetadataWalletRow(
            name: entry.group.displayName,
            kind:
                '${entry.group.isWatchOnly ? l10n.watchOnlyKind : l10n.recoveryPhraseKind}'
                ' · ${_networkName(l10n, entry.group.network)}',
            selected: draft.contains(entry.group.id),
            unavailableReason: entry.group.ambiguous
                ? l10n.sharedKeyReason
                : null,
            onChanged: (on) =>
                setState(() => _draft = draft.set(entry.group.id, on: on)),
          ),
        // The reason is said once, under a name the user can read: never the
        // raw identifier of the wallet.
        for (final wallet in status.unsupported)
          BackupMetadataWalletRow(
            name: switch (wallet.reason) {
              UnsupportedReason.watchOnly => l10n.watchOnlyKind,
              UnsupportedReason.silentPayments => l10n.silentPaymentsWallet,
              UnsupportedReason.noBitcoinAccount ||
              UnsupportedReason.other => l10n.unsupportedWallet,
            },
            selected: false,
            unavailableReason: l10n.unsupported,
          ),
      ],
      unverified: [
        for (final entry in status.groups)
          if (draft.contains(entry.group.id) &&
              !entry.group.isWatchOnly &&
              !entry.group.seedBackupVerified)
            entry.group.displayName,
      ],
      unattributedLabelCount: status.unattributedCount,
      onBack: _back,
      onContinue: draft.isEmpty
          ? null
          : _locationFirst
          ? () {
              if (_canAct) widget.settings.chooseWallets(draft.selected);
            }
          : () => _authorize(status),
    );
  }

  /// Authorizes the chosen location (the picker or the sign-in) before any
  /// wallet is chosen.
  Future<void> _authorizeLocation() async {
    final destination = _choice;
    if (destination == null || !_canAct) return;
    setState(() {
      _locationFirst = true;
      _choosing = true;
      _authorizing = destination;
    });
    if (_top == _Step.notChanged || _top == _Step.account) {
      _replaceTop(_Step.authorizing);
    } else {
      _push(_Step.authorizing);
    }
    await widget.settings.authorize(destination);
  }

  Future<void> _authorize(BackupRunStatus status) async {
    final draft = _draft;
    final destination = _choice ?? status.destination;
    if (draft == null || destination == null || !_canAct) return;
    final reselect = _reselect || destination != status.destination;
    setState(() {
      _choosing = reselect;
      _authorizing = destination;
    });
    if (_top == _Step.notChanged) {
      _replaceTop(_Step.authorizing);
    } else {
      _push(_Step.authorizing);
    }
    await widget.settings.turnOn(
      destination: destination,
      groups: draft.selected,
      reselect: reselect,
    );
  }

  Widget _accountPage() {
    final authorized = _authorized;
    if (authorized == null) return const _Waiting(onBack: null);
    final confirmation = authorized.confirmation;
    return BackupMetadataAccountView(
      destination: authorized.destination,
      account: confirmation.accountName ?? confirmation.account,
      onBack: _back,
      onUse: () {
        if (_canAct) _replaceTop(_Step.wallets);
      },
      // Choosing another account drops this authorization first.
      onUseAnother: () async {
        if (!_canAct) return;
        await _discardStaged();
        if (mounted && !widget.settings.hasStaged) await _authorizeLocation();
      },
    );
  }

  Widget _authorizingPage() => BackupMetadataAuthorizingView(
    destination: _authorizing ?? _choice ?? widget.destinations.first,
    choosing: _choosing,
  );

  Widget _confirm(BuildContext context, BackupRunStatus status) {
    final pending = _pending;
    if (pending == null) return const _Waiting(onBack: null);
    final names = [
      for (final entry in pending.status.groups)
        if (pending.groups.contains(entry.group.id)) entry.group.displayName,
    ];
    return BackupMetadataConfirmView(
      destination: pending.destination,
      accountName: pending.confirmation.accountName,
      account: pending.confirmation.account,
      wallets: names,
      editing: status.destination != null,
      onBack: _back,
      onConfirm: () async {
        if (!_canAct) return;
        final editing = status.destination != null;
        setState(() {
          _draft = null;
          _locationFirst = false;
          _running = true;
        });
        _reset(editing ? _Step.management : _Step.firstBackup);
        await widget.settings.confirm();
        if (mounted) setState(() => _running = false);
      },
    );
  }

  // ------------------------------------------------------------ first backup

  Widget _firstBackup(BuildContext context, BackupMetadataSettingsState state) {
    final status = _statusOf(state);
    final destination =
        status?.destination ??
        _pending?.destination ??
        widget.destinations.first;
    final included = [
      for (final entry in status?.groups ?? const <BackupGroupStatus>[])
        if (entry.included) entry,
    ];
    final verified =
        state is BackupMetadataSettingsReady &&
        included.isNotEmpty &&
        included.every(
          (entry) =>
              entry.lastDurableBackup != null &&
              entry.failure == null &&
              entry.actionNeeded == null,
        );
    final current = _running || state is BackupMetadataSettingsLoading
        ? BackupMetadataFirstBackupState.running
        : verified
        ? BackupMetadataFirstBackupState.verified
        : BackupMetadataFirstBackupState.failed;
    final locale = Localizations.localeOf(context).toString();
    final latest = _latest(included);
    return BackupMetadataFirstBackupView(
      state: current,
      destination: destination,
      accountName: status?.accountName,
      verifiedAt: latest == null ? null : formatBackupMoment(locale, latest),
      onDone: () => _reset(_Step.management),
      onRetry: widget.settings.backupNow,
      onChangeLocation: _changeLocation,
    );
  }

  String _stored(String locale, DateTime? at) =>
      at == null ? '' : formatBackupMoment(locale, at);

  DateTime? _latest(Iterable<BackupGroupStatus> groups) => groups
      .map((group) => group.lastDurableBackup)
      .whereType<DateTime>()
      .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);

  // ------------------------------------------------------------- management

  Widget _management(
    BuildContext context,
    BackupRunStatus status,
    BackupMetadataSettingsState state,
  ) {
    final destination = status.destination;
    if (destination == null) return const _Waiting(onBack: null);
    final included = [
      for (final entry in status.groups)
        if (entry.included) entry,
    ];
    final live = included.where((entry) => !entry.group.ambiguous).toList();
    final shared = included.where((entry) => entry.group.ambiguous).toList();
    final waiting = live.where((entry) => entry.pendingChanges).length;
    bool reasonIn(Set<BackupActionReason> reasons) =>
        live.any((entry) => reasons.contains(entry.actionNeeded));
    final kind = state is BackupMetadataSettingsLoading
        ? BackupMetadataManagementState.backingUp
        : reasonIn({
            BackupActionReason.authorizationRequired,
            BackupActionReason.permissionRevoked,
            BackupActionReason.accountChanged,
          })
        ? BackupMetadataManagementState.accessRemoved
        : live.any(
            (entry) => entry.failure != null || entry.actionNeeded != null,
          )
        ? BackupMetadataManagementState.unavailable
        : shared.isNotEmpty
        ? BackupMetadataManagementState.sharedKey
        : waiting > 0
        ? BackupMetadataManagementState.waiting
        : BackupMetadataManagementState.upToDate;
    final latest = _latest(live);
    final locale = Localizations.localeOf(context).toString();
    return BackupMetadataManagementView(
      state: kind,
      destination: destination,
      accountName: status.accountName,
      lastVerified: latest == null ? null : formatBackupMoment(locale, latest),
      wallets: [for (final entry in live) entry.group.displayName],
      walletsWaiting: waiting,
      sharedKeyWallet: shared.firstOrNull?.group.displayName,
      excluded: status.excluded,
      onBack: widget.onClose,
      onBackUpNow: widget.settings.backupNow,
      // Choosing the location again is a new choice: the account and the
      // wallets are confirmed before anything is sent.
      onChooseAgain: () {
        setState(() {
          _choice = destination;
          _reselect = true;
          _draft = BackupWalletDraft.from(status);
        });
        _authorize(status);
      },
      onChangeWallets: () {
        setState(() {
          _choice = destination;
          _reselect = false;
          _draft = BackupWalletDraft.from(status);
        });
        _push(_Step.wallets);
      },
      onChangeLocation: () {
        setState(() {
          _choice = null;
          _reselect = true;
          _draft = BackupWalletDraft.from(status);
        });
        _push(_Step.location);
      },
      onRestore: _startRestore,
      onTurnOff: () => _turnOff(context, destination, status.accountName),
    );
  }

  Future<void> _turnOff(
    BuildContext context,
    BackupDestination destination,
    String? accountName,
  ) async {
    var deleteFiles = false;
    final confirmed = await BullDialog.show<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialog) => BackupMetadataTurnOffDialog(
          destination: destination,
          accountName: accountName,
          deleteFiles: deleteFiles,
          onDeleteFilesChanged: (value) => setDialog(() => deleteFiles = value),
          onCancel: () => Navigator.of(dialog).pop(false),
          onTurnOff: () => Navigator.of(dialog).pop(true),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.settings.configure(
      destination: null,
      groups: const {},
      deleteOwnedFiles: deleteFiles,
    );
    if (mounted && widget.settings.state is BackupMetadataSettingsReady) {
      widget.onClose();
    }
  }

  // ---------------------------------------------------------------- restore

  void _startRestore() {
    setState(() => _restoreFrom = null);
    _push(_Step.restoreLocation);
  }

  void _discover() {
    final source = _restoreFrom;
    if (source == null) return;
    setState(() {
      _restoreAction = _RestoreAction.discover;
      _found = const [];
      _picked = null;
      _previewOpen = false;
    });
    _push(_Step.restore);
    final discovery = widget.restore.discover(source);
    discovery.whenComplete(() {
      final state = widget.restore.state;
      if (mounted && state is BackupMetadataRestoreDiscovered) {
        setState(() => _found = state.backups);
      }
    });
  }

  void _finishRestore(BackupRunStatus? status, RestoreReport report) {
    final completed = widget.onRestoreCompleted;
    final labels = report.labels;
    final complete =
        !report.isPartial &&
        report.excluded == 0 &&
        labels != null &&
        labels.labelsRejected.isEmpty &&
        labels.freezes.values.every(
          (outcome) => outcome == FreezeOutcome.applied,
        );
    if (widget.onFolderRestoreCompleted case final onCompleted?) {
      onCompleted(complete);
      return;
    }
    if (widget.startInRestore && completed != null && complete) {
      completed();
      return;
    }
    if (status?.destination == null) {
      widget.onClose();
      return;
    }
    _reset(_Step.management);
    widget.settings.refresh();
  }

  Widget _restorePage(BuildContext context, BackupRunStatus? status) {
    final locale = Localizations.localeOf(context).toString();
    final source = _restoreFrom ?? widget.destinations.first;
    return BlocBuilder<BackupMetadataRestoreCubit, BackupMetadataRestoreState>(
      bloc: widget.restore,
      builder: (context, state) {
        Widget list(List<DiscoveredBackup> backups) =>
            BackupMetadataRestoreListView(
              destination: source,
              locationName: backups.firstOrNull?.locationName,
              incomplete: backups.any((backup) => backup.discoveryIncomplete),
              choices: [
                for (final backup in backups)
                  BackupMetadataRestoreChoice(
                    wallet: backup.group.displayName,
                    stored: _stored(locale, backup.storedAt),
                    selected: identical(_picked, backup),
                    onSelect: () => setState(() => _picked = backup),
                  ),
              ],
              onBack: _back,
              onContinue: _picked == null
                  ? null
                  : () {
                      final picked = _picked;
                      if (picked == null) return;
                      setState(() {
                        _restoreAction = _RestoreAction.preview;
                        _previewOpen = true;
                      });
                      widget.restore.preview(picked);
                    },
            );
        return switch (state) {
          BackupMetadataRestoreInitial() || BackupMetadataRestoreLoading() =>
            const BackupMetadataRestoreRunningView(),
          BackupMetadataRestoreFailed(:final failure) =>
            BackupMetadataRestoreProblemView(
              destination: source,
              problem: switch ((_restoreAction, failure)) {
                (
                  _RestoreAction.discover,
                  BackupMetadataScanIncompleteFailure(),
                ) =>
                  BackupMetadataRestoreProblem.other,
                (_RestoreAction.discover, _) =>
                  BackupMetadataRestoreProblem.checkFailed,
                (_RestoreAction.preview, BackupMetadataIncompatibleFailure()) =>
                  BackupMetadataRestoreProblem.cannotRestore,
                _ => BackupMetadataRestoreProblem.other,
              },
              message: failure.toTranslated(context),
              onChooseAnother: _pop,
            ),
          BackupMetadataRestoreDiscovered(:final backups) =>
            backups.isEmpty
                ? BackupMetadataRestoreProblemView(
                    problem: BackupMetadataRestoreProblem.none,
                    destination: source,
                    onChooseAnother: _pop,
                  )
                : list(backups),
          BackupMetadataRestorePreview(
            :final backup,
            :final plan,
            :final choices,
          ) =>
            _previewOpen
                ? BackupMetadataRestorePreviewView(
                    wallet: backup.group.displayName,
                    stored: _stored(locale, backup.storedAt),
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
                    onBack: _back,
                    onRestore: () {
                      setState(() => _restoreAction = _RestoreAction.apply);
                      widget.restore.apply();
                    },
                  )
                : list(_found),
          final BackupMetadataRestoreReported reported => _result(
            reported,
            () => _finishRestore(status, reported.report),
          ),
        };
      },
    );
  }

  Widget _result(BackupMetadataRestoreReported reported, VoidCallback done) {
    final report = reported.report;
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
      labelsKept: reported.labelsKept,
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
      unmatchedAccounts: report.unmatchedAccounts,
      onDone: done,
      onRetry: report.isPartial || count((o) => o != FreezeOutcome.applied) > 0
          ? () {
              setState(() => _restoreAction = _RestoreAction.apply);
              widget.restore.apply();
            }
          : null,
    );
  }
}

class _Waiting extends StatelessWidget {
  final BackupMetadataFailure? failure;
  final VoidCallback? onBack;

  const _Waiting({this.failure, required this.onBack});

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    final text = failure?.toTranslated(context);
    return BackupPage(
      title: l10n.metadataBackupBar,
      onBack: onBack,
      loading: text == null,
      children: [if (text != null) Text(text, style: context.bullType.body)],
    );
  }
}
