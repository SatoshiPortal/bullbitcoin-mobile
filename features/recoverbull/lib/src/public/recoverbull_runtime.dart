import 'dart:async';

import 'package:backup_metadata/backup_metadata.dart'
    show BackupMetadata, BackupMetadataScopeChangedFailure;
import 'package:bull_logger/bull_logger.dart';
import 'package:bull_tor/tor.dart';

import '../data/datasources/google_drive_datasource.dart';

import 'package:file_system/file_system.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show Secrets;
import 'package:secrets/storage.dart' show SecretsInventory;

import '../data/attempt_monitoring_repository_impl.dart';
import '../data/backup_metadata_repository_impl.dart';
import '../data/database/recoverbull_storage.dart';
import '../data/database/recoverbull_wallet_backups.dart';
import '../data/database/wallet_backup_import.dart';
import '../data/google_drive_repository.dart';
import '../data/key_server_session_repository_impl.dart';
import '../data/secrets_vault_repository.dart';
import '../domain/entities/encrypted_vault.dart';
import '../domain/entities/recoverbull_flow.dart';
import '../domain/recoverbull_environment_port.dart';
import '../domain/recoverbull_failure.dart';
import '../domain/recoverbull_permission_port.dart';
import '../domain/recoverbull_route_port.dart';
import '../domain/recoverbull_wallet_port.dart';
import '../domain/wallet_backup_usage.dart';
import '../domain/usecases/acknowledge_backup_alerts_usecase.dart';
import '../domain/usecases/back_up_drive_vault_data_usecase.dart';
import '../domain/usecases/back_up_folder_vault_data_usecase.dart';
import '../domain/usecases/check_backup_monitoring_usecase.dart';
import '../domain/usecases/check_backup_server_usecase.dart';
import '../domain/usecases/complete_vault_usecase.dart';
import '../domain/usecases/create_and_store_vault_usecase.dart';
import '../domain/usecases/create_vault_usecase.dart';
import '../domain/usecases/discover_drive_backups_usecase.dart';
import '../domain/usecases/fetch_vault_key_usecase.dart';
import '../domain/usecases/manage_backup_settings_usecase.dart';
import '../domain/usecases/pick_vault_usecase.dart';
import '../domain/usecases/list_drive_vaults_usecase.dart';
import '../domain/usecases/read_drive_vault_usecase.dart';
import '../domain/usecases/delete_drive_vault_usecase.dart';
import '../domain/usecases/export_drive_vault_usecase.dart';
import '../domain/usecases/manage_vault_session_usecase.dart';
import '../domain/usecases/open_key_server_usecase.dart';
import '../domain/usecases/read_backup_status_usecase.dart';
import '../domain/usecases/recover_server_vault_usecase.dart';
import '../domain/usecases/parse_vault_usecase.dart';
import '../domain/usecases/restore_vault_usecase.dart';
import '../domain/usecases/restore_drive_vault_data_usecase.dart';
import '../domain/usecases/restore_folder_vault_data_usecase.dart';
import '../domain/usecases/save_vault_usecase.dart';
import '../domain/usecases/start_backup_monitoring_usecase.dart';
import '../domain/usecases/start_vault_flow_usecase.dart';
import '../domain/usecases/test_vault_usecase.dart';
import '../domain/usecases/watch_backup_monitoring_usecase.dart';
import '../presentation/backup_monitoring_cubit.dart';
import '../presentation/vault_flow_cubit.dart';
import '../presentation/vault_flow_presentation.dart';

/// Private package composition, never exported to consumers or the shell.
final class RecoverBullRuntime {
  final RecoverBullStorage _storage;
  final SecretsVaultRepository _vaults;
  final RecoverBullWalletPort _wallets;
  final StartVaultFlowUsecase _startFlow;
  final GoogleDriveRepositoryImpl _drive;
  final FileSystem _files;
  final KeyServerSessionRepositoryImpl _sessions;
  final RecoverBullRoutePort _routes;
  final BackupMetadataRepositoryImpl? _metadata;
  final AttemptMonitoringRepositoryImpl? _monitoring;
  final RecoverBullFailure unavailable;
  final StartBackupMonitoringUsecase? coldStart;
  final BackUpDriveVaultDataUsecase? _dataBackup;
  final RestoreDriveVaultDataUsecase? _dataRestore;
  final bool Function() _dataBackupAvailable;
  final Future<void> Function() _dataBackupReady;
  final BackUpFolderVaultDataUsecase? _folderBackup;
  final RestoreFolderVaultDataUsecase? _folderRestore;

  RecoverBullRuntime._(
    this._storage,
    this._vaults,
    this._wallets,
    this._startFlow,
    this._drive,
    this._files,
    this._sessions,
    this._routes,
    this._metadata,
    this._monitoring,
    this.unavailable,
    this.coldStart,
    this._dataBackup,
    this._dataRestore,
    this._dataBackupAvailable,
    this._dataBackupReady,
    this._folderBackup,
    this._folderRestore,
  );

  Future<Result<SecretBackupProjection, RecoverBullFailure>> backupProjection(
    Fingerprint fingerprint,
  ) async {
    try {
      final database = await _storage.open();
      return Ok(await readSecretBackupProjection(database, fingerprint.hex));
    } on Exception {
      return const Err(VaultStorageFailure());
    }
  }

  static Future<RecoverBullRuntime> open({
    required Secrets secrets,
    required SecretsInventory inventory,
    required RecoverBullWalletPort wallets,
    required RecoverBullEnvironmentPort environment,
    required RecoverBullPermissionPort permission,
    required RecoverBullRoutePort routes,
    required TorHttpClientFactory clients,
    required RecoverBullWalletBackups backups,
    BackupMetadata? dataBackup,
    bool Function() dataBackupAvailable = _always,
    Future<void> Function() dataBackupReady = _ready,
  }) => openWithStorage(
    storage: RecoverBullStorage.borrowing(backups),
    secrets: secrets,
    inventory: inventory,
    wallets: wallets,
    environment: environment,
    routes: routes,
    clients: clients,
    permission: permission,
    dataBackup: dataBackup,
    dataBackupAvailable: dataBackupAvailable,
    dataBackupReady: dataBackupReady,
  );

  static Future<RecoverBullRuntime> openWithStorage({
    required RecoverBullStorage storage,
    required Secrets secrets,
    required SecretsInventory inventory,
    required RecoverBullWalletPort wallets,
    required RecoverBullEnvironmentPort environment,
    required RecoverBullRoutePort routes,
    required TorHttpClientFactory clients,
    required RecoverBullPermissionPort permission,
    BackupMetadata? dataBackup,
    bool Function() dataBackupAvailable = _always,
    Future<void> Function() dataBackupReady = _ready,
  }) async {
    final vaults = SecretsVaultRepository(secrets, inventory);
    final drive = GoogleDriveRepositoryImpl(
      datasource: GoogleDriveAppDatasource(),
    );
    const files = FileSystem.open();
    final sessions = KeyServerSessionRepositoryImpl(routes, clients);
    BackupMetadataRepositoryImpl? metadata;
    AttemptMonitoringRepositoryImpl? monitoring;
    RecoverBullFailure unavailable = const RecoverBullJournalFailure();
    try {
      final database = await storage.open();
      metadata = BackupMetadataRepositoryImpl.configured(
        database,
        permission: permission,
      );
      monitoring = AttemptMonitoringRepositoryImpl(
        database,
        durable: true,
        readLiveSettings: metadata.settings,
        endpointChanges: environment.networkChanges,
      );
    } on Exception {
      unavailable = storage.unavailableFailure ?? unavailable;
      log.warning('recoverbull.storage.unavailable');
    }
    StartBackupMonitoringUsecase? coldStart;
    if (metadata != null && monitoring != null) {
      coldStart = StartBackupMonitoringUsecase(
        DiscoverDriveBackupsUsecase(drive, vaults, metadata, monitoring),
        CheckBackupMonitoringUsecase(
          monitoring,
          OpenKeyServerUsecase(metadata, sessions),
        ),
      );
    }
    return RecoverBullRuntime._(
      storage,
      vaults,
      wallets,
      StartVaultFlowUsecase(
        wallets,
        environment,
        warmup: metadata != null && routes is WarmableRecoverBullRoutePort
            ? routes
            : null,
      ),
      drive,
      files,
      sessions,
      routes,
      metadata,
      monitoring,
      unavailable,
      coldStart,
      dataBackup == null
          ? null
          : BackUpDriveVaultDataUsecase.using(drive.connect, dataBackup),
      dataBackup == null
          ? null
          : RestoreDriveVaultDataUsecase(({
              required readVaultAccount,
              required recoveredParent,
              required network,
              required provisioningSession,
            }) async {
              if (provisioningSession == null) {
                return const Err(BackupMetadataScopeChangedFailure());
              }
              return dataBackup.restoreFromDrive(
                readVaultAccount: readVaultAccount,
                recoveredParent: recoveredParent,
                network: network,
                provisioningSession: provisioningSession,
              );
            }),
      dataBackupAvailable,
      dataBackupReady,
      dataBackup == null || !dataBackup.offersFolderBackup
          ? null
          : BackUpFolderVaultDataUsecase.using(dataBackup),
      dataBackup == null || !dataBackup.offersFolderBackup
          ? null
          : RestoreFolderVaultDataUsecase.using(dataBackup),
    );
  }

  ReadBackupStatusUsecase get readStatus =>
      ReadBackupStatusUsecase(_metadata, unavailable);

  CheckBackupServerUsecase get checkServer {
    final metadata = _metadata;
    return CheckBackupServerUsecase(
      metadata == null ? null : OpenKeyServerUsecase(metadata, _sessions),
      metadata,
      unavailable,
    );
  }

  BackupMonitoringCubit? monitoringPresenter() {
    final monitoring = _monitoring;
    return monitoring == null
        ? null
        : BackupMonitoringCubit(
            WatchBackupMonitoringUsecase(monitoring),
            AcknowledgeBackupAlertsUsecase(monitoring),
          );
  }

  ParseVaultUsecase get parseVault => ParseVaultUsecase(_vaults);
  ManageBackupSettingsUsecase get settings =>
      ManageBackupSettingsUsecase(_metadata, unavailable);
  RecoverServerVaultUsecase get recoverServerVault => RecoverServerVaultUsecase(
    _startFlow,
    (context) => _operations(context).session,
    unavailable,
  );

  ({ManageVaultSessionUsecase? session, CompleteVaultUsecase complete})
  _operations(VaultFlowContext captured) {
    final wallets = CapturedRecoverBullWalletPort(_wallets, captured);
    final metadata = _metadata;
    final monitoring = _monitoring;
    final complete = CompleteVaultUsecase(
      TestVaultUsecase(_vaults, wallets),
      RestoreVaultUsecase(_vaults, wallets),
      metadata,
      monitoring,
      unavailableFailure: unavailable,
    );
    ManageVaultSessionUsecase? session;
    if (metadata != null && monitoring != null) {
      final fetch = FetchVaultKeyUsecase(monitoring);
      session = ManageVaultSessionUsecase(
        metadata,
        OpenKeyServerUsecase(metadata, _sessions),
        fetch,
        CreateAndStoreVaultUsecase(
          CreateVaultUsecase(_vaults, wallets),
          SaveVaultUsecase(_files, _drive),
          metadata,
          monitoring,
          fetch,
        ),
        complete,
      );
    }
    return (session: session, complete: complete);
  }

  Future<VaultFlowPresentation> flow(
    RecoverBullFlow kind, {
    EncryptedVault? vault,
  }) async {
    // Resolve data-backup availability concurrently behind the entry shimmer so
    // the flow never reads an unloaded default without delaying route push.
    final (_, captured) = await (
      _dataBackupReady(),
      _startFlow.execute(kind),
    ).wait;
    final operations = _operations(captured);
    final metadata = _metadata;
    final monitoring = _monitoring;
    return VaultFlowPresentation(
      VaultFlowCubit(
        ManageBackupSettingsUsecase(metadata, unavailable),
        (
          pick: PickVaultUsecase(_files),
          list: ListDriveVaultsUsecase(_drive),
          select: ReadDriveVaultUsecase(_drive),
          delete: DeleteDriveVaultUsecase(_drive),
          export: ExportDriveVaultUsecase(_files, _drive),
        ),
        operations.session,
        operations.complete,
        unavailable: unavailable,
        vault: vault,
        driveDataBackup: _dataBackup,
        driveDataRestore: _dataRestore,
        dataAvailable: _dataBackupAvailable,
        folderDataBackup: _folderBackup,
        folderDataRestore: _folderRestore,
        tor: _routes.watch(),
        snowflakeAvailable: () => _routes.snowflakeAvailable,
      ),
      captured.network,
      monitoring == null
          ? null
          : BackupMonitoringCubit(
              WatchBackupMonitoringUsecase(monitoring),
              AcknowledgeBackupAlertsUsecase(monitoring),
            ),
      defaultHasPassphrase: switch (captured.wallet) {
        Ok(value: final context?) => context.hasPassphrase,
        _ => false,
      },
    );
  }

  Future<void> dispose() async {
    _drive.dispose();
    await _storage.dispose();
  }
}

bool _always() => true;

Future<void> _ready() async {}
