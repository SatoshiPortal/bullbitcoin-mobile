import 'dart:io';
import 'dart:convert';

import 'package:bull_recoverbull/src/data/key_server_repository_impl.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_failure.dart';
import 'package:bull_recoverbull/src/domain/entities/encrypted_vault.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_repository.dart';
import 'package:bull_tor/tor.dart' show TorConnectFailure;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show VaultKey;

void main() {
  late HttpServer server;
  late KeyServerRepositoryImpl repository;
  var status = 200;
  var body = 'not JSON';
  String? challenge;
  var closed = 0;
  String? storedEnvelope;
  var roundTrip = false;

  setUp(() async {
    status = 200;
    body = 'not JSON';
    challenge = null;
    closed = 0;
    storedEnvelope = null;
    roundTrip = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (roundTrip) {
        final payload =
            jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        if (request.uri.path == '/store') {
          storedEnvelope = payload['encrypted_secret'] as String;
          request.response.statusCode = 201;
        } else {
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
        }
        await request.response.close();
        return;
      }
      request.response.statusCode = status;
      request.response.headers.set('Retry-After', '15');
      if (challenge case final value?) {
        request.response.headers.set(HttpHeaders.wwwAuthenticateHeader, value);
      }
      request.response.write(body);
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

  test('a refused server login is not a wrong backup password', () async {
    status = 401;
    challenge = 'Basic realm="Regtest"';
    for (final (expected, header) in [
      (KeyServerFailureKind.login, challenge),
      (KeyServerFailureKind.credentials, null),
    ]) {
      challenge = header;
      expect(
        await repository.attempts({'ab' * 32}),
        isA<Err<Object?, RecoverBullFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<KeyServerFailure>().having((f) => f.kind, 'kind', expected),
        ),
      );
    }
  });

  test('malformed info crosses the real client as badResponse', () async {
    final result = await repository.probe();
    expect(result, isA<Err<void, RecoverBullFailure>>());
    switch (result) {
      case Err(failure: KeyServerFailure(:final kind)):
        expect(kind, KeyServerFailureKind.badResponse);
      default:
        fail('Expected a typed server failure');
    }
  });

  test('outage retains backoff without becoming a targeted lockout', () async {
    status = 503;
    final result = await repository.attempts({'ab' * 32});
    switch (result) {
      case Err(failure: KeyServerFailure(:final kind, :final retryAfter)):
        expect(kind, KeyServerFailureKind.unavailable);
        expect(retryAfter, const Duration(seconds: 15));
      default:
        fail('Expected an unavailable server');
    }
  });

  test('a server error keeps its HTTP status as the cause', () async {
    status = 503;
    switch (await repository.probe()) {
      case Err(failure: KeyServerFailure(:final cause, :final httpStatus)):
        expect(cause, KeyServerUnreachableCause.httpError);
        expect(httpStatus, 503);
      default:
        fail('Expected an HTTP error');
    }
  });

  test('a malformed answer is named a bad response', () async {
    switch (await repository.probe()) {
      case Err(failure: KeyServerFailure(:final cause)):
        expect(cause, KeyServerUnreachableCause.badResponse);
      default:
        fail('Expected a bad response');
    }
  });

  test('a dead local Tor session is named, not a server outage', () async {
    final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = dead.port;
    await dead.close();
    TorConnectFailure? reported;
    final transport = HttpClient();
    final orphan = KeyServerRepositoryImpl(
      server: Uri.parse('http://127.0.0.1:$port'),
      transport: transport,
      releaseRoute: () async {},
      operationTimeout: keyServerOperationTimeout(null),
      takeConnectFailure: () {
        final failure = reported;
        reported = null;
        return failure;
      },
    );
    // The SOCKS layer reports the dead proxy just before the request fails.
    transport.connectionFactory = (uri, proxyHost, proxyPort) {
      reported = TorConnectFailure.proxyUnreachable;
      return Socket.startConnect(uri.host, uri.port);
    };
    switch (await orphan.probe()) {
      case Err(failure: KeyServerFailure(:final kind, :final cause)):
        expect(kind, KeyServerFailureKind.unavailable);
        expect(cause, KeyServerUnreachableCause.proxyGone);
      default:
        fail('Expected a gone proxy');
    }
    await orphan.close();
  });

  test('close releases the owned route exactly once', () async {
    await Future.wait([repository.close(), repository.close()]);
    expect(closed, 1);
    expect(await repository.probe(), isA<Err<void, RecoverBullFailure>>());
  });

  test('only a targeted 429 is a lockout', () async {
    status = 429;
    final poll = await repository.attempts({'ab' * 32});
    switch (poll) {
      case Err(failure: KeyServerFailure(:final kind)):
        expect(kind, KeyServerFailureKind.unavailable);
      default:
        fail('Expected unavailable telemetry');
    }
    final vault = EncryptedVault(
      id: '11' * 32,
      salt: '22' * 16,
      ciphertext: List.filled(64, 0),
      createdAt: DateTime.utc(2026),
    );
    switch (await repository.fetch(vault, 'synthetic password')) {
      case Err(failure: KeyServerFailure(:final kind)):
        expect(kind, KeyServerFailureKind.locked);
      default:
        fail('Expected targeted lockout');
    }
  });

  test('fetch preserves authenticated key and exact attempt status', () async {
    roundTrip = true;
    final vault = EncryptedVault(
      id: '11' * 32,
      salt: '22' * 16,
      ciphertext: List.filled(64, 0),
      createdAt: DateTime.utc(2026),
    );
    final key = VaultKey('ab' * 32);
    expect(await repository.store(vault, 'synthetic password', key), isA<Ok>());
    switch (await repository.fetch(vault, 'synthetic password')) {
      case Ok(:final value):
        expect(value.key.hex, key.hex);
        expect(value.observation?.requests, 2);
        expect(value.observation?.attempts, 1);
        expect(
          value.observation?.windowStartedAt,
          DateTime.utc(2026, 11, 9, 0, 1, 2),
        );
      case Err():
        fail('Expected authenticated fetch');
    }
  });
}
