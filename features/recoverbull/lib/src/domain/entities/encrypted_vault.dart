import 'package:recoverbull/recoverbull.dart' show PasskeyBackup;

import 'vault_passkey.dart';

/// A validated encrypted vault. Wire encoding belongs to the data layer.
///
/// Two formats share this entity and never coexist. The default constructor
/// builds the password-derived version 1 vault, identified by [salt]; the
/// [EncryptedVault.passkey] constructor builds the version 2 vault bound to a
/// [passkey]. Both constructors stay explicit so neither credential can be
/// absent or supplied twice.
final class EncryptedVault {
  static const maxCiphertextBytes = 1024 * 1024;
  static const _v1MinCiphertextBytes = 64;
  static const _v1OverheadBytes = 48;

  final String id;
  final List<int> ciphertext;
  final DateTime createdAt;
  final String? derivationPath;
  final String? _salt;
  final VaultPasskey? _passkey;

  EncryptedVault({
    required String id,
    required String salt,
    required List<int> ciphertext,
    required DateTime createdAt,
    String? derivationPath,
  }) : this._(
         id: id,
         salt: salt,
         passkey: null,
         ciphertext: ciphertext,
         createdAt: createdAt,
         derivationPath: derivationPath,
       );

  EncryptedVault.passkey({
    required String id,
    required VaultPasskey passkey,
    required List<int> ciphertext,
    required DateTime createdAt,
    String? derivationPath,
  }) : this._(
         id: id,
         salt: null,
         passkey: passkey,
         ciphertext: ciphertext,
         createdAt: createdAt,
         derivationPath: derivationPath,
       );

  EncryptedVault._({
    required String id,
    required String? salt,
    required this._passkey,
    required List<int> ciphertext,
    required this.createdAt,
    this.derivationPath,
  }) : id = id.toLowerCase(),
       _salt = salt?.toLowerCase(),
       ciphertext = List.unmodifiable(ciphertext) {
    if ((_salt == null) == (_passkey == null)) {
      throw ArgumentError('A vault carries exactly one credential');
    }
    if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(id)) {
      throw ArgumentError('Invalid vault identifier');
    }
    final passwordSalt = _salt;
    if (passwordSalt != null &&
        !RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(passwordSalt)) {
      throw ArgumentError('Invalid vault salt');
    }
    if (ciphertext.any((byte) => byte < 0 || byte > 255)) {
      throw ArgumentError('Invalid encrypted data size');
    }
    if (passwordSalt != null) {
      // Version 1 layout: 16-byte nonce, block-aligned AES-CBC/PKCS7
      // ciphertext and 32-byte HMAC.
      if (ciphertext.length < _v1MinCiphertextBytes ||
          ciphertext.length > maxCiphertextBytes ||
          (ciphertext.length - _v1OverheadBytes) % 16 != 0) {
        throw ArgumentError('Invalid encrypted data size');
      }
    } else if (ciphertext.length < PasskeyBackup.minCiphertextBytes ||
        ciphertext.length > maxCiphertextBytes) {
      // Version 2 layout: AES-256-GCM with no block alignment.
      throw ArgumentError('Invalid encrypted data size');
    }
  }

  /// Whether this vault is the passkey-bound version 2 format.
  bool get isPasskey => _passkey != null;

  /// The version 1 password-derivation salt, hex encoded, or null for a
  /// version 2 vault.
  String? get salt => _salt;

  /// The version 2 passkey binding, or null for a version 1 vault.
  VaultPasskey? get passkey => _passkey;

  String get filename =>
      '${createdAt.toIso8601String().substring(0, 10)}_encrypted_vault.json';
}
