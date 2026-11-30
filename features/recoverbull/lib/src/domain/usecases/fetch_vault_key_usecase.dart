import 'package:primitives/primitives.dart';

import '../entities/backup_settings.dart';
import '../entities/encrypted_vault.dart';
import '../entities/passkey_server_keys.dart';
import '../entities/vault_key_fetch.dart';
import '../recoverbull_failure.dart';
import '../repositories/attempt_monitoring_repository.dart';
import '../repositories/key_server_repository.dart';

/// Every counted request, including abandoned-backup cleanup, goes through
/// this durable gate. Manual key recovery uses RestoreVaultUsecase directly.
final class FetchVaultKeyUsecase {
  final AttemptMonitoringRepository _monitoring;

  const FetchVaultKeyUsecase(this._monitoring);

  Future<Result<VaultKeyFetch, RecoverBullFailure>> execute({
    required BackupSettings settings,
    required KeyServerRepository server,
    required EncryptedVault vault,
    required String password,
    bool trash = false,
  }) => _execute(
    settings: settings,
    vault: vault,
    trash: trash,
    request: (vault) =>
        trash ? server.trash(vault, password) : server.fetch(vault, password),
  );

  /// The version 2 counterpart of [execute]: the same durable gate, rate-limit
  /// accounting and reconciliation, with the passkey-derived keys replacing
  /// the password.
  Future<Result<VaultKeyFetch, RecoverBullFailure>> executeWithKeys({
    required BackupSettings settings,
    required KeyServerRepository server,
    required EncryptedVault vault,
    required PasskeyServerKeys keys,
    bool trash = false,
  }) => _execute(
    settings: settings,
    vault: vault,
    trash: trash,
    request: (vault) => trash
        ? server.trashWithKeys(vault, keys)
        : server.fetchWithKeys(vault, keys),
  );

  Future<Result<VaultKeyFetch, RecoverBullFailure>> _execute({
    required BackupSettings settings,
    required EncryptedVault vault,
    required bool trash,
    required Future<Result<VaultKeyFetch, RecoverBullFailure>> Function(
      EncryptedVault vault,
    )
    request,
  }) async {
    switch (await _monitoring.begin(settings, vault)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        final result = await request(vault);
        final recorded = switch (result) {
          Ok(value: final fetched) => await _monitoring.complete(
            value,
            observation: fetched.observation,
            trashed: trash,
          ),
          Err(:final failure) => await _monitoring.complete(
            value,
            lockout:
                failure is KeyServerFailure &&
                failure.kind == KeyServerFailureKind.locked,
          ),
        };
        // Failed reconciliation leaves the marker intact. An obtained key or
        // completed deletion remains successful even if metadata is unavailable.
        switch (recorded) {
          case Ok():
          case Err():
            return result;
        }
    }
  }
}
