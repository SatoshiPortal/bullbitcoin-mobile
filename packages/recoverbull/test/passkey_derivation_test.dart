import 'package:hex/hex.dart';
import 'package:recoverbull/recoverbull.dart';
import 'package:test/test.dart';

void main() {
  // Independent known-answer vector reviewed with Python hashlib/hmac and by
  // Astra: backup id, credential, PRF output, PRF salt, PRK, auth and
  // encryption keys.
  final backupId = HEX.decode(
    '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f',
  );
  final credentialId = HEX.decode('202122232425262728292a2b2c2d2e2f');
  final prfOutput = HEX.decode(
    '404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f',
  );
  const rpId = 'passkey-demo.ethicnology.com';

  const expectedPrfSalt =
      '63a8542a5e7594969f262f03ab60f1a9c69765e41da001c3b9cc5d8682a28b43';
  const expectedAuthenticationKey =
      '54273a62ac12b2cffffe3c1cb47430f9325517a5924a58377580380fc3f92d88';
  const expectedEncryptionKey =
      '3d14d910429a51282a9a9f4506885a65ec6af3510ca4c7a8b3387cc847d2eb1c';

  BackupKeys derive({
    List<int>? prf,
    String? rp,
    List<int>? credential,
    List<int>? id,
  }) {
    return PasskeyDerivation.deriveKeys(
      prfOutput: prf ?? prfOutput,
      rpId: rp ?? rpId,
      credentialId: credential ?? credentialId,
      backupId: id ?? backupId,
    );
  }

  group('PRF salt', () {
    test('matches the independent known-answer vector', () {
      expect(
        HEX.encode(PasskeyDerivation.prfSalt(backupId: backupId)),
        expectedPrfSalt,
      );
    });

    test('is 32 bytes and changes with the backup id', () {
      final salt = PasskeyDerivation.prfSalt(backupId: backupId);
      expect(salt.length, 32);

      final other = List<int>.filled(32, 0xaa);
      expect(salt, isNot(other));
      expect(
        PasskeyDerivation.prfSalt(backupId: other),
        isNot(PasskeyDerivation.prfSalt(backupId: backupId)),
      );
    });

    test('rejects a backup id that is not exactly 32 bytes', () {
      for (final length in [0, 31, 33]) {
        expect(
          () =>
              PasskeyDerivation.prfSalt(backupId: List<int>.filled(length, 0)),
          throwsA(isA<RecoverBullException>()),
          reason: '$length bytes',
        );
      }
    });
  });

  group('HKDF keys', () {
    test('match the independent known-answer vector', () {
      final keys = derive();
      expect(HEX.encode(keys.authenticationKey), expectedAuthenticationKey);
      expect(HEX.encode(keys.encryptionKey), expectedEncryptionKey);
    });

    test('authentication and encryption use separate labels', () {
      final keys = derive();
      expect(keys.authenticationKey, isNot(keys.encryptionKey));
    });

    test('each call returns fresh, mutable, caller-owned bytes', () {
      final originalPrf = List<int>.from(prfOutput);
      final first = derive();
      final second = derive();

      expect(prfOutput, originalPrf);
      expect(first.authenticationKey, second.authenticationKey);
      expect(first.encryptionKey, second.encryptionKey);
      expect(
        identical(first.authenticationKey, second.authenticationKey),
        false,
      );
      expect(identical(first.encryptionKey, second.encryptionKey), false);

      first.authenticationKey.fillRange(0, 32, 0);
      first.encryptionKey.fillRange(0, 32, 0);
      expect(HEX.encode(second.authenticationKey), expectedAuthenticationKey);
      expect(HEX.encode(second.encryptionKey), expectedEncryptionKey);
    });

    test('RP, credential and backup id are independently bound', () {
      final keys = derive();

      final otherRp = derive(rp: 'other.example.com');
      expect(otherRp.authenticationKey, isNot(keys.authenticationKey));
      expect(otherRp.encryptionKey, isNot(keys.encryptionKey));

      final otherCredential = derive(credential: List<int>.filled(16, 0x33));
      expect(otherCredential.authenticationKey, isNot(keys.authenticationKey));
      expect(otherCredential.encryptionKey, isNot(keys.encryptionKey));

      final otherId = derive(id: List<int>.filled(32, 0x44));
      expect(otherId.authenticationKey, isNot(keys.authenticationKey));
      expect(otherId.encryptionKey, isNot(keys.encryptionKey));
    });

    test('the RP is canonicalized before it is bound', () {
      final canonical = derive();
      final uppercase = derive(rp: 'PASSKEY-DEMO.ETHICNOLOGY.COM');
      expect(uppercase.authenticationKey, canonical.authenticationKey);
      expect(uppercase.encryptionKey, canonical.encryptionKey);
    });

    test('rejects PRF output that is not exactly 32 bytes', () {
      for (final length in [0, 31, 33]) {
        expect(
          () => derive(prf: List<int>.filled(length, 0)),
          throwsA(isA<RecoverBullException>()),
          reason: '$length bytes',
        );
      }
    });

    test('rejects a backup id that is not exactly 32 bytes', () {
      for (final length in [0, 31, 33]) {
        expect(
          () => derive(id: List<int>.filled(length, 0)),
          throwsA(isA<RecoverBullException>()),
          reason: '$length bytes',
        );
      }
    });

    test('accepts credential ids at both byte-length boundaries', () {
      final shortest = derive(credential: [0x01]);
      final longest = derive(credential: List<int>.filled(1023, 0x01));
      expect(shortest.authenticationKey.length, 32);
      expect(longest.authenticationKey.length, 32);
    });

    test('rejects credential ids outside the WebAuthn bounds', () {
      for (final length in [0, 1024]) {
        expect(
          () => derive(credential: List<int>.filled(length, 0x01)),
          throwsA(isA<RecoverBullException>()),
          reason: '$length bytes',
        );
      }
    });

    test('rejects a non-canonical relying-party id', () {
      expect(
        () => derive(rp: 'https://passkey-demo.ethicnology.com'),
        throwsA(isA<RecoverBullException>()),
      );
    });
  });
}
