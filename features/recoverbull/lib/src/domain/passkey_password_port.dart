import 'dart:typed_data';

import 'entities/encrypted_vault.dart';

/// Derives the short-lived key-server password from the passkey PRF and every
/// public field of the vault it protects.
abstract interface class PasskeyPasswordPort {
  /// The caller owns [prf] and erases it after this returns.
  String derive(Uint8List prf, EncryptedVault vault);
}
