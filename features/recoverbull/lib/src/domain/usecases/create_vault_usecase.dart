import 'package:primitives/primitives.dart';

import '../entities/vault_backup.dart';
import '../entities/vault_context.dart';
import '../entities/vault_passkey.dart';
import '../recoverbull_failure.dart';
import '../recoverbull_wallet_port.dart';
import '../repositories/vault_repository.dart';

final class CreateVaultUsecase {
  final VaultRepository _vaults;
  final RecoverBullWalletPort _wallets;

  const CreateVaultUsecase(this._vaults, this._wallets);

  Future<Result<VaultBackup, RecoverBullFailure>> execute({
    bool passphraseWarningAccepted = false,
  }) async {
    switch (await _context(passphraseWarningAccepted)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        return _vaults.create(value);
    }
  }

  /// Seals a version 2 vault bound to [passkey]. The raw [backupId] was drawn
  /// before the ceremony, never from the mnemonic, and becomes the file id.
  /// The wallet checks stay exactly those of [execute].
  Future<Result<VaultBackup, RecoverBullFailure>> executeWithPasskey({
    required List<int> backupId,
    required VaultPasskey passkey,
    bool passphraseWarningAccepted = false,
  }) async {
    switch (await _context(passphraseWarningAccepted)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        return _vaults.createPasskey(
          value,
          backupId: backupId,
          passkey: passkey,
        );
    }
  }

  Future<Result<VaultContext, RecoverBullFailure>> _context(
    bool passphraseWarningAccepted,
  ) async {
    switch (await _wallets.currentDefault()) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: null):
        return const Err(VaultWalletMissingFailure());
      case Ok(value: final context?):
        if (context.hasPassphrase && !passphraseWarningAccepted) {
          return const Err(VaultPassphraseAcknowledgementFailure());
        }
        return Ok(context);
    }
  }
}
