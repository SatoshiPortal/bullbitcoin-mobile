import 'package:backup_storage/backup_storage.dart' show BackupDestination;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:primitives/primitives.dart';

import '../domain/backup_metadata_failure.dart';
import '../domain/entities/backup_confirmation.dart';
import '../domain/entities/backup_status.dart';
import '../domain/usecases/configure_backup_usecase.dart';
import '../domain/usecases/get_backup_status_usecase.dart';
import '../domain/usecases/run_backup_usecase.dart';

sealed class BackupMetadataSettingsState {
  const BackupMetadataSettingsState();
}

final class BackupMetadataSettingsInitial extends BackupMetadataSettingsState {
  const BackupMetadataSettingsInitial();
}

final class BackupMetadataSettingsLoading extends BackupMetadataSettingsState {
  final BackupRunStatus? previous;

  const BackupMetadataSettingsLoading(this.previous);
}

final class BackupMetadataSettingsReady extends BackupMetadataSettingsState {
  final BackupRunStatus status;

  const BackupMetadataSettingsReady(this.status);
}

/// The user chose a destination and wallets and the account behind the grant is
/// known, but nothing was selected for sending yet: the user must confirm the
/// provider, the account and the wallets, or cancel and nothing is sent.
final class BackupMetadataSettingsConfirming
    extends BackupMetadataSettingsState {
  final BackupRunStatus status;
  final BackupConfirmation confirmation;
  final Set<String> groups;

  const BackupMetadataSettingsConfirming(
    this.status,
    this.confirmation,
    this.groups,
  );

  BackupDestination get destination => confirmation.destination;
}

/// The user authorized a destination (picked a folder, signed in) before
/// choosing wallets. Nothing is selected and nothing can be sent: the wallets
/// are chosen next, bound to this same authorization.
final class BackupMetadataSettingsAuthorized
    extends BackupMetadataSettingsState {
  final BackupRunStatus status;
  final BackupConfirmation confirmation;

  const BackupMetadataSettingsAuthorized(this.status, this.confirmation);

  BackupDestination get destination => confirmation.destination;
}

final class BackupMetadataSettingsFailed extends BackupMetadataSettingsState {
  final BackupMetadataFailure failure;
  final BackupRunStatus? previous;

  const BackupMetadataSettingsFailed(this.failure, this.previous);
}

final class BackupMetadataSettingsCubit
    extends Cubit<BackupMetadataSettingsState> {
  final GetBackupStatusUsecase _status;
  final ConfigureBackupUsecase _configure;
  final RunBackupUsecase _run;
  BackupRunStatus? _lastStatus;

  /// The staged intent that is neither confirmed nor discarded yet. It is
  /// kept apart from the state, so a failed status read or a later failure can
  /// never lose what cleaning up needs.
  BackupConfirmation? _handle;

  /// The operation running now, for [decline] to wait for.
  Future<void>? _inFlight;

  BackupMetadataSettingsCubit(this._status, this._configure, this._run)
    : super(const BackupMetadataSettingsInitial());

  /// Whether a staged choice is still held for [chooseWallets] to retry or
  /// [decline] to drop.
  bool get hasStaged => _handle != null;

  /// Whether an operation is running: a new one is refused until it ends.
  bool get isBusy => state is BackupMetadataSettingsLoading;

  Future<void> refresh() => _track(_perform(_status.execute));

  Future<void> backupNow() => _track(_perform(_run.execute));

  Future<void> _track(Future<void> work) {
    late final Future<void> tracked;
    tracked = work.whenComplete(() {
      if (identical(_inFlight, tracked)) _inFlight = null;
    });
    _inFlight = tracked;
    return tracked;
  }

  /// Turning on, step one: stores the destination and the account the user
  /// authorized, with no wallet selected, so nothing can be sent. A failure
  /// stops here: there is no backup after a failed configuration. Success
  /// moves to [BackupMetadataSettingsConfirming]. A destination that is
  /// already on and granted is reused unless [reselect] asks for a new choice.
  Future<void> turnOn({
    required BackupDestination destination,
    required Set<String> groups,
    bool reselect = false,
  }) => _track(
    _stage(
      destination,
      groups,
      reselect,
      (status, confirmation) =>
          BackupMetadataSettingsConfirming(status, confirmation, groups),
    ),
  );

  /// Turning on from a new location, step one: lets the user pick the folder
  /// or sign in before any wallet is chosen. Nothing is selected. Success
  /// moves to [BackupMetadataSettingsAuthorized]; [chooseWallets] follows.
  Future<void> authorize(BackupDestination destination) => _track(
    _stage(destination, const {}, true, BackupMetadataSettingsAuthorized.new),
  );

  /// Turning on from a new location, step two: binds the wallets to the
  /// authorization of [authorize], with no second pick. Callable again from
  /// [BackupMetadataSettingsConfirming] when the user went back to change the
  /// wallets. Success moves to [BackupMetadataSettingsConfirming].
  Future<void> chooseWallets(Set<String> groups) =>
      _track(_chooseWallets(groups));

  Future<void> _chooseWallets(Set<String> groups) async {
    final handle = _handle;
    final status = _lastStatus;
    if (handle == null || status == null || isClosed || isBusy) return;
    emit(BackupMetadataSettingsLoading(status));
    final staged = await _configure.stageGroups(handle, groups);
    if (isClosed) return;
    switch (staged) {
      case Ok(:final value):
        _handle = value;
        emit(BackupMetadataSettingsConfirming(status, value, groups));
      case Err(:final failure):
        // The handle stays whatever the reason: a locked keystore or a failing
        // journal can answer before the repository dropped anything, and only
        // the token-checked discard knows whether the pick is still staged.
        // The user can retry, and leaving drops it (a no-op when the
        // repository already did).
        emit(BackupMetadataSettingsFailed(failure, status));
    }
  }

  Future<void> _stage(
    BackupDestination destination,
    Set<String> groups,
    bool reselect,
    BackupMetadataSettingsState Function(BackupRunStatus, BackupConfirmation)
    staged,
  ) async {
    if (isClosed || isBusy) return;
    emit(BackupMetadataSettingsLoading(_lastStatus));
    final staging = await _configure.stage(
      destination,
      groups,
      reselect: reselect,
    );
    if (isClosed) return;
    final confirmation = switch (staging) {
      Ok(:final value) => value,
      Err(:final failure) => () {
        emit(BackupMetadataSettingsFailed(failure, _lastStatus));
        return null;
      }(),
    };
    if (confirmation == null) return;
    _handle = confirmation;
    final status = await _status.execute();
    if (isClosed) return;
    switch (status) {
      case Ok(:final value):
        _lastStatus = value;
        emit(staged(value, confirmation));
      case Err(:final failure):
        // The choice was staged but cannot be shown: drop it instead of
        // leaving a pick that nothing refers to.
        await _discard();
        if (isClosed) return;
        emit(BackupMetadataSettingsFailed(failure, _lastStatus));
    }
  }

  /// Turning on, step two: the user confirmed. Selects the wallets on the
  /// confirmed account, then backs up. A failed selection sends nothing.
  Future<void> confirm() => _track(_confirm());

  Future<void> _confirm() async {
    final current = state;
    if (current is! BackupMetadataSettingsConfirming || isClosed) return;
    emit(BackupMetadataSettingsLoading(current.status));
    final included = await _configure.include(
      current.groups,
      current.confirmation,
    );
    if (isClosed) return;
    if (included case Err(:final failure)) {
      await _discard();
      if (isClosed) return;
      emit(BackupMetadataSettingsFailed(failure, current.status));
      return;
    }
    _handle = null;
    emit(BackupMetadataSettingsReady(current.status));
    await backupNow();
  }

  /// Drops the staged intent, if any. A discard that fails keeps the handle,
  /// so a later [decline] can try again.
  Future<BackupMetadataFailure?> _discard() async {
    final handle = _handle;
    if (handle == null) return null;
    final off = await _configure.discardStaged(handle);
    if (off case Err(:final failure)) return failure;
    _handle = null;
    return null;
  }

  /// The user declined the confirmation, or left the pages that held it:
  /// turns the feature off again, nothing was sent and nothing of this
  /// installation is deleted. It waits for the operation in flight, so a
  /// choice that is still being staged is dropped too.
  Future<void> decline() {
    final pending = _inFlight;
    return _track(_decline(pending));
  }

  Future<void> _decline(Future<void>? pending) async {
    if (pending != null) await pending;
    if (_handle == null || isClosed) return;
    final status = _lastStatus;
    emit(BackupMetadataSettingsLoading(status));
    final failure = await _discard();
    if (isClosed) return;
    if (failure != null) {
      emit(BackupMetadataSettingsFailed(failure, status));
      return;
    }
    if (status != null) emit(BackupMetadataSettingsReady(status));
    await _perform(_status.execute);
  }

  Future<void> configure({
    required BackupDestination? destination,
    required Set<String> groups,
    bool deleteOwnedFiles = false,
  }) => _track(
    _perform(() async {
      final configured = await _configure.execute(
        destination: destination,
        groups: groups,
        deleteOwnedFiles: deleteOwnedFiles,
      );
      return switch (configured) {
        Ok() => _status.execute(),
        Err(:final failure) => Err(failure),
      };
    }),
  );

  Future<void> _perform(
    Future<Result<BackupRunStatus, BackupMetadataFailure>> Function() action,
  ) async {
    if (isClosed || isBusy) return;
    emit(BackupMetadataSettingsLoading(_lastStatus));
    final result = await action();
    if (isClosed) return;
    switch (result) {
      case Ok(:final value):
        _lastStatus = value;
        emit(BackupMetadataSettingsReady(value));
      case Err(:final failure):
        emit(BackupMetadataSettingsFailed(failure, _lastStatus));
    }
  }
}
