import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hex/hex.dart';
import 'package:recoverbull/recoverbull.dart';
import 'package:recoverbull/src/services/argon2.dart';
import 'package:recoverbull/src/services/encryption.dart';
import 'package:test/test.dart';

class _Captured {
  _Captured(this.method, this.uri, this.body);

  final String method;
  final Uri uri;
  final String body;
}

const _rpId = 'passkey-demo.ethicnology.com';

final _backupId = HEX.decode(
  '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f',
);
final _credentialId = HEX.decode('202122232425262728292a2b2c2d2e2f');
final _prfOutput = HEX.decode(
  '404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f',
);
final _vaultKey = List<int>.generate(32, (index) => index + 1);

final _keys = PasskeyDerivation.deriveKeys(
  prfOutput: _prfOutput,
  rpId: _rpId,
  credentialId: _credentialId,
  backupId: _backupId,
);

final _attemptStatus = {
  'version': 1,
  'total_attempts': 3,
  'total_requests': 5,
  'failed_attempts': 2,
  'remaining_attempts': 7,
  'window_started_at': '2026-11-30T00:00:00Z',
  'previous_attempt_at': null,
  'resets_at': '2026-11-30T01:00:00Z',
};

String _encryptedSecret(List<int> plaintext, List<int> encryptionKey) =>
    base64.encode(
      EncryptionService.mergeBytes(
        EncryptionService.encrypt(key: encryptionKey, plaintext: plaintext),
      ),
    );

Future<void> _json(
  HttpRequest request, {
  int status = 200,
  Object? body,
  Map<String, String> headers = const {},
}) async {
  request.response.statusCode = status;
  request.response.headers.contentType = ContentType.json;
  headers.forEach((name, value) => request.response.headers.set(name, value));
  if (body != null) request.response.write(jsonEncode(body));
  await request.response.close();
}

Future<T> _withServer<T>(
  Future<T> Function(KeyServer server, List<_Captured> captured) body, {
  required Future<void> Function(HttpRequest request, int index) respond,
}) async {
  final captured = <_Captured>[];
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final requestBody = await utf8.decoder.bind(request).join();
    captured.add(_Captured(request.method, request.uri, requestBody));
    await respond(request, captured.length - 1);
  });

  final client = HttpClient();
  final keyServer = KeyServer(
    address: Uri.parse('http://127.0.0.1:${server.port}'),
    client: client,
  );
  try {
    return await body(keyServer, captured);
  } finally {
    client.close(force: true);
    await server.close(force: true);
  }
}

void main() {
  group('v2 store', () {
    test('posts the exact identifier, authentication key and ciphertext', () {
      return _withServer(
        (server, captured) async {
          await server.storeBackupKeyWithKeys(
            backupId: _backupId,
            keys: _keys,
            backupKey: _vaultKey,
          );

          expect(captured, hasLength(1));
          final request = captured.single;
          expect(request.method, 'POST');
          expect(request.uri.path, '/store');

          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body.keys.toList(), [
            'identifier',
            'authentication_key',
            'encrypted_secret',
          ]);
          expect(body['identifier'], HEX.encode(_backupId));
          expect(
            body['authentication_key'],
            HEX.encode(_keys.authenticationKey),
          );

          final encrypted = base64.decode(body['encrypted_secret'] as String);
          final split = EncryptionService.splitBytes(encrypted);
          expect(
            EncryptionService.decrypt(
              key: _keys.encryptionKey,
              ciphertext: split.ciphertext,
              nonce: split.nonce,
              hmac: split.hmac,
            ),
            _vaultKey,
          );
        },
        respond: (request, index) =>
            _json(request, status: 201, body: const {}),
      );
    });

    test('preserves the v1 wrapper and its legacy key lengths', () {
      final password = utf8.encode('legacy-password');
      final salt = List<int>.filled(16, 0x42);
      final legacyKey = List<int>.filled(16, 0x24);
      final derived = Argon2.computeTwoKeysFromPassword(
        password: utf8.decode(password),
        salt: salt,
        length: 32,
      );

      return _withServer(
        (server, captured) async {
          await server.storeBackupKey(
            backupId: _backupId,
            password: password,
            backupKey: legacyKey,
            salt: salt,
          );

          final body = jsonDecode(captured.single.body) as Map<String, dynamic>;
          expect(body['identifier'], HEX.encode(_backupId));
          expect(body['authentication_key'], HEX.encode(derived.$1));

          final encrypted = base64.decode(body['encrypted_secret'] as String);
          final split = EncryptionService.splitBytes(encrypted);
          expect(
            EncryptionService.decrypt(
              key: derived.$2,
              ciphertext: split.ciphertext,
              nonce: split.nonce,
              hmac: split.hmac,
            ),
            legacyKey,
          );
        },
        respond: (request, index) =>
            _json(request, status: 201, body: const {}),
      );
    });

    test('rejects invalid keys before any HTTP request', () async {
      await _withServer(
        (server, captured) async {
          final cases = <Future<void> Function()>[
            () async => server.storeBackupKeyWithKeys(
              backupId: _backupId,
              keys: (
                authenticationKey: List.filled(31, 1),
                encryptionKey: _keys.encryptionKey,
              ),
              backupKey: _vaultKey,
            ),
            () async => server.storeBackupKeyWithKeys(
              backupId: _backupId,
              keys: (
                authenticationKey: _keys.authenticationKey,
                encryptionKey: List.filled(31, 1),
              ),
              backupKey: _vaultKey,
            ),
            () async => server.storeBackupKeyWithKeys(
              backupId: _backupId,
              keys: _keys,
              backupKey: List.filled(31, 1),
            ),
            () async {
              await server.fetchBackupKeyWithStatusWithKeys(
                backupId: _backupId,
                keys: (
                  authenticationKey: List.filled(31, 1),
                  encryptionKey: _keys.encryptionKey,
                ),
              );
            },
            () async {
              await server.trashBackupKeyWithStatusWithKeys(
                backupId: _backupId,
                keys: (
                  authenticationKey: _keys.authenticationKey,
                  encryptionKey: List.filled(33, 1),
                ),
              );
            },
          ];

          for (final attempt in cases) {
            await expectLater(attempt(), throwsA(isA<KeyServerException>()));
          }
          expect(captured, isEmpty);
        },
        respond: (request, index) =>
            _json(request, status: 201, body: const {}),
      );
    });

    test('maps a non-201 store response to the unchanged error', () {
      return _withServer(
        (server, captured) async {
          await expectLater(
            server.storeBackupKeyWithKeys(
              backupId: _backupId,
              keys: _keys,
              backupKey: _vaultKey,
            ),
            throwsA(
              isA<KeyServerException>().having(
                (error) => error.code,
                'code',
                500,
              ),
            ),
          );
        },
        respond: (request, index) =>
            _json(request, status: 500, body: const {'error': 'boom'}),
      );
    });
  });

  group('v2 fetch and trash', () {
    test('fetch posts the exact request and returns the 32-byte vault key', () {
      return _withServer(
        (server, captured) async {
          final result = await server.fetchBackupKeyWithStatusWithKeys(
            backupId: _backupId,
            keys: _keys,
          );

          expect(result.backupKey, _vaultKey);
          final status = result.attemptStatus;
          expect(status, isNotNull);
          expect(status!.totalAttempts, 3);
          expect(status.totalRequests, 5);
          expect(status.failedAttempts, 2);
          expect(status.remainingAttempts, 7);

          final request = captured.single;
          expect(request.method, 'POST');
          expect(request.uri.path, '/fetch');
          expect(
            request.body,
            jsonEncode({
              'identifier': HEX.encode(_backupId),
              'authentication_key': HEX.encode(_keys.authenticationKey),
            }),
          );
        },
        respond: (request, index) => _json(
          request,
          body: {
            'encrypted_secret': _encryptedSecret(
              _vaultKey,
              _keys.encryptionKey,
            ),
            'attempt_status': _attemptStatus,
          },
        ),
      );
    });

    test('fetch leaves attemptStatus null when the server omits it', () {
      return _withServer(
        (server, captured) async {
          final result = await server.fetchBackupKeyWithStatusWithKeys(
            backupId: _backupId,
            keys: _keys,
          );
          expect(result.backupKey, _vaultKey);
          expect(result.attemptStatus, isNull);
        },
        respond: (request, index) => _json(
          request,
          body: {
            'encrypted_secret': _encryptedSecret(
              _vaultKey,
              _keys.encryptionKey,
            ),
          },
        ),
      );
    });

    test('trash posts to /trash, accepts 202 and returns the vault key', () {
      return _withServer(
        (server, captured) async {
          final result = await server.trashBackupKeyWithStatusWithKeys(
            backupId: _backupId,
            keys: _keys,
          );

          expect(result.backupKey, _vaultKey);
          expect(result.attemptStatus, isNull);
          final request = captured.single;
          expect(request.method, 'POST');
          expect(request.uri.path, '/trash');
          expect(
            request.body,
            jsonEncode({
              'identifier': HEX.encode(_backupId),
              'authentication_key': HEX.encode(_keys.authenticationKey),
            }),
          );
        },
        respond: (request, index) => _json(
          request,
          status: 202,
          body: {
            'encrypted_secret': _encryptedSecret(
              _vaultKey,
              _keys.encryptionKey,
            ),
          },
        ),
      );
    });

    test('rejects a v2 response whose vault key is not exactly 32 bytes', () {
      return _withServer(
        (server, captured) async {
          for (final length in [31, 33]) {
            await expectLater(
              server.fetchBackupKeyWithStatusWithKeys(
                backupId: _backupId,
                keys: _keys,
              ),
              throwsA(isA<KeyServerException>()),
              reason: '$length bytes',
            );
          }
        },
        respond: (request, index) => _json(
          request,
          body: {
            'encrypted_secret': _encryptedSecret(
              List<int>.filled(index == 0 ? 31 : 33, 1),
              _keys.encryptionKey,
            ),
          },
        ),
      );
    });

    test('rejects a tampered v2 response through the HMAC', () {
      return _withServer(
        (server, captured) async {
          await expectLater(
            server.fetchBackupKeyWithStatusWithKeys(
              backupId: _backupId,
              keys: _keys,
            ),
            throwsA(isA<EncryptionException>()),
          );
        },
        respond: (request, index) async {
          final encrypted = base64.decode(
            _encryptedSecret(_vaultKey, _keys.encryptionKey),
          );
          encrypted[encrypted.length - 1] ^= 1;
          request.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'encrypted_secret': base64.encode(encrypted)}));
          await request.response.close();
        },
      );
    });

    test('the v1 fetch wrapper keeps its legacy key length acceptance', () {
      final password = utf8.encode('legacy-password');
      final salt = List<int>.filled(16, 0x42);
      final legacyKey = List<int>.filled(31, 0x24);
      final derived = Argon2.computeTwoKeysFromPassword(
        password: utf8.decode(password),
        salt: salt,
        length: 32,
      );

      return _withServer(
        (server, captured) async {
          final result = await server.fetchBackupKeyWithStatus(
            backupId: _backupId,
            password: password,
            salt: salt,
          );
          expect(result.backupKey, legacyKey);
          expect(result.attemptStatus?.totalAttempts, 3);

          expect(
            captured.single.body,
            jsonEncode({
              'identifier': HEX.encode(_backupId),
              'authentication_key': HEX.encode(derived.$1),
            }),
          );

          // The same response is rejected by the v2 boundary.
          await expectLater(
            server.fetchBackupKeyWithStatusWithKeys(
              backupId: _backupId,
              keys: _keys,
            ),
            throwsA(isA<KeyServerException>()),
          );
        },
        respond: (request, index) => _json(
          request,
          body: {
            'encrypted_secret': _encryptedSecret(
              legacyKey,
              index == 0 ? derived.$2 : _keys.encryptionKey,
            ),
            'attempt_status': _attemptStatus,
          },
        ),
      );
    });

    test('the v1 trash wrapper keeps its request and accepted status', () {
      final password = utf8.encode('legacy-password');
      final salt = List<int>.filled(16, 0x42);
      final legacyKey = List<int>.filled(20, 0x24);
      final derived = Argon2.computeTwoKeysFromPassword(
        password: utf8.decode(password),
        salt: salt,
        length: 32,
      );

      return _withServer(
        (server, captured) async {
          final result = await server.trashBackupKeyWithStatus(
            backupId: _backupId,
            password: password,
            salt: salt,
          );
          expect(result.backupKey, legacyKey);

          final request = captured.single;
          expect(request.method, 'POST');
          expect(request.uri.path, '/trash');
          expect(
            request.body,
            jsonEncode({
              'identifier': HEX.encode(_backupId),
              'authentication_key': HEX.encode(derived.$1),
            }),
          );
        },
        respond: (request, index) => _json(
          request,
          status: 202,
          body: {'encrypted_secret': _encryptedSecret(legacyKey, derived.$2)},
        ),
      );
    });

    test('a 429 keeps the rate-limit exception and retry-after', () {
      return _withServer(
        (server, captured) async {
          await expectLater(
            server.fetchBackupKeyWithStatusWithKeys(
              backupId: _backupId,
              keys: _keys,
            ),
            throwsA(
              isA<KeyServerRateLimitedException>()
                  .having((error) => error.code, 'code', 429)
                  .having((error) => error.attempts, 'attempts', 3)
                  .having(
                    (error) => error.retryAfter,
                    'retryAfter',
                    const Duration(seconds: 120),
                  ),
            ),
          );
        },
        respond: (request, index) => _json(
          request,
          status: 429,
          headers: const {'retry-after': '120'},
          body: const {
            'error': 'rate limited',
            'requested_at': '2026-11-30T00:00:00Z',
            'rate_limit_cooldown': 5,
            'attempts': 3,
          },
        ),
      );
    });
  });
}
