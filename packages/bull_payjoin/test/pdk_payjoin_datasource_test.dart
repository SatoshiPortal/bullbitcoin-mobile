import 'dart:async';
import 'dart:convert';

import 'package:bull_payjoin/src/engine/payjoin_engine_exception.dart';

import 'dart:core';
import 'dart:core' as core;
import 'dart:io' show File;
import 'dart:math';
import 'dart:typed_data';

import 'package:bull_payjoin/bull_payjoin.dart'
    show
        PayjoinLogCode,
        PayjoinLogEvent,
        PayjoinLogLevel,
        PayjoinLogPort,
        PayjoinLogRole;
import 'package:bull_payjoin/src/data/payjoin_model.dart';
import 'package:bull_payjoin/src/engine/payjoin_constants.dart';
import 'package:bull_payjoin/src/engine/payjoin_logger.dart';
import 'package:bull_payjoin/src/engine/payjoin_servers.dart';
import 'package:bull_payjoin/src/engine/pdk_payjoin_datasource.dart';
import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:mocktail/mocktail.dart';
import 'package:payjoin/payjoin.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import 'support/test_codec.dart';

class _MockDio extends Mock implements Dio {}

final class _CaptureLogPort implements PayjoinLogPort {
  final events = <PayjoinLogEvent>[];

  @override
  void write(PayjoinLogEvent event) => events.add(event);

  Iterable<PayjoinLogEvent> at(PayjoinLogLevel level) =>
      events.where((event) => event.level == level);
}

final _ohttpKeysBytes = Uint8List.fromList([
  0x01,
  0x00,
  0x16,
  0x04,
  0x52,
  0x73,
  0xda,
  0xa8,
  0xf6,
  0x4c,
  0xdf,
  0x80,
  0x8f,
  0x1e,
  0x94,
  0x03,
  0x98,
  0x09,
  0xf6,
  0x47,
  0xfc,
  0x21,
  0xca,
  0x68,
  0xb2,
  0xbd,
  0x31,
  0xe7,
  0x30,
  0xa9,
  0xc5,
  0x7d,
  0xf3,
  0x68,
  0x84,
  0xb2,
  0xe7,
  0x82,
  0x6e,
  0x2f,
  0xa1,
  0xad,
  0x2b,
  0x9f,
  0x23,
  0x88,
  0x15,
  0x76,
  0x5a,
  0xa6,
  0x7b,
  0x1f,
  0x56,
  0xcc,
  0x72,
  0xc6,
  0x69,
  0x83,
  0x40,
  0x69,
  0x89,
  0x86,
  0x87,
  0x80,
  0xee,
  0x59,
  0x9b,
  0x1f,
  0x00,
  0x04,
  0x00,
  0x01,
  0x00,
  0x03,
]);

OhttpKeys _fakeOhttpKeys() => OhttpKeys.decode(bytes: _ohttpKeysBytes);

void main() {
  group('prepared sender request identity', () {
    const address = '2N47mmrWXsNBvQR6k78hWJoTji57zXwNcU7';
    const fragment =
        'EX1WKV8CEC-OH1QYPM59NK2LXXS4890SUAXXYT25Z2VAPHP0X7YEYCJXGWAG6UG9ZU6NQ-RK1Q0DJS3VVDXWQQTLQ8022QGXSX7ML9PHZ6EDSF6AKEWQG758JPS2EV';
    late PdkPayjoinDatasource datasource;

    setUp(() {
      final dio = Dio();
      addTearDown(dio.close);
      datasource = PdkPayjoinDatasource(
        codec: const TestPayjoinCodec(),
        log: PayjoinLogger.silent,
        dio: dio,
      );
      addTearDown(datasource.dispose);
    });

    for (final (description, request, expected) in [
      (
        'uppercases the scheme and host without folding the path',
        'pj=https://payjo.in/MixedCase',
        'pj=HTTPS://PAYJO.IN/MixedCase',
      ),
      (
        'omits pjos=1 and alternative payment methods',
        'pjos=1&pj=https://payjo.in/MixedCase&lightning=lnbc1fixture&lno=lno1fixture',
        'pj=HTTPS://PAYJO.IN/MixedCase',
      ),
      (
        'preserves pjos=0, an explicit port and an encoded fragment',
        'pjos=0&pj=https://payjo.in:443/TXJCGKTKXLUUZ%23$fragment',
        'pjos=0&pj=HTTPS://PAYJO.IN:443/TXJCGKTKXLUUZ%23$fragment',
      ),
    ]) {
      test(description, () {
        final prepared = datasource.prepareSenderRequest(
          'bitcoin:$address?$request',
        );
        expect(prepared.id, 'bitcoin:$address?$expected');
        expect(datasource.prepareSenderRequest(prepared.id).id, prepared.id);
      });
    }

    test('rejects invalid and non-payjoin requests', () {
      for (final uri in ['not a bitcoin request', 'bitcoin:$address']) {
        expect(
          () => datasource.prepareSenderRequest(uri),
          throwsA(isA<NoValidPayjoinBip21Exception>()),
        );
      }
    });
  });

  group('JSON session persisters', () {
    test('receiver events round-trip and are exposed read-only', () {
      final persister = InMemoryJsonReceiverSessionPersister()
        ..save('a')
        ..save('b');

      expect(persister.load(), ['a', 'b']);
      expect(() => persister.events.add('c'), throwsUnsupportedError);
      expect(
        InMemoryJsonReceiverSessionPersister.fromJson(persister.toJson())
            .load(),
        ['a', 'b'],
      );
    });

    test('sender events round-trip and malformed input becomes empty', () {
      final persister = InMemoryJsonSenderSessionPersister()
        ..save('a')
        ..save('b');

      expect(
        InMemoryJsonSenderSessionPersister.fromJson(persister.toJson()).load(),
        ['a', 'b'],
      );
      expect(
        InMemoryJsonSenderSessionPersister.fromJson('not-json').load(),
        isEmpty,
      );
      expect(
        InMemoryJsonSenderSessionPersister.fromJson(jsonEncode([1, 2])).load(),
        isEmpty,
      );
    });
  });

  group('fetchDirectoryKeys', () {
    test(
      'trade receiver creation uses the prepared directory without discovery',
      () async {
        var fetches = 0;
        final datasource = PdkPayjoinDatasource(
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger.silent,
          dio: Dio(),
          ohttpKeysFetcher:
              ({
                required ohttpRelayUrl,
                required directoryUrl,
                required timeout,
              }) async {
                fetches++;
                return _fakeOhttpKeys();
              },
        );
        try {
          final model = await datasource.createReceiver(
            walletId: 'wallet',
            address: 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx',
            network: BitcoinNetwork.testnet,
            maxFeeRateSatPerVb: BigInt.one,
            expireAfterSec: 60,
            isTrade: true,
            directory: (
              keys: _fakeOhttpKeys(),
              directory: 'https://payjoin.lab.vinteum.org',
            ),
          );
          expect(fetches, 0, reason: 'creation makes no network request');
          expect(
            payjoinDirectoryOf(model.pjUri)?.host,
            'payjoin.lab.vinteum.org',
          );
        } finally {
          await datasource.dispose();
        }
      },
    );

    test('a network without a usable transport is refused without another '
        'attempt, while the other networks keep working', () async {
      var attempts = 0;
      final keys = _fakeOhttpKeys();
      final datasource = PdkPayjoinDatasource(
        codec: const TestPayjoinCodec(),
        log: PayjoinLogger.silent,
        dio: Dio(),
        ohttpKeysFetcher:
            ({
              required ohttpRelayUrl,
              required directoryUrl,
              required timeout,
            }) async {
              attempts++;
              return keys;
            },
      );
      try {
        // No regtest trust was injected, so only regtest operations are
        // refused; the production fleet still answers on the same store.
        await expectLater(
          datasource.fetchDirectoryKeys(network: BitcoinNetwork.regtest),
          throwsA(isA<PayjoinNetworkUnavailableException>()),
        );
        expect(attempts, 0);
        expect(
          (await datasource.fetchDirectoryKeys(network: BitcoinNetwork.mainnet))
              ?.keys,
          same(keys),
        );
        expect(
          (await datasource.fetchDirectoryKeys(network: BitcoinNetwork.testnet))
              ?.keys,
          same(keys),
        );
      } finally {
        await datasource.dispose();
      }
    });

    test('a refused regtest operation leaves a delayed production '
        'operation untouched', () async {
      final started = Completer<void>();
      final release = Completer<void>();
      var attempts = 0;
      final keys = _fakeOhttpKeys();
      final datasource = PdkPayjoinDatasource(
        codec: const TestPayjoinCodec(),
        log: PayjoinLogger.silent,
        dio: Dio(),
        ohttpKeysFetcher:
            ({
              required ohttpRelayUrl,
              required directoryUrl,
              required timeout,
            }) async {
              attempts++;
              if (attempts == 1) {
                started.complete();
                await release.future;
              }
              return keys;
            },
      );
      try {
        final pending = datasource.fetchDirectoryKeys(
          network: BitcoinNetwork.mainnet,
        );
        await started.future;
        // While that production operation is mid-flight, a regtest operation
        // is refused by its own missing trust and disturbs nothing else.
        await expectLater(
          datasource.fetchDirectoryKeys(network: BitcoinNetwork.regtest),
          throwsA(isA<PayjoinNetworkUnavailableException>()),
        );
        expect(
          (await datasource.fetchDirectoryKeys(network: BitcoinNetwork.testnet))
              ?.keys,
          same(keys),
        );
        release.complete();
        expect((await pending)?.keys, same(keys));
        expect(attempts, 2);
      } finally {
        await datasource.dispose();
      }
    });

    test(
      'moves to another relay off the directory host when one fails',
      () async {
        const directory = 'https://payjoin.lab.vinteum.org';
        const workingRelay = 'https://pj.bobspacebkk.com';
        final keys = _fakeOhttpKeys();
        final attempts = <(String, String)>[];
        final datasource = PdkPayjoinDatasource(
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger.silent,
          dio: Dio(),
          random: Random(2),
          ohttpKeysFetcher:
              ({
                required ohttpRelayUrl,
                required directoryUrl,
                required timeout,
              }) async {
                attempts.add((ohttpRelayUrl, directoryUrl));
                if (directoryUrl != directory ||
                    ohttpRelayUrl != workingRelay) {
                  throw StateError('unavailable');
                }
                return keys;
              },
        );

        final result = await datasource.fetchDirectoryKeys(
          network: BitcoinNetwork.mainnet,
        );

        expect(result?.keys, same(keys));
        expect(result?.directory, directory);
        expect(attempts.last, (workingRelay, directory));
        for (final (relay, directory) in attempts) {
          expect(relay, isNot(directory));
        }
        await datasource.dispose();
      },
    );

    test(
      'tries every relay outside each directory domain, then gives up',
      () async {
        final attempts = <(String, String)>[];
        final datasource = PdkPayjoinDatasource(
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger.silent,
          dio: Dio(),
          ohttpKeysFetcher:
              ({
                required ohttpRelayUrl,
                required directoryUrl,
                required timeout,
              }) async {
                attempts.add((ohttpRelayUrl, directoryUrl));
                throw StateError('unavailable');
              },
        );

        expect(
          await datasource.fetchDirectoryKeys(network: BitcoinNetwork.mainnet),
          isNull,
        );
        final urls = PayjoinConstants.serverUrls.map((url) => url.toString());
        expect(attempts.toSet(), {
          for (final directory in urls)
            for (final relay in urls)
              if (relay != directory) (relay, directory),
        });
        expect(attempts, hasLength(urls.length * (urls.length - 1)));
        await datasource.dispose();
      },
    );

    test(
      'warns once about a relay that failed, then logs its recovery',
      () async {
        const bull = 'https://pj.bullbitcoin.com';
        var bullUp = false;
        final port = _CaptureLogPort();
        final datasource = PdkPayjoinDatasource(
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger(port),
          dio: Dio(),
          random: Random(4),
          ohttpKeysFetcher:
              ({
                required ohttpRelayUrl,
                required directoryUrl,
                required timeout,
              }) async {
                if (ohttpRelayUrl == bull && !bullUp) {
                  throw StateError('relay down');
                }
                return _fakeOhttpKeys();
              },
        );

        for (var i = 0; i < 20; i++) {
          await datasource.fetchDirectoryKeys(network: BitcoinNetwork.mainnet);
        }
        final warning = port.at(PayjoinLogLevel.warning).single;
        expect(warning.code, PayjoinLogCode.relayUnreachable);
        expect(warning.server?.host, 'pj.bullbitcoin.com');
        expect(
          port
              .at(PayjoinLogLevel.info)
              .map((event) => event.server?.host)
              .toSet(),
          {'pj.bullbitcoin.com'},
          reason: 'repeats stay out of the persisted log',
        );

        bullUp = true;
        for (var i = 0; i < 20; i++) {
          await datasource.fetchDirectoryKeys(network: BitcoinNetwork.mainnet);
        }
        final recovered = port.at(PayjoinLogLevel.fine).single;
        expect(recovered.code, PayjoinLogCode.serverRecovered);
        expect(recovered.server?.host, 'pj.bullbitcoin.com');
        expect(port.at(PayjoinLogLevel.warning), hasLength(1));
        await datasource.dispose();
      },
    );

    test(
      'blames the directory, not its relays, when none reaches it',
      () async {
        final port = _CaptureLogPort();
        final datasource = PdkPayjoinDatasource(
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger(port),
          dio: Dio(),
          random: Random(5),
          ohttpKeysFetcher:
              ({
                required ohttpRelayUrl,
                required directoryUrl,
                required timeout,
              }) async {
                if (directoryUrl == 'https://pj.bullbitcoin.com') {
                  throw StateError('directory down');
                }
                return _fakeOhttpKeys();
              },
        );

        for (var i = 0; i < 20; i++) {
          expect(
            await datasource.fetchDirectoryKeys(
              network: BitcoinNetwork.mainnet,
            ),
            isNotNull,
          );
        }
        final warning = port.at(PayjoinLogLevel.warning).single;
        expect(warning.code, PayjoinLogCode.directoryUnreachable);
        expect(warning.server?.host, 'pj.bullbitcoin.com');
        expect(
          port.events.where(
            (event) => event.code == PayjoinLogCode.relayUnreachable,
          ),
          isEmpty,
        );
        await datasource.dispose();
      },
    );
  });

  group('transport admission', () {
    test('refuses only the network without usable trust', () async {
      final pdk = PdkPayjoinDatasource(
        codec: const TestPayjoinCodec(),
        log: PayjoinLogger.silent,
        dio: Dio(),
      );
      try {
        expect(
          () => pdk.requireTransport(BitcoinNetwork.regtest),
          throwsA(isA<PayjoinNetworkUnavailableException>()),
        );
        // The production networks keep their transport.
        expect(
          () => pdk.requireTransport(BitcoinNetwork.mainnet),
          returnsNormally,
        );
        expect(
          () => pdk.requireTransport(BitcoinNetwork.testnet),
          returnsNormally,
        );
      } finally {
        await pdk.dispose();
      }
    });
  });

  group('relays reach a directory only from another domain', () {
    final sameEntity = core.Uri.https('ohttp.example.com');
    final directory = core.Uri.https('dir.example.com');
    final otherEntity = core.Uri.https('relay.example.org');
    final servers = [sameEntity, directory, otherEntity];

    setUpAll(() => registerFallbackValue(Options()));

    test('when fetching the OHTTP keys of a directory', () async {
      final attempts = <(String, String)>[];
      final datasource = PdkPayjoinDatasource(
        codec: const TestPayjoinCodec(),
        log: PayjoinLogger.silent,
        dio: Dio(),
        servers: servers,
        ohttpKeysFetcher:
            ({
              required ohttpRelayUrl,
              required directoryUrl,
              required timeout,
            }) async {
              attempts.add((ohttpRelayUrl, directoryUrl));
              throw StateError('unavailable');
            },
      );

      expect(
        await datasource.fetchDirectoryKeys(network: BitcoinNetwork.mainnet),
        isNull,
      );
      expect(attempts.where((attempt) => attempt.$2 == directory.toString()), [
        (otherEntity.toString(), directory.toString()),
      ]);
      for (final (relay, dir) in attempts) {
        expect(
          payjoinDomainOf(core.Uri.parse(relay)),
          isNot(payjoinDomainOf(core.Uri.parse(dir))),
        );
      }
      await datasource.dispose();
    });

    test('when a receiver session polls its directory', () {
      fakeAsync((async) {
        final relayHosts = <String>[];
        final dio = _MockDio();
        when(
          () => dio.post<List<int>>(
            any(),
            data: any(named: 'data'),
            options: any(named: 'options'),
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer((invocation) async {
          final url = invocation.positionalArguments.first as String;
          relayHosts.add(core.Uri.parse(url).host);
          throw StateError('relay unavailable');
        });
        final datasource = PdkPayjoinDatasource(
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger.silent,
          dio: dio,
          servers: servers,
        );

        PayjoinReceiverModel? receiver;
        datasource
            .createReceiver(
              walletId: 'w1',
              address: 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx',
              network: BitcoinNetwork.testnet,
              maxFeeRateSatPerVb: BigInt.from(10),
              expireAfterSec: 600,
              isTrade: true,
              directory: (
                keys: _fakeOhttpKeys(),
                directory: directory.toString(),
              ),
            )
            .then((model) => receiver = model);
        async.flushMicrotasks();
        expect(payjoinDirectoryOf(receiver?.pjUri ?? '')?.host, directory.host);

        if (receiver case final model?) {
          datasource.startListeningForRequest(model);
        } else {
          fail('receiver was not created');
        }
        async.flushMicrotasks();
        async.elapse(Duration.zero);

        expect(relayHosts, [otherEntity.host]);
        datasource.dispose();
        async.flushMicrotasks();
      });
    });
  });

  group('postBytes', () {
    setUpAll(() {
      registerFallbackValue(RequestOptions(path: 'https://relay.example'));
      registerFallbackValue(Options());
    });

    test('propagates Dio timeouts for relay fallback', () async {
      final dio = _MockDio();
      when(
        () => dio.post<List<int>>(
          any(),
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: 'https://relay.example'),
          type: DioExceptionType.receiveTimeout,
        ),
      );

      expect(
        () => PdkPayjoinDatasource.postBytes(
          dio,
          'https://relay.example',
          Uint8List.fromList([1]),
          'message/ohttp-req',
        ),
        throwsA(
          isA<DioException>().having(
            (error) => error.type,
            'type',
            DioExceptionType.receiveTimeout,
          ),
        ),
      );
    });

    test('returns response bytes', () async {
      final dio = _MockDio();
      when(
        () => dio.post<List<int>>(
          any(),
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: 'https://relay.example'),
          data: [4, 5, 6],
        ),
      );

      expect(
        await PdkPayjoinDatasource.postBytes(
          dio,
          'https://relay.example',
          Uint8List.fromList([1]),
          'message/ohttp-req',
        ),
        Uint8List.fromList([4, 5, 6]),
      );
    });
  });

  group('polling lifecycle', () {
    const retryDelay = Duration(
      seconds: PayjoinConstants.directoryMinPollSpacingSec,
    );
    // BIP 173 test vector: a valid testnet P2WPKH address.
    const receiverAddress = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

    setUpAll(() {
      registerFallbackValue(RequestOptions(path: 'https://relay.example'));
      registerFallbackValue(Options());
      registerFallbackValue(CancelToken());
    });

    /// A receiver whose PDK session is really initialized, so a poll gets as
    /// far as the relay request; [expireAfterSec] bounds the engine-side
    /// expiry the poll enforces. With [cancelled], the PDK session is closed,
    /// so a poll replays to a state the request poll no longer serves.
    PayjoinReceiverModel initializedReceiver({
      required int expireAfterSec,
      bool cancelled = false,
    }) {
      final persister = InMemoryJsonReceiverSessionPersister();
      final initialized = ReceiverBuilder(
        address: receiverAddress,
        directory: PayjoinConstants.serverUrls.first.toString(),
        ohttpKeys: _fakeOhttpKeys(),
      ).withExpiration(expirationSecs: 3600).build().save(persister: persister);
      if (cancelled) initialized.cancel().save(persister: persister);
      return PayjoinModel.receiver(
        id: 'receiver-1',
        address: receiverAddress,
        network: BitcoinNetwork.testnet,
        receiver: persister.toJson(),
        walletId: 'w1',
        pjUri:
            'bitcoin:$receiverAddress?pj=${PayjoinConstants.serverUrls.first.toString()}',
        maxFeeRateSatPerVb: BigInt.from(100),
        createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        expireAfterSec: expireAfterSec,
      ) as PayjoinReceiverModel;
    }

    _MockDio relayDio() {
      final dio = _MockDio();
      when(() => dio.options).thenReturn(BaseOptions());
      return dio;
    }

    test(
      'receiver recovery distinguishes finalized and acknowledged proposals',
      () async {
        final datasource = PdkPayjoinDatasource(
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger.silent,
          dio: relayDio(),
        );
        addTearDown(datasource.dispose);
        final model = initializedReceiver(expireAfterSec: 0)
            .copyWith(proposalPsbt: 'proposal');
        final journal = InMemoryJsonReceiverSessionPersister.fromJson(
          model.receiver,
        )..save('{"FinalizedProposal":"signed-psbt"}');

        expect(
          datasource.receiverProposalNeedsFallback(
            model.copyWith(receiver: journal.toJson()),
          ),
          isTrue,
        );
        journal.save('{"PostedPayjoinProposal":[]}');
        expect(
          datasource.receiverProposalNeedsFallback(
            model.copyWith(receiver: journal.toJson()),
          ),
          isFalse,
        );
      },
    );

    Future<Response<List<int>>> Function(Invocation) throwingRelay() =>
        (invocation) async => throw DioException(
          requestOptions: RequestOptions(path: 'https://relay.example'),
          type: DioExceptionType.connectionError,
        );

    PayjoinSenderModel sender({
      required int createdAt,
      required int expireAfterSec,
    }) => PayjoinModel.sender(
      uri: 'bitcoin:tb1qsender?pj=https://payjo.in',
      network: BitcoinNetwork.testnet,
      sender: '[]',
      walletId: 'w1',
      originalPsbt: 'cHNidP8=',
      originalTxId: 'orig-txid',
      amountSat: 50000,
      createdAt: createdAt,
      expireAfterSec: expireAfterSec,
    ) as PayjoinSenderModel;

    PayjoinSenderModel expiredSender() =>
        sender(createdAt: 0, expireAfterSec: 300);

    for (final role in [PayjoinLogRole.receiver, PayjoinLogRole.sender]) {
      test('fatal ${role.name} poll warns once and leaves expiry armed', () {
        fakeAsync((async) {
          final clock = DateTime.now();
          final logs = _CaptureLogPort();
          final dio = relayDio();
          var posts = 0;
          when(
            () => dio.post<List<int>>(
              any(),
              data: any(named: 'data'),
              options: any(named: 'options'),
              cancelToken: any(named: 'cancelToken'),
            ),
          ).thenAnswer((_) async {
            posts++;
            throw switch (role) {
              PayjoinLogRole.receiver => FatalReceiverPersistedException(
                UnexpectedReceiverException(),
              ),
              PayjoinLogRole.sender => FatalSenderPersistedException(
                UnexpectedSenderException(),
              ),
            };
          });
          final datasource = PdkPayjoinDatasource(
            codec: const TestPayjoinCodec(),
            log: PayjoinLogger(logs),
            dio: dio,
            now: () => clock.add(async.elapsed),
          );
          final PayjoinModel model;
          if (role == PayjoinLogRole.receiver) {
            model = initializedReceiver(expireAfterSec: 3600)
                .copyWith(id: '0123456789abcdef');
          } else {
            final fixture = jsonDecode(
              File('test/fixtures/payjoin_026_events.json').readAsStringSync(),
            ) as Map<String, dynamic>;
            model =
                sender(
                  createdAt: clock.millisecondsSinceEpoch ~/ 1000,
                  expireAfterSec: 3600,
                ).copyWith(
                  uri: fixture['uri'] as String,
                  sender: jsonEncode(fixture['senderEvents']),
                );
          }

          void startPolling() => switch (model) {
            PayjoinReceiverModel() => datasource.startListeningForRequest(
              model,
            ),
            PayjoinSenderModel() => datasource.startListeningForProposal(model),
          };

          final expired = <PayjoinModel>[];
          datasource.expiredPayjoins.listen(expired.add);
          startPolling();
          async.elapse(retryDelay * 3);
          startPolling();
          async.elapse(retryDelay * 3);

          expect(posts, 1);
          expect(logs.events, hasLength(1));
          final event = logs.events.single;
          expect(event.level, PayjoinLogLevel.warning);
          expect(event.code, PayjoinLogCode.pollStoppedFatal);
          expect(event.role, role);
          expect(event.sessionRef, model.toEntity().logRef);
          expect(event.sessionRef, matches(RegExp(r'^[0-9a-f]{16}$')));
          expect(event.error, isNull);
          expect(event.trace, isNull);
          expect(event.server, isNull);
          expect(expired, isEmpty);

          async.elapse(const Duration(hours: 1));
          expect(expired.single.isExpired, isTrue);
          expect(posts, 1);
          expect(logs.events, hasLength(1));
          datasource.dispose();
          async.flushMicrotasks();
        });
      });
    }

    test('stopPolling prevents a pending expiry event', () {
      fakeAsync((async) {
        final datasource = PdkPayjoinDatasource(
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger.silent,
          dio: Dio(),
        );
        final events = <PayjoinModel>[];
        datasource.expiredPayjoins.listen(events.add);
        final model = expiredSender();

        datasource.startListeningForProposal(model);
        datasource.stopPolling(network: model.network, id: model.id);
        async.elapse(retryDelay * 3);

        expect(events, isEmpty);
        datasource.dispose();
        async.flushMicrotasks();
      });
    });

    test('corrupt saved poll state warns once and stop releases its state', () {
      fakeAsync((async) {
        final logs = _CaptureLogPort();
        final datasource = PdkPayjoinDatasource(
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger(logs),
          dio: relayDio(),
        );
        final receiver = initializedReceiver(expireAfterSec: 3600)
            .copyWith(receiver: '{invalid');
        datasource.startListeningForRequest(receiver);
        async.elapse(retryDelay * 3);
        expect(logs.at(PayjoinLogLevel.warning).map((event) => event.code), [
          PayjoinLogCode.storageFailure,
        ]);
        expect(logs.events.every((event) => event.error == null), isTrue);
        datasource.stopPolling(network: receiver.network, id: receiver.id);
        datasource.startListeningForRequest(receiver);
        async.elapse(Duration.zero);
        expect(logs.at(PayjoinLogLevel.warning), hasLength(2));
        datasource.dispose();
        async.flushMicrotasks();
      });
    });

    test('the first poll goes out right away', () {
      fakeAsync((async) {
        final dio = relayDio();
        when(
          () => dio.post<List<int>>(
            any(),
            data: any(named: 'data'),
            options: any(named: 'options'),
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer(throwingRelay());
        final datasource = PdkPayjoinDatasource(
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger.silent,
          dio: dio,
        );

        datasource.startListeningForRequest(
          initializedReceiver(expireAfterSec: 3600),
        );
        // No time passes: the request is already on its way to a relay.
        async.flushMicrotasks();
        async.elapse(Duration.zero);

        verify(
          () => dio.post<List<int>>(
            any(),
            data: any(named: 'data'),
            options: any(named: 'options'),
            cancelToken: any(named: 'cancelToken'),
          ),
        ).called(greaterThan(0));
        datasource.dispose();
        async.flushMicrotasks();
      });
    });

    test('a failed poll is retried after the retry delay', () {
      fakeAsync((async) {
        final dio = relayDio();
        when(
          () => dio.post<List<int>>(
            any(),
            data: any(named: 'data'),
            options: any(named: 'options'),
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer(throwingRelay());
        final datasource = PdkPayjoinDatasource(
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger.silent,
          dio: dio,
        );
        final relays = PayjoinConstants.serverUrls.length - 1;

        datasource.startListeningForRequest(
          initializedReceiver(expireAfterSec: 3600),
        );
        async.elapse(Duration.zero);
        verify(
          () => dio.post<List<int>>(
            any(),
            data: any(named: 'data'),
            options: any(named: 'options'),
            cancelToken: any(named: 'cancelToken'),
          ),
        ).called(relays);

        async.elapse(retryDelay - const Duration(milliseconds: 1));
        verifyNever(
          () => dio.post<List<int>>(
            any(),
            data: any(named: 'data'),
            options: any(named: 'options'),
            cancelToken: any(named: 'cancelToken'),
          ),
        );

        async.elapse(const Duration(milliseconds: 1));
        verify(
          () => dio.post<List<int>>(
            any(),
            data: any(named: 'data'),
            options: any(named: 'options'),
            cancelToken: any(named: 'cancelToken'),
          ),
        ).called(relays);
        datasource.dispose();
        async.flushMicrotasks();
      });
    });

    test('the expiry cuts a held poll short and settles the session', () {
      fakeAsync((async) {
        final dio = relayDio();
        CancelToken? seenToken;
        // A relay that holds the request until the poll's token is cancelled,
        // the way the directory holds an empty GET.
        when(
          () => dio.post<List<int>>(
            any(),
            data: any(named: 'data'),
            options: any(named: 'options'),
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer((invocation) async {
          final token = invocation.namedArguments[#cancelToken] as CancelToken;
          seenToken = token;
          throw await token.whenCancel;
        });
        // The datasource reads the fake clock, so the expiry moves with
        // async.elapse rather than with wall time.
        final start = DateTime.now();
        final datasource = PdkPayjoinDatasource(
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger.silent,
          dio: dio,
          now: () => start.add(async.elapsed),
        );
        final events = <PayjoinModel>[];
        datasource.expiredPayjoins.listen(events.add);
        final model = initializedReceiver(expireAfterSec: 2);
        final untilExpiry = DateTime.fromMillisecondsSinceEpoch(
          model.expiresAt * 1000,
        ).difference(start);

        datasource.startListeningForRequest(model);
        async.elapse(untilExpiry - const Duration(milliseconds: 1));
        expect(events, isEmpty);
        expect(seenToken?.isCancelled, isFalse);

        async.elapse(const Duration(milliseconds: 1));
        expect(events, hasLength(1));
        expect(events.single.isExpired, isTrue);
        expect(seenToken?.isCancelled, isTrue);

        // Settled, and the cancelled poll asked no other relay.
        async.elapse(retryDelay * 3);
        verify(
          () => dio.post<List<int>>(
            any(),
            data: any(named: 'data'),
            options: any(named: 'options'),
            cancelToken: any(named: 'cancelToken'),
          ),
        ).called(1);
        datasource.dispose();
        async.flushMicrotasks();
      });
    });

    test('dispose closes streams and is idempotent', () async {
      final datasource = PdkPayjoinDatasource(
        codec: const TestPayjoinCodec(),
        log: PayjoinLogger.silent,
        dio: Dio(),
      );

      await datasource.dispose();

      await expectLater(datasource.requestsForReceivers, emitsDone);
      await expectLater(datasource.proposalsForSenders, emitsDone);
      await expectLater(datasource.expiredPayjoins, emitsDone);
      await expectLater(datasource.dispose(), completes);
    });
  });
}
