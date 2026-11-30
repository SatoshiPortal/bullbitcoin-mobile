import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hex/hex.dart';
import 'package:recoverbull/recoverbull.dart';
import 'package:recoverbull/src/services/argon2.dart';
import 'package:recoverbull/src/services/encryption.dart';
import 'package:recoverbull/src/services/envelope_v2.dart';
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
final _vaultKey = HEX.decode(
  '606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f',
);

final _keys = PasskeyDerivation.deriveKeys(
  prfOutput: _prfOutput,
  rpId: _rpId,
  credentialId: _credentialId,
  backupId: _backupId,
);

// Independent known-answer server envelope: the 32-byte vault key wrapped
// under the passkey encryption key with the server AAD and the fixed nonce
// `000102030405060708090a0b`.
const _serverEnvelopeHex =
    '000102030405060708090a0bca4b4a357f2492008719dcaf3da10f3a64fc1066265528a0d87a361db548ad48679227c82d1154d40f937e8d8077eb06';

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

/// Version 1 response: AES-CBC/PKCS7 with an HMAC.
String _encryptedSecret(List<int> plaintext, List<int> encryptionKey) =>
    base64.encode(
      EncryptionService.mergeBytes(
        EncryptionService.encrypt(key: encryptionKey, plaintext: plaintext),
      ),
    );

/// Version 2 response: a 60-byte AES-256-GCM envelope, 59 or 61 bytes when the
/// wrapped secret is not the 32-byte vault key.
String _sealedServerSecret(
  List<int> plaintext, {
  List<int>? key,
  List<int>? backupId,
}) => base64.encode(
  V2Envelope.seal(
    key: key ?? _keys.encryptionKey,
    plaintext: plaintext,
    aad: V2Envelope.serverAad(backupId ?? _backupId),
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
  test('the fixture keys are the reviewed version 2 ones', () {
    expect(
      HEX.encode(_keys.encryptionKey),
      '3d14d910429a51282a9a9f4506885a65ec6af3510ca4c7a8b3387cc847d2eb1c',
    );
  });

  group('v2 store', () {
    test('posts the exact identifier, authentication key and envelope', () {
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

          // The vault key is wrapped in exactly 60 bytes: 80 standard Base64
          // characters, one 12-byte nonce, one 16-byte tag, no padding.
          final encoded = body['encrypted_secret'] as String;
          expect(encoded, hasLength(80));
          final envelope = base64.decode(encoded);
          expect(envelope, hasLength(60));
          expect(
            V2Envelope.open(
              key: _keys.encryptionKey,
              envelope: envelope,
              aad: V2Envelope.serverAad(_backupId),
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

    test('rejects invalid keys, ids and vault keys before any HTTP', () async {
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
              keys: (
                authenticationKey: _keys.authenticationKey,
                encryptionKey: List.filled(33, 1),
              ),
              backupKey: _vaultKey,
            ),
            () async => server.storeBackupKeyWithKeys(
              backupId: _backupId,
              keys: _keys,
              backupKey: List.filled(31, 1),
            ),
            () async => server.storeBackupKeyWithKeys(
              backupId: _backupId,
              keys: _keys,
              backupKey: List.filled(33, 1),
            ),
            () async => server.storeBackupKeyWithKeys(
              backupId: List.filled(31, 1),
              keys: _keys,
              backupKey: _vaultKey,
            ),
            () async => server.storeBackupKeyWithKeys(
              backupId: List.filled(33, 1),
              keys: _keys,
              backupKey: _vaultKey,
            ),
            () async {
              await server.fetchBackupKeyWithStatusWithKeys(
                backupId: List.filled(31, 1),
                keys: _keys,
              );
            },
            () async {
              await server.fetchBackupKeyWithStatusWithKeys(
                backupId: List.filled(33, 1),
                keys: _keys,
              );
            },
            () async {
              await server.trashBackupKeyWithStatusWithKeys(
                backupId: List.filled(31, 1),
                keys: _keys,
              );
            },
            () async {
              await server.trashBackupKeyWithStatusWithKeys(
                backupId: List.filled(33, 1),
                keys: _keys,
              );
            },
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
    test(
      'fetch posts the exact request and opens the known-answer envelope',
      () {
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
              'encrypted_secret': base64.encode(HEX.decode(_serverEnvelopeHex)),
              'attempt_status': _attemptStatus,
            },
          ),
        );
      },
    );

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
          body: {'encrypted_secret': _sealedServerSecret(_vaultKey)},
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
          body: {'encrypted_secret': _sealedServerSecret(_vaultKey)},
        ),
      );
    });

    test('rejects a server envelope that is not exactly 60 bytes', () {
      return _withServer(
        (server, captured) async {
          for (final length in [31, 33]) {
            await expectLater(
              server.fetchBackupKeyWithStatusWithKeys(
                backupId: _backupId,
                keys: _keys,
              ),
              throwsA(
                isA<KeyServerException>().having(
                  (error) => error.message,
                  'message',
                  contains('60 bytes'),
                ),
              ),
              reason: '${length + 28} byte envelope',
            );
          }
        },
        respond: (request, index) => _json(
          request,
          body: {
            'encrypted_secret': _sealedServerSecret(
              List<int>.filled(index == 0 ? 31 : 33, 1),
            ),
          },
        ),
      );
    });

    test('rejects a tampered server envelope through the GCM tag', () {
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
          final envelope = base64.decode(_sealedServerSecret(_vaultKey));
          envelope[envelope.length - 1] ^= 1;
          request.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'encrypted_secret': base64.encode(envelope)}));
          await request.response.close();
        },
      );
    });

    test('never authenticates a server envelope for another backup id', () {
      return _withServer(
        (server, captured) async {
          // The known-answer envelope is bound to _backupId: requesting it
          // under another 32-byte id must fail authentication and return no
          // vault key.
          final otherId = List<int>.filled(32, 0x11);
          await expectLater(
            server.fetchBackupKeyWithStatusWithKeys(
              backupId: otherId,
              keys: _keys,
            ),
            throwsA(isA<EncryptionException>()),
          );

          await expectLater(
            server.trashBackupKeyWithStatusWithKeys(
              backupId: otherId,
              keys: _keys,
            ),
            throwsA(isA<EncryptionException>()),
          );

          expect(captured.map((request) => request.uri.path), [
            '/fetch',
            '/trash',
          ]);
        },
        respond: (request, index) => _json(
          request,
          status: request.uri.path == '/trash' ? 202 : 200,
          body: {
            'encrypted_secret': base64.encode(HEX.decode(_serverEnvelopeHex)),
          },
        ),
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

          // The same v1 response is rejected by the v2 boundary: its envelope
          // is not the 60-byte AES-256-GCM server envelope.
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
