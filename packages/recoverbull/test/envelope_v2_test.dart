import 'dart:convert';

import 'package:hex/hex.dart';
import 'package:recoverbull/recoverbull.dart';
import 'package:recoverbull/src/services/envelope_v2.dart';
import 'package:test/test.dart';

// Independent AES-256-GCM known-answer fixture. The vault key, backup id,
// encryption key and nonce are the reviewed ones of the RecoverBull v2
// protocol; the derived file key, both AAD encodings and both sealed envelopes
// were recomputed outside this package (Python `hashlib`/`hmac` and
// `cryptography`) and matched byte for byte.
const _backupIdHex =
    '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';
const _vaultKeyHex =
    '606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f';
const _encryptionKeyHex =
    '3d14d910429a51282a9a9f4506885a65ec6af3510ca4c7a8b3387cc847d2eb1c';
const _nonceHex = '000102030405060708090a0b';
const _fileKeyHex =
    '1c73e09b3d397d6ad99e5b5c4aa4f432b25f6c5ce0c4740d69f0fe6c7f5bf720';
const _filePlaintext = '{"mnemonic":["abandon"],"mnemonicLanguage":"english"}';
const _fileEnvelopeHex =
    '000102030405060708090a0bac1498e3fd8b63e5c51a854450f0d8d0c81fa29d49ba3bcbe9bac62f9fa92f24fe9e4ebf443853065b4d651d86ade932aae7e8c93f9f8002d3a61bd3b712fb6bca7f47c3ad';
const _serverEnvelopeHex =
    '000102030405060708090a0bca4b4a357f2492008719dcaf3da10f3a64fc1066265528a0d87a361db548ad48679227c82d1154d40f937e8d8077eb06';

// `uint32be(46) || ASCII("bull/recoverbull/v2/vault-file/aes-256-gcm/aad")
// || raw backup id`, and the same for the 51-byte server label. Both labels
// are pinned here as hex so a rename cannot silently change the AAD.
const _fileAadHex =
    '0000002e62756c6c2f7265636f76657262756c6c2f76322f7661756c742d66696c652f6165732d3235362d67636d2f616164000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';
const _serverAadHex =
    '0000003362756c6c2f7265636f76657262756c6c2f76322f7365727665722d656e76656c6f70652f6165732d3235362d67636d2f616164000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';

void main() {
  final backupId = HEX.decode(_backupIdHex);
  final vaultKey = HEX.decode(_vaultKeyHex);
  final encryptionKey = HEX.decode(_encryptionKeyHex);
  final nonce = HEX.decode(_nonceHex);
  final fileKey = HEX.decode(_fileKeyHex);
  final filePlaintext = utf8.encode(_filePlaintext);
  final fileEnvelope = HEX.decode(_fileEnvelopeHex);
  final serverEnvelope = HEX.decode(_serverEnvelopeHex);

  List<int> fileAad([List<int>? id]) => V2Envelope.fileAad(id ?? backupId);
  List<int> serverAad([List<int>? id]) => V2Envelope.serverAad(id ?? backupId);

  List<int> sealFile(
    List<int> plaintext, {
    List<int>? key,
    List<int>? aad,
    List<int>? fixedNonce,
  }) {
    return V2Envelope.sealWithNonce(
      key: key ?? fileKey,
      plaintext: plaintext,
      aad: aad ?? fileAad(),
      nonce: fixedNonce ?? nonce,
    );
  }

  /// Opens and asserts that nothing is returned when authentication fails.
  void expectRejected({List<int>? key, List<int>? envelope, List<int>? aad}) {
    List<int>? opened;
    expect(() {
      opened = V2Envelope.open(
        key: key ?? fileKey,
        envelope: envelope ?? fileEnvelope,
        aad: aad ?? fileAad(),
      );
    }, throwsA(isA<EncryptionException>()));
    expect(opened, isNull, reason: 'no plaintext may escape a failed open');
  }

  group('file key derivation', () {
    test('matches the independent known-answer vector', () {
      final derived = V2Envelope.deriveFileKey(
        vaultKey: vaultKey,
        backupId: backupId,
      );
      expect(derived, hasLength(32));
      expect(HEX.encode(derived), _fileKeyHex);
    });

    test('is not the raw vault key', () {
      final derived = V2Envelope.deriveFileKey(
        vaultKey: vaultKey,
        backupId: backupId,
      );
      expect(derived, isNot(vaultKey));
    });

    test('changes with the raw backup id', () {
      final other = V2Envelope.deriveFileKey(
        vaultKey: vaultKey,
        backupId: List<int>.filled(32, 0xaa),
      );
      expect(other, isNot(fileKey));
    });

    test('rejects a vault key that is not 32 bytes', () {
      for (final length in [0, 31, 33]) {
        expect(
          () => V2Envelope.deriveFileKey(
            vaultKey: List<int>.filled(length, 1),
            backupId: backupId,
          ),
          throwsA(isA<EncryptionException>()),
          reason: '$length bytes',
        );
      }
    });

    test('rejects a backup id that is not 32 bytes', () {
      for (final length in [0, 31, 33]) {
        expect(
          () => V2Envelope.deriveFileKey(
            vaultKey: vaultKey,
            backupId: List<int>.filled(length, 0),
          ),
          throwsA(isA<EncryptionException>()),
          reason: '$length bytes',
        );
      }
    });
  });

  group('additional authenticated data', () {
    test('file AAD pins the 46-byte label and the raw backup id', () {
      expect(fileAad(), hasLength(4 + 46 + 32));
      expect(HEX.encode(fileAad()), _fileAadHex);
    });

    test('server AAD pins the 51-byte label and the raw backup id', () {
      expect(serverAad(), hasLength(4 + 51 + 32));
      expect(HEX.encode(serverAad()), _serverAadHex);
    });

    test('has no NUL terminator after the label', () {
      final bytes = fileAad();
      expect(
        bytes.sublist(4, 50),
        utf8.encode('bull/recoverbull/v2/vault-file/aes-256-gcm/aad'),
      );
      expect(bytes.sublist(50), backupId);
    });

    test('rejects a backup id that is not 32 bytes', () {
      for (final length in [0, 31, 33]) {
        expect(
          () => V2Envelope.fileAad(List<int>.filled(length, 0)),
          throwsA(isA<EncryptionException>()),
          reason: '$length bytes',
        );
        expect(
          () => V2Envelope.serverAad(List<int>.filled(length, 0)),
          throwsA(isA<EncryptionException>()),
          reason: '$length bytes',
        );
      }
    });
  });

  group('file envelope known answer', () {
    test('seals the exact 81-byte envelope', () {
      final sealed = sealFile(filePlaintext);
      expect(sealed, hasLength(81));
      expect(HEX.encode(sealed), _fileEnvelopeHex);
    });

    test('opens the exact envelope back to the plaintext', () {
      expect(
        V2Envelope.open(key: fileKey, envelope: fileEnvelope, aad: fileAad()),
        filePlaintext,
      );
    });

    test('opens offline from only the vault key and the envelope', () {
      // No other persisted state: the exported vault key plus the file's raw
      // id are enough to rebuild the file key and the AAD.
      final restoredKey = V2Envelope.deriveFileKey(
        vaultKey: vaultKey,
        backupId: backupId,
      );
      expect(
        V2Envelope.open(
          key: restoredKey,
          envelope: fileEnvelope,
          aad: V2Envelope.fileAad(backupId),
        ),
        filePlaintext,
      );
    });

    test('does not open with the raw vault key', () {
      expectRejected(key: vaultKey);
    });

    test('does not open with the server encryption key', () {
      expectRejected(key: encryptionKey);
    });
  });

  group('server envelope known answer', () {
    test('seals the exact 60-byte envelope, 80 Base64 characters', () {
      final sealed = V2Envelope.sealWithNonce(
        key: encryptionKey,
        plaintext: vaultKey,
        aad: serverAad(),
        nonce: nonce,
      );
      expect(sealed, hasLength(60));
      expect(HEX.encode(sealed), _serverEnvelopeHex);
      expect(base64.encode(sealed), hasLength(80));
    });

    test('opens the exact envelope back to the 32-byte vault key', () {
      expect(
        V2Envelope.open(
          key: encryptionKey,
          envelope: serverEnvelope,
          aad: serverAad(),
        ),
        vaultKey,
      );
    });

    test('does not open with the derived file key', () {
      expectRejected(key: fileKey, envelope: serverEnvelope, aad: serverAad());
    });

    test('does not open with the file AAD', () {
      expectRejected(
        key: encryptionKey,
        envelope: serverEnvelope,
        aad: fileAad(),
      );
    });
  });

  group('fresh nonces', () {
    test('every seal draws a new CSPRNG nonce', () {
      final first = V2Envelope.seal(
        key: fileKey,
        plaintext: filePlaintext,
        aad: fileAad(),
      );
      final second = V2Envelope.seal(
        key: fileKey,
        plaintext: filePlaintext,
        aad: fileAad(),
      );

      expect(first.sublist(0, 12), isNot(second.sublist(0, 12)));
      expect(first, isNot(second));
      for (final envelope in [first, second]) {
        expect(envelope, hasLength(81));
        expect(
          V2Envelope.open(key: fileKey, envelope: envelope, aad: fileAad()),
          filePlaintext,
        );
      }
    });
  });

  group('authentication failures', () {
    test('an altered nonce is rejected', () {
      final altered = List<int>.from(fileEnvelope)..[0] ^= 1;
      expectRejected(envelope: altered);
    });

    test('an altered ciphertext byte is rejected', () {
      final altered = List<int>.from(fileEnvelope)..[12] ^= 1;
      expectRejected(envelope: altered);
    });

    test('an altered tag byte is rejected', () {
      final altered = List<int>.from(fileEnvelope)
        ..[fileEnvelope.length - 1] ^= 1;
      expectRejected(envelope: altered);
    });

    test('a truncated tag is rejected', () {
      expectRejected(
        envelope: fileEnvelope.sublist(0, fileEnvelope.length - 1),
      );
    });

    test('a truncated nonce is rejected', () {
      expectRejected(envelope: fileEnvelope.sublist(1));
    });

    test('a wrong key is rejected', () {
      expectRejected(key: List<int>.filled(32, 0x11));
    });

    test('a wrong raw backup id is rejected', () {
      expectRejected(aad: V2Envelope.fileAad(List<int>.filled(32, 0x11)));
    });

    test('a wrong AAD label with the same key is rejected', () {
      expectRejected(aad: V2Envelope.serverAad(backupId));
    });

    test(
      'the server envelope does not authenticate with a wrong backup id',
      () {
        expectRejected(
          key: encryptionKey,
          envelope: serverEnvelope,
          aad: V2Envelope.serverAad(List<int>.filled(32, 0x11)),
        );
      },
    );
  });

  group('length boundaries', () {
    test('rejects envelopes below the 29-byte minimum', () {
      for (final length in [0, 1, 12, 27, 28]) {
        expect(
          () => V2Envelope.open(
            key: fileKey,
            envelope: List<int>.filled(length, 1),
            aad: fileAad(),
          ),
          throwsA(isA<EncryptionException>()),
          reason: '$length bytes',
        );
      }
    });

    test('rejects envelopes above the 1 MiB maximum', () {
      expect(
        () => V2Envelope.open(
          key: fileKey,
          envelope: List<int>.filled(V2Envelope.maxEnvelopeBytes + 1, 1),
          aad: fileAad(),
        ),
        throwsA(isA<EncryptionException>()),
      );
    });

    test('round-trips plaintext at 1, 15, 16, 17 and the maximum', () {
      for (final length in [1, 15, 16, 17, V2Envelope.maxPlaintextBytes]) {
        final plaintext = List<int>.generate(length, (index) => index % 251);
        final envelope = V2Envelope.seal(
          key: fileKey,
          plaintext: plaintext,
          aad: fileAad(),
        );
        expect(
          envelope,
          hasLength(V2Envelope.overheadBytes + length),
          reason: '$length bytes: GCM adds no padding',
        );
        expect(
          V2Envelope.open(key: fileKey, envelope: envelope, aad: fileAad()),
          plaintext,
          reason: '$length bytes',
        );
      }
    });

    test('rejects empty and oversized plaintext before sealing', () {
      for (final length in [0, V2Envelope.maxPlaintextBytes + 1]) {
        expect(
          () => sealFile(List<int>.filled(length, 1)),
          throwsA(isA<EncryptionException>()),
          reason: '$length bytes',
        );
      }
    });

    test('rejects keys that are not 32 bytes', () {
      for (final length in [0, 31, 33]) {
        expect(
          () => sealFile(filePlaintext, key: List<int>.filled(length, 1)),
          throwsA(isA<EncryptionException>()),
          reason: '$length bytes',
        );
        expect(
          () => V2Envelope.open(
            key: List<int>.filled(length, 1),
            envelope: fileEnvelope,
            aad: fileAad(),
          ),
          throwsA(isA<EncryptionException>()),
          reason: '$length bytes',
        );
      }
    });

    test('rejects nonces that are not 12 bytes', () {
      for (final length in [0, 11, 13]) {
        expect(
          () =>
              sealFile(filePlaintext, fixedNonce: List<int>.filled(length, 0)),
          throwsA(isA<EncryptionException>()),
          reason: '$length bytes',
        );
      }
    });

    test('rejects an empty AAD', () {
      expect(
        () => sealFile(filePlaintext, aad: const []),
        throwsA(isA<EncryptionException>()),
      );
      expect(
        () => V2Envelope.open(
          key: fileKey,
          envelope: fileEnvelope,
          aad: const [],
        ),
        throwsA(isA<EncryptionException>()),
      );
    });
  });
}
