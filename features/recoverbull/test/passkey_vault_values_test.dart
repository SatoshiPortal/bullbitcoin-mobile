import 'package:bull_recoverbull/src/domain/entities/encrypted_vault.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_server_keys.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_passkey.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:recoverbull/recoverbull.dart' show encodeCredentialId;

void main() {
  final credentialId = List<int>.generate(16, (i) => 0x40 + i);

  VaultPasskey passkey() =>
      VaultPasskey(rpId: 'passkeys.example.com', credentialId: credentialId);

  group('the vault discriminant is explicit', () {
    test('a password vault has a salt and no passkey', () {
      final vault = EncryptedVault(
        id: '11' * 32,
        salt: '22' * 16,
        ciphertext: List<int>.filled(64, 0),
        createdAt: DateTime.utc(2026),
      );

      expect(vault.isPasskey, isFalse);
      expect(vault.salt, '22' * 16);
      expect(vault.passkey, isNull);
    });

    test('a passkey vault has a passkey and no salt', () {
      final vault = EncryptedVault.passkey(
        id: '11' * 32,
        passkey: passkey(),
        ciphertext: List<int>.filled(29, 0),
        createdAt: DateTime.utc(2026),
        derivationPath: "1608'/0'/0'",
      );

      expect(vault.isPasskey, isTrue);
      expect(vault.salt, isNull);
      expect(vault.passkey, passkey());
      expect(vault.derivationPath, "1608'/0'/0'");
      expect(vault.filename, '2026-01-01_encrypted_vault.json');
    });
  });

  group('passkey metadata reuses the protocol rules', () {
    test('canonicalizes ASCII uppercase like the format library', () {
      final value = VaultPasskey(
        rpId: 'Passkeys.Example.com',
        credentialId: credentialId,
      );

      expect(value.rpId, 'passkeys.example.com');
      expect(value.credentialIdBase64Url, encodeCredentialId(credentialId));
    });

    for (final invalid in [
      '',
      'https://passkeys.example.com',
      'passkeys_example.com',
      '127.0.0.1',
      '.passkeys.example.com',
      'passkeys.example.com.',
      'passkeys..example.com',
      'pässkeys.example.com',
      '${'a' * 64}.example.com',
    ]) {
      test('rejects relying-party ID "$invalid"', () {
        expect(
          () => VaultPasskey(rpId: invalid, credentialId: credentialId),
          throwsArgumentError,
        );
      });
    }

    test('rejects an empty credential ID', () {
      expect(
        () =>
            VaultPasskey(rpId: 'passkeys.example.com', credentialId: const []),
        throwsArgumentError,
      );
    });

    test('rejects an oversized credential ID', () {
      expect(
        () => VaultPasskey(
          rpId: 'passkeys.example.com',
          credentialId: List<int>.filled(1024, 0),
        ),
        throwsArgumentError,
      );
    });

    test('exposes immutable credential bytes', () {
      final value = passkey();

      expect(() => value.credentialId.add(0), throwsUnsupportedError);
    });
  });

  group('the vault rejects malformed bytes', () {
    test('a version 2 ciphertext shorter than the GCM envelope', () {
      expect(
        () => EncryptedVault.passkey(
          id: '11' * 32,
          passkey: passkey(),
          ciphertext: List<int>.filled(28, 0),
          createdAt: DateTime.utc(2026),
        ),
        throwsArgumentError,
      );
    });

    test('a version 1 ciphertext shorter than its envelope', () {
      expect(
        () => EncryptedVault(
          id: '11' * 32,
          salt: '22' * 16,
          ciphertext: List<int>.filled(63, 0),
          createdAt: DateTime.utc(2026),
        ),
        throwsArgumentError,
      );
    });

    test('a version 1 ciphertext that is not block aligned', () {
      expect(
        () => EncryptedVault(
          id: '11' * 32,
          salt: '22' * 16,
          ciphertext: List<int>.filled(79, 0),
          createdAt: DateTime.utc(2026),
        ),
        throwsArgumentError,
      );
    });

    test('an invalid identifier', () {
      expect(
        () => EncryptedVault.passkey(
          id: '11' * 31,
          passkey: passkey(),
          ciphertext: List<int>.filled(29, 0),
          createdAt: DateTime.utc(2026),
        ),
        throwsArgumentError,
      );
    });
  });

  group('server keys are transient and validated', () {
    test('copies the bytes so later mutation cannot change them', () {
      final authentication = List<int>.filled(32, 0x11);
      final encryption = List<int>.filled(32, 0x22);
      final keys = PasskeyServerKeys(
        authenticationKey: authentication,
        encryptionKey: encryption,
      );
      authentication.fillRange(0, 32, 0);
      encryption.fillRange(0, 32, 0);

      expect(keys.authenticationKey, List<int>.filled(32, 0x11));
      expect(keys.encryptionKey, List<int>.filled(32, 0x22));
      expect(() => keys.authenticationKey.add(0), throwsUnsupportedError);
      expect(() => keys.encryptionKey.add(0), throwsUnsupportedError);
    });

    test('rejects short or long keys before any request', () {
      for (final length in [0, 31, 33]) {
        expect(
          () => PasskeyServerKeys(
            authenticationKey: List<int>.filled(length, 0),
            encryptionKey: List<int>.filled(32, 0),
          ),
          throwsArgumentError,
        );
      }
    });

    test('compares by value without exposing key material in toString', () {
      final keys = PasskeyServerKeys(
        authenticationKey: List<int>.filled(32, 0x11),
        encryptionKey: List<int>.filled(32, 0x22),
      );
      final same = PasskeyServerKeys(
        authenticationKey: List<int>.filled(32, 0x11),
        encryptionKey: List<int>.filled(32, 0x22),
      );

      expect(keys, same);
      expect(keys.toString(), isNot(contains('1111')));
    });
  });
}
