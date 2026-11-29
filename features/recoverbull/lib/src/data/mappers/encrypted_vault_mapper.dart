import 'package:convert/convert.dart' as convert;

import '../../domain/entities/encrypted_vault.dart';
import '../../domain/entities/vault_passkey.dart';
import '../models/encrypted_vault_model.dart';
import '../models/vault_passkey_model.dart';

final class EncryptedVaultMapper {
  static EncryptedVault toEntity(EncryptedVaultModel model) => EncryptedVault(
    id: convert.hex.encode(model.id),
    salt: convert.hex.encode(model.salt),
    ciphertext: model.ciphertext,
    createdAt: DateTime.fromMillisecondsSinceEpoch(model.createdAt),
    derivationPath: model.path,
    passkey: switch (model.passkey) {
      final VaultPasskeyModel passkey => _passkey(passkey),
      null => null,
    },
  );

  /// A decodable block may still be invalid; a bad file must stay a file
  /// error, never an unhandled argument error on the picker path.
  static VaultPasskey _passkey(VaultPasskeyModel passkey) {
    try {
      return VaultPasskey(
        rpId: passkey.rpId,
        credentialId: passkey.credentialId,
        prfSalt: passkey.prfSalt,
      );
    } on ArgumentError {
      throw const FormatException('Invalid passkey metadata');
    }
  }

  static EncryptedVaultModel fromEntity(EncryptedVault vault) =>
      EncryptedVaultModel(
        createdAt: vault.createdAt.millisecondsSinceEpoch,
        id: convert.hex.decode(vault.id),
        salt: convert.hex.decode(vault.salt),
        ciphertext: vault.ciphertext,
        path: vault.derivationPath,
        passkey: switch (vault.passkey) {
          final VaultPasskey passkey => VaultPasskeyModel(
            rpId: passkey.rpId,
            credentialId: passkey.credentialId,
            prfSalt: passkey.prfSalt,
          ),
          null => null,
        },
      );
  static EncryptedVault parse(String file) =>
      toEntity(EncryptedVaultModel.fromFile(file));
}
