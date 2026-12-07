import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart';

import 'recoverbull_wallet_backups.dart';

/// Whether a secret has a tested backup, read from the one RecoverBull
/// projection shared by every network: a seed is the same seed on every
/// network, so the active network is not a parameter and one positive proof is
/// enough. Two backups are never required.
final class RecoverBullBackupVerification
    implements InventoryBackupVerification {
  final RecoverBullWalletBackups _backups;

  const RecoverBullBackupVerification({required this._backups});

  /// A positive proof wins; without one, an unreadable store means the state
  /// is unknown, never missing.
  @override
  Future<Result<BackupProof, SecretFailure>> verify(
    Fingerprint secret, {
    String? replacingWallet,
  }) async => switch (await _backups.projection(
    secret,
    excludingWalletId: replacingWallet,
  )) {
    Ok(:final value)
        when value.encryptedVaultTested || value.physicalBackupTested =>
      const Ok(BackupProof.verified),
    Ok() => const Ok(BackupProof.missing),
    Err() => const Err(BackupStateUnavailableFailure()),
  };
}
