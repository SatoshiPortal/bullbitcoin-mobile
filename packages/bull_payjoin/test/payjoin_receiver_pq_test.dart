import 'dart:async';
import 'dart:convert';
import 'dart:io' show HandshakeException, SocketException;
import 'dart:math';

import 'package:bull_payjoin/src/data/payjoin_model.dart';
import 'package:bull_payjoin/src/engine/payjoin_logger.dart';
import 'package:bull_payjoin/src/engine/pdk_payjoin_datasource.dart';
import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:payjoin/payjoin.dart' as pdk;
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import 'support/late_pq_response_dio.dart';
import 'support/test_codec.dart';

const _address = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';
const _directory = 'https://directory.example.com';
const _ohttpConfig =
    'AQAWBFJz2qj2TN+Ajx6UA5gJ9kf8Icposr0x5zCpxX3zaISy54JuL6GtK58jiBV2WqZ7H1bMcsZpg0BpiYaHgO5Zmx8ABAABAAM=';

void main() {
  late Dio dio;
  late PdkPayjoinDatasource datasource;
  late List<RequestOptions> requests;
  late void Function(RequestOptions, RequestInterceptorHandler) respond;

  setUp(() {
    requests = [];
    respond = (request, handler) => handler.resolve(
      Response<List<int>>(requestOptions: request, data: [0], statusCode: 200),
    );
    dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request);
            respond(request, handler);
          },
        ),
      );
  });

  tearDown(() async {
    await datasource.dispose();
    dio.close(force: true);
  });

  pdk.OhttpKeys keys() =>
      pdk.OhttpKeys.decode(bytes: base64Decode(_ohttpConfig));

  pdk.PqKeyPostStep stored() => pdk.StoredPqKeyPostStep(
    pdk.ReceiverBuilder(
      address: _address,
      directory: _directory,
      ohttpKeys: keys(),
    ).withExpiration(expirationSecs: 120).build(),
  );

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

  Future<PayjoinReceiverModel> create({
    bool isTrade = false,
    Dio? transport,
    ReceiverPqKeyResponse? keyResponse,
    ReceiverPqPreparation? preparation,
    DateTime Function() now = DateTime.now,
  }) {
    datasource = PdkPayjoinDatasource(
      codec: const TestPayjoinCodec(),
      log: PayjoinLogger.silent,
      dio: transport ?? dio,
      receiverPqKeyResponse: keyResponse,
      now: now,
      random: Random(2),
      servers: [
        Uri.https('same-operator.example.com'),
        Uri.https('relay.example.org'),
        Uri.https('relay.example.net'),
      ],
    );
    return datasource.createReceiver(
      walletId: 'fixture',
      address: _address,
      network: BitcoinNetwork.testnet,
      directory: (keys: keys(), directory: _directory),
      maxFeeRateSatPerVb: BigInt.from(30),
      expireAfterSec: 120,
      amountSat: 15000,
      isTrade: isTrade,
      pqPreparation: preparation,
    );
  }

  for (final hanging in [false, true]) {
    test('PQ transport ${hanging ? 'hang' : 'transient failure'} rotates', () {
      fakeAsync((time) {
        respond = (request, handler) {
          if (requests.length == 1) {
            if (!hanging) transient(request, handler);
          } else {
            ok(request, handler);
          }
        };
        var nativeResponses = 0;
        PayjoinReceiverModel? created;
        Object? failure;
        unawaited(
          create(
            keyResponse: (_, _, _) {
              nativeResponses++;
              return stored();
            },
          ).then<void>(
            (value) => created = value,
            onError: (Object error) {
              failure = error;
            },
          ),
        );
        time.elapse(hanging ? const Duration(seconds: 5) : Duration.zero);
        expect(failure, isNull);
        expect(created, isNotNull);
        expect(nativeResponses, 1);
        expect(requests, hasLength(2));
        expect(requests.last.uri.host, isNot(requests.first.uri.host));
        expect(requests.last.data, isNot(orderedEquals(requests.first.data)));
        if (hanging) expect(requests.first.cancelToken?.isCancelled, isTrue);
      });
    });
  }

  test('PQ transport and native retry share three attempts', () async {
    respond = (request, handler) =>
        (requests.length == 2 ? ok : transient)(request, handler);
    var nativeResponses = 0;
    await expectLater(
      create(
        keyResponse: (builder, body, context) {
          nativeResponses++;
          return builder.processKeyResponse(body: body, ctx: context);
        },
      ),
      throwsA(isA<ReceiveCreationException>()),
    );
    expect(nativeResponses, 1);
    expect(requests, hasLength(3));
  });

  test('PQ transport three hangs cancel within the global budget', () {
    fakeAsync((time) {
      respond = (_, _) {};
      Object? failure;
      unawaited(
        create(keyResponse: (_, _, _) => fail('no response')).then<void>(
          (_) => fail('unexpected receiver'),
          onError: (Object e) {
            failure = e;
          },
        ),
      );
      time.elapse(const Duration(seconds: 15));
      expect(failure, isA<ReceiveCreationException>());
      expect(requests, hasLength(3));
      expect(requests.map((r) => r.cancelToken).toSet(), hasLength(3));
      expect(
        requests.map((r) => r.cancelToken?.isCancelled),
        everyElement(isTrue),
      );
    });
  });

  for (final dispose in [false, true]) {
    test(
      'PQ transport stops on ${dispose ? 'disposal' : 'permission withdrawal'}',
      () async {
        var allowed = true;
        respond = (request, handler) {
          allowed = false;
          if (dispose) unawaited(datasource.dispose());
          transient(request, handler);
        };
        await expectLater(
          create(
            keyResponse: (_, _, _) => fail('no response'),
            preparation: (
              remaining: () => const Duration(seconds: 15),
              permitted: () async => dispose || allowed,
              policyRevoked: const Stream<void>.empty(),
            ),
          ),
          throwsA(isA<ReceiveCreationException>()),
        );
        expect(requests, hasLength(1));
      },
    );
  }

  for (final (type, status, cause, attempts) in [
    (DioExceptionType.badResponse, 302, null, 1),
    (DioExceptionType.badResponse, 408, null, 3),
    (DioExceptionType.badResponse, 503, null, 3),
    (DioExceptionType.badResponse, 429, null, 1),
    (DioExceptionType.badResponse, 501, null, 1),
    (DioExceptionType.badResponse, null, null, 1),
    (DioExceptionType.connectionTimeout, null, null, 3),
    (DioExceptionType.sendTimeout, null, null, 3),
    (DioExceptionType.receiveTimeout, null, null, 3),
    (DioExceptionType.unknown, null, StateError('opaque error'), 1),
    (DioExceptionType.unknown, null, const SocketException('test'), 3),
    (DioExceptionType.unknown, null, const HandshakeException('test'), 1),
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
        respond = (request, handler) => handler.reject(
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
          create(keyResponse: (_, _, _) => fail('no response')),
          throwsA(isA<ReceiveCreationException>()),
        );
        expect(requests, hasLength(attempts));
      },
    );
  }

  for (final dispose in [false, true]) {
    test(
      'PQ transport ignores a late 200 after ${dispose ? 'disposal' : 'revocation'}',
      () async {
        final transport = LatePqResponseDio();
        final revoked = StreamController<void>.broadcast(sync: true);
        addTearDown(revoked.close);
        var nativeResponses = 0;
        final rejected = expectLater(
          create(
            transport: transport,
            keyResponse: (_, _, _) {
              nativeResponses++;
              return stored();
            },
            preparation: (
              remaining: () => const Duration(seconds: 15),
              permitted: () async => true,
              policyRevoked: revoked.stream,
            ),
          ),
          throwsA(isA<ReceiveCreationException>()),
        );
        final token = await transport.started.future;
        try {
          if (dispose) {
            await datasource.dispose();
          } else {
            revoked.add(null);
            await Future<void>.value();
          }
          expect(token?.isCancelled, isTrue);
        } finally {
          transport.response.complete();
        }
        await rejected;
        expect(nativeResponses, 0);
        expect(transport.requests, 1);
      },
    );
  }

  test('PQ transport rejects a 200 after permission is withdrawn', () async {
    var permitted = true;
    var permissionChecks = 0;
    var nativeResponses = 0;
    respond = (request, handler) {
      permitted = false;
      ok(request, handler);
    };
    await expectLater(
      create(
        keyResponse: (_, _, _) {
          nativeResponses++;
          return stored();
        },
        preparation: (
          remaining: () => const Duration(seconds: 15),
          permitted: () async {
            permissionChecks++;
            return permitted;
          },
          policyRevoked: const Stream<void>.empty(),
        ),
      ),
      throwsA(isA<ReceiveCreationException>()),
    );
    expect(permissionChecks, 2);
    expect(nativeResponses, 0);
    expect(requests.single.cancelToken?.isCancelled, isFalse);
  });

  test(
    'native Retry reuses the builder and rotates relays with fresh contexts',
    () async {
      final builders = <pdk.PqReceiverBuilder>[];
      final contexts = <pdk.ClientResponse>[];
      await expectLater(
        create(
          keyResponse: (builder, body, context) {
            builders.add(builder);
            contexts.add(context);
            return builder.processKeyResponse(body: body, ctx: context);
          },
        ),
        throwsA(isA<ReceiveCreationException>()),
      );
      expect(requests, hasLength(3));
      expect(builders, everyElement(same(builders.first)));
      expect(contexts.toSet(), hasLength(3));
      expect(
        requests.take(2).map((request) => request.uri.host),
        unorderedEquals(['relay.example.org', 'relay.example.net']),
      );
      expect(requests.last.uri.host, requests.first.uri.host);
      for (final request in requests) {
        expect(request.followRedirects, isFalse);
        expect(request.method, 'POST');
        expect(
          request.uri.path.toLowerCase(),
          '/https://directory.example.com/',
        );
        expect(request.uri.query, isEmpty);
        expect(request.uri.fragment, isEmpty);
      }
      expect(requests[0].data, isNot(orderedEquals(requests[1].data)));
      expect(requests[1].data, isNot(orderedEquals(requests[2].data)));
    },
  );

  test('Stored initializes the journal without extending expiration', () async {
    final startedAt = DateTime.now();
    var now = startedAt;
    final model = await create(
      now: () => now,
      keyResponse: (_, _, _) {
        expect(requests, hasLength(1));
        // The offline seam supplies a transition; the native PQ journal is verified by the OHTTP smoke.
        final transition =
            pdk.ReceiverBuilder(
                  address: _address,
                  directory: _directory,
                  ohttpKeys: keys(),
                )
                .withExpiration(expirationSecs: 120)
                .withAmount(amountSats: 15000)
                .build();
        now = now.add(const Duration(seconds: 10));
        return pdk.StoredPqKeyPostStep(transition);
      },
    );
    expect(model.createdAt, startedAt.millisecondsSinceEpoch ~/ 1000);
    final persister = InMemoryJsonReceiverSessionPersister.fromJson(
      model.receiver,
    );
    final event = jsonDecode(persister.events.single) as Map<String, dynamic>;
    final expiry = (event['Created'] as Map<String, dynamic>)['expiration'];
    expect(model.expiresAt, expiry);
    final state = pdk.replayReceiverEventLog(persister: persister).state();
    expect(state, isA<pdk.InitializedReceiveSession>());
    if (state case pdk.InitializedReceiveSession(:final inner)) {
      expect(inner.pjUri().asString(), model.pjUri);
      expect(inner.pjUri().amountSats(), 15000);
    }
    expect(datasource.isPolling(network: model.network, id: model.id), isFalse);
  });

  test('trade receiver is classic without posting keys', () async {
    final model = await create(isTrade: true);
    expect(requests, isEmpty);
    final uri = pdk.Uri.parse(uri: model.pjUri).checkPjSupported();
    expect(uri.pqKeyFetch(), isNull);
    expect(uri.amountSats(), 15000);
    expect(model.isTrade, isTrue);
  });

  test('a refused redirect cannot publish or try another relay', () async {
    respond = (request, handler) => handler.reject(
      DioException(
        requestOptions: request,
        type: DioExceptionType.badResponse,
        response: Response<void>(
          requestOptions: request,
          statusCode: 302,
          headers: Headers.fromMap({
            'location': ['$_directory/key'],
          }),
        ),
      ),
    );
    await expectLater(create(), throwsA(isA<ReceiveCreationException>()));
    expect(requests.single.followRedirects, isFalse);
    expect(requests.single.uri.host, isNot('directory.example.com'));
  });

  test('a terminal foreign error is not retried or exposed', () async {
    await expectLater(
      create(
        keyResponse: (_, _, _) =>
            throw pdk.UniffiInternalError.panicked('foreign details'),
      ),
      throwsA(
        isA<ReceiveCreationException>().having(
          (error) => error.message,
          'message',
          isNot(contains('foreign details')),
        ),
      ),
    );
    expect(requests, hasLength(1));
  });

  test('the remaining preparation budget cancels a stalled key post', () async {
    respond = (_, _) {};
    await expectLater(
      create(
        preparation: (
          remaining: () => const Duration(seconds: 1),
          permitted: () async => true,
          policyRevoked: const Stream<void>.empty(),
        ),
      ),
      throwsA(isA<ReceiveCreationException>()),
    );
    expect(requests.single.cancelToken?.isCancelled, isTrue);
  }, timeout: const Timeout(Duration(seconds: 5)));

  for (final (seconds, attempts) in [(3, 1), (7, 2)]) {
    // The datasource measures the budget with a real Stopwatch.
    test(
      'PQ transport stays within the ${seconds}s preparation budget',
      () async {
        final elapsed = Stopwatch()..start();
        final started = <Duration>[];
        final timers = <Duration>[];
        final budget = Duration(seconds: seconds);
        respond = (_, _) => started.add(elapsed.elapsed);
        await expectLater(
          runZoned(
            () => create(
              keyResponse: (_, _, _) => fail('no response'),
              preparation: (
                remaining: () => budget,
                permitted: () async => true,
                policyRevoked: const Stream<void>.empty(),
              ),
            ),
            // Observe actual deadlines: parent cancellation can hide a
            // request timer that was incorrectly set past the total budget.
            zoneSpecification: ZoneSpecification(
              createTimer: (_, parent, zone, duration, callback) {
                if (duration > Duration.zero) timers.add(duration);
                return parent.createTimer(zone, duration, callback);
              },
            ),
          ),
          throwsA(isA<ReceiveCreationException>()),
        );
        expect(requests, hasLength(attempts));
        expect(started.last, lessThan(budget));
        expect(elapsed.elapsed, lessThan(Duration(seconds: seconds + 1)));
        expect(timers.first, budget);
        if (attempts == 2) {
          expect(
            started.last - started.first,
            greaterThanOrEqualTo(const Duration(seconds: 5)),
          );
          expect(timers[1], const Duration(seconds: 5));
          expect(timers[2], lessThanOrEqualTo(const Duration(seconds: 2)));
        } else {
          expect(timers[1], lessThanOrEqualTo(budget));
        }
        expect(
          requests.map((request) => request.cancelToken?.isCancelled),
          everyElement(isTrue),
        );
      },
      timeout: const Timeout(Duration(seconds: 12)),
    );
  }
}
