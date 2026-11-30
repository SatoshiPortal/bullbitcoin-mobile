import 'package:recoverbull/recoverbull.dart'
    show RecoverBullException, canonicalRpId, encodeCredentialId;

/// The WebAuthn binding of a version 2 RecoverBull vault.
///
/// The passkey itself never reaches this package: this value only records the
/// canonical relying-party ID and the raw credential ID. Both are non-secret
/// root metadata of the vault file, carried beside the ciphertext and outside
/// the encrypted payload and its associated data. Validation and
/// canonicalization reuse the format library so there is exactly one set of
/// protocol rules.
final class VaultPasskey {
  /// Canonical lowercase ASCII DNS relying-party ID.
  final String rpId;

  /// Raw WebAuthn credential ID bytes, 1..1023 of them.
  final List<int> credentialId;

  factory VaultPasskey({
    required String rpId,
    required List<int> credentialId,
  }) {
    try {
      final canonical = canonicalRpId(rpId);
      final bytes = List<int>.unmodifiable(credentialId);
      // Canonical encoding rejects empty, oversized and malformed byte lists.
      encodeCredentialId(bytes);
      return VaultPasskey._(canonical, bytes);
    } on RecoverBullException catch (error) {
      throw ArgumentError(error.message);
    }
  }

  const VaultPasskey._(this.rpId, this.credentialId);

  /// The canonical unpadded base64url encoding written to the file.
  String get credentialIdBase64Url => encodeCredentialId(credentialId);

  @override
  bool operator ==(Object other) =>
      other is VaultPasskey &&
      other.rpId == rpId &&
      _sameBytes(other.credentialId, credentialId);

  @override
  int get hashCode => Object.hash(rpId, Object.hashAll(credentialId));
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
