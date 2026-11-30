import 'dart:convert';

import 'package:hex/hex.dart';
import 'package:recoverbull/src/models/exceptions.dart';
import 'package:recoverbull/src/passkey.dart';
import 'package:recoverbull/src/services/envelope_v2.dart';

/// Shared read-only view over an encrypted RecoverBull backup, whichever
/// format version carries it.
///
/// Sealed so the only implementations are the versioned containers in this
/// library: [BullBackup] for version 1 and [PasskeyBackup] for version 2.
/// [BackupContainer.fromMap] and [BackupContainer.fromJson] dispatch on the
/// root `version` field, and [BackupContainer.isValid] accepts either format.
sealed class BackupContainer {
  /// Maximum UTF-8 encoded JSON accepted for a backup.
  static const maxJsonBytes = 2 * 1024 * 1024;

  /// Maximum encoded container size: `nonce || ciphertext || tag or HMAC`.
  static const maxCiphertextBytes = 1024 * 1024;

  /// Conservative maximum plaintext shared by both formats.
  ///
  /// The version 1 AES-CBC/PKCS7 layout adds a whole padding block even when
  /// the plaintext is aligned, on top of its 16-byte nonce and 32-byte HMAC,
  /// so it fits less than version 2: [PasskeyBackup.maxPlaintextBytes] is the
  /// exact version 2 bound.
  static const maxPlaintextBytes = maxCiphertextBytes - 16 - 32 - 16;

  /// Unix timestamp in milliseconds when the backup was created.
  int get createdAt;

  /// Raw 32-byte unique id for the backup.
  List<int> get id;

  /// Base64 encoded nonce + ciphertext + HMAC.
  List<int> get ciphertext;

  /// The BIP85 derivation path of the backup key, when recorded.
  String? get path;

  /// Parses either format, dispatching on the root `version` field.
  factory BackupContainer.fromMap(Map<String, dynamic> map) {
    final version = map['version'];
    if (version is int && version == PasskeyBackup.formatVersion) {
      return PasskeyBackup.fromMap(map);
    }
    return BullBackup.fromMap(map);
  }

  /// Parses either format from JSON text.
  factory BackupContainer.fromJson(String json) {
    try {
      if (utf8.encode(json).length > maxJsonBytes) {
        throw RecoverBullException('Backup JSON exceeds $maxJsonBytes bytes');
      }
      final map = jsonDecode(json);
      if (map is! Map<String, dynamic>) {
        throw RecoverBullException('Backup JSON must be an object');
      }
      return BackupContainer.fromMap(map);
    } catch (e) {
      throw RecoverBullException('Invalid backup data format: ${e.toString()}');
    }
  }

  /// Converts this container back to its versioned map.
  Map<String, dynamic> toMap();

  /// Serializes this container to JSON text.
  String toJson();

  /// Whether [input] parses as either supported format version.
  static bool isValid(String input) {
    try {
      BackupContainer.fromJson(input);
      return true;
    } catch (_) {
      return false;
    }
  }
}

// Represents data associated with an encrypted backup.
class BullBackup implements BackupContainer {
  /// Maximum UTF-8 encoded JSON accepted for a backup.
  static const maxJsonBytes = BackupContainer.maxJsonBytes;

  /// Maximum encoded nonce + ciphertext + HMAC container size.
  static const maxCiphertextBytes = BackupContainer.maxCiphertextBytes;

  /// Maximum plaintext that fits in [maxCiphertextBytes]. AES-CBC/PKCS7 adds
  /// one 16-byte padding block even when the plaintext is block-aligned.
  static const maxPlaintextBytes = BackupContainer.maxPlaintextBytes;

  /// Unix timestamp in milliseconds when the backup was created.
  @override
  final int createdAt;

  /// Raw 32-byte unique id for the backup. Hex encoded in JSON.
  @override
  final List<int> id;

  /// Base64 encoded nonce + ciphertext + HMAC.
  @override
  final List<int> ciphertext;

  /// Hex encoded salt used for password key derivation (Argon2).
  final List<int> salt;

  /// Can be used to store the BIP85 derivation path of the backup key
  @override
  final String? path;

  /// Creates a new [BullBackup] instance.
  const BullBackup({
    required this.createdAt,
    required this.id,
    required this.ciphertext,
    required this.salt,
    this.path,
  });

  factory BullBackup.fromMap(Map<String, dynamic> map) {
    final version = map['version'];
    if (version != null && version != 1) {
      throw RecoverBullException('Unsupported backup format version');
    }
    // Version 1 is password-derived: a passkey block means the obsolete
    // v1+passkey hybrid, which is rejected instead of silently downgraded.
    if (map.containsKey('passkey')) {
      throw RecoverBullException(
        'Passkey metadata requires backup format version 2',
      );
    }

    final createdAt = map['created_at'];
    if (createdAt is! num) {
      throw RecoverBullException('Invalid created_at type');
    }

    final idValue = map['id'];
    if (idValue is! String) {
      throw RecoverBullException('Invalid backup id type');
    }
    final id = HEX.decode(idValue);
    if (id.length != 32) {
      throw RecoverBullException('Backup id must be 32 bytes');
    }

    final saltValue = map['salt'];
    if (saltValue is! String) {
      throw RecoverBullException('Invalid backup salt type');
    }
    final salt = HEX.decode(saltValue);
    if (salt.length != 16) {
      throw RecoverBullException('Backup salt must be 16 bytes');
    }

    final ciphertext = _decodeCiphertext(map['ciphertext']);

    final pathValue = map['path'];
    if (pathValue != null && pathValue is! String) {
      throw RecoverBullException('Invalid backup path type');
    }

    return BullBackup(
      createdAt: createdAt.toInt(),
      id: id,
      ciphertext: ciphertext,
      salt: salt,
      path: pathValue as String?,
    );
  }

  factory BullBackup.fromJson(String json) {
    try {
      if (utf8.encode(json).length > maxJsonBytes) {
        throw RecoverBullException('Backup JSON exceeds $maxJsonBytes bytes');
      }
      final map = jsonDecode(json);
      if (map is! Map<String, dynamic>) {
        throw RecoverBullException('Backup JSON must be an object');
      }
      return BullBackup.fromMap(map);
    } catch (e) {
      throw RecoverBullException('Invalid backup data format: ${e.toString()}');
    }
  }

  /// Converts this [BullBackup] instance to a map.
  @override
  Map<String, dynamic> toMap() {
    return {
      'version': 1,
      'created_at': createdAt,
      'id': HEX.encode(id),
      'ciphertext': base64.encode(ciphertext),
      'salt': HEX.encode(salt),
      'path': path,
    };
  }

  /// Converts this [BullBackup] instance to a JSON string.
  @override
  String toJson() => jsonEncode(toMap());

  static bool isValid(String input) {
    try {
      BullBackup.fromJson(input);
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// An encrypted backup carried by a WebAuthn passkey instead of a password.
///
/// The vault is encrypted with a 32-byte backup key, and the passkey-derived
/// authentication and encryption keys protect that backup key on the key
/// server. There is no password salt and no `prf_salt` field: the PRF salt is
/// derived deterministically from the backup id, so this container carries
/// only the id, the ciphertext, the optional path, and the passkey metadata.
///
/// The ciphertext is an AES-256-GCM envelope (`nonce || ciphertext || tag`)
/// sealed with a per-file key derived from the vault key and the raw backup id,
/// not with the vault key itself.
class PasskeyBackup implements BackupContainer {
  /// The root `version` value of this format.
  static const formatVersion = 2;

  /// Smallest accepted sealed file envelope: one plaintext byte plus the
  /// 12-byte nonce and 16-byte GCM tag.
  static const minCiphertextBytes = V2Envelope.minEnvelopeBytes;

  /// Largest accepted sealed file envelope.
  static const maxCiphertextBytes = V2Envelope.maxEnvelopeBytes;

  /// Largest plaintext that fits in [maxCiphertextBytes]. GCM adds no
  /// padding, so this is the remaining room once the nonce and tag are
  /// accounted for.
  static const maxPlaintextBytes = V2Envelope.maxPlaintextBytes;

  /// Unix timestamp in milliseconds when the backup was created.
  @override
  final int createdAt;

  /// Raw 32-byte unique id for the backup. Hex encoded in JSON.
  @override
  final List<int> id;

  /// Base64 encoded AES-256-GCM envelope: nonce, ciphertext and tag.
  @override
  final List<int> ciphertext;

  /// Can be used to store the BIP85 derivation path of the backup key
  @override
  final String? path;

  /// Canonical (lowercase ASCII DNS) relying-party ID of the passkey.
  final String rpId;

  /// Raw WebAuthn credential ID bytes, 1..1023 of them.
  final List<int> credentialId;

  PasskeyBackup._({
    required this.createdAt,
    required this.id,
    required this.ciphertext,
    required this.path,
    required this.rpId,
    required this.credentialId,
  });

  /// Creates an explicit version 2 container.
  ///
  /// [createdAt] is non-negative epoch milliseconds, [id] must be exactly 32
  /// raw bytes, [ciphertext] must be a sealed file envelope between
  /// [minCiphertextBytes] and [maxCiphertextBytes] bytes, [rpId] must be a
  /// valid relying-party domain, and [credentialId] must be 1..1023 raw bytes.
  /// Use `RecoverBull.createPasskeyBackup` to build one from a plaintext
  /// secret.
  factory PasskeyBackup({
    required int createdAt,
    required List<int> id,
    required List<int> ciphertext,
    String? path,
    required String rpId,
    required List<int> credentialId,
  }) {
    if (createdAt < 0) {
      throw RecoverBullException(
        'Backup created_at must be non-negative epoch milliseconds',
      );
    }
    if (id.length != 32) {
      throw RecoverBullException('Backup id must be 32 bytes');
    }
    _checkV2CiphertextSize(ciphertext);
    if (credentialId.isEmpty || credentialId.length > maxCredentialIdBytes) {
      throw RecoverBullException(
        'Credential id must have 1 to $maxCredentialIdBytes bytes',
      );
    }

    return PasskeyBackup._(
      createdAt: createdAt,
      id: id,
      ciphertext: ciphertext,
      path: path,
      rpId: canonicalRpId(rpId),
      credentialId: credentialId,
    );
  }

  factory PasskeyBackup.fromMap(Map<String, dynamic> map) {
    final version = map['version'];
    if (version is! int || version != formatVersion) {
      throw RecoverBullException('Unsupported backup format version');
    }
    // Version 2 derives its keys from a passkey: a password salt or a stored
    // PRF salt would change the derivation input, so both are rejected even
    // when null rather than being ignored.
    for (final forbidden in const ['salt', 'prf_salt']) {
      if (map.containsKey(forbidden)) {
        throw RecoverBullException(
          'Backup format version $formatVersion must not contain $forbidden',
        );
      }
    }

    final createdAt = map['created_at'];
    if (createdAt is! int || createdAt < 0) {
      throw RecoverBullException(
        'Invalid created_at type for backup format version $formatVersion',
      );
    }

    final idValue = map['id'];
    if (idValue is! String) {
      throw RecoverBullException('Invalid backup id type');
    }
    if (!_backupIdPattern.hasMatch(idValue)) {
      throw RecoverBullException('Backup id must be exactly 64 hex characters');
    }
    final id = _decodeHex(idValue);
    if (id.length != 32) {
      throw RecoverBullException('Backup id must be 32 bytes');
    }

    final ciphertext = _decodeV2Ciphertext(map['ciphertext']);

    final pathValue = map['path'];
    if (pathValue != null && pathValue is! String) {
      throw RecoverBullException('Invalid backup path type');
    }

    final passkeyValue = map['passkey'];
    if (passkeyValue is! Map<String, dynamic> ||
        passkeyValue.length != 2 ||
        !passkeyValue.containsKey('rp_id') ||
        !passkeyValue.containsKey('credential_id')) {
      throw RecoverBullException(
        'Passkey metadata must contain exactly rp_id and credential_id',
      );
    }
    final rpValue = passkeyValue['rp_id'];
    if (rpValue is! String) {
      throw RecoverBullException('Invalid passkey rp_id type');
    }
    final credentialValue = passkeyValue['credential_id'];
    if (credentialValue is! String) {
      throw RecoverBullException('Invalid passkey credential_id type');
    }

    return PasskeyBackup(
      createdAt: createdAt,
      id: id,
      ciphertext: ciphertext,
      path: pathValue as String?,
      rpId: rpValue,
      credentialId: decodeCredentialId(credentialValue),
    );
  }

  factory PasskeyBackup.fromJson(String json) {
    try {
      if (utf8.encode(json).length > BackupContainer.maxJsonBytes) {
        throw RecoverBullException(
          'Backup JSON exceeds ${BackupContainer.maxJsonBytes} bytes',
        );
      }
      final map = jsonDecode(json);
      if (map is! Map<String, dynamic>) {
        throw RecoverBullException('Backup JSON must be an object');
      }
      return PasskeyBackup.fromMap(map);
    } catch (e) {
      throw RecoverBullException('Invalid backup data format: ${e.toString()}');
    }
  }

  /// The canonical unpadded base64url encoding of [credentialId].
  String get credentialIdBase64Url => encodeCredentialId(credentialId);

  /// Converts this [PasskeyBackup] instance to a map, in the canonical field
  /// order `version`, `created_at`, `id`, `ciphertext`, `path`, `passkey`.
  @override
  Map<String, dynamic> toMap() {
    return {
      'version': formatVersion,
      'created_at': createdAt,
      'id': HEX.encode(id),
      'ciphertext': base64.encode(ciphertext),
      'path': path,
      'passkey': {'rp_id': rpId, 'credential_id': credentialIdBase64Url},
    };
  }

  /// Converts this [PasskeyBackup] instance to a JSON string.
  @override
  String toJson() => jsonEncode(toMap());
}

List<int> _decodeHex(String value) {
  try {
    return HEX.decode(value);
  } catch (_) {
    throw RecoverBullException('Invalid hex value');
  }
}

final _backupIdPattern = RegExp(r'^[0-9a-fA-F]{64}$');

List<int> _decodeV2Ciphertext(Object? value) {
  if (value is! String) {
    throw RecoverBullException('Invalid ciphertext type');
  }
  final List<int> ciphertext;
  try {
    ciphertext = base64.decode(value);
  } on FormatException catch (e) {
    throw RecoverBullException('Invalid ciphertext encoding: ${e.message}');
  }
  _checkV2CiphertextSize(ciphertext);
  return ciphertext;
}

List<int> _decodeCiphertext(Object? value) {
  if (value is! String) {
    throw RecoverBullException('Invalid ciphertext type');
  }
  final ciphertext = base64.decode(value);
  _checkCbcCiphertextSize(ciphertext);
  return ciphertext;
}

/// Version 1 layout: 16-byte nonce, block-aligned AES-CBC/PKCS7 ciphertext,
/// 32-byte HMAC.
void _checkCbcCiphertextSize(List<int> ciphertext) {
  if (ciphertext.length < 16 + 16 + 32 ||
      ciphertext.length > BackupContainer.maxCiphertextBytes ||
      (ciphertext.length - 16 - 32) % 16 != 0) {
    throw RecoverBullException('Invalid encrypted data size');
  }
}

/// Version 2 layout: AES-256-GCM envelope of 12-byte nonce, ciphertext,
/// 16-byte tag. No block alignment and no padding rule exist.
void _checkV2CiphertextSize(List<int> ciphertext) {
  if (ciphertext.length < PasskeyBackup.minCiphertextBytes ||
      ciphertext.length > PasskeyBackup.maxCiphertextBytes) {
    throw RecoverBullException('Invalid encrypted data size');
  }
}
