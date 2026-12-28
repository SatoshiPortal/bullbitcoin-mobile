import 'dart:async';

import 'package:backup_metadata/backup_metadata.dart'
    show DriveBackupState, FolderBackupState, FolderRestoreSource;
import 'package:backup_storage/backup_storage.dart'
    show BackupDestination, FolderSelection, StorageAccount;
import 'package:bull_tor/tor.dart'
    show
        TorConnecting,
        TorConnectionState,
        TorReady,
        TorSource,
        TorUninitialized;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show VaultKey;

import '../domain/entities/backup_settings.dart';
import '../domain/entities/drive_file_metadata.dart';
import '../domain/entities/drive_vault_read_receipt.dart';
import '../domain/entities/encrypted_vault.dart';
import '../domain/entities/vault_completion.dart';
import '../domain/entities/vault_context.dart';
import '../domain/entities/vault_provider.dart';
import '../domain/entities/vault_recovery.dart';
import '../domain/recoverbull_failure.dart';
import '../domain/usecases/complete_vault_usecase.dart';
import '../domain/usecases/back_up_drive_vault_data_usecase.dart';
import '../domain/usecases/back_up_folder_vault_data_usecase.dart';
import '../domain/usecases/manage_backup_settings_usecase.dart';
import '../domain/usecases/pick_vault_usecase.dart';
import '../domain/usecases/list_drive_vaults_usecase.dart';
import '../domain/usecases/read_drive_vault_usecase.dart';
import '../domain/usecases/read_folder_vaults_usecase.dart';
import '../domain/usecases/delete_drive_vault_usecase.dart';
import '../domain/usecases/export_drive_vault_usecase.dart';
import '../domain/usecases/manage_vault_session_usecase.dart';
import '../domain/usecases/restore_and_reactivate_drive_vault_data_usecase.dart';
import '../domain/usecases/restore_and_reactivate_folder_vault_data_usecase.dart';
import '../domain/usecases/restore_drive_vault_data_usecase.dart';
import '../domain/usecases/restore_folder_vault_data_usecase.dart';

enum KeyServerStatus { unknown, connecting, online, offline }

final class VaultFlowState {
  final bool busy;
  final KeyServerStatus keyServer;

  /// Failed key-server attempts on the current route; a new route starts again from zero.
  final int keyServerFailures;

  /// When the running key-server probe gives up; null while none runs.
  final DateTime? keyServerDeadline;
  final TorConnectionState tor;
  final bool hasPendingProviderSave;
  final BackupSettings? settings;
  final EncryptedVault? vault;
  final List<DriveFileMetadata>? files;
  final VaultCompletion? completion;
  final RecoverBullFailure? failure;
  final DriveVaultDataOffer? driveOffer;
  final DriveBackupState? localDriveDataDefault;
  final bool backUpDriveData;
  final DriveVaultDataBackup? driveBackup;
  final StorageAccount? readDriveAccount;
  final bool restoreDriveData;
  final DriveVaultDataRestore? driveRestore;

  const VaultFlowState({
    this.busy = false,
    this.keyServer = KeyServerStatus.unknown,
    this.keyServerFailures = 0,
    this.keyServerDeadline,
    this.tor = const TorUninitialized(),
    this.hasPendingProviderSave = false,
    this.settings,
    this.vault,
    this.files,
    this.completion,
    this.failure,
    this.driveOffer,
    this.localDriveDataDefault,
    this.backUpDriveData = false,
    this.driveBackup,
    this.readDriveAccount,
    this.restoreDriveData = true,
    this.driveRestore,
  });
}

/// Holds business results only. Passwords, focus and reveal state belong to the
/// protected screen; neither keys nor passwords are retained in cubit state.
final class VaultFlowCubit extends Cubit<VaultFlowState> {
  final ManageBackupSettingsUsecase _settings;
  final ({
    PickVaultUsecase pick,
    ListDriveVaultsUsecase list,
    ReadDriveVaultUsecase select,
    DeleteDriveVaultUsecase delete,
    ExportDriveVaultUsecase export,
  })
  _files;
  final ManageVaultSessionUsecase? _session;
  final CompleteVaultUsecase _complete;
  final BackUpDriveVaultDataUsecase? _driveDataBackup;
  final RestoreDriveVaultDataUsecase? _driveDataRestore;
  final BackUpFolderVaultDataUsecase? _folderDataBackup;
  final RestoreFolderVaultDataUsecase? _folderDataRestore;
  FolderSelection? _readFolder;
  List<EncryptedVault> _folderVaults = const [];
  FolderRestoreSource? _folderRestoreSource;
  bool _allowFolderRestore = false;
  bool _recoveredFromPin = false;
  bool _savedToFolder = false;
  bool _reactivatedInFolder = false;
  bool _driveRestoreStarted = false;
  Future<Object?>? _dataFlight;
  final bool Function() _dataAvailable;
  Object? _driveSaveAttempt;

  /// Consent attached to an already sealed vault's provider-only retry.
  ({bool requested, DriveVaultDataChoice? choice})? _pendingDriveData;
  final RecoverBullFailure unavailable;
  StreamSubscription<TorConnectionState>? _torSubscription;
  final bool Function() _snowflakeAvailable;
  bool _closing = false;

  /// A key-server probe runs beside the flow's operations rather than as one:
  /// a Tor bootstrap can take minutes, and recovering with the vault key needs
  /// no server, so it must not wait for it.
  bool _connecting = false;

  VaultFlowCubit(
    this._settings,
    this._files,
    this._session,
    this._complete, {
    required this.unavailable,
    EncryptedVault? vault,
    Stream<TorConnectionState>? tor,
    bool Function()? snowflakeAvailable,
    this._driveDataBackup,
    this._driveDataRestore,
    this._folderDataBackup,
    this._folderDataRestore,
    bool Function()? dataAvailable,
  }) : _dataAvailable = dataAvailable ?? (() => true),
       _snowflakeAvailable = snowflakeAvailable ?? (() => false),
       super(VaultFlowState(vault: vault)) {
    _torSubscription = tor?.listen((value) {
      if (_closing || isClosed) return;
      // An embedded route stays ready during directory refreshes. A new
      // verification of an external proxy must be shown as connecting.
      final current = state.tor;
      if (current is TorReady &&
          current.route.source == TorSource.embedded &&
          value is TorConnecting &&
          value.source == TorSource.embedded &&
          value.diagnostic == null) {
        return;
      }
      emit(_copy(tor: value));
    });
  }

  VaultFlowState _copy({
    KeyServerStatus? keyServer,
    int? keyServerFailures,
    TorConnectionState? tor,
    bool? hasPendingProviderSave,
    RecoverBullFailure? Function()? failure,
    DateTime? Function()? keyServerDeadline,
    DriveVaultDataOffer? Function()? driveOffer,
    DriveBackupState? Function()? localDriveDataDefault,
    bool? backUpDriveData,
    DriveVaultDataBackup? driveBackup,
    bool? restoreDriveData,
    DriveVaultDataRestore? Function()? driveRestore,
  }) => VaultFlowState(
    busy: state.busy,
    keyServer: keyServer ?? state.keyServer,
    keyServerFailures: keyServerFailures ?? state.keyServerFailures,
    keyServerDeadline: keyServerDeadline == null
        ? state.keyServerDeadline
        : keyServerDeadline(),
    tor: tor ?? state.tor,
    hasPendingProviderSave:
        hasPendingProviderSave ?? state.hasPendingProviderSave,
    settings: state.settings,
    vault: state.vault,
    files: state.files,
    completion: state.completion,
    failure: failure == null ? state.failure : failure(),
    driveOffer: driveOffer == null ? state.driveOffer : driveOffer(),
    localDriveDataDefault: localDriveDataDefault == null
        ? state.localDriveDataDefault
        : localDriveDataDefault(),
    backUpDriveData: backUpDriveData ?? state.backUpDriveData,
    driveBackup: driveBackup ?? state.driveBackup,
    readDriveAccount: state.readDriveAccount,
    restoreDriveData: restoreDriveData ?? state.restoreDriveData,
    driveRestore: driveRestore == null ? state.driveRestore : driveRestore(),
  );

  void _publish({
    bool busy = false,
    BackupSettings? settings,
    EncryptedVault? vault,
    List<DriveFileMetadata>? files,
    VaultCompletion? completion,
    RecoverBullFailure? failure,
    StorageAccount? Function()? selectDriveAccount,
  }) {
    if (_closing || isClosed) return;
    emit(
      VaultFlowState(
        busy: busy,
        keyServer: state.keyServer,
        keyServerFailures: state.keyServerFailures,
        keyServerDeadline: state.keyServerDeadline,
        tor: state.tor,
        hasPendingProviderSave: _session?.hasPendingProviderSave ?? false,
        settings: settings ?? state.settings,
        vault: vault ?? state.vault,
        files: files,
        completion: completion,
        failure: failure,
        driveOffer: state.driveOffer,
        localDriveDataDefault: state.localDriveDataDefault,
        backUpDriveData: state.backUpDriveData,
        driveBackup: state.driveBackup,
        readDriveAccount: selectDriveAccount == null
            ? state.readDriveAccount
            : selectDriveAccount(),
        restoreDriveData: selectDriveAccount == null
            ? state.restoreDriveData
            : true,
        driveRestore: selectDriveAccount == null ? state.driveRestore : null,
      ),
    );
  }

  Future<T?> _run<T>(
    Future<Result<T, RecoverBullFailure>> Function() action, {
    bool Function()? admitted,
  }) async {
    if (state.busy || _closing || isClosed) return null;
    _publish(busy: true, files: state.files);
    final result = await action();
    if (_closing || isClosed) return null;
    if (admitted?.call() == false) {
      _publish(files: state.files);
      return null;
    }
    switch (result) {
      case Err(:final failure):
        _publish(failure: failure, files: state.files);
        return null;
      case Ok(:final value):
        _publish(files: state.files);
        return value;
    }
  }

  Future<void> settings([
    BackupSettingsAction action = const ReadBackupSettings(),
  ]) async {
    final value = await _run(() => _settings.execute(action));
    if (value != null) _publish(settings: value);
  }

  Future<void> pick() async {
    final value = await _run(_files.pick.execute);
    if (value != null) adoptSelectedVault(value);
  }

  Future<List<DriveFileMetadata>?> list({required bool interactive}) async {
    final value = await _run(
      () => _files.list.execute(interactive: interactive),
    );
    if (value != null) _publish(files: value);
    return value;
  }

  Future<void> select(DriveFileMetadata file) async {
    final value = await _run(() => _files.select.execute(file));
    if (value != null) {
      adoptSelectedVault(value.vault, driveAccount: value.account);
    }
  }

  /// Runs an opening operation without publishing its result as the selection.
  Future<Result<T, RecoverBullFailure>?> _openVaultOperation<T>(
    Future<Result<T, RecoverBullFailure>> Function() action,
  ) async {
    if (state.busy || _closing || isClosed) return null;
    _publish(busy: true, files: state.files);
    final result = await action();
    if (_closing || isClosed) return null;
    _publish(files: state.files);
    return result;
  }

  Future<Result<EncryptedVault, RecoverBullFailure>?> openPickedVault() =>
      _openVaultOperation(_files.pick.execute);

  Future<Result<List<DriveFileMetadata>, RecoverBullFailure>?> openDriveList({
    required bool interactive,
  }) =>
      _openVaultOperation(() => _files.list.execute(interactive: interactive));

  Future<Result<DriveVaultReadReceipt, RecoverBullFailure>?> openDriveVault(
    DriveFileMetadata file,
  ) => _openVaultOperation(() => _files.select.execute(file));

  /// Adopts only the vault accepted by the active selection machine.
  bool adoptSelectedVault(
    EncryptedVault vault, {
    StorageAccount? driveAccount,
    FolderSelection? folder,
    List<EncryptedVault> folderVaults = const [],
    bool allowFolderRestore = false,
    bool keepRestoreChoice = false,
  }) {
    if (state.busy || _closing || isClosed) return false;
    if (folder != null && !folder.isCurrent) return false;
    final previous = _readFolder;
    if (previous != null && !identical(previous, folder)) {
      releaseReadFolder(previous);
    }
    _readFolder = folder;
    _folderVaults = folderVaults;
    _allowFolderRestore = allowFolderRestore;
    _recoveredFromPin = false;
    _folderRestoreSource = null;
    _driveRestoreStarted = false;
    _publish(
      vault: vault,
      files: state.files,
      selectDriveAccount: keepRestoreChoice ? null : () => driveAccount,
    );
    return true;
  }

  String? get selectedFolderName => _readFolder?.account.displayName;
  bool get hasReadFolder => _readFolder != null;
  List<EncryptedVault> get folderVaults => _folderVaults;
  FolderRestoreSource? get folderRestoreSource => _folderRestoreSource;

  /// Choosing another copy is a data operation, so it follows the flag.
  bool get canChooseFolderCopy =>
      _dataAvailable() && (_folderRestoreSource?.hasCopies ?? false);

  Future<Result<List<EncryptedVault>, RecoverBullFailure>> readFolderVaults(
    FolderSelection folder,
  ) => const ReadFolderVaultsUsecase().execute(folder);

  bool chooseFolderVault(EncryptedVault vault) {
    final folder = _readFolder;
    if (folder == null || !_folderVaults.contains(vault)) return false;
    return adoptSelectedVault(
      vault,
      folder: folder,
      folderVaults: _folderVaults,
      allowFolderRestore: _allowFolderRestore,
      keepRestoreChoice: true,
    );
  }

  void releaseReadFolder(FolderSelection folder) {
    if (!identical(_readFolder, folder)) return;
    _readFolder = null;
    _folderVaults = const [];
    _folderRestoreSource = null;
    unawaited(folder.close());
  }

  Future<void> export(DriveFileMetadata file) async {
    await _run(() => _files.export.execute(file));
  }

  Future<void> delete(DriveFileMetadata file) async {
    await _run(() => _files.delete.execute(file));
  }

  /// Whether the user's Tor settings let this flow restart through Snowflake.
  bool get snowflakeAvailable => _snowflakeAvailable();

  /// Probes the key server through this flow's route; the connection screen
  /// calls it once consent is granted, and again on Retry or New route.
  Future<void> connect({
    bool newRoute = false,
    bool restartTor = false,
    bool viaSnowflake = false,
  }) async {
    if (_connecting || _closing || isClosed) return;
    _connecting = true;
    emit(
      _copy(
        keyServer: KeyServerStatus.connecting,
        keyServerFailures: newRoute || restartTor || viaSnowflake ? 0 : null,
        failure: () => null,
        keyServerDeadline: () => null,
      ),
    );
    final Result<void, RecoverBullFailure> result;
    try {
      result =
          await (_session?.connect(
                newRoute: newRoute,
                restartTor: restartTor,
                viaSnowflake: viaSnowflake,
                onProbe: (deadline) {
                  if (_closing || isClosed) return;
                  emit(_copy(keyServerDeadline: () => deadline));
                },
              ) ??
              Future.value(Err<void, RecoverBullFailure>(unavailable)));
    } finally {
      _connecting = false;
    }
    if (_closing || isClosed) return;
    emit(switch (result) {
      Ok() => _copy(
        keyServer: KeyServerStatus.online,
        keyServerDeadline: () => null,
      ),
      Err(:final failure) => _copy(
        keyServer: KeyServerStatus.offline,
        keyServerDeadline: () => null,
        keyServerFailures: state.keyServerFailures + 1,
        failure: () => failure,
      ),
    });
  }

  /// Clears a failure once the screen has shown it.
  void clearFailure() {
    if (_closing || isClosed || state.failure == null) return;
    _publish(files: state.files);
  }

  bool get offersDriveData => _driveDataBackup != null && _dataAvailable();

  bool get offersFolderData => _folderDataBackup != null && _dataAvailable();

  /// Whether a folder read for a recovery asks for write access, so that the
  /// data backup can follow it there. A folder read only for its vault keeps
  /// the read-only grant, as does every flow while the data backup is off.
  bool get readFolderAsDataBackup =>
      _folderDataBackup != null && _dataAvailable() && state.restoreDriveData;
  bool get hasPendingFolderSave => _session?.hasPendingFolderSave ?? false;

  /// Whether the data backup of this flow belongs to a folder: the vault was
  /// saved there, or recovered from there and the backup followed it.
  bool get dataBackupInFolder => _savedToFolder || _reactivatedInFolder;

  Future<BackupDestination?> localFolderDefault() async =>
      _folderDataBackup?.localDestination();

  Future<Result<FolderSelection, RecoverBullFailure>> selectVaultFolder({
    required bool writable,
  }) async {
    final data = _folderDataBackup;
    if (data == null || !_dataAvailable() || _closing || isClosed) {
      return Err(unavailable);
    }
    final result = await data.select(writable: writable);
    if (result case Ok(:final value) when _closing || isClosed) {
      await value.close();
      return const Err(VaultCancelledFailure());
    }
    return result;
  }

  Future<FolderVaultDataOffer?> inspectFolderBackup(
    FolderSelection folder,
  ) async => _dataAvailable() ? _folderDataBackup?.inspect(folder) : null;

  Future<void> saveToFolder(
    FolderSelection folder, {
    String? password,
    required bool passphraseWarningAccepted,
    required bool backUpData,
    required FolderVaultDataOffer? offer,
    required bool retry,
  }) async {
    final session = _session;
    if (session == null ||
        state.busy ||
        _closing ||
        isClosed ||
        !folder.isCurrent) {
      return;
    }
    final completion = await _run(() {
      if (retry) return session.retryFolderSave(folder);
      if (password == null) {
        return Future.value(
          const Err<VaultCompletion, RecoverBullFailure>(
            VaultCancelledFailure(),
          ),
        );
      }
      return session.create(
        provider: VaultProvider.customLocation,
        password: password,
        passphraseWarningAccepted: passphraseWarningAccepted,
        folder: folder,
      );
    });
    if (completion == null || _closing || isClosed) return;
    _savedToFolder = true;
    _publish(vault: completion.vault, completion: completion);
    final data = _folderDataBackup;
    // The data backup went off since the choice: the vault stands alone.
    if (!_dataAvailable()) return;
    if (!backUpData) {
      if (offer?.state != FolderBackupState.sameFolder && offer != null) {
        emit(_copy(driveBackup: DriveVaultDataBackup.notConfigured));
      }
      return;
    }
    if (offer == null ||
        !identical(offer.folder, folder) ||
        data == null ||
        !folder.isCurrent) {
      emit(_copy(driveBackup: DriveVaultDataBackup.unknown));
      return;
    }
    emit(_copy(driveBackup: DriveVaultDataBackup.pending));
    unawaited(() async {
      final result = await data.execute(offer);
      if (!_closing && !isClosed && identical(state.completion, completion)) {
        emit(_copy(driveBackup: result));
      }
    }());
  }

  Future<void> readDriveDataDefault(Object attempt) async {
    final data = _driveDataBackup;
    if (data == null ||
        !_dataAvailable() ||
        state.busy ||
        _closing ||
        isClosed) {
      return;
    }
    if (identical(_driveSaveAttempt, attempt)) return;
    _driveSaveAttempt = attempt;
    _clearDriveOffer();
    bool admitted() => identical(_driveSaveAttempt, attempt);
    final local = await _run(
      () async => Ok(await data.localDefault()),
      admitted: admitted,
    );
    if (_closing || isClosed || !admitted()) return;
    emit(
      _copy(
        localDriveDataDefault: () => local,
        backUpDriveData:
            local == DriveBackupState.off ||
            local == DriveBackupState.sameAccount,
      ),
    );
  }

  /// Leaving the route or choosing another destination invalidates its offer
  /// and any account inspection still in flight.
  void abandonDriveSaveAttempt(Object attempt) {
    if (!identical(_driveSaveAttempt, attempt)) return;
    _driveSaveAttempt = null;
    if (!_closing && !isClosed) _clearDriveOffer();
  }

  void _clearDriveOffer() => emit(
    _copy(
      driveOffer: () => null,
      localDriveDataDefault: () => null,
      backUpDriveData: false,
    ),
  );

  /// Returns false on connection failure or when new account information
  /// needs a second Continue. That second tap reuses the admitted account.
  Future<bool> prepareDriveSave(Object attempt) async {
    final data = _driveDataBackup;
    bool admitted() => identical(_driveSaveAttempt, attempt);
    if (data == null || state.busy || _closing || isClosed) return false;
    // Data backup is off (or went off): the vault goes ahead without any
    // data operation.
    if (!_dataAvailable()) return true;
    if (!admitted()) return false;
    if (state.driveOffer != null) return true;
    final offer = await _run(data.prepare, admitted: admitted);
    if (offer == null || _closing || isClosed || !admitted()) return false;
    final choice = offer.choice;
    final review =
        choice?.state == DriveBackupState.elsewhere &&
        (choice?.differentDriveAccount == true ||
            state.localDriveDataDefault != DriveBackupState.elsewhere);
    emit(
      _copy(
        driveOffer: () => offer,
        backUpDriveData: !review && state.backUpDriveData,
      ),
    );
    return !review;
  }

  void setBackUpDriveData(bool enabled) {
    if (_closing ||
        isClosed ||
        state.busy ||
        !offersDriveData ||
        (state.driveOffer != null && state.driveOffer?.choice == null)) {
      return;
    }
    emit(_copy(backUpDriveData: enabled));
  }

  Future<void> create(
    VaultProvider provider,
    String password, {
    bool passphraseWarningAccepted = false,
  }) async {
    if (state.busy || _closing || isClosed) return;
    final offer = provider == VaultProvider.googleDrive
        ? state.driveOffer
        : null;
    final requested =
        offer != null && state.backUpDriveData && _dataAvailable();
    // Consume the account choice. If creating fails before the vault is
    // sealed, the next Continue must connect again, even on this route.
    if (offer != null) emit(_copy(driveOffer: () => null));
    final hadPendingSave = state.hasPendingProviderSave;
    final value = await _run(
      () =>
          _session?.create(
            provider: provider,
            password: password,
            passphraseWarningAccepted: passphraseWarningAccepted,
            preparedDriveAccount: offer?.account,
          ) ??
          Future.value(Err<VaultCompletion, RecoverBullFailure>(unavailable)),
    );
    if (value != null) {
      _created(value, requested, offer?.choice);
    } else if (!hadPendingSave && state.hasPendingProviderSave) {
      _pendingDriveData = (requested: requested, choice: offer?.choice);
    }
  }

  /// Without [provider], the vault goes where the user first chose.
  Future<void> retryProviderSave([VaultProvider? provider]) async {
    final intent = _pendingDriveData;
    final value = await _run(
      () =>
          _session?.retryProviderSave(provider) ??
          Future.value(Err<VaultCompletion, RecoverBullFailure>(unavailable)),
    );
    if (value != null) {
      _pendingDriveData = null;
      _created(value, intent?.requested ?? false, intent?.choice);
    }
  }

  void _created(
    VaultCompletion completion,
    bool requested,
    DriveVaultDataChoice? choice,
  ) {
    _publish(vault: completion.vault, completion: completion);
    final account = completion.writtenDriveAccount;
    final data = _driveDataBackup;
    if (!requested ||
        account == null ||
        data == null ||
        !_dataAvailable() ||
        _closing ||
        isClosed) {
      return;
    }
    if (choice == null) {
      emit(_copy(driveBackup: DriveVaultDataBackup.unknown));
      return;
    }
    emit(_copy(driveBackup: DriveVaultDataBackup.pending));
    unawaited(_backUpData(completion, data, choice, account));
  }

  Future<void> _backUpData(
    VaultCompletion completion,
    BackUpDriveVaultDataUsecase data,
    DriveVaultDataChoice choice,
    StorageAccount account,
  ) async {
    final outcome = await data.execute(choice, account);
    if (_closing || isClosed || !identical(state.completion, completion)) {
      return;
    }
    emit(_copy(driveBackup: outcome));
  }

  /// Retries creating the wallets of a recovery whose import committed without them.
  Future<void> retryWallets(VaultCompletion completion) async {
    final value = await _run(
      () async => Ok<VaultCompletion, RecoverBullFailure>(
        await _complete.retryWallets(completion),
      ),
    );
    if (value != null) _recovered(value);
  }

  bool get offersDriveRestore =>
      _driveDataRestore != null &&
      state.readDriveAccount != null &&
      _dataAvailable();

  bool get offersFolderRestore =>
      _folderDataRestore != null &&
      _dataAvailable() &&
      _allowFolderRestore &&
      (_readFolder?.isCurrent ?? false);

  void setRestoreDriveData(bool enabled) {
    if (_closing ||
        isClosed ||
        state.busy ||
        _driveRestoreStarted ||
        !(offersDriveRestore || offersFolderRestore)) {
      return;
    }
    emit(_copy(restoreDriveData: enabled));
  }

  void _recovered(VaultCompletion completion) {
    final account = identical(state.vault, completion.vault)
        ? state.readDriveAccount
        : null;
    final folder =
        identical(state.vault, completion.vault) &&
            offersFolderRestore &&
            _recoveredFromPin
        ? _readFolder
        : null;
    _publish(vault: completion.vault, completion: completion);
    final restore = _driveDataRestore;
    final recovery = completion.recovery;
    if (_closing ||
        isClosed ||
        !state.restoreDriveData ||
        !_dataAvailable() ||
        _driveRestoreStarted ||
        (folder == null && (account == null || restore == null)) ||
        recovery is! VaultRecovered) {
      return;
    }
    _driveRestoreStarted = true;
    final verified = completion.verifiedContext;
    if (verified == null || !verified.matches(recovery.context)) {
      emit(
        _copy(
          driveRestore: () =>
              (status: DriveVaultDataRestoreStatus.skipped, counts: null),
        ),
      );
      return;
    }
    emit(
      _copy(
        driveRestore: () =>
            (status: DriveVaultDataRestoreStatus.pending, counts: null),
      ),
    );
    final folderRestore = _folderDataRestore;
    if (folder != null && folderRestore != null) {
      unawaited(
        _restoreDataFromFolder(
          folderRestore,
          folder,
          recovery.context,
          completion.vault,
        ),
      );
    } else if (restore != null && account != null) {
      unawaited(
        _restoreDriveData(restore, account, recovery.context, completion.vault),
      );
    }
  }

  Future<void> _restoreDataFromFolder(
    RestoreFolderVaultDataUsecase restore,
    FolderSelection folder,
    VaultContext verified,
    EncryptedVault vault,
  ) async {
    bool live() =>
        !_closing &&
        !isClosed &&
        identical(state.vault, vault) &&
        identical(_readFolder, folder) &&
        folder.isCurrent;
    _reactivatedInFolder = true;
    final flight =
        RestoreAndReactivateFolderVaultDataUsecase(
          restore.execute,
          _folderDataBackup,
          () => _dataAvailable(),
        ).execute(
          folder,
          verified,
          onRestored: (notice, source) {
            if (!live()) return;
            _folderRestoreSource = source;
            emit(_copy(driveRestore: () => notice));
          },
          onReactivating: () {
            if (live()) emit(_copy(driveBackup: DriveVaultDataBackup.pending));
          },
        );
    _dataFlight = flight;
    final outcome = await flight;
    if (!live()) return;
    final backup = outcome.backup;
    if (backup != null) emit(_copy(driveBackup: backup));
  }

  Future<void> _restoreDriveData(
    RestoreDriveVaultDataUsecase restore,
    StorageAccount account,
    VaultContext verified,
    EncryptedVault vault,
  ) async {
    bool live() => !_closing && !isClosed && identical(state.vault, vault);
    final flight =
        RestoreAndReactivateDriveVaultDataUsecase(
          restore,
          _driveDataBackup,
          () => _dataAvailable(),
        ).execute(
          account,
          verified,
          onRestored: (result) {
            if (live()) emit(_copy(driveRestore: () => result));
          },
          onReactivating: () {
            if (live()) emit(_copy(driveBackup: DriveVaultDataBackup.pending));
          },
        );
    _dataFlight = flight;
    final outcome = await flight;
    if (!live()) return;
    final backup = outcome.backup;
    if (backup != null) emit(_copy(driveBackup: backup));
  }

  /// The restore of a recovered vault and the backup that follows it.
  bool get dataOperationPending =>
      state.driveRestore?.status == DriveVaultDataRestoreStatus.pending ||
      state.driveBackup == DriveVaultDataBackup.pending;

  Future<void> dismissDriveRestoreAfter(Future<bool?> Function() open) async {
    final completion = state.completion;
    final notice = state.driveRestore;
    if (await open() != true || _closing || isClosed) return;
    if (identical(state.completion, completion) &&
        state.driveRestore == notice) {
      // A standalone restore may add or keep different records. Clear the
      // obsolete warning rather than reusing the automatic restore totals.
      emit(_copy(driveRestore: () => null));
    }
  }

  void reportFolderCopyApplied(
    FolderRestoreSource source, {
    required bool complete,
  }) {
    if (_closing ||
        isClosed ||
        !identical(_folderRestoreSource, source) ||
        !(_readFolder?.isCurrent ?? false)) {
      return;
    }
    emit(
      _copy(
        driveRestore: () => (
          status: complete
              ? DriveVaultDataRestoreStatus.restored
              : DriveVaultDataRestoreStatus.partial,
          counts: null,
        ),
      ),
    );
  }

  /// Forgets a backup whose save did not complete, so the user can start over.
  void abandonPendingProviderSave() {
    if (state.busy || _closing || isClosed) return;
    if (_session?.abandonPendingProviderSave() ?? false) {
      _pendingDriveData = null;
      emit(_copy(hasPendingProviderSave: false));
    }
  }

  Future<void> verify(String password, BitcoinNetwork? network) async {
    final vault = state.vault;
    if (vault == null) return;
    if (!state.busy) _recoveredFromPin = true;
    final value = await _run(
      () =>
          _session?.verify(
            vault: vault,
            password: password,
            recoveryNetwork: network,
          ) ??
          Future.value(Err<VaultCompletion, RecoverBullFailure>(unavailable)),
    );
    if (value != null) _recovered(value);
  }

  Future<void> manual(
    VaultKey key,
    BitcoinNetwork? network, {
    String passphrase = '',
    bool allowUnverified = false,
    BackupSettings? capturedSettings,
  }) async {
    final vault = state.vault;
    if (vault == null) return;
    if (!state.busy) _recoveredFromPin = capturedSettings != null;
    final value = await _run(
      () => _complete.execute(
        vault: vault,
        key: key,
        recoveryNetwork: network,
        cancelled: () => _closing || isClosed,
        passphrase: passphrase,
        allowUnverified: allowUnverified,
        capturedSettings: capturedSettings,
      ),
    );
    if (value != null) _recovered(value);
  }

  Future<({VaultKey key, BackupSettings settings})?> verificationKey(
    String password,
  ) async {
    final vault = state.vault;
    if (vault == null) return null;
    return _run(
      () =>
          _session?.verificationKey(vault: vault, password: password) ??
          Future.value(
            Err<({VaultKey key, BackupSettings settings}), RecoverBullFailure>(
              unavailable,
            ),
          ),
    );
  }

  Future<VaultKey?> reveal(String password) async {
    final vault = state.vault;
    if (vault == null) return null;
    return _run(
      () =>
          _session?.reveal(vault: vault, password: password) ??
          Future.value(Err<VaultKey, RecoverBullFailure>(unavailable)),
    );
  }

  @override
  Future<void> close() async {
    // Fence callbacks immediately, while the session finishes accounting for
    // any network or storage operation already committed.
    _closing = true;
    if (_readFolder case final folder?) releaseReadFolder(folder);
    await _torSubscription?.cancel();
    final closing = _session?.close();
    await super.close();
    await closing;
    // A restore and its reactivation finish before the flow is gone.
    await _dataFlight;
  }
}
