import 'dart:convert';
import 'dart:io';

import 'package:bull_recoverbull/src/data/key_server_repository_impl.dart';
import 'package:bull_recoverbull/src/domain/entities/encrypted_vault.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_server_keys.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_key_fetch.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_passkey.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_failure.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_repository.dart';
import 'package:convert/convert.dart' as convert;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:recoverbull/recoverbull.dart' show PasskeyDerivation;
import 'package:secrets/secrets.dart' show VaultKey;

void main() {
  late HttpServer server;
  late KeyServerRepositoryImpl repository;
  late List<({String path, Map<String, dynamic> body})> requests;
  String? storedEnvelope;
  var closed = 0;

  final backupId = List<int>.generate(32, (i) => i + 1);
  const rpId = 'passkeys.example.com';
  final credentialId = List<int>.generate(16, (i) => 0x40 + i);
  final keys = PasskeyDerivation.deriveKeys(
    prfOutput: List<int>.generate(32, (i) => i + 100),
    rpId: rpId,
    credentialId: credentialId,
    backupId: backupId,
  );
  final serverKeys = PasskeyServerKeys(
    authenticationKey: keys.authenticationKey,
    encryptionKey: keys.encryptionKey,
  );

  EncryptedVault passkeyVault() => EncryptedVault.passkey(
    id: convert.hex.encode(backupId),
    passkey: VaultPasskey(rpId: rpId, credentialId: credentialId),
    ciphertext: List<int>.filled(29, 0x5a),
    createdAt: DateTime.utc(2026, 11, 20),
  );

  setUp(() async {
    requests = [];
    storedEnvelope = null;
    closed = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      requests.add((path: request.uri.path, body: body));
      switch (request.uri.path) {
        case '/store':
          storedEnvelope = body['encrypted_secret'] as String;
          request.response.statusCode = 201;
        case '/fetch':
          request.response.write(
            jsonEncode({
              'encrypted_secret': storedEnvelope,
              'attempt_status': {
                'version': 1,
                'total_attempts': 1,
                'total_requests': 2,
                'failed_attempts': 0,
                'remaining_attempts': 4,
                'window_started_at': '2026-11-09T00:01:02Z',
                'resets_at': '2026-11-09T12:01:02Z',
              },
            }),
          );
        case '/trash':
          request.response.statusCode = 202;
          request.response.write(
            jsonEncode({'encrypted_secret': storedEnvelope}),
          );
        default:
          request.response.statusCode = 404;
      }
      await request.response.close();
    });
    repository = KeyServerRepositoryImpl(
      server: Uri.parse('http://127.0.0.1:${server.port}'),
      transport: HttpClient(),
      releaseRoute: () async => closed++,
      operationTimeout: keyServerOperationTimeout(null),
    );
  });

  tearDown(() async {
    await repository.close();
    await server.close(force: true);
  });

  test('store, fetch and trash use the exact version 2 requests', () async {
    final vault = passkeyVault();
    final key = VaultKey('ab' * 32);

    expect(await repository.storeWithKeys(vault, serverKeys, key), isA<Ok>());
    expect(requests.single.path, '/store');
    expect(requests.single.body['identifier'], convert.hex.encode(backupId));
    expect(
      requests.single.body['authentication_key'],
      convert.hex.encode(keys.authenticationKey),
    );
    final envelope = base64.decode(
      requests.single.body['encrypted_secret'] as String,
    );
    expect(envelope.length, 60);
    expect(requests.single.body.containsKey('salt'), isFalse);

    switch (await repository.fetchWithKeys(vault, serverKeys)) {
      case Ok(:final value):
        expect(value.key.hex, key.hex);
        expect(value.observation?.requests, 2);
        expect(value.observation?.attempts, 1);
      case Err():
        fail('Expected an authenticated version 2 fetch');
    }
    expect(requests.last.path, '/fetch');
    expect(requests.last.body['identifier'], convert.hex.encode(backupId));
    expect(
      requests.last.body['authentication_key'],
      convert.hex.encode(keys.authenticationKey),
    );
    expect(requests.last.body.containsKey('encrypted_secret'), isFalse);

    switch (await repository.trashWithKeys(vault, serverKeys)) {
      case Ok(:final value):
        expect(value.key.hex, key.hex);
      case Err():
        fail('Expected an authenticated version 2 trash');
    }
    expect(requests.last.path, '/trash');
    expect(requests.last.body['identifier'], convert.hex.encode(backupId));
    expect(
      requests.last.body['authentication_key'],
      convert.hex.encode(keys.authenticationKey),
    );
    expect(closed, 0);
  });

  test('a version 1 vault is rejected before any version 2 request', () async {
    final vault = EncryptedVault(
      id: convert.hex.encode(backupId),
      salt: '22' * 16,
      ciphertext: List<int>.filled(64, 0),
      createdAt: DateTime.utc(2026),
    );
    final key = VaultKey('ab' * 32);

    expect(
      await repository.storeWithKeys(vault, serverKeys, key),
      isA<Err<void, RecoverBullFailure>>(),
    );
    expect(
      await repository.fetchWithKeys(vault, serverKeys),
      isA<Err<VaultKeyFetch, RecoverBullFailure>>(),
    );
    expect(
      await repository.trashWithKeys(vault, serverKeys),
      isA<Err<VaultKeyFetch, RecoverBullFailure>>(),
    );
    expect(requests, isEmpty);
  });
}
