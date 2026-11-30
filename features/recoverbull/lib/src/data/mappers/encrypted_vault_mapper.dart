import 'package:convert/convert.dart' as convert;

import '../../domain/entities/encrypted_vault.dart';
import '../../domain/entities/vault_passkey.dart';
import '../models/encrypted_vault_model.dart';

final class EncryptedVaultMapper {
  static EncryptedVault toEntity(EncryptedVaultModel model) {
    final createdAt = DateTime.fromMillisecondsSinceEpoch(model.createdAt);
    final passwordSalt = model.salt;
    if (passwordSalt != null) {
      return EncryptedVault(
        id: convert.hex.encode(model.id),
        salt: convert.hex.encode(passwordSalt),
        ciphertext: model.ciphertext,
        createdAt: createdAt,
        derivationPath: model.path,
      );
    }
    final relyingParty = model.rpId;
    final credential = model.credentialId;
    if (relyingParty == null || credential == null) {
      throw ArgumentError('Invalid vault model');
    }
    return EncryptedVault.passkey(
      id: convert.hex.encode(model.id),
      passkey: VaultPasskey(rpId: relyingParty, credentialId: credential),
      ciphertext: model.ciphertext,
      createdAt: createdAt,
      derivationPath: model.path,
    );
  }

  static EncryptedVaultModel fromEntity(EncryptedVault vault) {
    final createdAt = vault.createdAt.millisecondsSinceEpoch;
    final passwordSalt = vault.salt;
    if (passwordSalt != null) {
      return EncryptedVaultModel.v1(
        createdAt: createdAt,
        id: convert.hex.decode(vault.id),
        ciphertext: vault.ciphertext,
        salt: convert.hex.decode(passwordSalt),
        path: vault.derivationPath,
      );
    }
    final passkey = vault.passkey;
    if (passkey == null) {
      throw ArgumentError('Invalid vault');
    }
    return EncryptedVaultModel.passkey(
      createdAt: createdAt,
      id: convert.hex.decode(vault.id),
      ciphertext: vault.ciphertext,
      rpId: passkey.rpId,
      credentialId: passkey.credentialId,
      path: vault.derivationPath,
    );
  }

  static EncryptedVault parse(String file) =>
      toEntity(EncryptedVaultModel.fromFile(file));
}
