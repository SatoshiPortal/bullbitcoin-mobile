import 'dart:convert';

/// Persistence shape of the public passkey block inside a vault file.
///
/// Pure data: the domain value object is built by the mapper, which is where
/// validation happens.
final class VaultPasskeyModel {
  final String rpId;
  final List<int> credentialId;
  final List<int> prfSalt;

  const VaultPasskeyModel({
    required this.rpId,
    required this.credentialId,
    required this.prfSalt,
  });

  /// Reads the strict v1 block, or throws [FormatException] on anything else.
  factory VaultPasskeyModel.fromJson(Object? block) {
    if (block is! Map<String, dynamic> ||
        block.length != 4 ||
        block['version'] is! int ||
        block['version'] != version ||
        block['rp_id'] is! String ||
        block['credential_id'] is! String ||
        block['prf_salt'] is! String) {
      throw const FormatException('Invalid passkey metadata');
    }
    return VaultPasskeyModel(
      rpId: block['rp_id'] as String,
      credentialId: decodeBase64Url(block['credential_id'] as String),
      prfSalt: decodeBase64Url(block['prf_salt'] as String),
    );
  }

  static const version = 1;

  Map<String, dynamic> toJson() => {
    'version': version,
    'rp_id': rpId,
    'credential_id': encodeBase64Url(credentialId),
    'prf_salt': encodeBase64Url(prfSalt),
  };

  /// Unpadded base64url, as WebAuthn encodes credential IDs.
  static String encodeBase64Url(List<int> value) =>
      base64Url.encode(value).replaceAll('=', '');

  /// Rejects padding and any re-encoding that differs from [value], so the
  /// same bytes always have exactly one representation in a file.
  static List<int> decodeBase64Url(String value) {
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value)) {
      throw const FormatException('Invalid passkey encoding');
    }
    final decoded = base64Url.decode(base64Url.normalize(value));
    if (encodeBase64Url(decoded) != value) {
      throw const FormatException('Non-canonical passkey encoding');
    }
    return decoded;
  }
}
