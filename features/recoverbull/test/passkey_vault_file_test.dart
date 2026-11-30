import 'dart:convert';

import 'package:bull_recoverbull/src/data/mappers/encrypted_vault_mapper.dart';
import 'package:bull_recoverbull/src/domain/entities/encrypted_vault.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_passkey.dart';
import 'package:convert/convert.dart' as convert;
import 'package:flutter_test/flutter_test.dart';
import 'package:recoverbull/recoverbull.dart';

void main() {
  final createdAt = DateTime.utc(2026, 11, 20, 12, 34, 56);
  final id = List<int>.generate(32, (i) => i + 1);
  final credentialId = List<int>.generate(16, (i) => 0x40 + i);
  const path = "1608'/0'/0'";

  PasskeyBackup v2Backup() => PasskeyBackup(
    createdAt: createdAt.millisecondsSinceEpoch,
    id: id,
    ciphertext: List<int>.filled(PasskeyBackup.minCiphertextBytes, 0x5a),
    path: path,
    rpId: 'passkeys.example.com',
    credentialId: credentialId,
  );

  BullBackup v1Backup() => BullBackup(
    createdAt: createdAt.millisecondsSinceEpoch,
    id: id,
    ciphertext: List<int>.filled(80, 0x42),
    salt: List<int>.filled(16, 0x24),
    path: null,
  );

  group('a version 1 file stays unchanged', () {
    test('parses into a password vault with no passkey', () {
      final vault = EncryptedVaultMapper.parse(v1Backup().toJson());

      expect(vault.isPasskey, isFalse);
      expect(vault.salt, convert.hex.encode(List<int>.filled(16, 0x24)));
      expect(vault.passkey, isNull);
      expect(vault.id, convert.hex.encode(id));
      expect(vault.ciphertext, List<int>.filled(80, 0x42));
      expect(vault.derivationPath, isNull);
      expect(
        vault.createdAt.millisecondsSinceEpoch,
        createdAt.millisecondsSinceEpoch,
      );
    });

    test('re-encodes the exact format library bytes', () {
      final file = v1Backup().toJson();
      final vault = EncryptedVaultMapper.parse(file);

      expect(EncryptedVaultMapper.fromEntity(vault).toFile(), file);
    });

    test('keeps the historical field order and path null', () {
      final file = EncryptedVaultMapper.fromEntity(
        EncryptedVaultMapper.parse(v1Backup().toJson()),
      ).toFile();
      final map = jsonDecode(file) as Map<String, dynamic>;

      expect(map.keys.toList(), [
        'version',
        'created_at',
        'id',
        'ciphertext',
        'salt',
        'path',
      ]);
      expect(map['version'], 1);
      expect(map['path'], isNull);
      expect(map.containsKey('passkey'), isFalse);
    });
  });

  group('a version 2 passkey file', () {
    test('parses into a passkey vault', () {
      final vault = EncryptedVaultMapper.parse(v2Backup().toJson());
      final passkey = vault.passkey;

      expect(vault.isPasskey, isTrue);
      expect(vault.salt, isNull);
      expect(passkey, isNotNull);
      expect(passkey?.rpId, 'passkeys.example.com');
      expect(passkey?.credentialId, credentialId);
      expect(passkey?.credentialIdBase64Url, encodeCredentialId(credentialId));
      expect(vault.id, convert.hex.encode(id));
      expect(vault.ciphertext, List<int>.filled(29, 0x5a));
      expect(vault.derivationPath, path);
      expect(
        vault.createdAt.millisecondsSinceEpoch,
        createdAt.millisecondsSinceEpoch,
      );
    });

    test('re-encodes the exact format library bytes', () {
      final file = v2Backup().toJson();
      final vault = EncryptedVaultMapper.parse(file);

      expect(EncryptedVaultMapper.fromEntity(vault).toFile(), file);
    });

    test('canonicalizes an uppercase relying-party ID on the way in', () {
      final map = v2Backup().toMap();
      map['passkey'] = {
        'rp_id': 'Passkeys.Example.com',
        'credential_id': encodeCredentialId(credentialId),
      };

      final vault = EncryptedVaultMapper.parse(jsonEncode(map));

      expect(vault.passkey?.rpId, 'passkeys.example.com');
    });

    test('keeps the exact version 2 field order', () {
      final file = EncryptedVaultMapper.fromEntity(
        EncryptedVaultMapper.parse(v2Backup().toJson()),
      ).toFile();
      final map = jsonDecode(file) as Map<String, dynamic>;

      expect(map.keys.toList(), [
        'version',
        'created_at',
        'id',
        'ciphertext',
        'path',
        'passkey',
      ]);
      expect(map['version'], 2);
      expect(map['path'], path);
      expect(map.containsKey('salt'), isFalse);
      expect(map.containsKey('prf_salt'), isFalse);
    });

    test('a value object round trips through the mapper', () {
      final vault = EncryptedVault.passkey(
        id: convert.hex.encode(id),
        passkey: VaultPasskey(
          rpId: 'passkeys.example.com',
          credentialId: credentialId,
        ),
        ciphertext: List<int>.filled(29, 0x5a),
        createdAt: createdAt,
        derivationPath: path,
      );

      final restored = EncryptedVaultMapper.parse(
        EncryptedVaultMapper.fromEntity(vault).toFile(),
      );

      expect(restored.id, vault.id);
      expect(restored.passkey, vault.passkey);
      expect(restored.ciphertext, vault.ciphertext);
      expect(
        restored.createdAt.millisecondsSinceEpoch,
        vault.createdAt.millisecondsSinceEpoch,
      );
      expect(restored.derivationPath, vault.derivationPath);
    });
  });

  group('malformed files are rejected', () {
    test('an unsupported version', () {
      final map = v2Backup().toMap()..['version'] = 3;

      expect(
        () => EncryptedVaultMapper.parse(jsonEncode(map)),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('version 2 with a password salt', () {
      final map = v2Backup().toMap()
        ..['salt'] = convert.hex.encode(List.filled(16, 0x24));

      expect(
        () => EncryptedVaultMapper.parse(jsonEncode(map)),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('version 2 with a stored PRF salt', () {
      final map = v2Backup().toMap()
        ..['prf_salt'] = convert.hex.encode(List.filled(32, 0x24));

      expect(
        () => EncryptedVaultMapper.parse(jsonEncode(map)),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('version 1 carrying passkey metadata', () {
      final map = v1Backup().toMap()
        ..['passkey'] = {
          'rp_id': 'passkeys.example.com',
          'credential_id': encodeCredentialId(credentialId),
        };

      expect(
        () => EncryptedVaultMapper.parse(jsonEncode(map)),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('version 2 without passkey metadata', () {
      final map = v2Backup().toMap()..remove('passkey');

      expect(
        () => EncryptedVaultMapper.parse(jsonEncode(map)),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('version 2 with a non-canonical credential ID', () {
      final map = v2Backup().toMap()
        ..['passkey'] = {
          'rp_id': 'passkeys.example.com',
          'credential_id': '${encodeCredentialId(credentialId)}==',
        };

      expect(
        () => EncryptedVaultMapper.parse(jsonEncode(map)),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('version 2 with a short ciphertext', () {
      final map = v2Backup().toMap()
        ..['ciphertext'] = base64.encode(
          List<int>.filled(PasskeyBackup.minCiphertextBytes - 1, 0),
        );

      expect(
        () => EncryptedVaultMapper.parse(jsonEncode(map)),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('version 2 with a timestamp beyond the accepted range', () {
      final map = v2Backup().toMap()..['created_at'] = 8640000000000001;

      expect(
        () => EncryptedVaultMapper.parse(jsonEncode(map)),
        throwsA(isA<FormatException>()),
      );
    });

    test('version 1 with a misaligned CBC ciphertext', () {
      final map = v1Backup().toMap()
        ..['ciphertext'] = base64.encode(List<int>.filled(79, 0));

      expect(
        () => EncryptedVaultMapper.parse(jsonEncode(map)),
        throwsA(isA<RecoverBullException>()),
      );
    });
  });

  group('the format library keeps the versions apart', () {
    test('a version 2 file is not a version 1 backup', () {
      expect(
        () => BullBackup.fromJson(v2Backup().toJson()),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('a version 1 file is not a version 2 backup', () {
      expect(
        () => PasskeyBackup.fromJson(v1Backup().toJson()),
        throwsA(isA<RecoverBullException>()),
      );
    });
  });
}
