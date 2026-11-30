import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:recoverbull/recoverbull.dart';

/// A caller-owned pair of 32-byte keys derived from a passkey's PRF output.
///
/// Both lists are mutable so the caller can zeroize them once the key server
/// request is done: `keys.authenticationKey.fillRange(0, 32, 0)`.
typedef BackupKeys = ({List<int> authenticationKey, List<int> encryptionKey});

/// Deterministic RecoverBull v2 key derivation from a WebAuthn PRF result.
///
/// The protocol binds the format version, the relying-party ID, the raw
/// credential ID and the raw backup id into two HKDF-SHA256 outputs. It
/// deliberately excludes the timestamp, path and ciphertext, so a backup can
/// be re-encrypted or re-pathed without changing server credentials.
class PasskeyDerivation {
  static const keyLength = 32;

  static const _prfSaltLabel = 'bull/recoverbull/prf/v2';
  static const _hkdfSalt = 'bull/recoverbull/hkdf/v2';
  static const _authenticationLabel = 'bull/recoverbull/authentication/v2';
  static const _encryptionLabel = 'bull/recoverbull/encryption/v2';
  static const _formatVersion = PasskeyBackup.formatVersion;

  /// Deterministic WebAuthn `prf.eval.first` salt for [backupId]:
  /// `SHA256(UTF8("bull/recoverbull/prf/v2") || 0x00 || raw backup id)`.
  ///
  /// The caller passes the returned 32 bytes as the PRF salt; the platform
  /// returns 32 bytes, which [deriveKeys] requires exactly.
  static List<int> prfSalt({required List<int> backupId}) {
    _requireLength(backupId, 'Backup id');
    final input = <int>[...utf8.encode(_prfSaltLabel), 0, ...backupId];
    return SHA256Digest().process(Uint8List.fromList(input));
  }

  /// Derives the authentication and encryption keys from [prfOutput].
  ///
  /// [prfOutput] must be exactly the 32 bytes returned by WebAuthn's
  /// `prf.eval.first`; shorter or longer results are rejected rather than
  /// truncated. [rpId] is canonicalized exactly like [PasskeyBackup.rpId]
  /// before it is bound into the HKDF info.
  static BackupKeys deriveKeys({
    required List<int> prfOutput,
    required String rpId,
    required List<int> credentialId,
    required List<int> backupId,
  }) {
    _requireLength(prfOutput, 'PRF output');
    _requireLength(backupId, 'Backup id');
    if (credentialId.isEmpty || credentialId.length > maxCredentialIdBytes) {
      throw RecoverBullException(
        'Credential id must have 1 to $maxCredentialIdBytes bytes',
      );
    }
    final canonical = canonicalRpId(rpId);

    // RFC 5869 extract runs once; each label then expands from the same PRK.
    final prk = HKDFKeyDerivator(SHA256Digest())
        .extract(
          Uint8List.fromList(utf8.encode(_hkdfSalt)),
          Uint8List.fromList(prfOutput),
        )
        .key;
    try {
      return (
        authenticationKey: _expand(
          prk,
          _info(
            label: _authenticationLabel,
            rpId: canonical,
            credentialId: credentialId,
            backupId: backupId,
          ),
        ),
        encryptionKey: _expand(
          prk,
          _info(
            label: _encryptionLabel,
            rpId: canonical,
            credentialId: credentialId,
            backupId: backupId,
          ),
        ),
      );
    } finally {
      // The PRK is ours alone: wipe it as soon as both keys exist. The
      // caller's PRF output and the returned keys are left untouched.
      prk.fillRange(0, prk.length, 0);
    }
  }

  static List<int> _expand(Uint8List prk, Uint8List info) {
    // PointyCastle 3.9.1 treats a non-null deriveKey input as additional
    // info, not as IKM, and retains expand state on the instance. Extract is
    // already done, so a fresh derivator per label with skipExtract keeps the
    // RFC 5869 expansion exact.
    final derivator = HKDFKeyDerivator(SHA256Digest())
      ..init(HkdfParameters(prk, keyLength, null, info, true));
    final output = Uint8List(keyLength);
    derivator.deriveKey(null, 0, output, 0);
    return output;
  }

  static Uint8List _info({
    required String label,
    required String rpId,
    required List<int> credentialId,
    required List<int> backupId,
  }) {
    final builder = BytesBuilder(copy: false);
    void lengthPrefixed(List<int> value) {
      builder
        ..add(_uint32be(value.length))
        ..add(value);
    }

    lengthPrefixed(utf8.encode(label));
    builder.add(_uint32be(_formatVersion));
    lengthPrefixed(utf8.encode(rpId));
    lengthPrefixed(credentialId);
    lengthPrefixed(backupId);
    return builder.toBytes();
  }

  static Uint8List _uint32be(int value) {
    final bytes = Uint8List(4);
    bytes[0] = (value >> 24) & 0xff;
    bytes[1] = (value >> 16) & 0xff;
    bytes[2] = (value >> 8) & 0xff;
    bytes[3] = value & 0xff;
    return bytes;
  }

  static void _requireLength(List<int> value, String name) {
    if (value.length != keyLength) {
      throw RecoverBullException('$name must be exactly $keyLength bytes');
    }
  }
}
