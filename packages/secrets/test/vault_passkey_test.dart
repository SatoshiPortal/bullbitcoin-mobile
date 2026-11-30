import 'dart:convert';

import 'package:convert/convert.dart' as convert;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:recoverbull/recoverbull.dart';
import 'package:secrets/secrets.dart';

import 'fake_secure_storage_platform.dart';
import 'result_helpers.dart';

void main() {
  const words = [
    'abandon',
    'abandon',
    'abandon',
    'abandon',
    'abandon',
    'abandon',
    'abandon',
    'abandon',
    'abandon',
    'abandon',
    'abandon',
    'about',
  ];
  const plainFingerprint = '73c5da0a';
  const passphraseFingerprint = 'b4e3f5ed';

  final backupId = List<int>.generate(32, (i) => i + 1);
  const rpId = 'passkey-demo.ethicnology.com';
  final credentialId = List<int>.generate(16, (i) => 0x40 + i);

  String entryWith(String? passphrase) => jsonEncode({
    'mnemonicWords': words,
    'passphrase': passphrase,
    'runtimeType': 'mnemonic',
  });

  final mnemonicEntry = entryWith(null);

  Secrets secretsWith(FakeSecureStoragePlatform storage) {
    storage.install();
    return Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => '.',
    );
  }

  Future<Secret> secretIn(Secrets secrets) async =>
      ok(await secrets.fetch(Fingerprint(plainFingerprint)));

  Future<Secret> protectedSecretIn(Secrets secrets) async =>
      ok(await secrets.fetch(Fingerprint(passphraseFingerprint)));

  /// A version 2 file built with the package's public format API and the
  /// ordinary BIP85 vault key that sealed [v1File].
  String passkeyFileFor(String v1File, String keyHex) {
    final path = (jsonDecode(v1File) as Map<String, dynamic>)['path'] as String;
    return RecoverBull.createPasskeyBackup(
      backupId: backupId,
      rpId: rpId,
      credentialId: credentialId,
      secret: utf8.encode(
        jsonEncode({'mnemonic': words, 'mnemonicLanguage': 'english'}),
      ),
      backupKey: convert.hex.decode(keyHex),
      path: path,
    ).toJson();
  }

  group('sealing a passkey vault', () {
    late Secrets secrets;

    setUp(() {
      secrets = secretsWith(
        FakeSecureStoragePlatform(
          entries: {'seed_$plainFingerprint': mnemonicEntry},
        ),
      );
    });

    test('writes version 2 with the supplied backup id and passkey', () async {
      final vault = ok(
        await (await secretIn(secrets)).backup.recoverbullPasskey(
          backupId: backupId,
          rpId: rpId,
          credentialId: credentialId,
        ),
      );

      final file = jsonDecode(vault.vault.json) as Map<String, dynamic>;
      expect(file['version'], 2);
      expect(file['id'], convert.hex.encode(backupId));
      expect(file.containsKey('salt'), isFalse);
      expect(file.containsKey('prf_salt'), isFalse);
      expect(file['path'], startsWith("1608'/0'/"));
      expect(file['passkey'], {
        'rp_id': rpId,
        'credential_id': encodeCredentialId(credentialId),
      });
    });

    test('carries the caller metadata and never the words', () async {
      final vault = ok(
        await (await secretIn(secrets)).backup.recoverbullPasskey(
          backupId: backupId,
          rpId: rpId,
          credentialId: credentialId,
          metadata: const {'isEncryptedVaultTested': true},
        ),
      );

      for (final word in {...words}) {
        expect(vault.vault.json, isNot(contains(word)));
      }
      expect(vault.toString(), isNot(contains(vault.key.hex)));
      expect(vault.key.toString(), isNot(contains(vault.key.hex)));
    });

    test('the caller cannot overwrite the mnemonic field', () async {
      final secret = await secretIn(secrets);
      await expectLater(
        secret.backup.recoverbullPasskey(
          backupId: backupId,
          rpId: rpId,
          credentialId: credentialId,
          metadata: const {
            'mnemonic': <String>['attacker'],
          },
        ),
        throwsArgumentError,
      );
    });

    test(
      'the key is the ordinary BIP85 key, verified without storage',
      () async {
        final vault = ok(
          await (await secretIn(secrets)).backup.recoverbullPasskey(
            backupId: backupId,
            rpId: rpId,
            credentialId: credentialId,
          ),
        );
        final storage = FakeSecureStoragePlatform();
        final target = secretsWith(storage);

        expect(
          ok(
            await target.recoverbull.fingerprint(
              vault: vault.vault,
              key: vault.key,
            ),
          ),
          Fingerprint(plainFingerprint),
        );
        expect(storage.entries, isEmpty);
      },
    );

    test(
      'a passphrase-protected wallet keeps its passphrase-derived key',
      () async {
        final source = secretsWith(
          FakeSecureStoragePlatform(
            entries: {'seed_$passphraseFingerprint': entryWith('TREZOR')},
          ),
        );
        final secret = await protectedSecretIn(source);
        final vault = ok(
          await secret.backup.recoverbullPasskey(
            backupId: backupId,
            rpId: rpId,
            credentialId: credentialId,
          ),
        );
        final target = secretsWith(FakeSecureStoragePlatform());

        expect(
          err(
            await target.recoverbull.fingerprint(
              vault: vault.vault,
              key: vault.key,
            ),
          ),
          isA<VaultIdentityMismatchFailure>(),
        );
        expect(
          ok(
            await target.recoverbull.fingerprint(
              vault: vault.vault,
              key: vault.key,
              passphrase: 'TREZOR',
            ),
          ).hex,
          passphraseFingerprint,
        );
      },
    );
  });

  group('a passkey vault keeps the BIP85 passphrase check', () {
    test(
      'without the passphrase it reports a vault identity mismatch',
      () async {
        final source = secretsWith(
          FakeSecureStoragePlatform(
            entries: {'seed_$passphraseFingerprint': entryWith('TREZOR')},
          ),
        );
        final secret = await protectedSecretIn(source);
        final vault = ok(await secret.backup.recoverbull());
        final file = passkeyFileFor(vault.vault.json, vault.key.hex);

        final storage = FakeSecureStoragePlatform();
        final result = await secretsWith(storage).recoverbull.restore(
          vault: EncryptedVault(json: file),
          key: vault.key,
        );

        expect(err(result), isA<VaultIdentityMismatchFailure>());
        expect(storage.entries, isEmpty);
      },
    );

    test('a wrong passphrase is the same mismatch', () async {
      final source = secretsWith(
        FakeSecureStoragePlatform(
          entries: {'seed_$passphraseFingerprint': entryWith('TREZOR')},
        ),
      );
      final vault = ok(
        await (await protectedSecretIn(source)).backup.recoverbullPasskey(
          backupId: backupId,
          rpId: rpId,
          credentialId: credentialId,
        ),
      );
      final storage = FakeSecureStoragePlatform();

      final result = await secretsWith(storage).recoverbull
          .restore(vault: vault.vault, key: vault.key, passphrase: 'incorrect');

      expect(err(result), isA<VaultIdentityMismatchFailure>());
      expect(storage.entries, isEmpty);
    });

    test('the correct passphrase restores the wallet', () async {
      final source = secretsWith(
        FakeSecureStoragePlatform(
          entries: {'seed_$passphraseFingerprint': entryWith('TREZOR')},
        ),
      );
      final vault = ok(
        await (await protectedSecretIn(source)).backup.recoverbullPasskey(
          backupId: backupId,
          rpId: rpId,
          credentialId: credentialId,
        ),
      );
      final storage = FakeSecureStoragePlatform();

      final restored = ok(
        await secretsWith(storage).recoverbull
            .restore(vault: vault.vault, key: vault.key, passphrase: 'TREZOR'),
      );

      expect(restored.secret.id.hex, passphraseFingerprint);
      expect(storage.entries.keys, ['seed_$passphraseFingerprint']);
    });

    test('an unverified empty-passphrase sibling stays opt-in', () async {
      final source = secretsWith(
        FakeSecureStoragePlatform(
          entries: {'seed_$passphraseFingerprint': entryWith('TREZOR')},
        ),
      );
      final vault = ok(
        await (await protectedSecretIn(source)).backup.recoverbullPasskey(
          backupId: backupId,
          rpId: rpId,
          credentialId: credentialId,
        ),
      );

      final sibling = ok(
        await secretsWith(FakeSecureStoragePlatform()).recoverbull
            .restore(vault: vault.vault, key: vault.key, allowUnverified: true),
      );

      expect(sibling.secret.id.hex, plainFingerprint);
    });

    test(
      'a wallet without a passphrase restores without a false mismatch',
      () async {
        final source = secretsWith(
          FakeSecureStoragePlatform(
            entries: {'seed_$plainFingerprint': mnemonicEntry},
          ),
        );
        final vault = ok(
          await (await secretIn(source)).backup.recoverbullPasskey(
            backupId: backupId,
            rpId: rpId,
            credentialId: credentialId,
            metadata: const {'isEncryptedVaultTested': true},
          ),
        );
        final storage = FakeSecureStoragePlatform();

        final restored = ok(
          await secretsWith(storage).recoverbull
              .restore(vault: vault.vault, key: vault.key),
        );

        expect(restored.secret.id.hex, plainFingerprint);
        expect(restored.metadata, {'isEncryptedVaultTested': true});
        expect(restored.metadata.containsKey('mnemonic'), isFalse);
      },
    );
  });

  group('a passkey vault binds its identifying bytes', () {
    late Secrets secrets;

    setUp(() {
      secrets = secretsWith(
        FakeSecureStoragePlatform(
          entries: {'seed_$plainFingerprint': mnemonicEntry},
        ),
      );
    });

    test('changing the backup id no longer opens the file', () async {
      final vault = ok(
        await (await secretIn(secrets)).backup.recoverbullPasskey(
          backupId: backupId,
          rpId: rpId,
          credentialId: credentialId,
        ),
      );
      final file = jsonDecode(vault.vault.json) as Map<String, dynamic>
        ..['id'] = 'ff' * 32;
      final storage = FakeSecureStoragePlatform();

      final result = await secretsWith(storage).recoverbull.restore(
        vault: EncryptedVault(json: jsonEncode(file)),
        key: vault.key,
      );

      expect(err(result), isA<InvalidVaultFailure>());
      expect(storage.entries, isEmpty);
    });

    test('a wrong key fails rather than restoring garbage', () async {
      final vault = ok(
        await (await secretIn(secrets)).backup.recoverbullPasskey(
          backupId: backupId,
          rpId: rpId,
          credentialId: credentialId,
        ),
      );
      final storage = FakeSecureStoragePlatform();

      final result = await secretsWith(storage).recoverbull
          .restore(vault: vault.vault, key: VaultKey('f' * 64));

      expect(err(result), isA<InvalidVaultFailure>());
      expect(storage.entries, isEmpty);
    });

    test('a tampered ciphertext fails before storing anything', () async {
      final vault = ok(
        await (await secretIn(secrets)).backup.recoverbullPasskey(
          backupId: backupId,
          rpId: rpId,
          credentialId: credentialId,
        ),
      );
      final file = jsonDecode(vault.vault.json) as Map<String, dynamic>;
      final envelope = base64.decode(file['ciphertext'] as String);
      envelope[envelope.length - 1] ^= 0x01;
      file['ciphertext'] = base64.encode(envelope);
      final storage = FakeSecureStoragePlatform();

      final result = await secretsWith(storage).recoverbull.restore(
        vault: EncryptedVault(json: jsonEncode(file)),
        key: vault.key,
      );

      expect(err(result), isA<InvalidVaultFailure>());
      expect(storage.entries, isEmpty);
    });
  });
}
