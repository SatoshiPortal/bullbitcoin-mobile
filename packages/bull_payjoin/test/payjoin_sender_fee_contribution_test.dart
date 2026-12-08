import 'dart:convert';

import 'package:bull_payjoin/bull_payjoin.dart'
    show PayjoinLogCode, PayjoinLogEvent, PayjoinLogPort;
import 'package:bull_payjoin/src/data/payjoin_model.dart';
import 'package:bull_payjoin/src/engine/payjoin.dart';
import 'package:bull_payjoin/src/engine/payjoin_logger.dart';
import 'package:bull_payjoin/src/engine/pdk_payjoin_datasource.dart';
import 'package:dio/dio.dart';
import 'package:payjoin/payjoin.dart' as pdk;
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import 'support/test_codec.dart';

// Public ORIGINAL_PSBT and OHTTP key fixtures from payjoin-test-utils. The
// original pays 2N47mmrWXsNBvQR6k78hWJoTji57zXwNcU7 and keeps a change output,
// so a sender offering a fee contribution would take it from that change.
const _originalPsbt =
    'cHNidP8BAHMCAAAAAY8nutGgJdyYGXWiBEb45Hoe9lWGbkxh/6bNiOJdCDuDAAAAAAD+////AtyVuAUAAAAAF6kUHehJ8GnSdBUOOv6ujXLrWmsJRDCHgIQeAAAAAAAXqRR3QJbbz0hnQ8IvQ0fptGn+votneofTAAAAAAEBIKgb1wUAAAAAF6kU3k4ekGHKWRNbA1rV5tR5kEVDVNCHAQcXFgAUx4pFclNVgo1WWAdN1SYNX8tphTABCGsCRzBEAiB8Q+A6dep+Rz92vhy26lT0AjZn4PRLi8Bf9qoB/CMk0wIgP/Rj2PWZ3gEjUkTlhDRNAQ0gXwTO7t9n+V14pZ6oljUBIQMVmsAaoNWHVMS02LfTSe0e388LNitPa1UQZyOihY+FFgABABYAFEb2Giu6c4KO5YW0pfw3lGp9jMUUAAA=';
const _ohttpKeys =
    'AQAWBFJz2qj2TN+Ajx6UA5gJ9kf8Icposr0x5zCpxX3zaISy54JuL6GtK58jiBV2WqZ7H1bMcsZpg0BpiYaHgO5Zmx8ABAABAAM=';

final class _CaptureLogPort implements PayjoinLogPort {
  final events = <PayjoinLogEvent>[];

  @override
  void write(PayjoinLogEvent event) => events.add(event);
}

final class _OfflinePost extends PdkPayjoinDatasource {
  _OfflinePost({required super.log, required super.dio})
    : super(codec: const TestPayjoinCodec());

  @override
  Future<void> postOriginalProposal(
    pdk.WithReplyKey withReplyKey,
    InMemoryJsonSenderSessionPersister persister,
    PayjoinSenderModel senderModel,
  ) async {}
}

void main() {
  test(
    'the original post is logged under the persisted canonical id',
    () async {
      final receiver = pdk.ReceiverBuilder(
        address: '2N47mmrWXsNBvQR6k78hWJoTji57zXwNcU7',
        directory: 'https://directory.example.com',
        ohttpKeys: pdk.OhttpKeys.decode(bytes: base64Decode(_ohttpKeys)),
      ).build().save(persister: InMemoryJsonReceiverSessionPersister());
      final request = receiver.pjUri().asString();
      final alias = request.replaceFirst(
        'HTTPS://DIRECTORY.EXAMPLE.COM',
        'https://directory.example.com',
      );
      expect(alias, isNot(request));
      final log = _CaptureLogPort();
      final dio = Dio();
      addTearDown(dio.close);
      final datasource = _OfflinePost(log: PayjoinLogger(log), dio: dio);
      addTearDown(datasource.dispose);
      final model = await datasource.createSender(
        walletId: 'fixture-wallet',
        network: BitcoinNetwork.testnet,
        request: datasource.prepareSenderRequest(alias),
        originalPsbt: _originalPsbt,
        amountSat: 10000,
        networkFeesSatPerVb: 4,
        persistBeforePost: (row) async => expect(row.id, request),
      );
      expect(model.id, request);
      expect(
        log.events
            .singleWhere((event) => event.code == PayjoinLogCode.originalPosted)
            .sessionRef,
        Payjoin.logRefForId(request),
      );
    },
  );

  test('the sender leaves the receiver to pay for its own input', () async {
    final receiver = pdk.ReceiverBuilder(
      address: '2N47mmrWXsNBvQR6k78hWJoTji57zXwNcU7',
      directory: 'https://directory.example.com',
      ohttpKeys: pdk.OhttpKeys.decode(bytes: base64Decode(_ohttpKeys)),
    ).build().save(persister: InMemoryJsonReceiverSessionPersister());

    PayjoinSenderModel? persisted;
    final dio = Dio();
    // Reject before the HTTP adapter: fixture transactions never leave the test.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.reject(
          DioException.connectionError(
            requestOptions: options,
            reason: 'no network in tests',
          ),
        ),
      ),
    );
    final datasource = PdkPayjoinDatasource(
      codec: const TestPayjoinCodec(),
      dio: dio,
      log: PayjoinLogger.silent,
      servers: [Uri.https('relay.example.org')],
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
          persistBeforePost: (model) async => persisted = model,
        ),
        throwsA(isA<SendCreationException>()),
      );
    } finally {
      await datasource.dispose();
      dio.close(force: true);
    }

    final model = persisted;
    if (model == null) fail('the sender session was not persisted');
    final psbtContext = _createdPsbtContext(model.sender);
    expect(psbtContext, contains('fee_contribution'));
    expect(psbtContext['fee_contribution'], isNull);
    expect(
      psbtContext['min_fee_rate'],
      1000,
      reason: 'the payjoin must keep the fee rate the sender chose',
    );
  });
}

/// The `psbt_ctx` of the sender's `Created` session event.
Map<String, Object?> _createdPsbtContext(String senderJson) {
  final events = jsonDecode(senderJson) as List<Object?>;
  for (final event in events.whereType<String>().map(jsonDecode)) {
    if (event case {'Created': {'psbt_ctx': final Map<String, Object?> ctx}}) {
      return ctx;
    }
  }
  fail('no Created event in $senderJson');
}
