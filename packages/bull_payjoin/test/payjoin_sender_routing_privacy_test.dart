import 'dart:async';
import 'dart:convert';
import 'dart:io' show HandshakeException, SocketException;
import 'dart:math';
import 'dart:typed_data';

import 'package:bull_payjoin/bull_payjoin.dart'
    show PayjoinLogCode, PayjoinLogEvent, PayjoinLogPort;
import 'package:bull_payjoin/src/engine/payjoin_constants.dart';
import 'package:bull_payjoin/src/engine/payjoin_logger.dart';
import 'package:bull_payjoin/src/engine/pdk_payjoin_datasource.dart';
import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:mocktail/mocktail.dart';
import 'package:payjoin/payjoin.dart' as pdk;
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import 'support/late_pq_response_dio.dart';
import 'support/test_codec.dart';

// Public ORIGINAL_PSBT and OHTTP key fixtures from payjoin-test-utils.
const _originalPsbt =
    'cHNidP8BAHMCAAAAAY8nutGgJdyYGXWiBEb45Hoe9lWGbkxh/6bNiOJdCDuDAAAAAAD+////AtyVuAUAAAAAF6kUHehJ8GnSdBUOOv6ujXLrWmsJRDCHgIQeAAAAAAAXqRR3QJbbz0hnQ8IvQ0fptGn+votneofTAAAAAAEBIKgb1wUAAAAAF6kU3k4ekGHKWRNbA1rV5tR5kEVDVNCHAQcXFgAUx4pFclNVgo1WWAdN1SYNX8tphTABCGsCRzBEAiB8Q+A6dep+Rz92vhy26lT0AjZn4PRLi8Bf9qoB/CMk0wIgP/Rj2PWZ3gEjUkTlhDRNAQ0gXwTO7t9n+V14pZ6oljUBIQMVmsAaoNWHVMS02LfTSe0e388LNitPa1UQZyOihY+FFgABABYAFEb2Giu6c4KO5YW0pfw3lGp9jMUUAAA=';
const _ohttpKeys =
    'AQAWBFJz2qj2TN+Ajx6UA5gJ9kf8Icposr0x5zCpxX3zaISy54JuL6GtK58jiBV2WqZ7H1bMcsZpg0BpiYaHgO5Zmx8ABAABAAM=';
const _expiredBip21 =
    'bitcoin:2N47mmrWXsNBvQR6k78hWJoTji57zXwNcU7?pjos=0&pj=HTTPS://PJ.BULLBITCOIN.COM/TXJCGKTKXLUUZ%23EX1WKV8CEC-OH1QYPM59NK2LXXS4890SUAXXYT25Z2VAPHP0X7YEYCJXGWAG6UG9ZU6NQ-RK1Q0DJS3VVDXWQQTLQ8022QGXSX7ML9PHZ6EDSF6AKEWQG758JPS2EV';

final class _CaptureLogPort implements PayjoinLogPort {
  final events = <PayjoinLogEvent>[];

  @override
  void write(PayjoinLogEvent event) => events.add(event);
}

final class _FakePqKeys extends Fake implements pdk.PqKeys {}

final class _FakeDecapsulationException extends Fake
    implements pdk.DecapsulationException {}

final class _UnknownPqStep extends Fake implements pdk.PqKeyFetchStep {}

void main() {
  group('advertised sender PQ', () {
    const network = BitcoinNetwork.testnet;
    TypeMatcher<SendCreationException> failed({
      required bool originalMayBeDelivered,
    }) => isA<SendCreationException>().having(
      (error) => error.originalMayBeDelivered,
      'originalMayBeDelivered',
      originalMayBeDelivered,
    );
    final terminalFailure = failed(originalMayBeDelivered: false);
    late Dio dio;
    late PdkPayjoinDatasource datasource;
    late List<RequestOptions> requests;
    late int? requestsAtPersist;
    late void Function(RequestOptions, RequestInterceptorHandler) reply;

    setUp(() {
      requests = [];
      requestsAtPersist = null;
      reply = (options, handler) {
        handler.resolve(
          Response<List<int>>(
            requestOptions: options,
            data: [0], // Not an OHTTP response: native PQ returns Retry.
            statusCode: 200,
          ),
        );
      };
      dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            reply(options, handler);
          },
        ),
      );
    });

    tearDown(() async {
      await datasource.dispose();
      dio.close(force: true);
    });

    Future<void> send(
      String offer, {
      BitcoinNetwork onNetwork = network,
      Dio? transport,
      SenderPqKeyResponse? keyResponse,
      List<Uri>? servers,
    }) {
      datasource = PdkPayjoinDatasource(
        dio: transport ?? dio,
        log: PayjoinLogger.silent,
        codec: const TestPayjoinCodec(),
        senderPqKeyResponse: keyResponse,
        servers:
            servers ??
            [
              Uri.https('relay.example.com'), // Same operator as the directory.
              Uri.https('relay.example.org'),
            ],
      );
      return datasource.createSender(
        walletId: 'fixture-wallet',
        network: onNetwork,
        request: datasource.prepareSenderRequest(offer),
        originalPsbt: _originalPsbt,
        amountSat: 10000,
        networkFeesSatPerVb: 4,
        persistBeforePost: (_) async => requestsAtPersist = requests.length,
      );
    }

    final independentRelays = [
      Uri.https('relay.example.org'),
      Uri.https('relay.example.net'),
    ];

    void transient(RequestOptions request, RequestInterceptorHandler handler) =>
        handler.reject(
          DioException.connectionError(requestOptions: request, reason: 'test'),
        );

    void ok(RequestOptions request, RequestInterceptorHandler handler) =>
        handler.resolve(
          Response<List<int>>(
            requestOptions: request,
            data: [0],
            statusCode: 200,
          ),
        );

    for (final hanging in [false, true]) {
      test('PQ transport ${hanging ? 'hang' : 'transient failure'} rotates', () {
        fakeAsync((time) {
          reply = (request, handler) {
            if (requests.length == 1) {
              if (!hanging) transient(request, handler);
            } else {
              ok(request, handler);
            }
          };
          final keys = _FakePqKeys();
          var nativeResponses = 0;
          var applied = false;
          Object? failure;
          unawaited(
            send(
              _offer(),
              servers: independentRelays,
              keyResponse: (_, _, _) {
                expect(requests, hasLength(2));
                expect(requestsAtPersist, isNull);
                nativeResponses++;
                return (
                  step: pdk.ReadyPqKeyFetchStep(keys),
                  withKeys: (builder, received) {
                    expect(received, same(keys));
                    expect(requestsAtPersist, isNull);
                    applied = true;
                    return builder; // Native key application is covered by regtest.
                  },
                );
              },
            ).then<void>(
              (_) => fail('the original response is not OHTTP'),
              onError: (Object error) => failure = error,
            ),
          );
          time.elapse(hanging ? const Duration(seconds: 5) : Duration.zero);
          expect(failure, failed(originalMayBeDelivered: true));
          expect(nativeResponses, 1);
          expect(applied, isTrue);
          expect(requestsAtPersist, 2);
          // The unchanged original-post path tries both relays on a bad reply.
          expect(requests, hasLength(4));
          expect(requests[1].uri.host, isNot(requests[0].uri.host));
          expect(requests[1].data, isNot(orderedEquals(requests[0].data)));
          if (hanging) expect(requests.first.cancelToken?.isCancelled, isTrue);
        });
      });
    }

    test('PQ transport and native retry share three attempts', () async {
      reply = (request, handler) =>
          (requests.length == 2 ? ok : transient)(request, handler);
      var nativeResponses = 0;
      await expectLater(
        send(
          _offer(),
          servers: independentRelays,
          keyResponse: (fetch, body, context) {
            nativeResponses++;
            return (
              step: fetch.processResponse(response: body, ohttpCtx: context),
              withKeys: (_, _) => fail('unexpected key application'),
            );
          },
        ),
        throwsA(terminalFailure),
      );
      expect(nativeResponses, 1);
      expect(requests, hasLength(3));
      expect(requestsAtPersist, isNull);
    });

    test('PQ transport disposal prevents another request', () async {
      reply = (request, handler) {
        unawaited(datasource.dispose());
        transient(request, handler);
      };
      await expectLater(
        send(_offer(), servers: independentRelays),
        throwsA(terminalFailure),
      );
      expect(requests, hasLength(1));
      expect(requestsAtPersist, isNull);
    });

    for (final (type, status, cause, attempts) in [
      (DioExceptionType.badResponse, 302, null, 1),
      (DioExceptionType.badResponse, 408, null, 3),
      (DioExceptionType.badResponse, 500, null, 3),
      (DioExceptionType.badResponse, 502, null, 3),
      (DioExceptionType.badResponse, 504, null, 3),
      (DioExceptionType.badResponse, 429, null, 1),
      (DioExceptionType.badResponse, 501, null, 1),
      (DioExceptionType.badResponse, null, null, 1),
      (DioExceptionType.connectionTimeout, null, null, 3),
      (DioExceptionType.sendTimeout, null, null, 3),
      (DioExceptionType.receiveTimeout, null, null, 3),
      (DioExceptionType.unknown, null, StateError('opaque error'), 1),
      (DioExceptionType.unknown, null, const SocketException('test'), 3),
      (
        DioExceptionType.connectionError,
        null,
        const HandshakeException('test'),
        1,
      ),
      (DioExceptionType.badCertificate, null, null, 1),
      (DioExceptionType.transformTimeout, null, null, 1),
      (DioExceptionType.cancel, null, null, 1),
    ]) {
      test(
        'PQ transport classifies $type $status ${cause.runtimeType}',
        () async {
          reply = (request, handler) => handler.reject(
            DioException(
              requestOptions: request,
              type: type,
              response: Response<void>(
                requestOptions: request,
                statusCode: status,
              ),
              error: cause,
            ),
          );
          await expectLater(
            send(_offer(), servers: independentRelays),
            throwsA(terminalFailure),
          );
          expect(requests, hasLength(attempts));
          expect(requestsAtPersist, isNull);
        },
      );
    }

    test('PQ transport ignores a late 200 after disposal', () async {
      final transport = LatePqResponseDio();
      var nativeResponses = 0;
      final rejected = expectLater(
        send(
          _offer(),
          transport: transport,
          keyResponse: (_, _, _) {
            nativeResponses++;
            return (
              step: pdk.UnsupportedSuitePqKeyFetchStep(),
              withKeys: (_, _) => fail('no key application'),
            );
          },
        ),
        throwsA(terminalFailure),
      );
      final token = await transport.started.future;
      try {
        await datasource.dispose();
        expect(token?.isCancelled, isTrue);
      } finally {
        transport.response.complete();
      }
      await rejected;
      expect(nativeResponses, 0);
      expect(requestsAtPersist, isNull);
      expect(transport.requests, 1);
    });

    test('exhausts native Retry without posting or persisting', () async {
      await expectLater(
        send(
          _offer(),
          servers: [
            Uri.https('relay.example.com'),
            Uri.https('relay.example.org'),
            Uri.https('relay.example.net'),
          ],
        ),
        throwsA(terminalFailure),
      );
      expect(requestsAtPersist, isNull);
      expect(requests, hasLength(3));
      expect(
        requests.take(2).map((request) => request.uri.host),
        unorderedEquals(['relay.example.org', 'relay.example.net']),
      );
      expect(requests.last.uri.host, requests.first.uri.host);
      for (final request in requests) {
        expect(request.followRedirects, isFalse);
        expect(request.method, 'POST');
        expect(request.data, isA<Uint8List>());
        expect(
          request.uri.path.toLowerCase(),
          '/https://directory.example.com/',
        );
        expect(request.uri.fragment, isEmpty);
        expect(request.uri.query, isEmpty);
      }
      expect(requests[0].data, isNot(orderedEquals(requests[1].data)));
      expect(requests[1].data, isNot(orderedEquals(requests[2].data)));
    });

    for (final mode in ['classic URI', 'unsupported suite', 'ready keys']) {
      test(
        '$mode posts one original, after any key fetch and persistence',
        () async {
          final keys = _FakePqKeys();
          final next = mode == 'unsupported suite'
              ? pdk.UnsupportedSuitePqKeyFetchStep()
              : pdk.ReadyPqKeyFetchStep(keys);
          var keyResponses = 0;
          var applications = 0;
          await expectLater(
            send(
              _offer(pq: mode != 'classic URI'),
              keyResponse: (_, _, _) {
                keyResponses++;
                return (
                  step: next,
                  withKeys: (builder, receivedKeys) {
                    applications++;
                    expect(receivedKeys, same(keys));
                    expect(requestsAtPersist, isNull);
                    return builder; // Native keys are opaque to this test.
                  },
                );
              },
            ),
            throwsA(failed(originalMayBeDelivered: true)),
          );
          final keyFetches = mode == 'classic URI' ? 0 : 1;
          expect(keyResponses, keyFetches);
          expect(applications, mode == 'ready keys' ? 1 : 0);
          expect(requestsAtPersist, keyFetches);
          expect(requests, hasLength(keyFetches + 1));
        },
      );
    }

    test('does not retry or downgrade a terminal native response', () async {
      await expectLater(
        send(
          _offer(),
          keyResponse: (_, _, _) => throw pdk.DecapsulationSenderException(
            _FakeDecapsulationException(),
          ),
        ),
        throwsA(terminalFailure),
      );
      expect(requests, hasLength(1));
      expect(requestsAtPersist, isNull);
    });

    test('does not downgrade an unrecognized binding result', () async {
      await expectLater(
        send(
          _offer(),
          keyResponse: (_, _, _) => (
            step: _UnknownPqStep(),
            withKeys: (_, _) => fail('unexpected key application'),
          ),
        ),
        throwsA(terminalFailure),
      );
      expect(requests, hasLength(1));
      expect(requestsAtPersist, isNull);
    });

    test('does not post if applying verified keys throws', () async {
      const privateDetails = 'private binding details';
      await expectLater(
        send(
          _offer(),
          keyResponse: (_, _, _) => (
            step: pdk.ReadyPqKeyFetchStep(_FakePqKeys()),
            withKeys: (_, _) =>
                throw pdk.UniffiInternalError.panicked(privateDetails),
          ),
        ),
        throwsA(
          failed(originalMayBeDelivered: false).having(
            (error) => error.message,
            'message',
            isNot(contains(privateDetails)),
          ),
        ),
      );
      expect(requests, hasLength(1));
      expect(requestsAtPersist, isNull);
    });

    test(
      'a relay redirect ends PQ without following it or downgrading',
      () async {
        reply = (options, handler) {
          handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.badResponse,
              response: Response<void>(
                requestOptions: options,
                statusCode: 302,
                headers: Headers.fromMap({
                  'location': ['https://directory.example.com/key'],
                }),
              ),
            ),
          );
        };
        await expectLater(
          send(
            _offer(),
            servers: [
              Uri.https('relay.example.org'),
              Uri.https('relay.example.net'),
            ],
          ),
          throwsA(terminalFailure),
        );
        expect(requestsAtPersist, isNull);
        expect(requests.single.followRedirects, isFalse);
        expect(
          requests.single.uri.host,
          isIn(['relay.example.org', 'relay.example.net']),
        );
      },
    );

    test('no request is sent without an independent relay', () async {
      await expectLater(
        send(_offer(), servers: [Uri.https('relay.example.com')]),
        throwsA(terminalFailure),
      );
      expect(requestsAtPersist, isNull);
      expect(requests, isEmpty);
    });

    test('an expired PQ request fails locally before persisting', () async {
      await expectLater(
        send(_expiredBip21.replaceFirst('-RK1', '-PQ1-RK1')),
        throwsA(terminalFailure),
      );
      expect(requestsAtPersist, isNull);
      expect(requests, isEmpty);
    });

    test('regtest without trust refuses instead of using production', () async {
      await expectLater(
        send(_offer(), onNetwork: BitcoinNetwork.regtest),
        throwsA(terminalFailure),
      );
      expect(requestsAtPersist, isNull);
      expect(requests, isEmpty);
    });

    test('disposal cancels key fetch with no persisted attempt', () async {
      final started = Completer<RequestOptions>();
      reply = (options, _) => started.complete(options);
      final sending = expectLater(send(_offer()), throwsA(terminalFailure));
      final request = await started.future;
      await datasource.dispose();
      await sending;
      expect(request.cancelToken?.isCancelled, isTrue);
      expect(requestsAtPersist, isNull);
    }, timeout: const Timeout(Duration(seconds: 5)));

    test('PQ transport three hangs cancel within the global budget', () {
      fakeAsync((time) {
        reply = (_, _) {}; // Leave the request unresolved until cancellation.
        Object? failure;
        unawaited(
          send(_offer()).then<void>(
            (_) {},
            onError: (Object error) {
              failure = error;
            },
          ),
        );
        time.elapse(Duration.zero);
        expect(requests, hasLength(1));
        time.elapse(const Duration(seconds: 5));
        expect(requests, hasLength(2));
        expect(requests.first.cancelToken?.isCancelled, isTrue);
        time.elapse(const Duration(seconds: 5));
        expect(requests, hasLength(3));
        expect(requests[1].cancelToken?.isCancelled, isTrue);
        time.elapse(const Duration(seconds: 5));
        expect(requests, hasLength(3));
        expect(requests.map((r) => r.cancelToken).toSet(), hasLength(3));
        expect(
          requests.map((r) => r.cancelToken?.isCancelled),
          everyElement(isTrue),
        );
        expect(failure, terminalFailure);
        expect(requestsAtPersist, isNull);
        unawaited(datasource.dispose());
        time.flushMicrotasks();
      });
    });
  });

  test('an expired URI does not mark a server as unreachable', () async {
    final port = _CaptureLogPort();
    var requests = 0;
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests++;
          handler.reject(
            DioException.connectionError(
              requestOptions: options,
              reason: 'unexpected request',
            ),
          );
        },
      ),
    );
    final datasource = PdkPayjoinDatasource(
      dio: dio,
      log: PayjoinLogger(port),
      codec: const TestPayjoinCodec(),
    );
    try {
      await expectLater(
        datasource.createSender(
          walletId: 'fixture-wallet',
          network: BitcoinNetwork.testnet,
          request: datasource.prepareSenderRequest(_expiredBip21),
          originalPsbt: _originalPsbt,
          amountSat: 10000,
          networkFeesSatPerVb: 4,
          persistBeforePost: (_) async {},
        ),
        throwsA(isA<SendCreationException>()),
      );
      expect(requests, 0);
      expect(
        port.events.where(
          (event) => {
            PayjoinLogCode.relayUnreachable,
            PayjoinLogCode.directoryUnreachable,
            PayjoinLogCode.relayFailure,
            PayjoinLogCode.serverRecovered,
          }.contains(event.code),
        ),
        isEmpty,
        reason: 'local validation must not change server availability',
      );
    } finally {
      await datasource.dispose();
      dio.close(force: true);
    }
  });

  for (final directory in PayjoinConstants.serverUrls) {
    test('sender retries only other servers for ${directory.host}', () async {
      await _expectSenderRoutes(
        directory: directory,
        servers: PayjoinConstants.serverUrls,
        expectedRelays: PayjoinConstants.serverUrls
            .where((server) => server != directory)
            .toList(),
      );
    });
  }

  test(
    'sender excludes another subdomain of its directory on every retry',
    () async {
      final directory = Uri.https('directory.example.com');
      final sameDomain = Uri.https('relay.example.com');
      final independent = Uri.https('relay.example.org');
      await _expectSenderRoutes(
        directory: directory,
        servers: [directory, sameDomain, independent],
        expectedRelays: [independent],
      );
    },
  );

  test(
    'sender makes no request when all relays share the directory domain',
    () async {
      await _expectSenderRoutes(
        directory: Uri.https('directory.example.com'),
        servers: [Uri.https('relay.example.com')],
        expectedRelays: [],
      );
    },
  );

  test(
    'sender still reaches a directory outside the configured pool',
    () async {
      await _expectSenderRoutes(
        directory: Uri.https('payjo.in'),
        servers: PayjoinConstants.serverUrls,
        expectedRelays: PayjoinConstants.serverUrls,
      );
    },
  );
}

String _offer({bool pq = true}) {
  final receiver = pdk.ReceiverBuilder(
    address: '2N47mmrWXsNBvQR6k78hWJoTji57zXwNcU7',
    directory: 'https://directory.example.com',
    ohttpKeys: pdk.OhttpKeys.decode(bytes: base64Decode(_ohttpKeys)),
  ).build().save(persister: InMemoryJsonReceiverSessionPersister());
  final uri = receiver.pjUri().asString();
  return pq ? uri.replaceFirst('-RK1', '-PQ1-RK1') : uri;
}

Future<void> _expectSenderRoutes({
  required Uri directory,
  required List<Uri> servers,
  required List<Uri> expectedRelays,
}) async {
  final receiver = pdk.ReceiverBuilder(
    address: '2N47mmrWXsNBvQR6k78hWJoTji57zXwNcU7',
    directory: directory.toString(),
    ohttpKeys: pdk.OhttpKeys.decode(bytes: base64Decode(_ohttpKeys)),
  ).build().save(persister: InMemoryJsonReceiverSessionPersister());

  for (var seed = 0; seed < 3; seed++) {
    final attempts = <String>[];
    var persisted = false;
    final dio = Dio();
    // Reject before the HTTP adapter: fixture transactions never leave the test.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(
            persisted,
            isTrue,
            reason: 'persist before exposing the original',
          );
          attempts.add(options.uri.host);
          handler.reject(
            DioException.connectionError(
              requestOptions: options,
              reason: 'simulate an unavailable relay',
            ),
          );
        },
      ),
    );
    final datasource = PdkPayjoinDatasource(
      codec: const TestPayjoinCodec(),
      dio: dio,
      log: PayjoinLogger.silent,
      servers: servers,
      random: Random(seed),
    );
    try {
      await expectLater(
        datasource.createSender(
          walletId: 'fixture-wallet',
          network: BitcoinNetwork.testnet,
          request: datasource.prepareSenderRequest(receiver.pjUri().asString()),
          originalPsbt: _originalPsbt,
          amountSat: 10000,
          networkFeesSatPerVb: 4,
          persistBeforePost: (_) async => persisted = true,
        ),
        throwsA(isA<SendCreationException>()),
      );
      expect(persisted, isTrue);
      expect(
        attempts,
        unorderedEquals(expectedRelays.map((relay) => relay.host)),
        reason: 'seed=$seed, directory=${directory.host}',
      );
    } finally {
      await datasource.dispose();
      dio.close(force: true);
    }
  }
}
