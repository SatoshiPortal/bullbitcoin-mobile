import 'package:recoverbull/recoverbull.dart' show PasskeyDerivation;

/// The transient passkey-derived keys that protect the server copy of a vault
/// key.
///
/// The authentication key is sent to the key server; the encryption key wraps
/// the vault key in the server envelope. Both are unmodifiable copies so a
/// caller cannot change the bytes after handing them over, and this package
/// never persists, logs or caches them. The type is domain-owned so the
/// key-server boundary does not expose a format-library record.
final class PasskeyServerKeys {
  final List<int> authenticationKey;
  final List<int> encryptionKey;

  PasskeyServerKeys({
    required List<int> authenticationKey,
    required List<int> encryptionKey,
  }) : authenticationKey = _copy(authenticationKey, 'authentication key'),
       encryptionKey = _copy(encryptionKey, 'encryption key');

  static List<int> _copy(List<int> value, String name) {
    if (value.length != PasskeyDerivation.keyLength) {
      throw ArgumentError(
        'The $name must be ${PasskeyDerivation.keyLength} bytes',
      );
    }
    return List<int>.unmodifiable(value);
  }

  @override
  bool operator ==(Object other) =>
      other is PasskeyServerKeys &&
      _sameBytes(other.authenticationKey, authenticationKey) &&
      _sameBytes(other.encryptionKey, encryptionKey);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(authenticationKey),
    Object.hashAll(encryptionKey),
  );
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
