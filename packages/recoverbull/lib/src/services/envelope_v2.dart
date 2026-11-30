import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:recoverbull/src/models/exceptions.dart';
import 'package:recoverbull/src/utils.dart';

/// AES-256-GCM envelopes of backup format version 2.
///
/// Both version 2 roles serialize exactly `nonce[12] || ciphertext || tag[16]`,
/// without padding and with the full 16-byte tag. `version: 2` fixes this
/// suite: there is no negotiation, no CBC detection and no fallback.
///
/// The two roles differ only in their key and additional authenticated data:
///
/// - file: key from [deriveFileKey] (`HKDF-SHA256` over the vault key, salted
///   with the raw backup id), AAD from [fileAad];
/// - server: the existing 32-byte `encryptionKey` directly, AAD from
///   [serverAad].
///
/// `created_at` and `path` are not authenticated: they are non-security
/// metadata, as in version 1.
class V2Envelope {
  /// Length of the random GCM nonce.
  static const nonceLength = 12;

  /// Length of the full GCM authentication tag, in bytes.
  static const tagLength = 16;

  /// Bytes a sealed envelope adds to its plaintext.
  static const overheadBytes = nonceLength + tagLength;

  /// Smallest accepted sealed file envelope: [minPlaintextBytes] plus
  /// [overheadBytes].
  static const minEnvelopeBytes = overheadBytes + minPlaintextBytes;

  /// Largest accepted sealed file envelope, matching the shared encrypted
  /// container cap.
  static const maxEnvelopeBytes = 1024 * 1024;

  /// Smallest accepted plaintext. GCM needs no block alignment.
  static const minPlaintextBytes = 1;

  /// Largest plaintext that fits in [maxEnvelopeBytes].
  static const maxPlaintextBytes = maxEnvelopeBytes - overheadBytes;

  /// Exact size of a server envelope wrapping the 32-byte vault key: 80
  /// standard Base64 characters.
  static const serverEnvelopeBytes = serverVaultKeyBytes + overheadBytes;

  /// Length of the vault key a server envelope carries.
  static const serverVaultKeyBytes = 32;

  /// Length of every AES-256-GCM key used by this package.
  static const keyLength = 32;

  /// Length of a raw backup id.
  static const backupIdLength = 32;

  static const _fileKeyInfo = 'bull/recoverbull/v2/vault-file/aes-256-gcm/key';
  static const _fileAadLabel = 'bull/recoverbull/v2/vault-file/aes-256-gcm/aad';
  static const _serverAadLabel =
      'bull/recoverbull/v2/server-envelope/aes-256-gcm/aad';

  /// Derives the file encryption key:
  /// `HKDF-SHA256(IKM=vaultKey, salt=raw backup id, info=file key label, L=32)`
  /// with RFC 5869 extract then expand.
  ///
  /// The raw vault key never encrypts the file directly: this separates the
  /// file from version 1 and from any other backup sealed with the same
  /// deterministic (BIP85) vault key. No extra salt is persisted, so the
  /// exported vault key plus the file's raw backup id remain sufficient for
  /// offline recovery.
  static List<int> deriveFileKey({
    required List<int> vaultKey,
    required List<int> backupId,
  }) {
    _validateKey(vaultKey, 'vault key');
    _validateBackupId(backupId);

    final derivator = HKDFKeyDerivator(SHA256Digest())
      ..init(
        HkdfParameters(
          Uint8List.fromList(vaultKey),
          keyLength,
          Uint8List.fromList(backupId),
          Uint8List.fromList(utf8.encode(_fileKeyInfo)),
        ),
      );
    final output = Uint8List(keyLength);
    derivator.deriveKey(null, 0, output, 0);
    return output;
  }

  /// AAD of a file envelope:
  /// `uint32be(46) || ASCII("bull/recoverbull/v2/vault-file/aes-256-gcm/aad")
  /// || raw backup id`, with no terminator and no version field.
  static List<int> fileAad(List<int> backupId) => _aad(_fileAadLabel, backupId);

  /// AAD of a server envelope:
  /// `uint32be(51) || ASCII("bull/recoverbull/v2/server-envelope/aes-256-gcm/aad")
  /// || raw backup id`, with no terminator and no version field.
  static List<int> serverAad(List<int> backupId) =>
      _aad(_serverAadLabel, backupId);

  /// Seals [plaintext] under [key] and [aad] with a fresh CSPRNG nonce.
  ///
  /// Every call draws a new [nonceLength]-byte `Random.secure()` nonce; a
  /// retry may resend the same sealed envelope, but re-encrypting always
  /// re-seals with a fresh nonce.
  static List<int> seal({
    required List<int> key,
    required List<int> plaintext,
    required List<int> aad,
  }) {
    return sealWithNonce(
      key: key,
      plaintext: plaintext,
      aad: aad,
      nonce: generateRandomBytes(length: nonceLength),
    );
  }

  /// Same as [seal], with the caller-supplied [nonce].
  ///
  /// This is the minimal seam the known-answer tests need to pin exact bytes.
  /// Production code always goes through [seal]: repeating a nonce under the
  /// same key breaks GCM confidentiality and authenticity.
  static List<int> sealWithNonce({
    required List<int> key,
    required List<int> plaintext,
    required List<int> aad,
    required List<int> nonce,
  }) {
    _validateKey(key, 'encryption key');
    _validateNonce(nonce);
    _validateAad(aad);
    _validatePlaintext(plaintext);

    final sealed = _process(
      forEncryption: true,
      key: key,
      nonce: nonce,
      aad: aad,
      input: plaintext,
      operation: 'sealing',
    );

    // [sealed] already ends with the tag: the envelope only prepends the
    // nonce to it.
    return Uint8List(nonceLength + sealed.length)
      ..setAll(0, nonce)
      ..setAll(nonceLength, sealed);
  }

  /// Opens and authenticates [envelope] under [key] and [aad].
  ///
  /// The envelope layout is checked before any cryptography, and the tag is
  /// verified before this method returns anything: on any failure it throws an
  /// [EncryptionException] and no plaintext is returned.
  static List<int> open({
    required List<int> key,
    required List<int> envelope,
    required List<int> aad,
  }) {
    _validateKey(key, 'encryption key');
    _validateAad(aad);
    _validateEnvelope(envelope);

    return _process(
      forEncryption: false,
      key: key,
      nonce: envelope.sublist(0, nonceLength),
      aad: aad,
      input: envelope.sublist(nonceLength),
      operation: 'opening',
    );
  }

  /// One-shot GCM over [input]: `nonce` authenticates with `aad`, and
  /// [GCMBlockCipher.process] verifies the tag before returning on open.
  static List<int> _process({
    required bool forEncryption,
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> input,
    required String operation,
  }) {
    try {
      final cipher = GCMBlockCipher(AESEngine())
        ..init(
          forEncryption,
          AEADParameters(
            KeyParameter(Uint8List.fromList(key)),
            tagLength * 8,
            Uint8List.fromList(nonce),
            Uint8List.fromList(aad),
          ),
        );
      return cipher.process(Uint8List.fromList(input));
    } catch (e) {
      throw EncryptionException('AES-256-GCM $operation failed', e);
    }
  }

  static List<int> _aad(String label, List<int> backupId) {
    _validateBackupId(backupId);
    final labelBytes = utf8.encode(label);
    return Uint8List(4 + labelBytes.length + backupId.length)
      ..setAll(0, _uint32be(labelBytes.length))
      ..setAll(4, labelBytes)
      ..setAll(4 + labelBytes.length, backupId);
  }

  static Uint8List _uint32be(int value) {
    return Uint8List(4)
      ..[0] = (value >> 24) & 0xff
      ..[1] = (value >> 16) & 0xff
      ..[2] = (value >> 8) & 0xff
      ..[3] = value & 0xff;
  }

  static void _validateKey(List<int> key, String name) {
    if (key.length != keyLength) {
      throw EncryptionException(
        'Invalid Key length',
        'Expected $keyLength bytes for the $name, got ${key.length}',
      );
    }
  }

  static void _validateNonce(List<int> nonce) {
    if (nonce.length != nonceLength) {
      throw EncryptionException(
        'Invalid nonce length',
        'Expected $nonceLength bytes, got ${nonce.length}',
      );
    }
  }

  static void _validateBackupId(List<int> backupId) {
    if (backupId.length != backupIdLength) {
      throw EncryptionException(
        'Invalid backup id length',
        'Expected $backupIdLength bytes, got ${backupId.length}',
      );
    }
  }

  static void _validateAad(List<int> aad) {
    if (aad.isEmpty) {
      throw EncryptionException('Invalid AAD', 'Expected a non-empty AAD');
    }
  }

  static void _validatePlaintext(List<int> plaintext) {
    if (plaintext.length < minPlaintextBytes ||
        plaintext.length > maxPlaintextBytes) {
      throw EncryptionException(
        'Invalid plaintext size',
        'Expected $minPlaintextBytes..$maxPlaintextBytes bytes, '
            'got ${plaintext.length}',
      );
    }
  }

  static void _validateEnvelope(List<int> envelope) {
    if (envelope.length < minEnvelopeBytes ||
        envelope.length > maxEnvelopeBytes) {
      throw EncryptionException(
        'Invalid encrypted data size',
        'Expected $minEnvelopeBytes..$maxEnvelopeBytes bytes, '
            'got ${envelope.length}',
      );
    }
  }
}
