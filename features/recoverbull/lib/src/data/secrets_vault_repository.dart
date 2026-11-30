import 'package:primitives/primitives.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:secrets/secrets.dart' as custody;

import '../domain/entities/encrypted_vault.dart';
import '../domain/entities/vault_backup.dart';
import '../domain/entities/vault_context.dart';
import '../domain/entities/vault_passkey.dart';
import '../domain/recoverbull_failure.dart';
import '../domain/repositories/vault_repository.dart';
import 'mappers/encrypted_vault_mapper.dart';

final class SecretsVaultRepository implements VaultRepository {
  final custody.Secrets _secrets;

  const SecretsVaultRepository(this._secrets);

  @override
  Result<EncryptedVault, RecoverBullFailure> parse(String document) {
    try {
      return Ok(EncryptedVaultMapper.parse(document));
    } on Exception {
      return const Err(VaultInvalidFailure());
    } on ArgumentError {
      // Entity validation is the boundary for an untrusted file's fields.
      return const Err(VaultInvalidFailure());
    }
  }

  @override
  String encode(EncryptedVault vault) =>
      EncryptedVaultMapper.fromEntity(vault).toFile();

  @override
  Future<Result<VaultBackup, RecoverBullFailure>> create(
    VaultContext context,
  ) async {
    final custody.Secret secret;
    switch (await _secrets.fetch(context.fingerprint)) {
      case Err(:final failure):
        return Err(_failure(failure));
      case Ok(:final value):
        secret = value;
    }
    if (!secret.info.isMnemonic) {
      return const Err(VaultUnsupportedSecretFailure());
    }
    final result = await secret.backup.recoverbull(
      metadata: {
        'masterFingerprint': context.fingerprint.hex,
        'isEncryptedVaultTested': false,
        'latestEncryptedBackup': null,
      },
    );
    return switch (result) {
      Err(:final failure) => Err(_failure(failure)),
      Ok(:final value) => parse(value.vault.json).map((vault) {
        log.fine('recoverbull vault sealed');
        return VaultBackup(vault: vault, key: value.key, context: context);
      }),
    };
  }

  @override
  Future<Result<VaultBackup, RecoverBullFailure>> createPasskey(
    VaultContext context, {
    required List<int> backupId,
    required VaultPasskey passkey,
  }) async {
    final custody.Secret secret;
    switch (await _secrets.fetch(context.fingerprint)) {
      case Err(:final failure):
        return Err(_failure(failure));
      case Ok(:final value):
        secret = value;
    }
    if (!secret.info.isMnemonic) {
      return const Err(VaultUnsupportedSecretFailure());
    }
    final result = await secret.backup.recoverbullPasskey(
      backupId: backupId,
      rpId: passkey.rpId,
      credentialId: passkey.credentialId,
      metadata: {
        'masterFingerprint': context.fingerprint.hex,
        'isEncryptedVaultTested': false,
        'latestEncryptedBackup': null,
      },
    );
    return switch (result) {
      Err(:final failure) => Err(_failure(failure)),
      Ok(:final value) => parse(value.vault.json).map((vault) {
        log.fine('recoverbull passkey vault sealed');
        return VaultBackup(vault: vault, key: value.key, context: context);
      }),
    };
  }

  @override
  Future<Result<Fingerprint, RecoverBullFailure>> fingerprint(
    EncryptedVault vault,
    custody.VaultKey key, {
    String passphrase = '',
  }) async =>
      (await _secrets.recoverbull.fingerprint(
            vault: custody.EncryptedVault(json: encode(vault)),
            key: key,
            passphrase: passphrase,
          ))
          .map((fingerprint) {
            log.fine('recoverbull vault inspected');
            return fingerprint;
          })
          .mapErr(_decryptFailure);

  @override
  Future<Result<Fingerprint, RecoverBullFailure>> restore(
    EncryptedVault vault,
    custody.VaultKey key, {
    String passphrase = '',
    bool allowUnverified = false,
  }) async =>
      (await _secrets.recoverbull.restore(
            vault: custody.EncryptedVault(json: encode(vault)),
            key: key,
            passphrase: passphrase,
            allowUnverified: allowUnverified,
          ))
          .map((restored) {
            log.fine('recoverbull vault imported');
            return restored.secret.id;
          })
          .mapErr(_decryptFailure);

  /// With a key supplied, an unreadable vault means the key does not open it.
  static RecoverBullFailure _decryptFailure(custody.SecretFailure failure) =>
      failure is custody.InvalidVaultFailure
      ? const VaultDecryptionFailure()
      : _failure(failure);

  static RecoverBullFailure _failure(custody.SecretFailure failure) =>
      switch (failure) {
        custody.KeystoreLockedFailure() => const VaultKeystoreLockedFailure(),
        custody.SecretNotFoundFailure() => const VaultSecretMissingFailure(),
        custody.FetchSecretFailure() ||
        custody.StoreSecretFailure() => const VaultStorageFailure(),
        custody.VaultIdentityMismatchFailure() =>
          const VaultPassphraseRequiredFailure(),
        custody.InvalidVaultFailure() => const VaultInvalidFailure(),
        custody.MnemonicRequiredFailure() =>
          const VaultUnsupportedSecretFailure(),
        _ => const RecoverBullUnexpectedFailure(),
      };
}
