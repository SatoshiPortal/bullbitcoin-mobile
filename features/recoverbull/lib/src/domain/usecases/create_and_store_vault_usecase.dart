import 'dart:math';

import 'package:backup_storage/backup_storage.dart'
    show FolderSelection, StorageAccount;
import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';

import '../entities/backup_settings.dart';
import '../entities/encrypted_vault.dart';
import '../entities/vault_completion.dart';
import '../entities/vault_context.dart';
import '../entities/vault_provider.dart';
import '../recoverbull_failure.dart';
import '../repositories/attempt_monitoring_repository.dart';
import '../repositories/backup_metadata_repository.dart';
import '../repositories/key_server_repository.dart';
import 'create_vault_usecase.dart';
import 'fetch_vault_key_usecase.dart';
import 'save_vault_usecase.dart';

typedef _PendingVault = ({
  EncryptedVault vault,
  VaultContext context,
  Uri server,
  VaultProvider provider,
  String? folderSuffix,
});

/// One flow owns this instance. Retry keeps only the encrypted file, never its
/// password or key. The session owner waits for execute before closing it.
final class CreateAndStoreVaultUsecase {
  final CreateVaultUsecase _create;
  final SaveVaultUsecase _save;
  final BackupMetadataRepository _metadata;
  final AttemptMonitoringRepository _monitoring;
  final FetchVaultKeyUsecase _fetch;

  /// A sealed vault whose provider write failed, with the provider the user chose.
  _PendingVault? _pending;
  bool _closed = false;
  bool _busy = false;

  CreateAndStoreVaultUsecase(
    this._create,
    this._save,
    this._metadata,
    this._monitoring,
    this._fetch,
  );

  bool get hasPendingProviderSave => _pending != null;
  bool get hasPendingFolderSave => _pending?.folderSuffix != null;

  void close() {
    _closed = true;
    _pending = null;
  }

  Future<Result<VaultCompletion, RecoverBullFailure>> execute({
    required BackupSettings settings,
    required KeyServerRepository server,
    required VaultProvider provider,
    required String password,
    bool passphraseWarningAccepted = false,
    StorageAccount? preparedDriveAccount,
    FolderSelection? folder,
  }) async {
    if (_closed) return const Err(VaultCancelledFailure());
    if (_busy || hasPendingProviderSave) {
      return const Err(VaultContextChangedFailure());
    }
    _busy = true;
    try {
      final _PendingVault pending;
      final created = await _create.execute(
        passphraseWarningAccepted: passphraseWarningAccepted,
      );
      if (_closed) return const Err(VaultCancelledFailure());
      switch (created) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          // Register all created vaults, independently of certification.
          switch (await _monitoring.register(settings, value.vault)) {
            case Err(:final failure):
              return Err(failure);
            case Ok():
              break;
          }
          if (_closed) return const Err(VaultCancelledFailure());
          switch (await _metadata.settings()) {
            case Err(:final failure):
              return Err(failure);
            case Ok(value: final current):
              if (!current.permissionGranted ||
                  current.server != settings.server ||
                  !current.sameGeneration(settings)) {
                return const Err(VaultContextChangedFailure());
              }
          }
          if (_closed) return const Err(VaultCancelledFailure());
          switch (await server.store(value.vault, password, value.key)) {
            case Err(:final failure):
              return Err(failure);
            case Ok():
              break;
          }
          if (_closed) {
            // No provider was invoked. Cleanup is counted and must pass the
            // same durable admission gate as a user-initiated fetch.
            final cleanup = await _fetch.execute(
              settings: settings,
              server: server,
              vault: value.vault,
              password: password,
              trash: true,
            );
            if (cleanup is Err) {
              log.warning('recoverbull.abandoned.cleanup.failed');
            }
            return const Err(VaultCancelledFailure());
          }
          pending = (
            vault: value.vault,
            context: value.context,
            server: settings.server,
            provider: provider,
            folderSuffix: folder == null ? null : _newFolderSuffix(),
          );
          _pending = pending;
      }
      return await _savePending(
        pending,
        provider,
        preparedDriveAccount: preparedDriveAccount,
        folder: folder,
      );
    } finally {
      _busy = false;
    }
  }

  /// Retries only the provider write; the original server password stays valid.
  /// Without [provider], the vault goes where the user first chose.
  Future<Result<VaultCompletion, RecoverBullFailure>> retryProviderSave([
    VaultProvider? provider,
  ]) => _retry(provider: provider);

  Future<Result<VaultCompletion, RecoverBullFailure>> retryFolderSave(
    FolderSelection folder,
  ) => _retry(folder: folder);

  Future<Result<VaultCompletion, RecoverBullFailure>> _retry({
    VaultProvider? provider,
    FolderSelection? folder,
  }) async {
    if (_closed) return const Err(VaultCancelledFailure());
    final pending = _pending;
    if (_busy || pending == null) {
      return const Err(VaultContextChangedFailure());
    }
    _busy = true;
    try {
      return await _savePending(
        pending,
        provider ?? pending.provider,
        folder: folder,
      );
    } finally {
      _busy = false;
    }
  }

  /// Forgets the sealed vault so the user can start over with another password.
  /// Its key stays on the server: a failed write may still have produced a file
  /// that it opens.
  bool abandonPendingProviderSave() {
    if (_busy || _pending == null) return false;
    _pending = null;
    return true;
  }

  Future<Result<VaultCompletion, RecoverBullFailure>> _savePending(
    _PendingVault pending,
    VaultProvider provider, {
    StorageAccount? preparedDriveAccount,
    FolderSelection? folder,
  }) async {
    if ((pending.folderSuffix != null) != (folder != null)) {
      return const Err(VaultStorageFailure());
    }
    // From here onward even a provider failure may have written a file.
    // Neither close nor retry may trash its key.
    final saved = await _save.execute(
      pending.vault,
      provider,
      preparedAccount: preparedDriveAccount,
      folder: folder,
      folderSuffix: pending.folderSuffix,
    );
    switch (saved) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        _pending = null;
        final recorded = await _metadata.markStored(
          pending.context,
          pending.vault,
        );
        return Ok(
          VaultCompletion(
            vault: pending.vault,
            writtenDriveAccount: value,
            warning: switch (recorded) {
              Err(:final failure) => failure,
              Ok() => null,
            },
          ),
        );
    }
  }

  static String _newFolderSuffix() {
    final random = Random.secure();
    return List.generate(
      8,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }
}
