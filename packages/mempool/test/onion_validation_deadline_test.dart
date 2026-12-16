import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bull_tor/tor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mempool/src/data/http_mempool_server_validator.dart';
import 'package:mempool/src/domain/mempool_failure.dart';
import 'package:mempool/src/domain/ports/mempool_tor_session_port.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

final class _Client extends Mock implements HttpClient {}

final class _Request extends Mock implements HttpClientRequest {}

final class _Headers extends Mock implements HttpHeaders {}

final class _Body extends StreamView<List<int>> implements HttpClientResponse {
  _Body(super.stream);

  @override
  final headers = _Headers();
  @override
  int get statusCode => 200;
  @override
  bool get isRedirect => false;
  @override
  List<RedirectInfo> get redirects => const [];
  @override
  String get reasonPhrase => 'OK';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Route implements MempoolTorSessionPort {
  int closes = 0;

  @override
  Future<MempoolTorRoute?> open({required String serverUrl}) async =>
      MempoolTorRoute(
        TorProxyEndpoint(host: '127.0.0.1', port: 9050),
        () async => closes++,
      );
}

void main() {
  setUpAll(() => registerFallbackValue(Uri()));

  testWidgets('a progressing onion reply still reaches the overall deadline', (
    tester,
  ) async {
    final bytes = StreamController<List<int>>();
    final client = _Client();
    final request = _Request();
    final route = _Route();
    final response = _Body(bytes.stream);
    when(() => client.openUrl(any(), any())).thenAnswer((_) async => request);
    when(request.close).thenAnswer((_) async => response);
    final validator = HttpMempoolServerValidator(
      torSessionPort: route,
      torHttpClientFactory: const TorHttpClientFactory(),
    );
    Result<void, MempoolFailure>? result;
    try {
      final validation = HttpOverrides.runZoned(
        () => validator.validateServer(
          url: 'test.onion',
          network: BitcoinNetwork.mainnet,
          enableSsl: false,
        ),
        createHttpClient: (_) => client,
      ).then((value) => result = value);
      unawaited(validation);
      await tester.pump();
      for (var n = 0; n < 7; n++) {
        // Each interval is shorter than the receive timeout; the body never
        // reaches the byte cap, so only the wall-clock deadline can end it.
        bytes.add(Uint8List.fromList([0x20]));
        await tester.pump(const Duration(seconds: 15));
      }
      expect(
        result,
        isA<Err<void, MempoolFailure>>().having(
          (result) => result.failure,
          'timeout',
          isA<MempoolValidationTimeoutFailure>(),
        ),
      );
      expect(route.closes, 1);
      verify(request.abort).called(greaterThanOrEqualTo(1));
      verify(() => client.close(force: true)).called(greaterThanOrEqualTo(1));
    } finally {
      unawaited(bytes.close());
      await tester.pump();
    }
  });
}
