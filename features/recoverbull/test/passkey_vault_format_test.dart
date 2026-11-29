import 'dart:convert';
import 'dart:typed_data';

import 'package:bull_recoverbull/src/data/mappers/encrypted_vault_mapper.dart';
import 'package:bull_recoverbull/src/data/passkey_password_deriver.dart';
import 'package:bull_recoverbull/src/domain/entities/encrypted_vault.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_passkey.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final vault = EncryptedVault(
    id: 'ab' * 32,
    salt: 'cd' * 16,
    ciphertext: List.filled(64, 42),
    createdAt: DateTime.fromMillisecondsSinceEpoch(123456),
    derivationPath: "1608'/0'/1'",
    passkey: VaultPasskey(
      rpId: 'passkey.example.com',
      credentialId: const [0, 128, 255],
      prfSalt: List.generate(32, (i) => i),
    ),
  );

  Map<String, dynamic> document() =>
      jsonDecode(EncryptedVaultMapper.fromEntity(vault).toFile())
          as Map<String, dynamic>;

  test('preserves passkey metadata across parse and serialization', () {
    final file = EncryptedVaultMapper.fromEntity(vault).toFile();
    final parsed = EncryptedVaultMapper.parse(file);
    expect(parsed.passkey?.rpId, 'passkey.example.com');
    expect(parsed.passkey?.credentialId, const [0, 128, 255]);
    expect(parsed.passkey?.prfSalt, List.generate(32, (i) => i));
    expect(EncryptedVaultMapper.fromEntity(parsed).toFile(), file);
  });

  test('a round trip derives the same password from the same PRF', () {
    const deriver = PasskeyPasswordDeriver();
    final prf = Uint8List.fromList(List.generate(32, (i) => 100 + i));
    final parsed = EncryptedVaultMapper.parse(
      EncryptedVaultMapper.fromEntity(vault).toFile(),
    );
    expect(parsed.passkey, isNotNull);
    expect(deriver.derive(prf, parsed), deriver.derive(prf, vault));
  });

  test('encodes the public block as unpadded base64url', () {
    final block = document()['passkey'] as Map<String, dynamic>;
    expect(block['version'], 1);
    expect(block['rp_id'], 'passkey.example.com');
    expect(block['credential_id'], 'AID_');
    expect(
      block['prf_salt'],
      base64Url.encode(List.generate(32, (i) => i)).replaceAll('=', ''),
    );
  });

  test('a legacy vault still parses and omits the block', () {
    final file = document()..remove('passkey');
    final parsed = EncryptedVaultMapper.parse(jsonEncode(file));
    expect(parsed.passkey, isNull);
    expect(parsed.id, 'ab' * 32);
    expect(EncryptedVaultMapper.fromEntity(parsed).toFile(), jsonEncode(file));
  });

  test('rejects malformed and unknown passkey blocks', () {
    for (final invalid in <Object?>[
      null,
      <String, Object>{},
      {
        'version': 1.0,
        'rp_id': 'passkey.example.com',
        'credential_id': 'AA',
        'prf_salt': base64Url.encode(List.filled(32, 0)).replaceAll('=', ''),
      },
      {
        'version': 2,
        'rp_id': 'passkey.example.com',
        'credential_id': 'AA',
        'prf_salt': 'AA',
      },
      {
        'version': 1,
        'rp_id': 'passkey.example.com',
        'credential_id': 'AA==',
        'prf_salt': 'AA',
      },
      {
        'version': 1,
        'rp_id': 'passkey.example.com',
        'credential_id': 'AA',
        'prf_salt': 'AA',
      },
      {
        'version': 1,
        'rp_id': 'Not A Domain',
        'credential_id': 'AA',
        'prf_salt': base64Url.encode(List.filled(32, 0)).replaceAll('=', ''),
      },
      {
        'version': 1,
        'rp_id': 'passkey.example.com',
        'credential_id': 'AA',
        'prf_salt': base64Url.encode(List.filled(32, 0)).replaceAll('=', ''),
        'extra': true,
      },
    ]) {
      final file = document()..['passkey'] = invalid;
      expect(
        () => EncryptedVaultMapper.parse(jsonEncode(file)),
        throwsFormatException,
        reason: '$invalid',
      );
    }
  });
}
