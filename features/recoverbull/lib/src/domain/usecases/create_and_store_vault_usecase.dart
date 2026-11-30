import 'dart:math';

import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';

import '../entities/backup_settings.dart';
import '../entities/encrypted_vault.dart';
import '../entities/passkey_server_keys.dart';
import '../entities/vault_backup.dart';
import '../entities/vault_completion.dart';
import '../entities/vault_context.dart';
import '../entities/vault_key_fetch.dart';
import '../entities/vault_provider.dart';
import '../recoverbull_failure.dart';
import '../repositories/attempt_monitoring_repository.dart';
import '../repositories/backup_metadata_repository.dart';
import '../repositories/key_server_repository.dart';
import 'create_vault_usecase.dart';
import 'fetch_vault_key_usecase.dart';
import 'passkey_ceremony_usecase.dart';
import 'save_vault_usecase.dart';

/// One flow owns this instance. Retry keeps only the encrypted file, never its
/// password or key. The session owner waits for execute before closing it.
final class CreateAndStoreVaultUsecase {
  static const _backupIdBytes = 32;

  final CreateVaultUsecase _create;
  final SaveVaultUsecase _save;
  final BackupMetadataRepository _metadata;
  final AttemptMonitoringRepository _monitoring;
  final FetchVaultKeyUsecase _fetch;
  final PasskeyCeremonyUsecase? _passkeys;
  final Random _random;

  /// A sealed vault whose provider write failed, with the provider the user chose.
  ({
    EncryptedVault vault,
    VaultContext context,
    Uri server,
    VaultProvider provider,
  })?
  _pending;
  bool _closed = false;
  bool _busy = false;

  CreateAndStoreVaultUsecase(
    this._create,
    this._save,
    this._metadata,
    this._monitoring,
    this._fetch, [
    this._passkeys,
    Random? random,
  ]) : _random = random ?? Random.secure();

  bool get hasPendingProviderSave => _pending != null;

  /// Whether the save waiting for its provider holds a version 2 vault, so the
  /// screen can explain the retry without mentioning a password.
  bool get hasPendingPasskeySave => _pending?.vault.isPasskey ?? false;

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
  }) => _execute(
    settings: settings,
    provider: provider,
    seal: () =>
        _create.execute(passphraseWarningAccepted: passphraseWarningAccepted),
    store: (backup) => server.store(backup.vault, password, backup.key),
    cleanup: (backup) => _fetch.execute(
      settings: settings,
      server: server,
      vault: backup.vault,
      password: password,
      trash: true,
    ),
  );

  /// Creates a version 2 vault: draw a fresh backup id, register the passkey,
  /// seal under the ordinary BIP85 key, then store the vault key wrapped with
  /// the passkey-derived server keys. The terminal PRF bytes stay in the
  /// ceremony and never reach this instance.
  Future<Result<VaultCompletion, RecoverBullFailure>> executeWithPasskey({
    required BackupSettings settings,
    required KeyServerRepository server,
    required VaultProvider provider,
    bool passphraseWarningAccepted = false,
  }) {
    final passkeys = _passkeys;
    if (passkeys == null) {
      return Future.value(const Err(VaultPasskeyUnavailableFailure()));
    }
    PasskeyServerKeys? keys;
    return _execute(
      settings: settings,
      provider: provider,
      seal: () async {
        final backupId = _backupId();
        final registered = await passkeys.register(backupId: backupId);
        switch (registered) {
          case Err(:final failure):
            return Err(failure);
          case Ok(:final value):
            if (_closed) return const Err(VaultCancelledFailure());
            keys = value.keys;
            return _create.executeWithPasskey(
              backupId: backupId,
              passkey: value.passkey,
              passphraseWarningAccepted: passphraseWarningAccepted,
            );
        }
      },
      store: (backup) {
        final serverKeys = keys;
        if (serverKeys == null) {
          return Future.value(const Err(VaultPasskeyUnavailableFailure()));
        }
        return server.storeWithKeys(backup.vault, serverKeys, backup.key);
      },
      cleanup: (backup) {
        final serverKeys = keys;
        if (serverKeys == null) {
          return Future.value(const Err(VaultPasskeyUnavailableFailure()));
        }
        return _fetch.executeWithKeys(
          settings: settings,
          server: server,
          vault: backup.vault,
          keys: serverKeys,
          trash: true,
        );
      },
    );
  }

  /// Retries only the provider write; the original server password stays valid.
  /// Without [provider], the vault goes where the user first chose.
  Future<Result<VaultCompletion, RecoverBullFailure>> retryProviderSave([
    VaultProvider? provider,
  ]) async {
    if (_closed) return const Err(VaultCancelledFailure());
    final pending = _pending;
    if (_busy || pending == null) {
      return const Err(VaultContextChangedFailure());
    }
    _busy = true;
    try {
      return await _savePending(pending, provider ?? pending.provider);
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

  Future<Result<VaultCompletion, RecoverBullFailure>> _execute({
    required BackupSettings settings,
    required VaultProvider provider,
    required Future<Result<VaultBackup, RecoverBullFailure>> Function() seal,
    required Future<Result<void, RecoverBullFailure>> Function(
      VaultBackup backup,
    )
    store,
    required Future<Result<VaultKeyFetch, RecoverBullFailure>> Function(
      VaultBackup backup,
    )
    cleanup,
  }) async {
    if (_closed) return const Err(VaultCancelledFailure());
    if (_busy || hasPendingProviderSave) {
      return const Err(VaultContextChangedFailure());
    }
    _busy = true;
    try {
      final sealed = await seal();
      if (_closed) return const Err(VaultCancelledFailure());
      final VaultBackup backup;
      switch (sealed) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          backup = value;
      }
      // Register all created vaults, independently of certification.
      switch (await _monitoring.register(settings, backup.vault)) {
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
      switch (await store(backup)) {
        case Err(:final failure):
          return Err(failure);
        case Ok():
          break;
      }
      if (_closed) {
        // No provider was invoked. Cleanup is counted and must pass the same
        // durable admission gate as a user-initiated fetch.
        final abandoned = await cleanup(backup);
        if (abandoned is Err) {
          log.warning('recoverbull.abandoned.cleanup.failed');
        }
        return const Err(VaultCancelledFailure());
      }
      final pending = (
        vault: backup.vault,
        context: backup.context,
        server: settings.server,
        provider: provider,
      );
      _pending = pending;
      return await _savePending(pending, provider);
    } finally {
      _busy = false;
    }
  }

  /// A fresh CSPRNG id drawn before registration, never derived from the
  /// mnemonic, so the backup id cannot reveal anything about the seed.
  List<int> _backupId() =>
      List<int>.generate(_backupIdBytes, (_) => _random.nextInt(256));

  Future<Result<VaultCompletion, RecoverBullFailure>> _savePending(
    ({
      EncryptedVault vault,
      VaultContext context,
      Uri server,
      VaultProvider provider,
    })
    pending,
    VaultProvider provider,
  ) async {
    // From here onward even a provider failure may have written a file.
    // Neither close nor retry may trash its key.
    final saved = await _save.execute(pending.vault, provider);
    switch (saved) {
      case Err(:final failure):
        return Err(failure);
      case Ok():
        _pending = null;
        final recorded = await _metadata.markStored(
          pending.context,
          pending.vault,
        );
        return Ok(
          VaultCompletion(
            vault: pending.vault,
            warning: switch (recorded) {
              Err(:final failure) => failure,
              Ok() => null,
            },
          ),
        );
    }
  }
}
