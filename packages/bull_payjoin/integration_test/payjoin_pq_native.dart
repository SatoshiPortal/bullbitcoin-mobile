import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:bull_payjoin/src/domain/payjoin_regtest_profile.dart';
import 'package:bull_payjoin/src/engine/payjoin_logger.dart';
import 'package:bull_payjoin/src/engine/pdk_payjoin_datasource.dart';
import 'package:dio/dio.dart';
import 'package:payjoin/payjoin.dart' as pdk;
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import '../test/support/test_codec.dart';

const _network = BitcoinNetwork.regtest;
const _amount = 100000;
const _codec = TestPayjoinCodec();
const _rpcTimeout = Duration(seconds: 10);

Future<void> verifyNativePayjoinPqNegotiation() async {
  final buildProfile =
      RegtestProfile.fromBuildEnvironment() ??
      fail('The isolated regtest fixture is required');
  final profile = PayjoinRegtestProfile.fromBuildEnvironment(
    buildProfile: buildProfile,
  );
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..findProxy = (_) => 'DIRECT';
  addTearDown(() => client.close(force: true));
  final info = await _rpc<Map<String, dynamic>>(client, 'getblockchaininfo');
  expect(info['chain'], 'regtest');

  // The runner already funded the sender wallet. Use a separate receiver
  // wallet for the destination; the signed original is never broadcast.
  const receiverWallet = 'native-pq-receiver';
  await _rpc<Object>(client, 'createwallet', [receiverWallet]);
  final address = await _rpc<String>(client, 'getnewaddress', [
    '',
    'bech32',
  ], receiverWallet);
  final funded = await _rpc<Map<String, dynamic>>(
    client,
    'walletcreatefundedpsbt',
    [
      [],
      [
        {address: 0.001},
      ],
      0,
      {'fee_rate': 2},
    ],
    'ci',
  );
  final signed = await _rpc<Map<String, dynamic>>(client, 'walletprocesspsbt', [
    funded['psbt'],
  ], 'ci');
  expect(signed['complete'] == true, isTrue);
  final original = signed['psbt'] as String;
  final originalTxId = _codec.decodePsbt(original).txid;

  final dio = Dio();
  addTearDown(() => dio.close(force: true));
  PdkPayjoinDatasource openDatasource() {
    final datasource = PdkPayjoinDatasource(
      dio: dio,
      codec: _codec,
      log: PayjoinLogger.silent,
      regtestProfile: profile,
      random: Random(0),
    );
    addTearDown(datasource.dispose);
    return datasource;
  }

  final receiverDatasource = openDatasource();
  final directory =
      await receiverDatasource.fetchDirectoryKeys(network: _network) ??
      fail('Pinned local OHTTP discovery did not complete');
  final receiver = await receiverDatasource.createReceiver(
    walletId: receiverWallet,
    network: _network,
    address: address,
    maxFeeRateSatPerVb: BigInt.from(30),
    expireAfterSec: 180,
    directory: directory,
    amountSat: _amount,
  );
  final offer = pdk.Uri.parse(uri: receiver.pjUri).checkPjSupported();
  expect(offer.pqKeyFetch() != null, isTrue);
  expect(
    _createdPq(
      InMemoryJsonReceiverSessionPersister.fromJson(receiver.receiver).events,
    ),
    isTrue,
    reason: 'the receiver must have stored its native PQ keys',
  );

  final senderDatasource = openDatasource();
  var checkedBeforePost = false;
  final sender = await senderDatasource.createSender(
    walletId: 'ci',
    network: _network,
    request: senderDatasource.prepareSenderRequest(receiver.pjUri),
    originalPsbt: original,
    amountSat: _amount,
    networkFeesSatPerVb: 2,
    persistBeforePost: (model) async {
      final journal = InMemoryJsonSenderSessionPersister.fromJson(model.sender);
      expect(
        _createdPq(journal.events),
        isTrue,
        reason: 'the sender must apply the fetched PQ keys before posting',
      );
      expect(
        pdk.replaySenderEventLog(persister: journal).state()
            is pdk.WithReplyKeySendSession,
        isTrue,
      );
      checkedBeforePost = true;
    },
  );
  expect(checkedBeforePost, isTrue);
  final posted = InMemoryJsonSenderSessionPersister.fromJson(sender.sender);
  expect(
    pdk.replaySenderEventLog(persister: posted).state()
        is pdk.PollingForProposalSendSession,
    isTrue,
  );

  final received = receiverDatasource.requestsForReceivers
      .timeout(const Duration(seconds: 20))
      .first;
  receiverDatasource.startListeningForRequest(receiver);
  expect((await received).originalTxId, originalTxId);
}

// Check only for the discriminator: the native journal contains key material.
bool _createdPq(List<String> events) {
  if (events.isEmpty) return false;
  try {
    return switch (jsonDecode(events.first)) {
      {'Created': {'pq': Object _}} => true,
      _ => false,
    };
  } on FormatException {
    return false;
  }
}

Future<T> _rpc<T>(
  HttpClient client,
  String method, [
  List<Object?> args = const [],
  String? wallet,
]) async {
  final request = await client
      .postUrl(
        Uri.http('127.0.0.1:18443', wallet == null ? '/' : '/wallet/$wallet'),
      )
      .timeout(_rpcTimeout);
  request.headers.set(
    HttpHeaders.authorizationHeader,
    'Basic ${base64Encode(utf8.encode('ci:ci'))}',
  );
  request.headers.contentType = ContentType.json;
  request.write(
    jsonEncode({
      'jsonrpc': '1.0',
      'id': 'native-pq',
      'method': method,
      'params': args,
    }),
  );
  final response = await request.close().timeout(_rpcTimeout);
  final body = await response
      .transform(utf8.decoder)
      .join()
      .timeout(_rpcTimeout);
  final reply = jsonDecode(body);
  return switch (reply) {
    {'error': null, 'result': final T result} => result,
    _ => throw StateError(
      'Regtest RPC $method failed (HTTP ${response.statusCode})',
    ),
  };
}
