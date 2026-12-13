import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mempool/mempool.dart';
import 'package:primitives/primitives.dart';

const _genesis =
    '000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f';

void main() {
  late HttpServer server;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  });
  tearDown(() async => server.close(force: true));

  Future<Result<void, MempoolFailure>> check({
    BitcoinNetwork network = BitcoinNetwork.mainnet,
    Duration timeout = const Duration(seconds: 5),
  }) => MempoolServerProbe.check(
    address: '${server.address.address}:${server.port}',
    enableSsl: false,
    network: network,
    timeout: timeout,
  );

  Matcher failure(Matcher matcher) => isA<Err<void, MempoolFailure>>().having(
    (result) => result.failure,
    'failure',
    matcher,
  );

  for (final network in [BitcoinNetwork.mainnet, BitcoinNetwork.testnet]) {
    test('matches the returned Bitcoin genesis against $network', () async {
      server.listen((request) {
        final response = request.response;
        switch (request.uri.path) {
          case '/api/v1/blocks/tip/height':
            response.write('880000');
          case '/api/block/$_genesis':
            response.headers.contentType = ContentType.json;
            response.write('{"id":"$_genesis","height":0}');
          default:
            response.statusCode = HttpStatus.notFound;
        }
        response.close();
      });
      expect(
        await check(network: network),
        network == BitcoinNetwork.mainnet
            ? isA<Ok<void, MempoolFailure>>()
            : failure(isA<MempoolValidationNetworkMismatchFailure>()),
      );
    });
  }

  test('rejects a web page in place of the API', () async {
    server.listen((request) {
      request.response
        ..write('<!doctype html><title>Test</title>')
        ..close();
    });
    expect(
      await check(),
      failure(isA<MempoolValidationInvalidResponseFailure>()),
    );
  });

  for (final declared in [true, false]) {
    for (final oversizedTip in [true, false]) {
      test(
        'rejects an oversized ${oversizedTip ? 'tip' : 'genesis'} (${declared ? 'declared' : 'chunked'})',
        () async {
          server.listen((request) async {
            final isTip = request.uri.path.endsWith('/height');
            final response = request.response;
            response.headers.contentType = isTip
                ? ContentType.text
                : ContentType.json;
            final body = isTip ? '880000' : '{"id":"$_genesis","height":0}';
            if (isTip == oversizedTip) {
              final padded = '$body${' ' * 8192}';
              if (declared) {
                response.contentLength = padded.length;
                response.write(padded);
              } else {
                response.bufferOutput = false;
                response.write(padded.substring(0, 2048));
                await response.flush();
                response.write(padded.substring(2048));
              }
            } else {
              response.write(body);
            }
            await response.close();
          });
          expect(
            await check(),
            failure(isA<MempoolValidationInvalidResponseFailure>()),
          );
        },
      );
    }
  }

  test(
    'classifies a failed TLS handshake without falling back to HTTP',
    () async {
      final raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final clients = <Socket>[];
      addTearDown(() async {
        for (final client in clients) {
          client.destroy();
        }
        await raw.close();
      });
      raw.listen((client) {
        clients.add(client);
        client.listen((_) => client.writeln('HTTP/1.1 200 OK'));
      });
      expect(
        await MempoolServerProbe.check(
          address: '${raw.address.address}:${raw.port}',
          enableSsl: true,
          network: BitcoinNetwork.mainnet,
        ),
        failure(
          isA<MempoolValidationConnectionErrorFailure>().having(
            (error) => error.tls,
            'tls',
            isTrue,
          ),
        ),
      );
    },
  );

  test('a silent peer runs into the overall deadline', () async {
    server.listen((_) {});
    expect(
      await check(timeout: const Duration(milliseconds: 100)),
      failure(isA<MempoolValidationTimeoutFailure>()),
    );
  });

  test('refuses onion before network access', () async {
    expect(
      await MempoolServerProbe.check(
        address:
            'mempoolhqx4isw62xs7abwphsq7ldayuidyx2v2oethdhhj6mlo2r6ad.onion.',
        enableSsl: true,
        network: BitcoinNetwork.mainnet,
      ),
      failure(isA<MempoolValidationTorNotRunningFailure>()),
    );
  });

  test('never follows redirects from a clearnet endpoint', () async {
    final paths = <String>[];
    final base = 'http://${server.address.address}:${server.port}';
    server.listen((request) {
      paths.add(request.uri.path);
      request.response.redirect(Uri.parse('$base/redirected'));
    });
    expect(
      await check(),
      failure(isA<MempoolValidationNotMempoolServerFailure>()),
    );
    expect(paths, ['/api/v1/blocks/tip/height']);
  });
}
