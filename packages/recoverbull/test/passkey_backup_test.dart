import 'dart:convert';

import 'package:hex/hex.dart';
import 'package:recoverbull/recoverbull.dart';
import 'package:test/test.dart';

const _rpId = 'passkey-demo.ethicnology.com';
const _credentialBase64Url = 'ICEiIyQlJicoKSorLC0uLw';
const _credentialHex = '202122232425262728292a2b2c2d2e2f';
const _backupIdHex =
    '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';
const _ciphertextBase64 =
    'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8gISIjJCUmJygpKissLS4vMDEy'
    'MzQ1Njc4OTo7PD0+Pw==';

const _goldenV2Json =
    '{"version":2,"created_at":1700000000000,'
    '"id":"000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f",'
    '"ciphertext":"AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8gISIjJCUmJygpKiss'
    'LS4vMDEyMzQ1Njc4OTo7PD0+Pw==",'
    '"path":null,'
    '"passkey":{"rp_id":"passkey-demo.ethicnology.com",'
    '"credential_id":"ICEiIyQlJicoKSorLC0uLw"}}';

const _goldenV1Ciphertext =
    'AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ==';

const _goldenV1Json =
    '{"version":1,"created_at":1,'
    '"id":"0101010101010101010101010101010101010101010101010101010101010101",'
    '"ciphertext":"$_goldenV1Ciphertext",'
    '"salt":"02020202020202020202020202020202",'
    '"path":null}';

void main() {
  List<int> bytes(int start, int length) =>
      List<int>.generate(length, (index) => start + index);
  String repeat(String value, int count) => List.filled(count, value).join();

  PasskeyBackup sampleBackup({String? path}) => PasskeyBackup(
    createdAt: 1700000000000,
    id: bytes(0, 32),
    ciphertext: bytes(0, 64),
    path: path,
    rpId: _rpId,
    credentialId: HEX.decode(_credentialHex),
  );

  Map<String, dynamic> v2Map() => {
    'version': 2,
    'created_at': 1700000000000,
    'id': _backupIdHex,
    'ciphertext': _ciphertextBase64,
    'path': null,
    'passkey': {'rp_id': _rpId, 'credential_id': _credentialBase64Url},
  };

  Map<String, dynamic> v1Map() => {
    'version': 1,
    'created_at': 1,
    'id': List.filled(32, '01').join(),
    'ciphertext': _goldenV1Ciphertext,
    'salt': List.filled(16, '02').join(),
    'path': null,
  };

  group('version 2 JSON', () {
    test('serializes byte-exact in the canonical field order', () {
      expect(sampleBackup().toJson(), _goldenV2Json);
    });

    test('parses back through the container dispatch unchanged', () {
      final parsed = BackupContainer.fromJson(_goldenV2Json);
      expect(parsed, isA<PasskeyBackup>());
      parsed as PasskeyBackup;
      expect(parsed.createdAt, 1700000000000);
      expect(parsed.id, bytes(0, 32));
      expect(parsed.ciphertext, bytes(0, 64));
      expect(parsed.path, isNull);
      expect(parsed.rpId, _rpId);
      expect(parsed.credentialId, HEX.decode(_credentialHex));
      expect(parsed.credentialIdBase64Url, _credentialBase64Url);
      expect(parsed.toJson(), _goldenV2Json);
    });

    test('writes the path before the passkey block', () {
      final backup = sampleBackup(path: 'm/84\'/0\'/0\'');
      final map = backup.toMap();
      expect(map.keys.toList(), [
        'version',
        'created_at',
        'id',
        'ciphertext',
        'path',
        'passkey',
      ]);
      expect((map['passkey'] as Map).keys.toList(), ['rp_id', 'credential_id']);
      expect(backup.toJson(), contains('"path":"m/84\'/0\'/0\'","passkey":'));
    });

    test('tolerates unknown root fields', () {
      final map = v2Map()..['future_field'] = {'anything': true};
      final parsed = BackupContainer.fromMap(map) as PasskeyBackup;
      expect(parsed.id, HEX.decode(_backupIdHex));
      expect(parsed.toMap().containsKey('future_field'), isFalse);
    });

    test('rejects a root salt key, including null', () {
      for (final salt in [null, '', repeat('00', 16)]) {
        final map = v2Map()..['salt'] = salt;
        expect(
          () => BackupContainer.fromMap(map),
          throwsA(isA<RecoverBullException>()),
          reason: 'salt $salt',
        );
      }
    });

    test('rejects a root prf_salt key, including null', () {
      for (final salt in [null, 'abc']) {
        final map = v2Map()..['prf_salt'] = salt;
        expect(
          () => BackupContainer.fromMap(map),
          throwsA(isA<RecoverBullException>()),
          reason: 'prf_salt $salt',
        );
      }
    });

    test('rejects an obsolete version 1 backup carrying passkey metadata', () {
      final withVersion = v2Map()..['version'] = 1;
      final withoutVersion = v2Map()..remove('version');
      for (final map in [withVersion, withoutVersion]) {
        expect(
          () => BackupContainer.fromMap(map),
          throwsA(isA<RecoverBullException>()),
        );
      }
    });

    test('rejects a non-integer or negative created_at', () {
      for (final value in [1.5, -1, '1', null]) {
        final map = v2Map()..['created_at'] = value;
        expect(
          () => BackupContainer.fromMap(map),
          throwsA(isA<RecoverBullException>()),
          reason: 'created_at $value',
        );
      }
    });

    test('rejects a backup id that is not 32 raw bytes', () {
      for (final id in ['00', repeat('zz', 32), 32]) {
        final map = v2Map()..['id'] = id;
        expect(
          () => BackupContainer.fromMap(map),
          throwsA(isA<RecoverBullException>()),
          reason: 'id $id',
        );
      }
    });

    test('requires exactly 64 hex characters for the v2 backup id', () {
      final cases = <Object?>[
        _backupIdHex.substring(0, 63),
        '${_backupIdHex.substring(0, 32)} ${_backupIdHex.substring(32)}',
        ' $_backupIdHex',
        '$_backupIdHex ',
        '${_backupIdHex}0',
        _backupIdHex.replaceRange(0, 1, 'g'),
        repeat('0', 63),
      ];
      for (final id in cases) {
        final map = v2Map()..['id'] = id;
        expect(
          () => BackupContainer.fromMap(map),
          throwsA(isA<RecoverBullException>()),
          reason: 'id "$id"',
        );
      }
    });

    test('accepts uppercase v2 id hex and can still write it lowercase', () {
      final map = v2Map()..['id'] = _backupIdHex.toUpperCase();
      final parsed = BackupContainer.fromMap(map) as PasskeyBackup;
      expect(parsed.id, HEX.decode(_backupIdHex));
      expect(parsed.toMap()['id'], _backupIdHex);
    });

    test('normalizes malformed v2 base64 ciphertext to a backup error', () {
      for (final value in ['***', 'not base64!']) {
        final map = v2Map()..['ciphertext'] = value;
        expect(
          () => BackupContainer.fromMap(map),
          throwsA(isA<RecoverBullException>()),
          reason: value,
        );
      }
    });

    test('rejects ciphertext outside the version 2 envelope layout', () {
      for (final length in [
        0,
        1,
        27,
        28,
        PasskeyBackup.maxCiphertextBytes + 1,
      ]) {
        final map = v2Map()
          ..['ciphertext'] = base64.encode(List.filled(length, 1));
        expect(
          () => BackupContainer.fromMap(map),
          throwsA(isA<RecoverBullException>()),
          reason: '$length bytes',
        );
      }
    });

    test(
      'accepts every envelope length in 29..1 MiB, block-aligned or not',
      () {
        for (final length in [
          29,
          30,
          64,
          65,
          81,
          PasskeyBackup.maxCiphertextBytes,
        ]) {
          final map = v2Map()
            ..['ciphertext'] = base64.encode(List.filled(length, 1));
          final parsed = BackupContainer.fromMap(map) as PasskeyBackup;
          expect(parsed.ciphertext, hasLength(length), reason: '$length bytes');
        }
      },
    );

    test('rejects a non-string path', () {
      final map = v2Map()..['path'] = 1;
      expect(
        () => BackupContainer.fromMap(map),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('rejects a missing, null, or non-map passkey block', () {
      for (final map in [
        v2Map()..remove('passkey'),
        v2Map()..['passkey'] = null,
        v2Map()..['passkey'] = 'rp',
      ]) {
        expect(
          () => BackupContainer.fromMap(map),
          throwsA(isA<RecoverBullException>()),
        );
      }
    });

    test('rejects unknown, missing, null, or mistyped passkey fields', () {
      final mutations = <Map<String, dynamic>>[
        {'rp_id': _rpId, 'credential_id': _credentialBase64Url, 'version': 1},
        {'rp_id': _rpId},
        {'credential_id': _credentialBase64Url},
        {'rp_id': null, 'credential_id': _credentialBase64Url},
        {'rp_id': _rpId, 'credential_id': null},
        {'rp_id': 1, 'credential_id': _credentialBase64Url},
        {'rp_id': _rpId, 'credential_id': 1},
        {'rp_id': _rpId, 'credential_id': _credentialBase64Url, 'future': true},
      ];
      for (final passkey in mutations) {
        final map = v2Map()..['passkey'] = passkey;
        expect(
          () => BackupContainer.fromMap(map),
          throwsA(isA<RecoverBullException>()),
          reason: '$passkey',
        );
      }
    });

    test('rejects a non-integer version, including 2.0', () {
      for (final version in [2.0, '2']) {
        final map = v2Map()..['version'] = version;
        expect(
          () => BackupContainer.fromMap(map),
          throwsA(isA<RecoverBullException>()),
          reason: '$version',
        );
      }
    });

    test('rejects an unsupported later version', () {
      final map = v2Map()..['version'] = 3;
      expect(
        () => BackupContainer.fromMap(map),
        throwsA(isA<RecoverBullException>()),
      );
    });
  });

  group('credential id canonical encoding', () {
    test('accepts canonical unpadded base64url', () {
      expect(
        decodeCredentialId(_credentialBase64Url),
        HEX.decode(_credentialHex),
      );
    });

    test('round-trips both WebAuthn byte-length boundaries', () {
      for (final length in [1, 1023]) {
        final raw = List<int>.generate(length, (index) => index % 251);
        final encoded = encodeCredentialId(raw);
        expect(encoded.contains('='), isFalse);
        expect(decodeCredentialId(encoded), raw);
      }
    });

    test(
      'rejects padding, the standard alphabet and non-zero trailing bits',
      () {
        for (final value in ['', '$_credentialBase64Url==', 'AB', 'A+', 'A/']) {
          expect(
            () => decodeCredentialId(value),
            throwsA(isA<RecoverBullException>()),
            reason: value,
          );
        }
      },
    );

    test('rejects empty and oversized raw credential ids', () {
      expect(
        () => encodeCredentialId(const []),
        throwsA(isA<RecoverBullException>()),
      );
      expect(
        () => encodeCredentialId(List.filled(1024, 1)),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('rejects a credential id that is not canonical base64url in JSON', () {
      for (final value in ['$_credentialBase64Url=', 'AB', 'A+']) {
        final map = v2Map()
          ..['passkey'] = {'rp_id': _rpId, 'credential_id': value};
        expect(
          () => BackupContainer.fromMap(map),
          throwsA(isA<RecoverBullException>()),
          reason: value,
        );
      }
    });
  });

  group('relying-party canonicalization', () {
    test('accepts a canonical domain and folds ASCII uppercase', () {
      expect(canonicalRpId(_rpId), _rpId);
      expect(canonicalRpId('PASSKEY-DEMO.ETHICNOLOGY.COM'), _rpId);

      final map = v2Map()
        ..['passkey'] = {
          'rp_id': 'PASSKEY-DEMO.ETHICNOLOGY.COM',
          'credential_id': _credentialBase64Url,
        };
      final parsed = BackupContainer.fromMap(map) as PasskeyBackup;
      expect(parsed.rpId, _rpId);
      expect(parsed.toJson(), contains('"rp_id":"$_rpId"'));
    });

    test('rejects scheme, port, path, credentials and whitespace', () {
      for (final value in [
        'https://$_rpId',
        '$_rpId:443',
        '$_rpId/path',
        'user@$_rpId',
        ' $_rpId',
        '$_rpId ',
        'a\tb.com',
      ]) {
        expect(
          () => canonicalRpId(value),
          throwsA(isA<RecoverBullException>()),
          reason: value,
        );
      }
    });

    test('rejects empty, malformed and non-ASCII labels', () {
      for (final value in [
        '',
        '.$_rpId',
        '$_rpId.',
        'a..b.com',
        '-a.com',
        'a-.com',
        'exa_mple.com',
        'exämple.com',
        '${repeat('a', 64)}.com',
        '${repeat('a', 250)}.com',
      ]) {
        expect(
          () => canonicalRpId(value),
          throwsA(isA<RecoverBullException>()),
          reason: value,
        );
      }
    });

    test('rejects IP literals', () {
      for (final value in ['127.0.0.1', '::1', '[::1]']) {
        expect(
          () => canonicalRpId(value),
          throwsA(isA<RecoverBullException>()),
          reason: value,
        );
      }
    });

    test('accepts the maximum length and label boundaries', () {
      final longestLabel = '${repeat('a', 63)}.com';
      expect(canonicalRpId(longestLabel), longestLabel);

      final labels = <String>[];
      var remaining = 253;
      while (remaining > 0) {
        final length = remaining > 63 ? 63 : remaining;
        labels.add(repeat('a', length));
        remaining -= length + 1;
      }
      // Join with dots, trimming the extra separator the loop allowed for.
      final longest = labels.join('.');
      expect(longest.length, lessThanOrEqualTo(253));
      expect(canonicalRpId(longest), longest);
    });
  });

  group('container dispatch and version 1 compatibility', () {
    test('parses the version 1 fixture to the same bytes and JSON', () {
      final parsed = BackupContainer.fromJson(_goldenV1Json);
      expect(parsed, isA<BullBackup>());
      expect(parsed.toJson(), _goldenV1Json);
      expect(BullBackup.isValid(_goldenV1Json), isTrue);
      expect(BullBackup.isValid(_goldenV2Json), isFalse);
    });

    test('still accepts a version 1 backup with no version field', () {
      final map = jsonDecode(_goldenV1Json) as Map<String, dynamic>;
      map.remove('version');
      final parsed = BullBackup.fromJson(jsonEncode(map));
      expect(parsed.salt.length, 16);
    });

    test('BackupContainer.isValid accepts both formats', () {
      expect(BackupContainer.isValid(_goldenV1Json), isTrue);
      expect(BackupContainer.isValid(_goldenV2Json), isTrue);
      expect(BackupContainer.isValid('{}'), isFalse);
    });

    test('version 1 keeps rejecting version 2 and passkey metadata', () {
      expect(
        () => BullBackup.fromJson(_goldenV2Json),
        throwsA(isA<RecoverBullException>()),
      );
      final v1WithPasskey = v1Map()..['passkey'] = {'rp_id': _rpId};
      expect(
        () => BullBackup.fromMap(v1WithPasskey),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('version 1 keeps its non-null 16-byte salt requirement', () {
      final map = v1Map()..remove('salt');
      expect(
        () => BullBackup.fromMap(map),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('version 1 keeps its raw base64 decoding failure type', () {
      final map = v1Map()..['ciphertext'] = '***';
      expect(() => BullBackup.fromMap(map), throwsFormatException);
    });

    test('version 1 tolerates unknown root fields', () {
      final map = v1Map()..['future_field'] = 42;
      expect(() => BullBackup.fromMap(map), returnsNormally);
    });
  });

  group('version 2 creation and restore', () {
    final vaultKey = List<int>.generate(32, (index) => index + 1);
    final secret = utf8.encode('abandon abandon abandon abandon about');

    test('carries the caller-provided id and restores the secret', () {
      final backupId = List<int>.generate(32, (index) => 0x80 + (index % 64));
      final createdAt = DateTime.fromMillisecondsSinceEpoch(
        1700000000000,
        isUtc: true,
      );

      final backup = RecoverBull.createPasskeyBackup(
        backupId: backupId,
        rpId: _rpId,
        credentialId: HEX.decode(_credentialHex),
        secret: secret,
        backupKey: vaultKey,
        path: 'm/84\'/0\'/0\'',
        createdAt: createdAt,
      );

      expect(backup.id, backupId);
      expect(backup.createdAt, 1700000000000);
      expect(backup.path, 'm/84\'/0\'/0\'');
      expect(backup.rpId, _rpId);
      expect(backup.credentialId, HEX.decode(_credentialHex));

      final map = backup.toMap();
      expect(map.containsKey('salt'), isFalse);
      expect(map.containsKey('prf_salt'), isFalse);

      final parsed = BackupContainer.fromJson(backup.toJson()) as PasskeyBackup;
      expect(parsed.id, backupId);
      expect(
        RecoverBull.restoreBackup(backup: parsed, backupKey: vaultKey),
        secret,
      );
      // The widened restorer keeps accepting a version 1 container.
      final v1 = RecoverBull.createBackup(secret: secret, backupKey: vaultKey);
      expect(
        RecoverBull.restoreBackup(backup: v1, backupKey: vaultKey),
        secret,
      );
    });

    test('rejects a non-32-byte backup id', () {
      for (final length in [0, 31, 33]) {
        expect(
          () => RecoverBull.createPasskeyBackup(
            backupId: List.filled(length, 1),
            rpId: _rpId,
            credentialId: HEX.decode(_credentialHex),
            secret: secret,
            backupKey: vaultKey,
          ),
          throwsA(isA<RecoverBullException>()),
          reason: '$length bytes',
        );
      }
    });

    test('rejects a non-32-byte vault key', () {
      for (final length in [0, 31, 33]) {
        expect(
          () => RecoverBull.createPasskeyBackup(
            backupId: List.filled(32, 1),
            rpId: _rpId,
            credentialId: HEX.decode(_credentialHex),
            secret: secret,
            backupKey: List.filled(length, 1),
          ),
          throwsA(isA<RecoverBullException>()),
          reason: '$length bytes',
        );
      }
    });

    test('rejects empty and oversized plaintext', () {
      expect(
        () => RecoverBull.createPasskeyBackup(
          backupId: List.filled(32, 1),
          rpId: _rpId,
          credentialId: HEX.decode(_credentialHex),
          secret: const [],
          backupKey: vaultKey,
        ),
        throwsA(isA<RecoverBullException>()),
      );
      expect(
        () => RecoverBull.createPasskeyBackup(
          backupId: List.filled(32, 1),
          rpId: _rpId,
          credentialId: HEX.decode(_credentialHex),
          secret: List.filled(PasskeyBackup.maxPlaintextBytes + 1, 0),
          backupKey: vaultKey,
        ),
        throwsA(isA<RecoverBullException>()),
        reason: 'GCM fits ${PasskeyBackup.maxPlaintextBytes} bytes, not more',
      );
    });

    test('rejects a creation time before the Unix epoch', () {
      expect(
        () => RecoverBull.createPasskeyBackup(
          backupId: List.filled(32, 1),
          rpId: _rpId,
          credentialId: HEX.decode(_credentialHex),
          secret: secret,
          backupKey: vaultKey,
          createdAt: DateTime.fromMillisecondsSinceEpoch(-1, isUtc: true),
        ),
        throwsA(isA<RecoverBullException>()),
      );
    });

    test('rejects a tampered file envelope without returning plaintext', () {
      final backup = RecoverBull.createPasskeyBackup(
        backupId: List.filled(32, 3),
        rpId: _rpId,
        credentialId: HEX.decode(_credentialHex),
        secret: secret,
        backupKey: vaultKey,
      );
      final tampered = List<int>.from(backup.ciphertext);
      tampered[20] ^= 1;

      List<int>? restored;
      expect(() {
        restored = RecoverBull.restoreBackup(
          backup: PasskeyBackup(
            createdAt: backup.createdAt,
            id: backup.id,
            ciphertext: tampered,
            rpId: _rpId,
            credentialId: HEX.decode(_credentialHex),
          ),
          backupKey: vaultKey,
        );
      }, throwsA(isA<RecoverBullException>()));
      expect(restored, isNull);
    });

    test('version 1 and version 2 envelopes never cross-open', () {
      // Version 1 CBC bytes carried by a version 2 container: the GCM tag
      // cannot verify, and nothing falls back to CBC.
      final v1 = RecoverBull.createBackup(secret: secret, backupKey: vaultKey);
      expect(
        () => RecoverBull.restoreBackup(
          backup: PasskeyBackup(
            createdAt: v1.createdAt,
            id: v1.id,
            ciphertext: v1.ciphertext,
            rpId: _rpId,
            credentialId: HEX.decode(_credentialHex),
          ),
          backupKey: vaultKey,
        ),
        throwsA(
          isA<RecoverBullException>().having(
            (error) => error.message,
            'message',
            contains('AES-256-GCM'),
          ),
        ),
      );

      // A version 2 envelope carried by a version 1 container: the CBC HMAC
      // cannot verify, and nothing falls back to GCM. A 36-byte secret yields
      // the 64 bytes a version 1 container accepts, so only the construction
      // rejects it.
      final v2 = RecoverBull.createPasskeyBackup(
        backupId: List.filled(32, 7),
        rpId: _rpId,
        credentialId: HEX.decode(_credentialHex),
        secret: List.filled(36, 0x41),
        backupKey: vaultKey,
      );
      expect(v2.ciphertext, hasLength(64));
      expect(
        () => RecoverBull.restoreBackup(
          backup: BullBackup(
            createdAt: 1,
            id: v2.id,
            ciphertext: v2.ciphertext,
            salt: List.filled(16, 2),
          ),
          backupKey: vaultKey,
        ),
        throwsA(
          isA<RecoverBullException>().having(
            (error) => error.message,
            'message',
            isNot(contains('AES-256-GCM')),
          ),
        ),
      );
    });
  });
}
