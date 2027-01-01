import 'dart:async';
import 'dart:io';

import 'package:bull_recoverbull/src/data/key_server_session_repository_impl.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_failure.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_route_port.dart';
import 'package:bull_tor/tor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

void main() {
  Future<Duration> operationTimeoutThrough(TorTransport transport) async {
    final sessions = KeyServerSessionRepositoryImpl(
      _Routes(transport),
      const TorHttpClientFactory(),
    );
    final result = await sessions.open(Uri.parse('http://server.onion'));
    final server = switch (result) {
      Ok(:final value) => value,
      Err(:final failure) => fail('$failure'),
    };
    addTearDown(server.close);
    return server.operationTimeout;
  }

  // Tor's own budget must expire first so its reason, not a bare timeout, reaches the user.
  test('an operation outlasts the Tor connect budget of its route', () async {
    for (final transport in TorTransport.values) {
      expect(
        await operationTimeoutThrough(transport),
        greaterThan(transport.connectBudget),
      );
    }
  });

  test('Snowflake gives a key-server operation a longer budget', () async {
    expect(
      await operationTimeoutThrough(TorTransport.snowflake),
      greaterThan(await operationTimeoutThrough(TorTransport.direct)),
    );
  });

  test('a login is sent to its own server only', () async {
    final proxy = await _SocksKeyServer.start();
    addTearDown(proxy.close);
    final sessions = KeyServerSessionRepositoryImpl(
      _Routes(
        TorTransport.direct,
        port: proxy.port,
        authorization: RecoverBullAuthorization(
          server: Uri.parse('http://server.onion'),
          header: 'Basic login',
        ),
      ),
      const TorHttpClientFactory(),
    );
    for (final url in ['http://server.onion', 'http://other.onion']) {
      switch (await sessions.open(Uri.parse(url))) {
        case Ok(:final value):
          final _ = await value.probe();
          await value.close();
        case Err(:final failure):
          fail('$failure');
      }
    }
    expect(proxy.requests, hasLength(2));
    expect(proxy.requests.first, contains('host: server.onion'));
    expect(proxy.requests.first, contains('authorization: basic login'));
    expect(proxy.requests.last, contains('host: other.onion'));
    expect(proxy.requests.last, isNot(contains('authorization')));
  });

  test(
    'loopback and clearnet servers are rejected before opening a route',
    () async {
      final routes = _Routes(TorTransport.direct);
      final sessions = KeyServerSessionRepositoryImpl(
        routes,
        const TorHttpClientFactory(),
      );
      for (final url in ['http://127.0.0.1:1234', 'http://example.com']) {
        expect(await sessions.open(Uri.parse(url)), isA<Err>());
      }
      expect(routes.opens, 0);
    },
  );
}

/// A SOCKS5 proxy that answers every request itself with 503.
final class _SocksKeyServer {
  final ServerSocket _server;
  final requests = <String>[];

  _SocksKeyServer._(this._server) {
    _server.listen(_serve);
  }

  static Future<_SocksKeyServer> start() async =>
      _SocksKeyServer._(await ServerSocket.bind('127.0.0.1', 0));

  int get port => _server.port;

  Future<void> close() => _server.close();

  void _serve(Socket socket) {
    var step = 0;
    final request = StringBuffer();
    socket.listen((bytes) {
      switch (step) {
        case 0:
          step = 1;
          socket.add([5, 0]);
        case 1:
          step = 2;
          socket.add([5, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
        default:
          request.write(String.fromCharCodes(bytes));
          if (!request.toString().contains('\r\n\r\n')) return;
          requests.add(request.toString().toLowerCase());
          socket.write(
            'HTTP/1.1 503 Unavailable\r\n'
            'Content-Length: 0\r\nConnection: close\r\n\r\n',
          );
          unawaited(socket.flush().then((_) => socket.close()));
      }
    }, onError: (Object _) {});
  }
}

final class _Routes implements RecoverBullRoutePort {
  final TorTransport transport;
  int opens = 0;

  final int port;
  final RecoverBullAuthorization? authorization;

  _Routes(this.transport, {this.port = 9050, this.authorization});

  @override
  Future<Result<RecoverBullRoute, RecoverBullFailure>> open({
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async {
    opens++;
    return Ok(
      RecoverBullRoute(
        TorRoute(
          source: TorSource.embedded,
          endpoint: TorProxyEndpoint(host: '127.0.0.1', port: port),
          evidence: TorReadinessEvidence.embeddedBootstrap,
          transport: transport,
        ),
        () async {},
        authorization: authorization,
      ),
    );
  }

  @override
  bool get snowflakeAvailable => true;

  @override
  Stream<TorConnectionState> watch() => const Stream.empty();
}
