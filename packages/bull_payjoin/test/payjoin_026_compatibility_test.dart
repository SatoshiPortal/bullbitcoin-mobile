import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bull_payjoin/src/data/payjoin_model.dart';
import 'package:bull_payjoin/src/engine/payjoin_logger.dart';
import 'package:bull_payjoin/src/engine/payjoin_ownership.dart';
import 'package:bull_payjoin/src/engine/pdk_payjoin_datasource.dart';
import 'package:dio/dio.dart';
import 'package:payjoin/payjoin.dart' as pj;
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import 'support/test_codec.dart';

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  const codec = TestPayjoinCodec();
  const network = BitcoinNetwork.testnet;
  final journal = _fixture('payjoin_026_events');
  final receiverEvents = (journal['receiverEvents'] as List).cast<String>();
  final senderEvents = (journal['senderEvents'] as List).cast<String>();
  final address = journal['address'] as String;
  final uri = journal['uri'] as String;
  final fallbackTxId = journal['fallbackTxId'] as String;

  late Dio dio;
  late PdkPayjoinDatasource datasource;
  setUp(() {
    dio = Dio();
    datasource = PdkPayjoinDatasource(
      codec: codec,
      log: PayjoinLogger.silent,
      dio: dio,
      servers: [
        Uri.parse('https://first.example'),
        Uri.parse('https://other.invalid'),
      ],
    );
  });
  tearDown(() async {
    await datasource.dispose();
    dio.close();
  });

  for (final vector in _fixture('payjoin_026_uri')['vectors'] as List) {
    final id = vector['id'] as String;
    test('Payjoin 0.26 sender identity: $id', () {
      final input = vector['input'] as String;
      if (vector['payjoinSupported'] != true) {
        expect(
          () => datasource.prepareSenderRequest(input),
          throwsA(isA<NoValidPayjoinBip21Exception>()),
        );
        return;
      }
      final expected = vector['canonical'] as String;
      final request = datasource.prepareSenderRequest(input);
      if (vector['protocolFragmentParameter'] case final String parameter) {
        final endpoint = Uri.parse(request.pjUri.pjEndpoint());
        expect(endpoint.fragment.split('-'), contains(parameter));
      }
      expect(request.id, expected);
      expect(datasource.prepareSenderRequest(expected).id, expected);
    });
  }

  test(
    'BIP321 required aliases change protocol syntax, not sender identity',
    () {
      const address = '2N47mmrWXsNBvQR6k78hWJoTji57zXwNcU7';
      const endpoint = 'https://payjo.in/Case';
      final old = datasource.prepareSenderRequest(
        'bitcoin:$address?amount=0.00000001&pjos=0&pj=$endpoint',
      );
      final required = datasource.prepareSenderRequest(
        'BITCOIN:$address?req-PJ=$endpoint&req-pjos=0&req-amount=0.00000001',
      );
      expect(required.id, old.id);
      expect(required.pjUri.asString().toLowerCase(), contains('req-pj='));
      expect(required.pjUri.amountSats(), 1);
      for (final query in [
        'pj=$endpoint&req-unknown=1',
        'pj=$endpoint&REQ-UNKNOWN=1',
        'pj=$endpoint&req-pj=$endpoint',
        'pj=$endpoint&pjos=0&req-pjos=1',
        'pj=$endpoint&amount=0.01&req-amount=0.01',
      ]) {
        expect(
          () => datasource.prepareSenderRequest('bitcoin:$address?$query'),
          throwsA(isA<NoValidPayjoinBip21Exception>()),
        );
      }
    },
  );

  test('replays the 0.26 sender before and after directory POST', () {
    for (final (length, matcher) in [
      (1, isA<pj.WithReplyKeySendSession>()),
      (2, isA<pj.PollingForProposalSendSession>()),
    ]) {
      final events = senderEvents.take(length).toList();
      final persister = InMemoryJsonSenderSessionPersister.fromJson(
        jsonEncode(events),
      );
      expect(pj.replaySenderEventLog(persister: persister).state(), matcher);
      expect(persister.events, events);
    }
  });

  test('replays real 0.26 receiver transitions and extracts the fallback', () {
    for (final (length, matcher) in [
      (1, isA<pj.InitializedReceiveSession>()),
      (2, isA<pj.UncheckedOriginalPayloadReceiveSession>()),
      (3, isA<pj.MaybeInputsOwnedReceiveSession>()),
      (4, isA<pj.ReceiverPendingFallbackReceiveSession>()),
    ]) {
      final events = receiverEvents.take(length).toList();
      final persister = InMemoryJsonReceiverSessionPersister.fromJson(
        jsonEncode(events),
      );
      expect(pj.replayReceiverEventLog(persister: persister).state(), matcher);
      expect(persister.events, events);
    }
    final persister = InMemoryJsonReceiverSessionPersister.fromJson(
      jsonEncode(receiverEvents.take(2).toList()),
    );
    final unchecked =
        (pj.replayReceiverEventLog(persister: persister).state()
                as pj.UncheckedOriginalPayloadReceiveSession)
            .inner;
    final extracted = unchecked.extractTxToCheckBroadcastSuitability();
    unchecked.assumeInteractiveReceiver().save(persister: persister);
    final next =
        pj.replayReceiverEventLog(persister: persister).state()
            as pj.MaybeInputsOwnedReceiveSession;
    final fallback = next.inner
        .cancel()
        .save(persister: persister)
        ?.fallbackTx();
    expect(
      extracted,
      orderedEquals(base64Decode(journal['fallbackTxBase64'] as String)),
    );
    expect(fallback, orderedEquals(extracted));
    // The signed SegWit fixture includes witness bytes in the comparison,
    // not just in a txid projection.
    expect(extracted.take(6), [2, 0, 0, 0, 0, 1]);
    final transaction = codec.decodeTransaction(extracted);
    expect(transaction.txid, fallbackTxId);
    expect(
      amountReceived(
        transaction,
        codec: codec,
        address: address,
        network: network,
      ),
      95983068,
    );
  });

  test(
    'malformed OHTTP responses retry sender POST without persisting',
    () async {
      final persister = InMemoryJsonSenderSessionPersister.fromJson(
        jsonEncode(senderEvents.take(1).toList()),
      );
      final sender =
          pj.replaySenderEventLog(persister: persister).state()
              as pj.WithReplyKeySendSession;
      final posts = <(String, Uint8List)>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            posts.add((options.uri.host, options.data as Uint8List));
            handler.resolve(
              Response<List<int>>(
                requestOptions: options,
                data: [0],
                statusCode: 200,
              ),
            );
          },
        ),
      );
      final model = PayjoinModel.sender(
        uri: uri,
        network: network,
        sender: persister.toJson(),
        walletId: 'wallet',
        originalPsbt: '',
        originalTxId: fallbackTxId,
        amountSat: 1,
        createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        expireAfterSec: 60,
      ) as PayjoinSenderModel;
      await expectLater(
        datasource.postOriginalProposal(sender.inner, persister, model),
        throwsA(isA<SendCreationException>()),
      );
      expect(
        posts.map((post) => post.$1),
        unorderedEquals(['first.example', 'other.invalid']),
      );
      expect(posts[0].$2, isNot(orderedEquals(posts[1].$2)));
      expect(persister.events, senderEvents.take(1));
      expect(persister.isClosed, isFalse);
    },
  );

  for (final receiver in [false, true]) {
    for (final cancel in [false, true]) {
      test(
        '${receiver ? 'receiver' : 'sender'} poll ${cancel ? 'stops on cancellation' : 'retries with fresh OHTTP contexts'}',
        () async {
          final requested = Completer<void>();
          final posts = <(String, Uint8List)>[];
          final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          final PayjoinModel model;
          if (receiver) {
            final receiverModel = PayjoinModel.receiver(
              id: 'receiver',
              address: address,
              network: network,
              receiver: jsonEncode(receiverEvents.take(1).toList()),
              walletId: 'wallet',
              pjUri: uri,
              maxFeeRateSatPerVb: BigInt.one,
              createdAt: now,
              expireAfterSec: 30,
            ) as PayjoinReceiverModel;
            model = receiverModel;
            datasource.startListeningForRequest(receiverModel);
          } else {
            final senderModel = PayjoinModel.sender(
              uri: uri,
              network: network,
              sender: jsonEncode(senderEvents),
              walletId: 'wallet',
              originalPsbt: '',
              originalTxId: fallbackTxId,
              amountSat: 1,
              createdAt: now,
              expireAfterSec: 30,
            ) as PayjoinSenderModel;
            model = senderModel;
            datasource.startListeningForProposal(senderModel);
          }
          dio.interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, handler) {
                posts.add((options.uri.host, options.data as Uint8List));
                if (cancel) {
                  datasource.stopPolling(network: network, id: model.id);
                }
                if (posts.length == (cancel ? 1 : 2)) requested.complete();
                handler.resolve(
                  Response<List<int>>(
                    requestOptions: options,
                    data: [0],
                    statusCode: 200,
                  ),
                );
              },
            ),
          );
          await requested.future.timeout(const Duration(seconds: 5));
          if (cancel) {
            // Drain the cancelled request before checking the relay count.
            await Future<void>.delayed(Duration.zero);
            expect(posts, hasLength(1));
          } else {
            expect(posts.map((post) => post.$1).toSet(), hasLength(2));
            expect(posts[0].$2, isNot(orderedEquals(posts[1].$2)));
          }
        },
      );
    }
  }
}
