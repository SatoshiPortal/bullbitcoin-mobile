import 'dart:io';

import 'package:recoverbull/recoverbull.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer server;
  late HttpClient client;
  final seen = <(String, String?)>[];
  late void Function(HttpRequest request) respond;

  setUp(() async {
    seen.clear();
    client = HttpClient();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      seen.add((
        request.uri.path,
        request.headers.value(HttpHeaders.authorizationHeader),
      ));
      respond(request);
      await request.response.close();
    });
  });
  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
  });

  KeyServer keyServer({String? authorization}) => KeyServer(
    address: Uri.parse('http://127.0.0.1:${server.port}'),
    client: client,
    authorization: authorization,
  );

  void refuse(HttpRequest request, {String? challenge}) {
    request.response.statusCode = HttpStatus.unauthorized;
    if (challenge != null) {
      request.response.headers.set(
        HttpHeaders.wwwAuthenticateHeader,
        challenge,
      );
    }
    request.response.write('{"error":"refused"}');
  }

  test('without a login no header is sent', () async {
    respond = refuse;
    await expectLater(keyServer().infos(), throwsA(isA<KeyServerException>()));
    expect(seen, [('/info', null)]);
  });

  test('a login is sent with every request', () async {
    respond = refuse;
    final server = keyServer(authorization: 'Basic eDp5');
    await expectLater(server.infos(), throwsA(isA<KeyServerException>()));
    await expectLater(
      server.fetchBackupKey(
        backupId: List.filled(32, 1),
        password: 'password'.codeUnits,
        salt: List.filled(16, 2),
      ),
      throwsA(isA<KeyServerException>()),
    );
    expect(seen, hasLength(2));
    expect(seen.map((request) => request.$2).toSet(), {'Basic eDp5'});
  });

  test('a login never follows a redirect', () async {
    respond = (request) {
      request.response.statusCode = HttpStatus.found;
      request.response.headers.set(HttpHeaders.locationHeader, '/elsewhere');
    };
    await expectLater(
      keyServer(authorization: 'Basic eDp5').infos(),
      throwsA(isA<KeyServerException>()),
    );
    expect(seen, [('/info', 'Basic eDp5')]);
  });

  test(
    'a refused login is told apart from a refused backup password',
    () async {
      respond = (request) =>
          refuse(request, challenge: 'Basic realm="Regtest"');
      await expectLater(
        keyServer().infos(),
        throwsA(isA<KeyServerAuthorizationException>()),
      );
      respond = refuse;
      await expectLater(
        keyServer().infos(),
        throwsA(isNot(isA<KeyServerAuthorizationException>())),
      );
    },
  );
}
