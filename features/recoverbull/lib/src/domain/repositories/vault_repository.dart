import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show VaultKey;

import '../entities/encrypted_vault.dart';
import '../entities/vault_backup.dart';
import '../entities/vault_context.dart';
import '../entities/vault_passkey.dart';
import '../recoverbull_failure.dart';

abstract interface class VaultRepository {
  @useResult
  Result<EncryptedVault, RecoverBullFailure> parse(String document);

  String encode(EncryptedVault vault);

  @useResult
  Future<Result<VaultBackup, RecoverBullFailure>> create(VaultContext context);

  /// Seals a version 2 vault whose raw [backupId] is the file id and whose key
  /// stays the ordinary BIP85 key. [passkey] only binds the server envelope:
  /// no PRF output or server key ever enters this boundary.
  @useResult
  Future<Result<VaultBackup, RecoverBullFailure>> createPasskey(
    VaultContext context, {
    required List<int> backupId,
    required VaultPasskey passkey,
  });

  /// Stateless inspection: never imports a temporary secret.
  @useResult
  Future<Result<Fingerprint, RecoverBullFailure>> fingerprint(
    EncryptedVault vault,
    VaultKey key, {
    String passphrase = '',
  });

  /// Imports inside Secrets and returns only the stored public identity.
  @useResult
  Future<Result<Fingerprint, RecoverBullFailure>> restore(
    EncryptedVault vault,
    VaultKey key, {
    String passphrase = '',
    bool allowUnverified = false,
  });
}
