import 'package:backup_storage/backup_storage.dart';
import 'package:get_it/get_it.dart';

import 'data/backup_metadata_repository_impl.dart';
import 'data/backup_metadata_store.dart';
import 'domain/ports/backup_attention_port.dart';
import 'domain/ports/backup_inventory_port.dart';
import 'domain/ports/backup_labels_port.dart';
import 'domain/ports/backup_secrets_port.dart';
import 'domain/repositories/backup_metadata_codec.dart';
import 'domain/usecases/apply_restore_usecase.dart';
import 'domain/usecases/back_up_to_drive_usecase.dart';
import 'domain/usecases/back_up_to_folder_usecase.dart';
import 'domain/usecases/configure_backup_usecase.dart';
import 'domain/usecases/discover_backups_usecase.dart';
import 'domain/usecases/get_backup_status_usecase.dart';
import 'domain/usecases/get_backup_summary_usecase.dart';
import 'domain/usecases/preview_restore_usecase.dart';
import 'domain/usecases/restore_from_drive_usecase.dart';
import 'domain/usecases/restore_from_folder_usecase.dart';
import 'domain/usecases/run_backup_usecase.dart';
import 'presentation/backup_metadata_restore_cubit.dart';
import 'presentation/backup_metadata_settings_cubit.dart';

abstract final class BackupMetadataLocator {
  static void setup({
    required GetIt locator,
    required BackupMetadataStore store,
    required BackupInventoryPort inventory,
    required BackupLabelsPort labels,
    required BackupSecretsPort secrets,
    required BackupMetadataCodec codec,
    required Iterable<BackupStorage> storages,
    required BackupAttentionPort attention,
  }) {
    final repository = BackupMetadataRepositoryImpl(
      store: store,
      inventory: inventory,
      labels: labels,
      secrets: secrets,
      codec: codec,
      storages: storages,
      attention: attention,
    );
    final run = RunBackupUsecase(repository, secrets);
    final restore = RestoreFromDriveUsecase(repository, labels, secrets);
    locator
      ..registerSingleton(run)
      ..registerSingleton(BackUpToDriveUsecase(repository, run))
      ..registerSingleton(BackUpToFolderUsecase(repository, run))
      ..registerSingleton(restore)
      ..registerSingleton(RestoreFromFolderUsecase(repository, restore))
      ..registerSingleton(GetBackupStatusUsecase(repository))
      ..registerSingleton(GetBackupSummaryUsecase(repository))
      ..registerSingleton(ConfigureBackupUsecase(repository))
      ..registerSingleton(DiscoverBackupsUsecase(repository))
      ..registerSingleton(PreviewRestoreUsecase(labels))
      ..registerSingleton(ApplyRestoreUsecase(labels, secrets))
      ..registerFactory(
        () => BackupMetadataSettingsCubit(locator(), locator(), locator()),
      )
      ..registerFactory(
        () => BackupMetadataRestoreCubit(locator(), locator(), locator()),
      );
  }
}
