import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;

import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_payjoin/src/data/local_payjoin_datasource.dart';
import 'package:bull_payjoin/src/data/payjoin_database.dart';
import 'package:bull_payjoin/src/data/payjoin_model.dart';
import 'package:bull_payjoin/src/data/payjoin_input_pair_model.dart';
import 'package:bull_payjoin/src/data/payjoin_policy_store.dart';
import 'package:bull_payjoin/src/engine/payjoin.dart' as internal;
import 'package:bull_payjoin/src/engine/payjoin_admission.dart';
import 'package:bull_payjoin/src/engine/payjoin_engine.dart';
import 'package:bull_payjoin/src/engine/payjoin_engine_exception.dart';
import 'package:bull_payjoin/src/engine/payjoin_logger.dart';
import 'package:bull_payjoin/src/engine/pdk_payjoin_datasource.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:mocktail/mocktail.dart';
import 'package:payjoin/payjoin.dart' show OhttpKeys, PjUri;
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import 'support/test_codec.dart';

class _MockPdkPayjoinDatasource extends Mock implements PdkPayjoinDatasource {}

class _FakePjUri extends Fake implements PjUri {}

class _MockWalletPort extends Mock implements PayjoinWalletPort {}

const _walletWitness = 'test wallet state';

PayjoinWalletCandidates _candidates(
  List<PayjoinUtxo> coins, {
  Object witness = _walletWitness,
}) => (coins: coins, witness: witness);

class _MockBlockchainPort extends Mock implements PayjoinBlockchainPort {}

class _MockTransactionPort extends Mock implements PayjoinTransactionPort {}

class _MockLabelsPort extends Mock implements PayjoinLabelsPort {}

/// Records nothing as aborted: the write that follows a successful fallback
/// broadcast is what fails.
class _FailingAbortLocal extends LocalPayjoinDatasource {
  _FailingAbortLocal({required super.db});

  @override
  Future<bool> markAborted(PayjoinModel payjoin) =>
      Future.error(StateError('disk full'));
}

class _RefusingAbortLocal extends LocalPayjoinDatasource {
  final bool throws;

  _RefusingAbortLocal({required super.db, required this.throws});

  @override
  Future<bool> markAborted(PayjoinModel payjoin) async {
    if (throws) throw Exception('Abort write failed');
    return false;
  }
}

/// Records nothing as completed: the write that follows a successful payjoin
/// broadcast is what fails.
class _FailingCompleteLocal extends LocalPayjoinDatasource {
  _FailingCompleteLocal({required super.db});

  @override
  Future<bool> markCompleted(PayjoinModel payjoin) =>
      Future.error(StateError('disk full'));
}

final class _CaptureLogPort implements PayjoinLogPort {
  final events = <PayjoinLogEvent>[];

  @override
  void write(PayjoinLogEvent event) => events.add(event);

  Iterable<PayjoinLogEvent> withCode(PayjoinLogCode code) =>
      events.where((event) => event.code == code);
}

/// The real local datasource, except that the two writes an engine must
/// finish before arming a directory poll wait on [storeReceiverGate] and
/// [updateSenderGate] when they are set, and [updateSenderError] makes the
/// post-POST sender update fail.
class _GatedLocalPayjoinDatasource extends LocalPayjoinDatasource {
  Completer<void>? storeReceiverGate;
  Completer<void>? updateSenderGate;
  Object? updateSenderError;
  Completer<void>? receiverSnapshotRead;
  Completer<void>? receiverSnapshotGate;
  Future<void> Function()? afterReceiverStored;
  Future<void> Function()? afterAllFetched;
  Future<void> Function(String id)? afterReceiverFetched;
  Object? fetchSenderError;

  _GatedLocalPayjoinDatasource({required super.db});

  @override
  Future<void> storeReceiver(
    PayjoinReceiverModel receiver, {
    Future<void> Function()? beforeCommit,
  }) async {
    await storeReceiverGate?.future;
    await super.storeReceiver(receiver, beforeCommit: beforeCommit);
    await afterReceiverStored?.call();
  }

  @override
  Future<List<PayjoinReceiverModel>> fetchReceivers() async {
    final snapshot = await super.fetchReceivers();
    receiverSnapshotRead?.complete();
    await receiverSnapshotGate?.future;
    return snapshot;
  }

  @override
  Future<List<PayjoinModel>> fetchAll({
    String? walletId,
    bool onlyUnfinished = false,
    bool includeExpiredReservations = false,
    BitcoinNetwork? network,
  }) async {
    final rows = await super.fetchAll(
      walletId: walletId,
      onlyUnfinished: onlyUnfinished,
      includeExpiredReservations: includeExpiredReservations,
      network: network,
    );
    if (afterAllFetched case final callback?) {
      afterAllFetched = null;
      await callback();
    }
    return rows;
  }

  @override
  Future<PayjoinReceiverModel?> fetchReceiver({
    required BitcoinNetwork network,
    required String id,
  }) async {
    final row = await super.fetchReceiver(network: network, id: id);
    await afterReceiverFetched?.call(id);
    return row;
  }

  @override
  Future<PayjoinSenderModel?> fetchSender({
    required BitcoinNetwork network,
    required String uri,
  }) async {
    if (fetchSenderError case final error?) throw error;
    return super.fetchSender(network: network, uri: uri);
  }

  @override
  Future<void> updateSenderSessionState(PayjoinSenderModel sender) async {
    await updateSenderGate?.future;
    if (updateSenderError case final error?) throw error;
    await super.updateSenderSessionState(sender);
  }
}

/// Serialized one-input, one-output transaction: the stored original body of a
/// receiver, decodable so a targeted pass can judge it.
const _originalBodyHex =
    '0100000001111111111111111111111111111111111111111111111111111111'
    '11111111110000000000ffffffff0101000000000000000000000000';

// Public OHTTP key configuration from payjoin-test-utils.
const _ohttpKeyConfig =
    'AQAWBFJz2qj2TN+Ajx6UA5gJ9kf8Icposr0x5zCpxX3zaISy54JuL6GtK58jiBV2WqZ7H1bMcsZpg0BpiYaHgO5Zmx8ABAABAAM=';

/// A discovered directory, as [PayjoinRepositoryImpl.discoverReceiverDirectory]
/// returns one.
ReceiverDirectory directory({String url = 'https://payjo.in'}) => (
  keys: OhttpKeys.decode(bytes: base64Decode(_ohttpKeyConfig)),
  directory: url,
);

void main() {
  late PayjoinDatabase database;
  late LocalPayjoinDatasource local;
  late PayjoinPolicyStore policy;
  late _MockPdkPayjoinDatasource pdk;
  late _MockBlockchainPort blockchain;
  late _MockTransactionPort transactions;
  late _MockLabelsPort labels;
  late _MockWalletPort wallet;
  late StreamController<PayjoinReceiverModel> requests;
  late StreamController<PayjoinSenderModel> proposals;
  late PayjoinRepositoryImpl engine;
  late _CaptureLogPort logs;

  setUpAll(() {
    registerFallbackValue(BigInt.zero);
    registerFallbackValue(BitcoinNetwork.testnet);
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(<PayjoinTransaction>[]);
    registerFallbackValue((PayjoinReceiverModel _) async {});
    registerFallbackValue(directory());
    registerFallbackValue(PreparedSenderRequest(id: '', pjUri: _FakePjUri()));
  });

  PayjoinReceiverModel receiver({
    String id = 'receiver-1',
    Uint8List? originalTransaction,
    String? originalTransactionId,
    String? proposalPsbt,
    String? transactionId,
    bool isTrade = false,
  }) => PayjoinModel.receiver(
    id: id,
    address: 'tb1qreceiver',
    network: BitcoinNetwork.testnet,
    receiver: '[]',
    walletId: 'wallet-1',
    pjUri: 'bitcoin:tb1qreceiver?pj=https://payjo.in/$id',
    maxFeeRateSatPerVb: BigInt.from(10000),
    createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    expireAfterSec: 3600,
    originalTxBytes: originalTransaction,
    originalTxId: originalTransactionId,
    amountSat: 50000,
    proposalPsbt: proposalPsbt,
    txId: transactionId,
    isTrade: isTrade,
  ) as PayjoinReceiverModel;

  PayjoinSenderModel sender({
    String uri = 'bitcoin:tb1qsender?pj=https://payjo.in',
    String originalPsbt = 'cHNidP8=',
    String originalTxId = 'original-tx',
  }) => PayjoinModel.sender(
    uri: uri,
    network: BitcoinNetwork.testnet,
    sender: '[]',
    walletId: 'wallet-1',
    originalPsbt: originalPsbt,
    originalTxId: originalTxId,
    amountSat: 50000,
    createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    expireAfterSec: 3600,
  ) as PayjoinSenderModel;

  // Single-input, single-output unsigned PSBT. Real enough for the codec to
  // extract the spent outpoint, which is what the freeze reads.
  const oneInputPsbt =
      'cHNidP8BAFICAAAAARERERERERERERERERERERERERERERERERERERERERERAAAAAAD9////'
      'AaCGAQAAAAAAFgAUIiIiIiIiIiIiIiIiIiIiIiIiIiIAAAAAAAEBH2iHAQAAAAAAFgAUMzMz'
      'MzMzMzMzMzMzMzMzMzMzMzMAAA==';

  /// A stored receiver body the codec decodes, so a targeted pass can judge the
  /// outpoint it spends and the output it pays.
  final originalBody = Uint8List.fromList([
    for (var index = 0; index < _originalBodyHex.length; index += 2)
      int.parse(_originalBodyHex.substring(index, index + 2), radix: 16),
  ]);

  /// A second decodable PSBT, distinct from [oneInputPsbt], so a test can tell
  /// the payjoin candidate from the original one.
  const secondInputPsbt =
      'cHNidP8BAFICAAAAASIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiAAAA'
      'AAD9////AYgTAAAAAAAAFgAUqqqqqqqqqqqqqqqqqqqqqqqqqqqqAAAAAAAAAA==';

  /// The txid a targeted pass reports for a stored body: the one the wallet
  /// stores and scans, never the id the session happens to record for it.
  String psbtTxId(String psbt) =>
      const TestPayjoinCodec().decodePsbt(psbt).txid;

  String bodyTxId(Uint8List bytes) =>
      const TestPayjoinCodec().decodeTransaction(bytes).txid;

  /// A sender whose expiry elapsed two hours ago, so a resume routes it
  /// straight through the expiry handler (`_resumeOne`).
  PayjoinSenderModel expiredSender({
    String uri = 'bitcoin:tb1qsender?pj=https://payjo.in',
    String? proposalPsbt,
    String? transactionId,
  }) => PayjoinModel.sender(
    uri: uri,
    network: BitcoinNetwork.testnet,
    sender: '[]',
    walletId: 'wallet-1',
    originalPsbt: oneInputPsbt,
    originalTxId: psbtTxId(oneInputPsbt),
    amountSat: 50000,
    createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 7200,
    expireAfterSec: 3600,
    proposalPsbt: proposalPsbt,
    txId: transactionId,
  ) as PayjoinSenderModel;

  /// Stubs one grouped presence read: [answer] settles each candidate the
  /// engine sends, keyed by its txid, as a single pass would.
  void stubPresence(bool? Function(String txid) answer) =>
      when(
        () => transactions.transactionsPresence(
          walletId: any(named: 'walletId'),
          transactions: any(named: 'transactions'),
          refresh: any(named: 'refresh'),
        ),
      ).thenAnswer(
        (invocation) async => {
          for (final transaction
              in invocation.namedArguments[#transactions]
                  as List<PayjoinTransaction>)
            transaction.txid: answer(transaction.txid),
        },
      );

  setUp(() async {
    database = PayjoinDatabase.forTesting(NativeDatabase.memory());
    local = LocalPayjoinDatasource(db: database);
    policy = PayjoinPolicyStore(database);
    await database
        .into(database.payjoinPolicies)
        .insert(
          const PayjoinPolicyRow(
            id: 1,
            receiveEnabled: true,
            sendEnabled: true,
            buyEnabled: true,
            sellEnabled: true,
            minimumAmountSat: 10000,
            sessionLifetimeSeconds: 86400,
          ),
        );
    pdk = _MockPdkPayjoinDatasource();
    when(() => pdk.prepareSenderRequest(any())).thenAnswer(
      (invocation) => PreparedSenderRequest(
        id: invocation.positionalArguments.single as String,
        pjUri: _FakePjUri(),
      ),
    );
    when(
      () => pdk.isPolling(
        network: any(named: 'network'),
        id: any(named: 'id'),
      ),
    ).thenReturn(false);
    registerFallbackValue(receiver());
    when(() => pdk.receiverProposalNeedsFallback(any())).thenReturn(false);
    blockchain = _MockBlockchainPort();
    transactions = _MockTransactionPort();
    when(
      () => transactions.protectObservedSpend(
        walletId: any(named: 'walletId'),
        transactionId: any(named: 'transactionId'),
      ),
    ).thenAnswer((_) async => true);
    labels = _MockLabelsPort();
    wallet = _MockWalletPort();
    requests = StreamController<PayjoinReceiverModel>.broadcast();
    proposals = StreamController<PayjoinSenderModel>.broadcast();
    when(() => pdk.requestsForReceivers).thenAnswer((_) => requests.stream);
    when(() => pdk.proposalsForSenders).thenAnswer((_) => proposals.stream);
    when(() => pdk.expiredPayjoins).thenAnswer((_) => const Stream.empty());
    when(() => pdk.dispose()).thenAnswer((_) async {});
    when(
      () => pdk.stopPolling(
        network: any(named: 'network'),
        id: any(named: 'id'),
      ),
    ).thenReturn(null);
    when(() => transactions.watchWallet(any()))
        .thenAnswer((_) => const Stream.empty());
    stubPresence((_) => false);
    when(() => transactions.refreshWallet(any())).thenAnswer((_) async {});
    logs = _CaptureLogPort();
    engine = PayjoinRepositoryImpl(
      codec: const TestPayjoinCodec(),
      localPayjoinDatasource: local,
      pdkPayjoinDatasource: pdk,
      log: PayjoinLogger(logs),
      wallet: wallet,
      blockchain: blockchain,
      transactions: transactions,
      policy: policy,
      labels: labels,
    );
  });

  tearDown(() async {
    await engine.dispose();
    await requests.close();
    await proposals.close();
    await database.close();
  });

  /// Swaps the engine for one whose local datasource can hold its writes.
  Future<_GatedLocalPayjoinDatasource> useGatedLocal({
    PayjoinLogger log = PayjoinLogger.silent,
  }) async {
    await engine.dispose();
    final gated = _GatedLocalPayjoinDatasource(db: database);
    engine = PayjoinRepositoryImpl(
      codec: const TestPayjoinCodec(),
      localPayjoinDatasource: gated,
      pdkPayjoinDatasource: pdk,
      log: log,
      wallet: _MockWalletPort(),
      blockchain: blockchain,
      transactions: transactions,
      policy: policy,
      labels: labels,
    );
    return gated;
  }

  /// Lets every pending microtask and zero-delay timer run.
  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  void stubCreateReceiver(PayjoinReceiverModel model) {
    when(
      () => pdk.createReceiver(
        walletId: any(named: 'walletId'),
        address: any(named: 'address'),
        network: any(named: 'network'),
        maxFeeRateSatPerVb: any(named: 'maxFeeRateSatPerVb'),
        expireAfterSec: any(named: 'expireAfterSec'),
        directory: any(named: 'directory'),
        amountSat: any(named: 'amountSat'),
        isTrade: any(named: 'isTrade'),
        pqPreparation: any(named: 'pqPreparation'),
      ),
    ).thenAnswer((_) async => model);
  }

  /// Mirrors the real datasource: the write-ahead persist stores [prePost],
  /// the returned model carries [posted].
  void stubCreateSender(PayjoinSenderModel prePost, PayjoinSenderModel posted) {
    when(
      () => pdk.createSender(
        walletId: any(named: 'walletId'),
        network: any(named: 'network'),
        request: any(named: 'request'),
        originalPsbt: any(named: 'originalPsbt'),
        networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
        amountSat: any(named: 'amountSat'),
        expireAfterSec: any(named: 'expireAfterSec'),
        persistBeforePost: any(named: 'persistBeforePost'),
      ),
    ).thenAnswer((inv) async {
      final persist =
          inv.namedArguments[#persistBeforePost]
              as Future<void> Function(PayjoinSenderModel);
      await persist(prePost);
      return posted;
    });
  }

  group('sender request aliases', () {
    const alias = 'bitcoin:tb1qsender?pjos=1&pj=https://payjo.in';
    const canonical = 'bitcoin:tb1qsender?pj=HTTPS://PAYJO.IN';
    late PayjoinSenderModel model;
    late int builds;
    late int posts;
    late Future<void> Function() post;

    setUp(() {
      model = sender(uri: canonical).copyWith(sender: '["pre-post"]');
      builds = posts = 0;
      post = () async {};
      when(
        () => pdk.prepareSenderRequest(alias),
      ).thenReturn(PreparedSenderRequest(id: canonical, pjUri: _FakePjUri()));
      when(
        () => pdk.createSender(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          request: any(named: 'request'),
          originalPsbt: any(named: 'originalPsbt'),
          networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
          amountSat: any(named: 'amountSat'),
          expireAfterSec: any(named: 'expireAfterSec'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      ).thenAnswer((invocation) async {
        final request =
            invocation.namedArguments[#request] as PreparedSenderRequest;
        expect(request.id, canonical);
        builds++;
        final persist =
            invocation.namedArguments[#persistBeforePost]
                as Future<void> Function(PayjoinSenderModel);
        await persist(model);
        posts++;
        await post();
        return model.copyWith(sender: '["posted"]');
      });
    });

    Future<internal.PayjoinSender> create(String request) =>
        engine.createPayjoinSender(
          walletId: model.walletId,
          network: model.network,
          bip21: request,
          originalPsbt: model.originalPsbt,
          amountSat: model.amountSat,
          networkFeesSatPerVb: 1,
        );

    Future<PayjoinSenderModel?> row() =>
        local.fetchSender(network: model.network, uri: canonical);

    test('arms a canonical row after ambiguous publication', () async {
      post = () async => throw SendCreationException('relay down');
      await expectLater(
        create(alias),
        throwsA(
          isA<PayjoinSenderKeptException>().having(
            (error) => error.publicationUnknown,
            'publication unknown',
            true,
          ),
        ),
      );
      final stored = model.copyWith(hasNetworkEvidence: true);
      expect(await row(), stored);
      expect(
        await local.fetchSender(network: model.network, uri: alias),
        isNull,
      );
      verify(() => pdk.startListeningForProposal(stored)).called(1);
      verify(() => transactions.watchWallet(model.walletId)).called(1);
    });

    test('rejects a live duplicate before building or posting', () async {
      await local.storeSender(model);
      final rejection = await create(alias)
          .then<Object?>((value) => value, onError: (Object error) => error);
      expect(builds, 0);
      expect(posts, 0);
      expect(
        rejection,
        isA<PayjoinSessionConflictException>().having(
          (error) => error.id,
          'existing id',
          canonical,
        ),
      );
      expect(await row(), model);
    });

    test('replaces an expired row without evidence', () async {
      await local.storeSender(
        model.copyWith(isExpired: true, originalTxId: 'expired-tx'),
      );
      expect((await create(alias)).id, canonical);
      expect((await row())?.originalTxId, model.originalTxId);
      expect((await row())?.isExpired, isFalse);
      expect(posts, 1);
      expect(await local.fetchSenders(), hasLength(1));
    });

    test('serializes concurrent starts on one row', () async {
      final enteredPost = Completer<void>();
      final releasePost = Completer<void>();
      post = () async {
        enteredPost.complete();
        await releasePost.future;
      };
      final first = create(canonical);
      await enteredPost.future;
      final second = create(alias)
          .then<Object?>((value) => value, onError: (Object error) => error);
      await settle();
      final buildsWhilePosting = builds;
      releasePost.complete();
      expect((await first).id, canonical);
      final rejection = await second;
      expect(buildsWhilePosting, 1);
      expect(builds, 1);
      expect(posts, 1);
      expect(
        rejection,
        isA<PayjoinSessionConflictException>().having(
          (error) => error.id,
          'existing id',
          canonical,
        ),
      );
      expect(await local.fetchSenders(), hasLength(1));
    });

    test(
      'withdraws evidence on proven non-delivery and arms the row',
      () async {
        bool? evidenceBeforePost;
        post = () async {
          evidenceBeforePost = (await row())?.hasNetworkEvidence;
          throw SendCreationException(
            'request did not leave the device',
            originalMayBeDelivered: false,
          );
        };
        final rejection = await create(alias)
            .then<Object?>((value) => value, onError: (Object error) => error);
        expect(evidenceBeforePost, isTrue);
        expect((await row())?.hasNetworkEvidence, isFalse);
        expect(
          rejection,
          isA<PayjoinSenderKeptException>().having(
            (error) => error.publicationUnknown,
            'publication unknown',
            false,
          ),
        );
        verify(() => pdk.startListeningForProposal(model)).called(1);
      },
    );

    test('logs the canonical session reference after a failed post', () async {
      post = () async => throw SendCreationException('relay down');
      await expectLater(
        create(alias),
        throwsA(isA<PayjoinSenderKeptException>()),
      );
      expect(
        logs
            .withCode(PayjoinLogCode.senderKeptAfterPostFailure)
            .map((event) => event.sessionRef),
        [internal.Payjoin.logRefForId(canonical)],
      );
    });
  });

  test('receiver creation persists before returning', () async {
    final model = receiver();
    when(
      () => pdk.createReceiver(
        walletId: any(named: 'walletId'),
        address: any(named: 'address'),
        network: any(named: 'network'),
        maxFeeRateSatPerVb: any(named: 'maxFeeRateSatPerVb'),
        expireAfterSec: any(named: 'expireAfterSec'),
        directory: any(named: 'directory'),
        amountSat: any(named: 'amountSat'),
        isTrade: any(named: 'isTrade'),
        pqPreparation: any(named: 'pqPreparation'),
      ),
    ).thenAnswer((_) async => model);

    final created = await engine.createPayjoinReceiver(
      walletId: model.walletId,
      address: model.address,
      network: BitcoinNetwork.testnet,
      maxFeeRateSatPerVb: model.maxFeeRateSatPerVb,
      expireAfterSec: model.expireAfterSec,
      directory: directory(),
      amountSat: model.amountSat,
    );

    expect(created.id, model.id);
    expect(
      await local.fetchReceiver(network: model.network, id: model.id),
      isNotNull,
    );
  });

  test('receiver polling waits for the row to be stored', () async {
    final gated = await useGatedLocal();
    final model = receiver();
    stubCreateReceiver(model);
    gated.storeReceiverGate = Completer<void>();

    var exposed = false;
    final creation = engine
        .createPayjoinReceiver(
          walletId: model.walletId,
          address: model.address,
          network: BitcoinNetwork.testnet,
          maxFeeRateSatPerVb: model.maxFeeRateSatPerVb,
          expireAfterSec: model.expireAfterSec,
          directory: directory(),
          amountSat: model.amountSat,
        )
        .whenComplete(() => exposed = true);
    await settle();
    expect(exposed, isFalse);
    verifyNever(() => pdk.startListeningForRequest(model));

    gated.storeReceiverGate?.complete();
    await creation;
    verify(() => pdk.startListeningForRequest(model)).called(1);
  });

  test(
    'PQ publication revoked after its store never exposes or resumes the row',
    () async {
      final gated = await useGatedLocal();
      final model = receiver();
      stubCreateReceiver(model);
      final snapshotTaken = Completer<void>();
      final releaseSnapshot = Completer<void>();
      late Future<List<internal.Payjoin>> staleRead;
      addTearDown(() {
        if (!releaseSnapshot.isCompleted) releaseSnapshot.complete();
      });
      gated.afterReceiverStored = () async {
        expect(await engine.getPayjoinById(model.id), isNull);
        expect(await engine.getPayjoins(), isEmpty);
        await engine.resumePayjoinsOnStartup();
        gated.afterAllFetched = () async {
          snapshotTaken.complete();
          await releaseSnapshot.future;
        };
        staleRead = engine.getPayjoins();
        await snapshotTaken.future;
        await policy.setActionEnabled(PayjoinAction.receive, enabled: false);
      };
      await expectLater(
        engine.createPayjoinReceiver(
          walletId: model.walletId,
          address: model.address,
          network: model.network,
          maxFeeRateSatPerVb: model.maxFeeRateSatPerVb,
          expireAfterSec: model.expireAfterSec,
          directory: directory(),
        ),
        throwsA(isA<ReceiveCreationException>()),
      );
      releaseSnapshot.complete();
      expect(await staleRead, isEmpty);
      verifyNever(() => pdk.startListeningForRequest(model));
      expect(
        await local.fetchReceiver(network: model.network, id: model.id),
        isNull,
      );
    },
  );

  test(
    'startup retries a receiver read after another receiver rolls back',
    () async {
      final gated = await useGatedLocal();
      final existing = receiver(id: 'existing');
      final revoked = receiver(id: 'revoked');
      await gated.storeReceiver(existing);
      stubCreateReceiver(revoked);
      when(() => pdk.startListeningForRequest(existing)).thenReturn(null);

      final readingExisting = Completer<void>();
      final releaseRead = Completer<void>();
      var existingReads = 0;
      // Arm the gate after the resume snapshot, not during the earlier recovery sweep.
      gated.afterAllFetched = () async {
        gated.afterReceiverFetched = (id) async {
          if (id == existing.id && ++existingReads == 1) {
            readingExisting.complete();
            await releaseRead.future;
          }
        };
      };
      final resuming = engine.resumePayjoinsOnStartup();
      try {
        await readingExisting.future.timeout(const Duration(seconds: 5));
        verifyNever(() => pdk.startListeningForRequest(existing));

        var admitted = true;
        gated.afterReceiverStored = () async => admitted = false;
        await expectLater(
          runUnderPayjoinAdmission(
            () => admitted,
            () => engine.createPayjoinReceiver(
              walletId: revoked.walletId,
              address: revoked.address,
              network: revoked.network,
              maxFeeRateSatPerVb: revoked.maxFeeRateSatPerVb,
              expireAfterSec: revoked.expireAfterSec,
              directory: directory(),
            ),
            receiverRevocations: const Stream<void>.empty(),
          ),
          throwsA(isA<ReceiveCreationException>()),
        );
        expect(
          await gated.fetchReceiver(network: revoked.network, id: revoked.id),
          isNull,
        );
        verifyNever(() => pdk.startListeningForRequest(revoked));
      } finally {
        releaseRead.complete();
        await resuming;
      }
      expect(existingReads, 2);
      verify(() => pdk.startListeningForRequest(existing)).called(1);
    },
  );

  test(
    'failed trade creation cancels a poll started by concurrent resume',
    () async {
      final gated = await useGatedLocal();
      final model = receiver(isTrade: true);
      stubCreateReceiver(model);
      final snapshotRead = Completer<void>();
      final snapshotGate = Completer<void>();
      gated.receiverSnapshotRead = snapshotRead;
      gated.receiverSnapshotGate = snapshotGate;
      final active = <String>{};
      when(() => pdk.startListeningForRequest(model)).thenAnswer((_) {
        active.add(model.id);
      });
      when(
        () => pdk.stopPolling(
          network: any(named: 'network'),
          id: any(named: 'id'),
        ),
      ).thenAnswer((invocation) {
        active.remove(invocation.namedArguments[#id] as String);
      });

      final resume = engine.resumePayjoinsOnStartup();
      await snapshotRead.future;
      gated.afterReceiverStored = () async {
        snapshotGate.complete();
        await resume;
        expect(active, {model.id});
        // The second policy read now fails after the row was stored and polled.
        await database.delete(database.payjoinPolicies).go();
      };

      await expectLater(
        engine.createPayjoinReceiver(
          walletId: model.walletId,
          address: model.address,
          network: BitcoinNetwork.testnet,
          maxFeeRateSatPerVb: model.maxFeeRateSatPerVb,
          expireAfterSec: model.expireAfterSec,
          directory: directory(),
          amountSat: model.amountSat,
          isTrade: true,
        ),
        throwsStateError,
      );
      expect(
        await local.fetchReceiver(network: model.network, id: model.id),
        isNull,
      );
      expect(active, isEmpty);
    },
  );

  test('disposing waits for an unpublished PQ receiver to roll back', () async {
    final gated = await useGatedLocal();
    final model = receiver();
    stubCreateReceiver(model);
    final stored = Completer<void>();
    final release = Completer<void>();
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    gated.afterReceiverStored = () async {
      stored.complete();
      await release.future;
    };
    final starting = expectLater(
      engine.createPayjoinReceiver(
        walletId: model.walletId,
        address: model.address,
        network: model.network,
        maxFeeRateSatPerVb: model.maxFeeRateSatPerVb,
        expireAfterSec: model.expireAfterSec,
        directory: directory(),
      ),
      throwsA(isA<ReceiveCreationException>()),
    );
    await stored.future;
    var disposed = false;
    final disposing = engine.dispose().whenComplete(() => disposed = true);
    await settle();
    final disposedWhileStored = disposed;
    release.complete();
    await starting;
    await disposing;
    expect(disposedWhileStored, isFalse);
    expect(
      await local.fetchReceiver(network: model.network, id: model.id),
      isNull,
    );
    verifyNever(() => pdk.startListeningForRequest(model));
  });

  test('a receiver disabled during creation never starts polling', () async {
    final model = receiver();
    when(
      () => pdk.createReceiver(
        walletId: any(named: 'walletId'),
        address: any(named: 'address'),
        network: any(named: 'network'),
        maxFeeRateSatPerVb: any(named: 'maxFeeRateSatPerVb'),
        expireAfterSec: any(named: 'expireAfterSec'),
        directory: any(named: 'directory'),
        amountSat: any(named: 'amountSat'),
        isTrade: any(named: 'isTrade'),
        pqPreparation: any(named: 'pqPreparation'),
      ),
    ).thenAnswer((_) async {
      // The switch flips while the directory session is being created.
      await policy.setActionEnabled(PayjoinAction.receive, enabled: false);
      return model;
    });

    await expectLater(
      engine.createPayjoinReceiver(
        walletId: model.walletId,
        address: model.address,
        network: BitcoinNetwork.testnet,
        maxFeeRateSatPerVb: model.maxFeeRateSatPerVb,
        expireAfterSec: model.expireAfterSec,
        directory: directory(),
        amountSat: model.amountSat,
      ),
      throwsA(isA<ReceiveCreationException>()),
    );

    expect(
      await local.fetchReceiver(network: model.network, id: model.id),
      isNull,
    );
    verifyNever(() => pdk.startListeningForRequest(model));
  });

  group('session references in fallback warnings', () {
    const senderUri = 'bitcoin:tb1qsender?amount=0.0005&pj=https://payjo.in';
    const senderRef = 'd52bbc0e5e45bd62';
    const receiverId = '0123456789abcdef';

    test('a missing sender session is logged without its URI', () async {
      final result = await engine.tryBroadcastOriginalTransaction(
        sender(uri: senderUri).toEntity(),
      );

      expect(result, isA<Err<internal.Payjoin, PayjoinFailure>>());
      final warning = logs.withCode(PayjoinLogCode.fallbackRejected).single;
      expect(warning.level, PayjoinLogLevel.warning);
      expect(warning.sessionRef, senderRef);
    });

    test('a sender presence check failure is logged without its URI', () async {
      final model = sender(
        uri: senderUri,
        originalPsbt: oneInputPsbt,
        originalTxId: psbtTxId(oneInputPsbt),
      );
      await local.storeSender(model);
      when(
        () => transactions.transactionsPresence(
          walletId: model.walletId,
          transactions: any(named: 'transactions'),
          refresh: true,
        ),
      ).thenAnswer((_) async => throw Exception('Presence check unavailable'));

      final result = await engine.tryBroadcastOriginalTransaction(
        model.toEntity(),
      );

      expect(result, isA<Err<internal.Payjoin, PayjoinFailure>>());
      final warning = logs.withCode(PayjoinLogCode.watchFailure).single;
      expect(warning.level, PayjoinLogLevel.warning);
      expect(warning.sessionRef, senderRef);
    });

    test('a missing receiver session retains its opaque id', () async {
      final result = await engine.tryBroadcastOriginalTransaction(
        receiver(id: receiverId).toEntity(),
      );

      expect(result, isA<Err<internal.Payjoin, PayjoinFailure>>());
      final warning = logs.withCode(PayjoinLogCode.fallbackRejected).single;
      expect(warning.sessionRef, receiverId);
    });

    test('logRefForId preserves lowercase 16-hex ids and hashes other ids', () {
      expect(internal.Payjoin.logRefForId(receiverId), receiverId);
      expect(internal.Payjoin.logRefForId(senderUri), senderRef);
      expect(
        internal.Payjoin.logRefForId('0123456789abcdeg'),
        'f95db7a3a36b44df',
      );
      expect(
        internal.Payjoin.logRefForId('0123456789ABCDEF'),
        '2125b2c332b1113a',
      );
      expect(internal.Payjoin.logRefForId(''), 'e3b0c44298fc1c14');
    });

    // Logs are recorded after PayjoinLogger hashes; only the source shows more.
    test('the engine passes only hashed session references', () {
      final file = File('lib/src/engine/payjoin_engine.dart');
      final source = file.readAsStringSync();
      final argument = RegExp(r'sessionRef:\s*([^\n]+)');
      final hashed = RegExp(
        r'^(?:\w+(?:\.toEntity\(\))?\.logRef|Payjoin\.logRefForId\([\w.]+\)),$',
      );

      final raw = [
        for (final match in argument.allMatches(source))
          if (!hashed.hasMatch(match[1] ?? '')) match[1],
      ];

      expect(argument.hasMatch(source), isTrue);
      expect(raw, isEmpty);
    });
  });

  group('session milestones', () {
    test('a started receiver is logged on the receiver side', () async {
      final model = receiver(id: '0123456789abcdef');
      when(
        () => pdk.createReceiver(
          walletId: any(named: 'walletId'),
          address: any(named: 'address'),
          network: any(named: 'network'),
          maxFeeRateSatPerVb: any(named: 'maxFeeRateSatPerVb'),
          expireAfterSec: any(named: 'expireAfterSec'),
          directory: any(named: 'directory'),
          amountSat: any(named: 'amountSat'),
          isTrade: any(named: 'isTrade'),
          pqPreparation: any(named: 'pqPreparation'),
        ),
      ).thenAnswer((_) async => model);

      await engine.createPayjoinReceiver(
        walletId: model.walletId,
        address: model.address,
        network: BitcoinNetwork.testnet,
        maxFeeRateSatPerVb: model.maxFeeRateSatPerVb,
        expireAfterSec: model.expireAfterSec,
        directory: directory(),
        amountSat: model.amountSat,
      );

      final started = logs.withCode(PayjoinLogCode.sessionStarted).single;
      expect(started.level, PayjoinLogLevel.fine);
      expect(started.role, PayjoinLogRole.receiver);
      expect(started.sessionRef, '0123456789abcdef');
    });

    test('a fallback broadcast is told apart from a payjoin', () async {
      final model = receiver(
        originalTransaction: originalBody,
        originalTransactionId: bodyTxId(originalBody),
      );
      await local.storeReceiver(model);
      when(
        () => blockchain.broadcastTransaction(
          network: BitcoinNetwork.testnet,
          transaction: any(named: 'transaction'),
        ),
      ).thenAnswer((_) async {});

      await engine.tryBroadcastOriginalTransaction(model.toEntity());

      final fallback = logs.withCode(PayjoinLogCode.fallbackBroadcast).single;
      expect(fallback.level, PayjoinLogLevel.fine);
      expect(fallback.role, PayjoinLogRole.receiver);
      expect(logs.withCode(PayjoinLogCode.sessionCompleted), isEmpty);
    });

    test('a cancelled receiver is logged', () async {
      await local.storeReceiver(receiver());

      await engine.cancelReceiver('receiver-1');

      expect(
        logs.withCode(PayjoinLogCode.sessionCancelled).single.role,
        PayjoinLogRole.receiver,
      );
    });

    test('a sender that expired while closed is logged on resume', () async {
      final model = expiredSender();
      await local.storeSender(model);
      when(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      ).thenThrow(StateError('electrum unavailable'));

      await engine.resumePayjoinsOnStartup();

      final resumed = logs.withCode(PayjoinLogCode.sessionResumed).single;
      expect(resumed.role, PayjoinLogRole.sender);
      // A sender id is the payment request itself; only its digest leaves.
      expect(resumed.sessionRef, matches(RegExp(r'^[0-9a-f]{16}$')));
    });

    // Expiry events are matched by name so these tests compile, and fail for
    // the right reason, against the engine that predates the new codes.
    Iterable<PayjoinLogEvent> named(String name) =>
        logs.events.where((event) => event.code.name == name);

    test('a sender with no proposal recorded says only that', () async {
      await local.storeSender(expiredSender());
      when(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async {});

      await engine.resumePayjoinsOnStartup();

      final expired = named('expiredWithoutProposal').single;
      expect(expired.role, PayjoinLogRole.sender);
      // Polling may have failed on every relay: local absence is all the
      // engine knows, so nothing may blame the counterparty.
      expect(expired.code.description, isNot(contains('answer')));
    });

    test(
      'a receiver that already proposed is not said to be unanswered',
      () async {
        final model =
            receiver(
              originalTransaction: Uint8List.fromList([1, 2, 3]),
              originalTransactionId: 'original-tx',
              proposalPsbt: 'cHNidP8=',
              transactionId: 'payjoin-tx',
            ).copyWith(
              createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 7200,
            );
        await local.storeReceiver(model);

        await engine.resumePayjoinsOnStartup();

        final expired = named('expiredMidNegotiation').single;
        expect(expired.role, PayjoinLogRole.receiver);
        expect(expired.code.description, isNot(contains('answer')));
      },
    );

    test(
      'a failed fallback broadcast is told apart from a recorded one',
      () async {
        await local.storeSender(expiredSender());
        when(
          () => blockchain.broadcastPsbt(
            walletId: any(named: 'walletId'),
            sessionId: any(named: 'sessionId'),
            network: any(named: 'network'),
            psbt: any(named: 'psbt'),
          ),
        ).thenThrow(StateError('electrum unavailable'));

        await engine.resumePayjoinsOnStartup();

        expect(named('fallbackBroadcastFailed'), isNotEmpty);
        expect(logs.withCode(PayjoinLogCode.fallbackBroadcast), isEmpty);
      },
    );
  });

  test('a fallback broadcast that could not be recorded is not called a '
      'broadcast failure', () async {
    final failing = _FailingAbortLocal(db: database);
    final failingEngine = PayjoinRepositoryImpl(
      codec: const TestPayjoinCodec(),
      localPayjoinDatasource: failing,
      pdkPayjoinDatasource: pdk,
      log: PayjoinLogger(logs),
      wallet: wallet,
      blockchain: blockchain,
      transactions: transactions,
      policy: policy,
      labels: labels,
    );
    addTearDown(failingEngine.dispose);
    await failing.storeSender(expiredSender());
    when(
      () => blockchain.broadcastPsbt(
        walletId: any(named: 'walletId'),
        sessionId: any(named: 'sessionId'),
        network: any(named: 'network'),
        psbt: any(named: 'psbt'),
      ),
    ).thenAnswer((_) async {});

    await failingEngine.resumePayjoinsOnStartup();

    // The original did reach the network: claiming it failed would send a
    // user to re-pay an order that is already paid.
    expect(logs.withCode(PayjoinLogCode.fallbackBroadcast), isNotEmpty);
    expect(logs.withCode(PayjoinLogCode.broadcastFailure), isEmpty);
    expect(
      logs.events.where(
        (event) => event.code.name == 'fallbackBroadcastFailed',
      ),
      isEmpty,
    );
    expect(logs.withCode(PayjoinLogCode.storageFailure), isNotEmpty);
  });

  test('relay health asks the servers of the given network', () async {
    when(() => pdk.fetchDirectoryKeys(network: BitcoinNetwork.regtest))
        .thenAnswer((_) async => null);

    expect(
      await engine.checkOhttpRelayHealth(network: BitcoinNetwork.regtest),
      isFalse,
    );
    verify(() => pdk.fetchDirectoryKeys(network: BitcoinNetwork.regtest))
        .called(1);
  });

  group('receiver directory discovery', () {
    test('a receiver the policy does not permit discovers nothing', () async {
      // defaults(): receiving from users off.
      await policy.save(PayjoinPolicy.defaults());

      await expectLater(
        engine.discoverReceiverDirectory(
          network: BitcoinNetwork.testnet,
          isTrade: false,
        ),
        throwsStateError,
      );
      verifyNever(() => pdk.fetchDirectoryKeys(network: any(named: 'network')));
    });

    test(
      'a buy receiver whose switch is off discovers nothing either',
      () async {
        await policy.save(
          PayjoinPolicy.defaults().copyWith(
            receiveEnabled: true,
            buyEnabled: false,
          ),
        );

        await expectLater(
          engine.discoverReceiverDirectory(
            network: BitcoinNetwork.testnet,
            isTrade: true,
          ),
          throwsStateError,
        );
        verifyNever(
          () => pdk.fetchDirectoryKeys(network: any(named: 'network')),
        );
      },
    );

    test('a permitted receiver gets the discovered directory', () async {
      final discovered = directory();
      when(() => pdk.fetchDirectoryKeys(network: any(named: 'network')))
          .thenAnswer((_) async => discovered);

      expect(
        await engine.discoverReceiverDirectory(
          network: BitcoinNetwork.testnet,
          isTrade: false,
        ),
        discovered,
      );
      verify(() => pdk.fetchDirectoryKeys(network: any(named: 'network')))
          .called(1);
    });

    test('a network transport refusal is not wrapped', () async {
      when(() => pdk.fetchDirectoryKeys(network: any(named: 'network')))
          .thenAnswer(
            (_) async =>
                throw const PayjoinNetworkUnavailableException('offline'),
          );

      await expectLater(
        engine.discoverReceiverDirectory(
          network: BitcoinNetwork.testnet,
          isTrade: false,
        ),
        throwsA(isA<PayjoinNetworkUnavailableException>()),
      );
    });

    test('receiver creation hands the prepared directory on', () async {
      final model = receiver();
      final discovered = directory(url: 'https://pj.example');
      when(
        () => pdk.createReceiver(
          walletId: any(named: 'walletId'),
          address: any(named: 'address'),
          network: any(named: 'network'),
          maxFeeRateSatPerVb: any(named: 'maxFeeRateSatPerVb'),
          expireAfterSec: any(named: 'expireAfterSec'),
          directory: any(named: 'directory'),
          amountSat: any(named: 'amountSat'),
          isTrade: any(named: 'isTrade'),
          pqPreparation: any(named: 'pqPreparation'),
        ),
      ).thenAnswer((_) async => model);

      await engine.createPayjoinReceiver(
        walletId: model.walletId,
        address: model.address,
        network: model.network,
        maxFeeRateSatPerVb: model.maxFeeRateSatPerVb,
        expireAfterSec: model.expireAfterSec,
        amountSat: model.amountSat,
        directory: discovered,
      );

      verify(
        () => pdk.createReceiver(
          walletId: model.walletId,
          address: model.address,
          network: model.network,
          maxFeeRateSatPerVb: model.maxFeeRateSatPerVb,
          expireAfterSec: model.expireAfterSec,
          directory: discovered,
          amountSat: model.amountSat,
          isTrade: false,
          pqPreparation: any(named: 'pqPreparation'),
        ),
      ).called(1);
    });
  });

  test('receiver creation fails closed when policy is disabled', () async {
    await policy.save(PayjoinPolicy.defaults());

    expect(
      () => engine.createPayjoinReceiver(
        walletId: 'wallet-1',
        address: 'tb1qreceiver',
        network: BitcoinNetwork.testnet,
        maxFeeRateSatPerVb: BigInt.from(10000),
        expireAfterSec: 3600,
        directory: directory(),
      ),
      throwsStateError,
    );
    verifyNever(
      () => pdk.createReceiver(
        walletId: any(named: 'walletId'),
        address: any(named: 'address'),
        network: any(named: 'network'),
        maxFeeRateSatPerVb: any(named: 'maxFeeRateSatPerVb'),
        expireAfterSec: any(named: 'expireAfterSec'),
        directory: any(named: 'directory'),
        amountSat: any(named: 'amountSat'),
        isTrade: any(named: 'isTrade'),
        pqPreparation: any(named: 'pqPreparation'),
      ),
    );
  });

  group('independent receive and buy switches', () {
    test('a buy receiver starts with receiving off and buying on', () async {
      // defaults(): receiving off, buying on — the shipped state.
      await policy.save(PayjoinPolicy.defaults());
      final model = receiver(isTrade: true);
      when(
        () => pdk.createReceiver(
          walletId: any(named: 'walletId'),
          address: any(named: 'address'),
          network: any(named: 'network'),
          maxFeeRateSatPerVb: any(named: 'maxFeeRateSatPerVb'),
          expireAfterSec: any(named: 'expireAfterSec'),
          directory: any(named: 'directory'),
          amountSat: any(named: 'amountSat'),
          isTrade: any(named: 'isTrade'),
          pqPreparation: any(named: 'pqPreparation'),
        ),
      ).thenAnswer((_) async => model);

      final created = await engine.createPayjoinReceiver(
        walletId: model.walletId,
        address: model.address,
        network: BitcoinNetwork.testnet,
        maxFeeRateSatPerVb: model.maxFeeRateSatPerVb,
        expireAfterSec: model.expireAfterSec,
        directory: directory(),
        amountSat: model.amountSat,
        isTrade: true,
      );

      expect(created.id, model.id);
      expect(
        await local.fetchReceiver(network: model.network, id: model.id),
        isNotNull,
      );
    });

    test('a buy receiver fails closed when buying is off, even with '
        'receiving on', () async {
      await policy.save(
        PayjoinPolicy.defaults().copyWith(
          receiveEnabled: true,
          buyEnabled: false,
        ),
      );

      expect(
        () => engine.createPayjoinReceiver(
          walletId: 'wallet-1',
          address: 'tb1qreceiver',
          network: BitcoinNetwork.testnet,
          maxFeeRateSatPerVb: BigInt.from(10000),
          expireAfterSec: 3600,
          directory: directory(),
          isTrade: true,
        ),
        throwsStateError,
      );
    });

    test(
      'turning receiving off settles user receivers but keeps buy ones',
      () async {
        final regular = receiver(id: 'regular');
        final trade = receiver(id: 'trade', isTrade: true);
        await local.storeReceiver(regular);
        await local.storeReceiver(trade);

        final disabled = await policy.setActionEnabled(
          PayjoinAction.receive,
          enabled: false,
        );
        await engine.settleReceiversNotPermittedBy(disabled);

        expect(
          await local.fetchReceiver(network: regular.network, id: regular.id),
          isNull,
        );
        expect(
          await local.fetchReceiver(network: trade.network, id: trade.id),
          isNotNull,
        );
      },
    );

    test(
      'turning buying off settles buy receivers but keeps user ones',
      () async {
        final regular = receiver(id: 'regular');
        final trade = receiver(id: 'trade', isTrade: true);
        await local.storeReceiver(regular);
        await local.storeReceiver(trade);

        final disabled = await policy.setActionEnabled(
          PayjoinAction.buy,
          enabled: false,
        );
        await engine.settleReceiversNotPermittedBy(disabled);

        expect(
          await local.fetchReceiver(network: regular.network, id: regular.id),
          isNotNull,
        );
        expect(
          await local.fetchReceiver(network: trade.network, id: trade.id),
          isNull,
        );
      },
    );

    test('settleAllReceivers ignores policy and settles everything', () async {
      final regular = receiver(id: 'regular');
      final trade = receiver(id: 'trade', isTrade: true);
      await local.storeReceiver(regular);
      await local.storeReceiver(trade);

      await engine.settleAllReceivers();

      expect(
        await local.fetchReceiver(network: regular.network, id: regular.id),
        isNull,
      );
      expect(
        await local.fetchReceiver(network: trade.network, id: trade.id),
        isNull,
      );
    });

    test('startup resumes a buy receiver while receiving is off', () async {
      final trade = receiver(id: 'trade', isTrade: true);
      await local.storeReceiver(trade);
      await policy.save(PayjoinPolicy.defaults());
      when(() => pdk.startListeningForRequest(trade)).thenReturn(null);

      await engine.resumePayjoinsOnStartup();

      expect(
        await local.fetchReceiver(network: trade.network, id: trade.id),
        isNotNull,
      );
      verify(() => pdk.startListeningForRequest(trade)).called(1);

      when(() => pdk.isPolling(network: trade.network, id: trade.id))
          .thenReturn(true);
      await engine.resumePayjoinsOnStartup();
      expect(
        logs
            .withCode(PayjoinLogCode.sessionResumed)
            .map((event) => event.level),
        [PayjoinLogLevel.fine, PayjoinLogLevel.info],
      );
    });

    test('startup removes an idle buy receiver while buying is off', () async {
      final trade = receiver(id: 'trade', isTrade: true);
      await local.storeReceiver(trade);
      await policy.setActionEnabled(PayjoinAction.buy, enabled: false);

      await engine.resumePayjoinsOnStartup();

      expect(
        await local.fetchReceiver(network: trade.network, id: trade.id),
        isNull,
      );
      verifyNever(() => pdk.startListeningForRequest(trade));
    });

    group('a sender request arriving after a switch changed', () {
      late StreamController<PayjoinReceiverModel> requests;

      setUp(() async {
        // The main setUp's engine listens to an empty request stream; replace
        // it with one this group can feed.
        await engine.dispose();
        registerFallbackValue(receiver());
        requests = StreamController<PayjoinReceiverModel>();
        when(() => pdk.requestsForReceivers).thenAnswer((_) => requests.stream);
        when(() => pdk.declineReceiverSession(any())).thenReturn('[]');
        when(
          () => blockchain.broadcastTransaction(
            network: any(named: 'network'),
            transaction: any(named: 'transaction'),
          ),
        ).thenAnswer((_) async {});
        final wallet = _MockWalletPort();
        when(
          () => wallet.spendableUtxos(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
          ),
        ).thenAnswer((_) async => _candidates([]));
        engine = PayjoinRepositoryImpl(
          codec: const TestPayjoinCodec(),
          localPayjoinDatasource: local,
          pdkPayjoinDatasource: pdk,
          log: PayjoinLogger.silent,
          wallet: wallet,
          blockchain: blockchain,
          transactions: transactions,
          policy: policy,
          labels: labels,
        );
      });

      tearDown(() => requests.close());

      Future<void> deliverRequest(PayjoinReceiverModel stored) async {
        await local.storeReceiver(stored);
        requests.add(
          stored.copyWith(
            originalTxBytes: Uint8List.fromList([1, 2, 3]),
            originalTxId: 'original-tx',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      test('a buy receiver declines and broadcasts the original once buying '
          'is off', () async {
        await policy.setActionEnabled(PayjoinAction.buy, enabled: false);

        await deliverRequest(receiver(id: 'trade', isTrade: true));

        verify(() => pdk.declineReceiverSession(any())).called(1);
        verify(
          () => blockchain.broadcastTransaction(
            network: any(named: 'network'),
            transaction: any(named: 'transaction'),
          ),
        ).called(1);
        expect(
          (await local.fetchReceiver(
            network: BitcoinNetwork.testnet,
            id: 'trade',
          ))?.isAborted,
          isTrue,
        );
      });

      test('a user receiver is not declined when only buying is off', () async {
        await policy.setActionEnabled(PayjoinAction.buy, enabled: false);

        await deliverRequest(receiver(id: 'regular'));

        verifyNever(() => pdk.declineReceiverSession(any()));
      });
    });
  });

  test(
    'a blocked below-minimum fallback does not escape the receiver listener',
    () async {
      await engine.dispose();
      final model = receiver(id: 'blocked-fallback').copyWith(amountSat: 9999);
      await local.storeReceiver(model);
      when(() => pdk.declineReceiverSession(any())).thenReturn('[]');
      var deniedBroadcasts = 0;
      final zoneErrors = <Object>[];
      final attempted = Completer<void>();
      when(
        () => blockchain.broadcastTransaction(
          network: model.network,
          transaction: any(named: 'transaction'),
        ),
      ).thenAnswer((_) async {
        deniedBroadcasts++;
        if (!attempted.isCompleted) attempted.complete();
        throw const PayjoinSpendBlockedException(busy: false);
      });
      runZonedGuarded(
        () {
          engine = PayjoinRepositoryImpl(
            codec: const TestPayjoinCodec(),
            localPayjoinDatasource: local,
            pdkPayjoinDatasource: pdk,
            log: PayjoinLogger(logs),
            wallet: wallet,
            blockchain: blockchain,
            transactions: transactions,
            policy: policy,
            labels: labels,
          );
          requests.add(
            model.copyWith(
              originalTxBytes: originalBody,
              originalTxId: bodyTxId(originalBody),
            ),
          );
        },
        (error, stack) {
          zoneErrors.add(error);
        },
      );
      // A local refusal is settled while handling the very first attempt: let
      // that attempt happen, then drain a bounded number of event-loop turns so
      // a second broadcast or an escaped error would surface before asserting.
      await attempted.future;
      for (var turn = 0; turn < 200; turn++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(logs.withCode(PayjoinLogCode.requestBelowMinimum), hasLength(1));
      final stored = await local.fetchReceiver(
        network: model.network,
        id: model.id,
      );
      expect(stored, isNotNull);
      expect(stored?.isCompleted, isFalse);
      expect(stored?.isAborted, isFalse);
      expect(logs.withCode(PayjoinLogCode.fallbackBroadcast), isEmpty);
      expect(zoneErrors, isEmpty);
      expect(deniedBroadcasts, 1);
    },
  );

  test('a refused recovery fallback after an empty input set does not escape '
      'the receiver listener', () async {
    await engine.dispose();
    // Above the anti-probing minimum, so the request reaches input selection
    // instead of the below-minimum decline.
    final model = receiver(
      id: 'empty-inputs',
      originalTransaction: originalBody,
      originalTransactionId: bodyTxId(originalBody),
    );
    await local.storeReceiver(model);
    when(
      () => wallet.spendableUtxos(
        walletId: model.walletId,
        network: BitcoinNetwork.testnet,
      ),
    ).thenAnswer((_) async => _candidates([]));
    var refusedBroadcasts = 0;
    final zoneErrors = <Object>[];
    final attempted = Completer<void>();
    when(
      () => blockchain.broadcastTransaction(
        network: model.network,
        transaction: any(named: 'transaction'),
      ),
    ).thenAnswer((_) async {
      refusedBroadcasts++;
      if (!attempted.isCompleted) attempted.complete();
      throw const PayjoinSpendBlockedException(busy: false);
    });
    runZonedGuarded(
      () {
        engine = PayjoinRepositoryImpl(
          codec: const TestPayjoinCodec(),
          localPayjoinDatasource: local,
          pdkPayjoinDatasource: pdk,
          log: PayjoinLogger(logs),
          wallet: wallet,
          blockchain: blockchain,
          transactions: transactions,
          policy: policy,
          labels: labels,
        );
        requests.add(model);
      },
      (error, stack) {
        zoneErrors.add(error);
      },
    );
    // The empty input set is refused first; the recovery fallback that runs
    // inside that handler then meets the wallet's own refusal.
    await attempted.future;
    await pumpEventQueue(times: 100);
    expect(logs.withCode(PayjoinLogCode.walletFailure), isNotEmpty);
    expect(refusedBroadcasts, 1);
    expect(logs.withCode(PayjoinLogCode.fallbackBroadcast), isEmpty);
    // A local refusal is a settled answer, not a crash: it must stay inside
    // this handler, whatever branch of it the fallback ran from.
    expect(zoneErrors, isEmpty);
    final stored = await local.fetchReceiver(
      network: model.network,
      id: model.id,
    );
    expect(stored, isNotNull);
    expect(stored?.isCompleted, isFalse);
    expect(stored?.isAborted, isFalse);
  });

  Future<void> checkCommittedProposalAfterRefusedFallback({
    required bool disposeBeforeRefusal,
  }) async {
    await engine.dispose();
    final model = receiver(
      id: 'committed-refused',
      originalTransaction: originalBody,
      originalTransactionId: bodyTxId(originalBody),
    );
    await local.storeReceiver(model);
    final proposal = model.copyWith(
      proposalPsbt: oneInputPsbt,
      txId: psbtTxId(oneInputPsbt),
    );
    registerFallbackValue(model);
    registerFallbackValue(<PayjoinInputPairModel>[]);
    registerFallbackValue((Outpoint _) => true);
    registerFallbackValue((Uint8List _) => true);
    registerFallbackValue((String psbt) => psbt);
    when(
      () => wallet.spendableUtxos(
        walletId: model.walletId,
        network: BitcoinNetwork.testnet,
      ),
    ).thenAnswer(
      (_) async => _candidates([
        PayjoinUtxo(
          outpoint: (txId: '11' * 32, vout: 0),
          value: Sats.fromInt(100000),
          scriptPubkey: Uint8List.fromList([0, 20]),
          confirmed: true,
        ),
      ]),
    );
    when(
      () => wallet.captureOwnership(
        walletId: model.walletId,
        network: BitcoinNetwork.testnet,
      ),
    ).thenAnswer(
      (_) async => PayjoinWalletOwnership(
        witness: _walletWitness,
        ownsScript: (_) => true,
        ownsOutpoint: (_) => true,
      ),
    );
    when(
      () => pdk.proposePayjoin(
        receiverModel: any(named: 'receiverModel'),
        ownsOutpoint: any(named: 'ownsOutpoint'),
        hasReceiverOutput: any(named: 'hasReceiverOutput'),
        inputPairs: any(named: 'inputPairs'),
        signPsbt: any(named: 'signPsbt'),
        persistBeforePost: any(named: 'persistBeforePost'),
      ),
    ).thenAnswer((invocation) async {
      final persist =
          invocation.namedArguments[#persistBeforePost]
              as Future<void> Function(PayjoinReceiverModel);
      await persist(proposal);
      // The POST failed after the proposal was committed locally: the
      // handler falls back, and that fallback is refused below.
      throw PayjoinNotFoundException('Proposal relay rejected the POST');
    });
    var refusedBroadcasts = 0;
    final fallbackEntered = Completer<void>();
    final releaseFallback = Completer<void>();
    when(
      () => blockchain.broadcastTransaction(
        network: model.network,
        transaction: any(named: 'transaction'),
      ),
    ).thenAnswer((_) async {
      refusedBroadcasts++;
      if (!fallbackEntered.isCompleted) fallbackEntered.complete();
      await releaseFallback.future;
      throw const PayjoinSpendBlockedException(busy: false);
    });
    final zoneErrors = <Object>[];
    runZonedGuarded(() {
      engine = PayjoinRepositoryImpl(
        codec: const TestPayjoinCodec(),
        localPayjoinDatasource: local,
        pdkPayjoinDatasource: pdk,
        log: PayjoinLogger(logs),
        wallet: wallet,
        blockchain: blockchain,
        transactions: transactions,
        policy: policy,
        labels: labels,
      );
      requests.add(model);
    }, (error, stack) => zoneErrors.add(error));
    // Release the refusal only after disposal has cleared the live watches.
    try {
      await fallbackEntered.future.timeout(const Duration(seconds: 5));
      if (disposeBeforeRefusal) {
        await engine.dispose();
        clearInteractions(transactions);
      }
    } finally {
      releaseFallback.complete();
    }
    await pumpEventQueue(times: 100);
    expect(refusedBroadcasts, 1);
    expect(zoneErrors, isEmpty);
    final stored = await local.fetchReceiver(
      network: model.network,
      id: model.id,
    );
    expect(stored?.proposalPsbt, oneInputPsbt);
    expect(stored?.isCompleted, isFalse);
    expect(stored?.isAborted, isFalse);
    if (disposeBeforeRefusal) {
      verifyNever(() => transactions.watchWallet(any()));
    } else {
      // Retain both the original and proposal watches while still live.
      verify(() => transactions.watchWallet(model.walletId)).called(2);
    }
  }

  test(
    'a committed proposal stays watched when the recovery fallback is refused',
    () =>
        checkCommittedProposalAfterRefusedFallback(disposeBeforeRefusal: false),
  );

  test(
    'a recovery fallback refused after disposal does not rearm watches',
    () =>
        checkCommittedProposalAfterRefusedFallback(disposeBeforeRefusal: true),
  );

  for (final coherent in [true, false]) {
    test(
      coherent
          ? 'receiver reservation uses the capture witness without retrying effects'
          : 'candidate and ownership generations must match before proposing',
      () async {
        await engine.dispose();
        const capture = (generation: 17, revision: 8);
        final seen = <Object?>[];
        engine = PayjoinRepositoryImpl(
          codec: const TestPayjoinCodec(),
          localPayjoinDatasource: local,
          pdkPayjoinDatasource: pdk,
          log: PayjoinLogger(logs),
          wallet: wallet,
          blockchain: blockchain,
          transactions: transactions,
          policy: policy,
          labels: labels,
          admitInputs:
              ({
                required walletId,
                required network,
                required inputs,
                required sessionId,
                required persist,
                required Object witness,
              }) async {
                seen.add(witness);
                // The wallet generation changed before admission. Without the old
                // witness an admission against the current wallet would succeed.
                if (witness == capture) {
                  return const Err(PayjoinSpendBlockedFailure(busy: false));
                }
                await persist();
                return const Ok(null);
              },
        );
        final model = receiver(
          id: 'captured-reservation',
          originalTransaction: originalBody,
          originalTransactionId: bodyTxId(originalBody),
        );
        final proposal = model.copyWith(
          proposalPsbt: oneInputPsbt,
          txId: psbtTxId(oneInputPsbt),
        );
        await local.storeReceiver(model);
        when(
          () => wallet.spendableUtxos(
            walletId: model.walletId,
            network: model.network,
          ),
        ).thenAnswer(
          (_) async => _candidates([
            PayjoinUtxo(
              outpoint: (txId: '11' * 32, vout: 0),
              value: Sats.fromInt(100000),
              scriptPubkey: Uint8List.fromList([0, 20]),
              confirmed: true,
            ),
          ], witness: coherent ? capture : (generation: 16, revision: 8)),
        );
        final ownershipRead = Completer<void>();
        when(
          () => wallet.captureOwnership(
            walletId: model.walletId,
            network: model.network,
          ),
        ).thenAnswer((_) async {
          ownershipRead.complete();
          return PayjoinWalletOwnership(
            witness: capture,
            ownsScript: (_) => true,
            ownsOutpoint: (_) => true,
          );
        });
        registerFallbackValue(model);
        registerFallbackValue(<PayjoinInputPairModel>[]);
        registerFallbackValue((Outpoint _) => true);
        registerFallbackValue((Uint8List _) => true);
        registerFallbackValue((String psbt) => psbt);
        var possiblePosts = 0;
        final attempted = Completer<void>();
        when(
          () => pdk.proposePayjoin(
            receiverModel: any(named: 'receiverModel'),
            ownsOutpoint: any(named: 'ownsOutpoint'),
            hasReceiverOutput: any(named: 'hasReceiverOutput'),
            inputPairs: any(named: 'inputPairs'),
            signPsbt: any(named: 'signPsbt'),
            persistBeforePost: any(named: 'persistBeforePost'),
          ),
        ).thenAnswer((invocation) async {
          final persist =
              invocation.namedArguments[#persistBeforePost]
                  as Future<void> Function(PayjoinReceiverModel);
          try {
            await persist(proposal);
            possiblePosts++;
            return proposal;
          } finally {
            attempted.complete();
          }
        });
        requests.add(model);
        await (coherent ? attempted.future : ownershipRead.future).timeout(
          const Duration(seconds: 5),
        );
        await pumpEventQueue();
        expect(seen, coherent ? [capture] : isEmpty);
        expect(possiblePosts, 0);
        expect(attempted.isCompleted, coherent);
        expect(
          (await local.fetchReceiver(
            network: model.network,
            id: model.id,
          ))?.proposalPsbt,
          isNull,
        );
        verify(
          () => wallet.captureOwnership(
            walletId: model.walletId,
            network: model.network,
          ),
        ).called(1);
        verify(
          () => wallet.spendableUtxos(
            walletId: model.walletId,
            network: model.network,
          ),
        ).called(1);
        verifyNever(
          () => blockchain.broadcastTransaction(
            network: any(named: 'network'),
            transaction: any(named: 'transaction'),
          ),
        );
      },
    );
  }

  test(
    'a busy wallet read resumes the proposal once the wallet is available',
    () async {
      final model = receiver(
        id: 'busy-wallet',
        originalTransaction: originalBody,
        originalTransactionId: bodyTxId(originalBody),
      );
      final proposal = model.copyWith(
        proposalPsbt: oneInputPsbt,
        txId: psbtTxId(oneInputPsbt),
      );
      await local.storeReceiver(model);
      registerFallbackValue(model);
      registerFallbackValue(<PayjoinInputPairModel>[]);
      registerFallbackValue((Outpoint _) => true);
      registerFallbackValue((Uint8List _) => true);
      registerFallbackValue((String psbt) => psbt);
      // The injected delay is the retry window itself; tests zero it out so
      // the waiting is driven by event-loop turns instead of wall time.
      engine.fallbackRetryDelay = Duration.zero;
      var reads = 0;
      when(
        () => wallet.spendableUtxos(
          walletId: model.walletId,
          network: BitcoinNetwork.testnet,
        ),
      ).thenAnswer((_) async {
        reads++;
        // The wallet is busy with another operation first, then free: the
        // read itself is transient, the request is not.
        if (reads == 1) throw const PayjoinSpendBlockedException(busy: true);
        return _candidates([
          PayjoinUtxo(
            outpoint: (txId: '11' * 32, vout: 0),
            value: Sats.fromInt(100000),
            scriptPubkey: Uint8List.fromList([0, 20]),
            confirmed: true,
          ),
        ]);
      });
      when(
        () => wallet.captureOwnership(
          walletId: model.walletId,
          network: BitcoinNetwork.testnet,
        ),
      ).thenAnswer(
        (_) async => PayjoinWalletOwnership(
          witness: _walletWitness,
          ownsScript: (_) => true,
          ownsOutpoint: (_) => true,
        ),
      );
      when(
        () => pdk.proposePayjoin(
          receiverModel: any(named: 'receiverModel'),
          ownsOutpoint: any(named: 'ownsOutpoint'),
          hasReceiverOutput: any(named: 'hasReceiverOutput'),
          inputPairs: any(named: 'inputPairs'),
          signPsbt: any(named: 'signPsbt'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      ).thenAnswer((invocation) async {
        final persist =
            invocation.namedArguments[#persistBeforePost]
                as Future<void> Function(PayjoinReceiverModel);
        await persist(proposal);
        return proposal;
      });
      final statuses = <internal.PayjoinStatus>[];
      final proposed = Completer<void>();
      final subscription = engine.payjoinStream.listen((session) {
        statuses.add(session.status);
        if (session.status == internal.PayjoinStatus.proposed &&
            !proposed.isCompleted) {
          proposed.complete();
        }
      });
      addTearDown(subscription.cancel);
      requests.add(model);
      // The resumed proposal is the signal; the timeout only fails the test
      // instead of hanging it.
      await proposed.future.timeout(const Duration(seconds: 5));
      await pumpEventQueue(times: 100);
      // Only the read was retried: one request, one negotiation, two reads.
      expect(statuses, contains(internal.PayjoinStatus.proposed));
      expect(reads, 2);
      expect(logs.withCode(PayjoinLogCode.requestReceived), hasLength(1));
      verify(
        () => pdk.proposePayjoin(
          receiverModel: any(named: 'receiverModel'),
          ownsOutpoint: any(named: 'ownsOutpoint'),
          hasReceiverOutput: any(named: 'hasReceiverOutput'),
          inputPairs: any(named: 'inputPairs'),
          signPsbt: any(named: 'signPsbt'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      ).called(1);
      // Nothing fell back: the wallet never refused the payment itself.
      verifyNever(
        () => blockchain.broadcastTransaction(
          network: any(named: 'network'),
          transaction: any(named: 'transaction'),
        ),
      );
      final stored = await local.fetchReceiver(
        network: model.network,
        id: model.id,
      );
      expect(stored?.proposalPsbt, oneInputPsbt);
      expect(stored?.isAborted, isFalse);
    },
  );

  Future<void> checkOwnershipCaptureRefusal({
    required bool disposeDuringCapture,
    bool expireDuringCapture = false,
    Exception? captureError,
  }) async {
    await engine.dispose();
    final model = receiver(
      id: 'disposed-during-ownership',
      originalTransaction: originalBody,
      originalTransactionId: bodyTxId(originalBody),
    ).copyWith(expireAfterSec: expireDuringCapture ? 2 : 3600);
    await local.storeReceiver(model);
    registerFallbackValue(<PayjoinInputPairModel>[]);
    registerFallbackValue((Outpoint _) => true);
    registerFallbackValue((Uint8List _) => true);
    registerFallbackValue((String psbt) async => psbt);
    var reads = 0;
    when(
      () => wallet.spendableUtxos(
        walletId: model.walletId,
        network: model.network,
      ),
    ).thenAnswer((_) async {
      if (++reads == 1) throw const PayjoinSpendBlockedException(busy: true);
      return _candidates([
        PayjoinUtxo(
          outpoint: (txId: '11' * 32, vout: 0),
          value: Sats.fromInt(100000),
          scriptPubkey: Uint8List.fromList([0, 20]),
          confirmed: true,
        ),
      ]);
    });
    final captureEntered = Completer<void>();
    late Completer<PayjoinWalletOwnership> releaseCapture;
    var captures = 0;
    when(
      () => wallet.captureOwnership(
        walletId: model.walletId,
        network: model.network,
      ),
    ).thenAnswer((_) {
      if (++captures == 1) captureEntered.complete();
      return releaseCapture.future;
    });
    when(
      () => wallet.signPsbt(
        walletId: model.walletId,
        network: model.network,
        psbt: oneInputPsbt,
        witness: _walletWitness,
      ),
    ).thenAnswer((_) async => oneInputPsbt);
    when(
      () => blockchain.broadcastTransaction(
        network: model.network,
        transaction: any(named: 'transaction'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => pdk.proposePayjoin(
        receiverModel: any(named: 'receiverModel'),
        ownsOutpoint: any(named: 'ownsOutpoint'),
        hasReceiverOutput: any(named: 'hasReceiverOutput'),
        inputPairs: any(named: 'inputPairs'),
        signPsbt: any(named: 'signPsbt'),
        persistBeforePost: any(named: 'persistBeforePost'),
      ),
    ).thenAnswer((invocation) async {
      final sign =
          invocation.namedArguments[#signPsbt]
              as Future<String> Function(String);
      await sign(oneInputPsbt);
      return model.copyWith(
        proposalPsbt: oneInputPsbt,
        txId: psbtTxId(oneInputPsbt),
      );
    });
    final zoneErrors = <Object>[];
    final statuses = <internal.PayjoinStatus>[];
    runZonedGuarded(() {
      // Keep the injected error in the same error zone as the request handler.
      releaseCapture = Completer<PayjoinWalletOwnership>();
      engine = PayjoinRepositoryImpl(
        codec: const TestPayjoinCodec(),
        localPayjoinDatasource: local,
        pdkPayjoinDatasource: pdk,
        log: PayjoinLogger(logs),
        wallet: wallet,
        blockchain: blockchain,
        transactions: transactions,
        policy: policy,
        labels: labels,
      )..fallbackRetryDelay = Duration.zero;
      final subscription = engine.payjoinStream.listen(
        (session) => statuses.add(session.status),
      );
      addTearDown(subscription.cancel);
      requests.add(model);
    }, (error, stack) => zoneErrors.add(error));

    try {
      await captureEntered.future.timeout(const Duration(seconds: 5));
      if (disposeDuringCapture) {
        clearInteractions(pdk);
        await engine.dispose();
        verify(() => pdk.dispose()).called(1);
        clearInteractions(transactions);
      }
      if (expireDuringCapture) {
        expect(model.isExpiryTimePassed, isFalse);
        final expiredAt = DateTime.fromMillisecondsSinceEpoch(
          (model.expiresAt + 1) * 1000,
        );
        while (!model.isExpiryTimePassed) {
          final remaining = expiredAt.difference(DateTime.now());
          await Future<void>.delayed(
            remaining > Duration.zero
                ? remaining
                : const Duration(milliseconds: 10),
          );
        }
        expect(model.isExpiryTimePassed, isTrue);
      }
    } finally {
      if (captureError != null && captureEntered.isCompleted) {
        releaseCapture.completeError(captureError);
      } else {
        releaseCapture.complete(
          PayjoinWalletOwnership(
            witness: _walletWitness,
            ownsScript: (_) => true,
            ownsOutpoint: (_) => true,
          ),
        );
      }
    }
    await pumpEventQueue(times: 100);

    expect(reads, 2);
    expect(captures, 1);
    verifyNever(
      () => pdk.proposePayjoin(
        receiverModel: any(named: 'receiverModel'),
        ownsOutpoint: any(named: 'ownsOutpoint'),
        hasReceiverOutput: any(named: 'hasReceiverOutput'),
        inputPairs: any(named: 'inputPairs'),
        signPsbt: any(named: 'signPsbt'),
        persistBeforePost: any(named: 'persistBeforePost'),
      ),
    );
    verifyNever(
      () => wallet.signPsbt(
        walletId: any(named: 'walletId'),
        network: any(named: 'network'),
        psbt: any(named: 'psbt'),
      ),
    );
    verifyNever(
      () => blockchain.broadcastTransaction(
        network: any(named: 'network'),
        transaction: any(named: 'transaction'),
      ),
    );
    if (disposeDuringCapture) {
      verifyNever(() => transactions.watchWallet(any()));
    } else {
      verify(() => transactions.watchWallet(model.walletId)).called(1);
      expect(logs.withCode(PayjoinLogCode.walletFailure), isEmpty);
    }
    expect(statuses, [internal.PayjoinStatus.requested]);
    expect(zoneErrors, isEmpty);
    final stored = await local.fetchReceiver(
      network: model.network,
      id: model.id,
    );
    expect(stored?.proposalPsbt, isNull);
    expect(stored?.isCompleted, isFalse);
    expect(stored?.isAborted, isFalse);
    expect(stored?.isExpired, isFalse);
  }

  test(
    'a busy wallet retry does not propose after disposal during ownership capture',
    () => checkOwnershipCaptureRefusal(disposeDuringCapture: true),
  );

  test(
    'a busy wallet retry does not recover after an ownership capture error after disposal',
    () => checkOwnershipCaptureRefusal(
      disposeDuringCapture: true,
      captureError: Exception('sync: closed'),
    ),
  );

  test(
    'busy ownership capture stops a live request without retry or fallback',
    () => checkOwnershipCaptureRefusal(
      disposeDuringCapture: false,
      captureError: const PayjoinSpendBlockedException(busy: true),
    ),
  );

  test(
    'a receiver expiring during ownership capture never proposes or falls back',
    () => checkOwnershipCaptureRefusal(
      disposeDuringCapture: false,
      expireDuringCapture: true,
    ),
  );

  test(
    'a failed wallet retry does not start recovery after disposal',
    () async {
      await engine.dispose();
      final model = receiver(
        id: 'disposed-wallet-retry',
        originalTransaction: originalBody,
        originalTransactionId: bodyTxId(originalBody),
      );
      await local.storeReceiver(model);
      final retryEntered = Completer<void>();
      final releaseRetry = Completer<void>();
      var reads = 0;
      when(
        () => wallet.spendableUtxos(
          walletId: model.walletId,
          network: model.network,
        ),
      ).thenAnswer((_) async {
        if (++reads == 1) throw const PayjoinSpendBlockedException(busy: true);
        if (!retryEntered.isCompleted) retryEntered.complete();
        await releaseRetry.future;
        throw Exception('sync: storage');
      });
      when(
        () => blockchain.broadcastTransaction(
          network: model.network,
          transaction: any(named: 'transaction'),
        ),
      ).thenThrow(const PayjoinSpendBlockedException(busy: false));
      final zoneErrors = <Object>[];
      runZonedGuarded(() {
        engine = PayjoinRepositoryImpl(
          codec: const TestPayjoinCodec(),
          localPayjoinDatasource: local,
          pdkPayjoinDatasource: pdk,
          log: PayjoinLogger(logs),
          wallet: wallet,
          blockchain: blockchain,
          transactions: transactions,
          policy: policy,
          labels: labels,
        )..fallbackRetryDelay = Duration.zero;
        requests.add(model);
      }, (error, stack) => zoneErrors.add(error));

      try {
        await retryEntered.future.timeout(const Duration(seconds: 5));
        // The test owns the database separately: recovery can still read the
        // pending row even though the engine has finished disposing.
        await engine.dispose();
        clearInteractions(transactions);
      } finally {
        releaseRetry.complete();
      }
      await pumpEventQueue(times: 100);

      expect(reads, 2);
      expect(zoneErrors, isEmpty);
      final stored = await local.fetchReceiver(
        network: model.network,
        id: model.id,
      );
      expect(stored?.proposalPsbt, isNull);
      expect(stored?.isCompleted, isFalse);
      expect(stored?.isAborted, isFalse);
      verifyNever(() => transactions.watchWallet(any()));
      verifyNever(
        () => blockchain.broadcastTransaction(
          network: any(named: 'network'),
          transaction: any(named: 'transaction'),
        ),
      );
    },
  );

  test(
    'a wallet busy for every read is given up after the bounded budget',
    () async {
      final model = receiver(
        id: 'busy-budget',
        originalTransaction: originalBody,
        originalTransactionId: bodyTxId(originalBody),
      );
      await local.storeReceiver(model);
      final held = sender(originalPsbt: secondInputPsbt);
      await local.storeSender(held);
      engine.fallbackRetryDelay = Duration.zero;
      var reads = 0;
      final budgetSpent = Completer<void>();
      when(
        () => wallet.spendableUtxos(
          walletId: model.walletId,
          network: BitcoinNetwork.testnet,
        ),
      ).thenAnswer((_) async {
        reads++;
        if (reads == 3 && !budgetSpent.isCompleted) budgetSpent.complete();
        throw const PayjoinSpendBlockedException(busy: true);
      });
      final statuses = <internal.PayjoinStatus>[];
      final subscription = engine.payjoinStream.listen(
        (session) => statuses.add(session.status),
      );
      addTearDown(subscription.cancel);
      requests.add(model);
      // The last budgeted read is the signal; the timeout only fails the test
      // instead of hanging it.
      await budgetSpent.future.timeout(const Duration(seconds: 5));
      // Drain the typed containment: a fourth read, a proposal or a broadcast
      // would land in this window.
      await pumpEventQueue(times: 100);
      // Exactly the budget, never a fourth read: the exhausted retry is
      // contained by the existing typed handler, not retried further.
      expect(reads, 3);
      expect(statuses, isNot(contains(internal.PayjoinStatus.proposed)));
      verifyNever(
        () => wallet.captureOwnership(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
        ),
      );
      verifyNever(
        () => pdk.proposePayjoin(
          receiverModel: any(named: 'receiverModel'),
          ownsOutpoint: any(named: 'ownsOutpoint'),
          hasReceiverOutput: any(named: 'hasReceiverOutput'),
          inputPairs: any(named: 'inputPairs'),
          signPsbt: any(named: 'signPsbt'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      );
      verifyNever(
        () => wallet.signPsbt(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      );
      verifyNever(
        () => blockchain.broadcastTransaction(
          network: any(named: 'network'),
          transaction: any(named: 'transaction'),
        ),
      );
      final stored = await local.fetchReceiver(
        network: model.network,
        id: model.id,
      );
      expect(stored?.proposalPsbt, isNull);
      expect(stored?.isCompleted, isFalse);
      expect(stored?.isAborted, isFalse);
      expect(stored?.isExpired, isFalse);
      final reserved = (await engine.getInputReservations()).single;
      expect(reserved.sessionId, held.id);
      expect(reserved.outpoint, (txId: '22' * 32, vout: 0));
      expect(reserved.status, PayjoinStatus.requested);
    },
  );

  test(
    'a receiver already expired never reads the wallet or proposes',
    () async {
      final model =
          receiver(
            id: 'expired-before-read',
            originalTransaction: originalBody,
            originalTransactionId: bodyTxId(originalBody),
          ).copyWith(
            createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 60,
            expireAfterSec: 0,
          );
      await local.storeReceiver(model);
      var reads = 0;
      when(
        () => wallet.spendableUtxos(
          walletId: model.walletId,
          network: BitcoinNetwork.testnet,
        ),
      ).thenAnswer((_) async {
        reads++;
        return _candidates([]);
      });
      final statuses = <internal.PayjoinStatus>[];
      final subscription = engine.payjoinStream.listen(
        (session) => statuses.add(session.status),
      );
      addTearDown(subscription.cancel);
      requests.add(model);
      // The handler has no timer on this path: it records the request, emits
      // it and returns before any read. Drain those turns, then assert.
      await pumpEventQueue(times: 100);
      expect(logs.withCode(PayjoinLogCode.requestReceived), hasLength(1));
      // The emit proves the handler passed its recording step and reached the
      // proposal decision with nothing left to await but the expiry check.
      expect(statuses, isNotEmpty);
      expect(reads, 0);
      expect(statuses, isNot(contains(internal.PayjoinStatus.proposed)));
      verifyNever(
        () => pdk.proposePayjoin(
          receiverModel: any(named: 'receiverModel'),
          ownsOutpoint: any(named: 'ownsOutpoint'),
          hasReceiverOutput: any(named: 'hasReceiverOutput'),
          inputPairs: any(named: 'inputPairs'),
          signPsbt: any(named: 'signPsbt'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      );
      verifyNever(
        () => blockchain.broadcastTransaction(
          network: any(named: 'network'),
          transaction: any(named: 'transaction'),
        ),
      );
      final stored = await local.fetchReceiver(
        network: model.network,
        id: model.id,
      );
      expect(stored?.isCompleted, isFalse);
      expect(stored?.isAborted, isFalse);
    },
  );

  test(
    'a disposed engine proposes nothing after a refused busy read',
    () async {
      final model = receiver(
        id: 'disposed-while-waiting',
        originalTransaction: originalBody,
        originalTransactionId: bodyTxId(originalBody),
      );
      await local.storeReceiver(model);
      // The retry window itself, driven by event-loop turns instead of wall
      // time: the disposal check after it is what the test proves.
      engine.fallbackRetryDelay = Duration.zero;
      final readStarted = Completer<void>();
      final readRefused = Completer<void>();
      var reads = 0;
      when(
        () => wallet.spendableUtxos(
          walletId: model.walletId,
          network: BitcoinNetwork.testnet,
        ),
      ).thenAnswer((_) async {
        reads++;
        readStarted.complete();
        await readRefused.future;
        throw const PayjoinSpendBlockedException(busy: true);
      });
      requests.add(model);
      await readStarted.future;
      readRefused.complete();
      await engine.dispose();
      // Flush the retry the refusal scheduled: a session disposed while
      // waiting must not read again, propose, or broadcast.
      await pumpEventQueue(times: 100);
      expect(reads, 1);
      verifyNever(
        () => pdk.proposePayjoin(
          receiverModel: any(named: 'receiverModel'),
          ownsOutpoint: any(named: 'ownsOutpoint'),
          hasReceiverOutput: any(named: 'hasReceiverOutput'),
          inputPairs: any(named: 'inputPairs'),
          signPsbt: any(named: 'signPsbt'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      );
      verifyNever(
        () => blockchain.broadcastTransaction(
          network: any(named: 'network'),
          transaction: any(named: 'transaction'),
        ),
      );
      final stored = await local.fetchReceiver(
        network: model.network,
        id: model.id,
      );
      expect(stored?.isCompleted, isFalse);
      expect(stored?.isAborted, isFalse);
    },
  );

  test('a definitive wallet refusal is not retried as a busy read', () async {
    final model = receiver(
      id: 'refused-read',
      originalTransaction: originalBody,
      originalTransactionId: bodyTxId(originalBody),
    );
    await local.storeReceiver(model);
    // A refusal is settled on the first read; zero the delay so an erroneous
    // retry would land in the drain below instead of a second later.
    engine.fallbackRetryDelay = Duration.zero;
    var reads = 0;
    final firstRead = Completer<void>();
    when(
      () => wallet.spendableUtxos(
        walletId: model.walletId,
        network: BitcoinNetwork.testnet,
      ),
    ).thenAnswer((_) async {
      reads++;
      if (!firstRead.isCompleted) firstRead.complete();
      // Not contention: the wallet refused this spend, and reading again
      // cannot change its answer.
      throw const PayjoinSpendBlockedException(busy: false);
    });
    final statuses = <internal.PayjoinStatus>[];
    final subscription = engine.payjoinStream.listen(
      (session) => statuses.add(session.status),
    );
    addTearDown(subscription.cancel);
    requests.add(model);
    // The first read is the signal; the timeout only fails the test instead of
    // hanging it.
    await firstRead.future.timeout(const Duration(seconds: 5));
    await pumpEventQueue(times: 100);
    expect(reads, 1);
    expect(statuses, isNot(contains(internal.PayjoinStatus.proposed)));
    verifyNever(
      () => pdk.proposePayjoin(
        receiverModel: any(named: 'receiverModel'),
        ownsOutpoint: any(named: 'ownsOutpoint'),
        hasReceiverOutput: any(named: 'hasReceiverOutput'),
        inputPairs: any(named: 'inputPairs'),
        signPsbt: any(named: 'signPsbt'),
        persistBeforePost: any(named: 'persistBeforePost'),
      ),
    );
    verifyNever(
      () => blockchain.broadcastTransaction(
        network: any(named: 'network'),
        transaction: any(named: 'transaction'),
      ),
    );
    final stored = await local.fetchReceiver(
      network: model.network,
      id: model.id,
    );
    expect(stored?.isCompleted, isFalse);
    expect(stored?.isAborted, isFalse);
  });

  test('cancel removes an idle receiver without broadcasting', () async {
    final model = receiver();
    await local.storeReceiver(model);

    await engine.cancelReceiver(model.id);

    expect(
      await local.fetchReceiver(network: model.network, id: model.id),
      isNull,
    );
    verifyNever(
      () => blockchain.broadcastTransaction(
        network: any(named: 'network'),
        transaction: any(named: 'transaction'),
      ),
    );
    verify(() => pdk.stopPolling(network: model.network, id: model.id))
        .called(1);
  });

  test('cancelling a committed proposal does not claim no payment', () async {
    final model = receiver(proposalPsbt: 'cHNidP9wcm9wb3NhbA==');
    await local.storeReceiver(model);

    await engine.cancelReceiver(model.id);

    expect(
      await local.fetchReceiver(network: model.network, id: model.id),
      isNotNull,
    );
    expect(logs.withCode(PayjoinLogCode.sessionCancelled), isEmpty);
    expect(logs.withCode(PayjoinLogCode.fallbackBroadcast), isEmpty);
  });

  test(
    'cancelling with an original logs its payment, not an idle cancellation',
    () async {
      final model = receiver(
        originalTransaction: Uint8List.fromList([1, 2, 3]),
        originalTransactionId: 'original-tx',
      );
      await local.storeReceiver(model);
      when(() => pdk.declineReceiverSession(model)).thenReturn(model.receiver);
      when(
        () => blockchain.broadcastTransaction(
          network: BitcoinNetwork.testnet,
          transaction: any(named: 'transaction'),
        ),
      ).thenAnswer((_) async {});

      await engine.cancelReceiver(model.id);

      expect(logs.withCode(PayjoinLogCode.sessionCancelled), isEmpty);
      expect(logs.withCode(PayjoinLogCode.fallbackBroadcast), hasLength(1));
      expect(
        (await local.fetchReceiver(
          network: model.network,
          id: model.id,
        ))?.isAborted,
        isTrue,
      );
    },
  );

  for (final variant in [
    'BIP321 alias',
    'PQ offer',
    'expired PQ offer',
    'new PQ offer',
  ]) {
    test(
      'a fresh engine handles a $variant with 0.26 sender identity',
      () async {
        final fixture = jsonDecode(
          File('test/fixtures/payjoin_026_events.json').readAsStringSync(),
        ) as Map<String, dynamic>;
        final legacyUri = fixture['uri'] as String;
        final expired = variant == 'expired PQ offer';
        final existing = variant != 'new PQ offer';
        final fetchesKeys = expired || !existing;
        final model =
            sender(
              uri: legacyUri,
              originalPsbt: fixture['originalPsbt'] as String,
              originalTxId: fixture['fallbackTxId'] as String,
            ).copyWith(
              sender: jsonEncode(fixture['senderEvents']),
              isExpired: expired,
              hasNetworkEvidence: !expired,
            );
        if (existing) await local.storeSender(model);
        await engine.dispose();

        final dio = Dio();
        addTearDown(dio.close);
        var posts = 0;
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              posts++;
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
        engine = PayjoinRepositoryImpl(
          codec: const TestPayjoinCodec(),
          localPayjoinDatasource: LocalPayjoinDatasource(db: database),
          pdkPayjoinDatasource: PdkPayjoinDatasource(
            codec: const TestPayjoinCodec(),
            dio: dio,
            log: PayjoinLogger.silent,
          ),
          wallet: wallet,
          blockchain: blockchain,
          transactions: transactions,
          policy: policy,
          labels: labels,
          log: PayjoinLogger.silent,
        );
        final alias = variant != 'BIP321 alias'
            ? legacyUri.replaceFirst('-RK1', '-PQ1-RK1')
            : legacyUri
                  .replaceFirst('pj=', 'req-PJ=')
                  .replaceFirst('pjos=', 'req-pjos=')
                  .replaceFirst('HTTPS://LOCALHOST', 'https://localhost');
        final resumed = await engine.senderByRequestUri(
          network: model.network,
          requestUri: alias,
        );
        expect(posts, 0);
        await expectLater(
          engine.createPayjoinSender(
            walletId: model.walletId,
            network: model.network,
            bip21: alias,
            originalPsbt: model.originalPsbt,
            amountSat: model.amountSat,
            networkFeesSatPerVb: 1,
          ),
          throwsA(
            fetchesKeys
                ? isA<SendCreationException>().having(
                    (error) => error.originalMayBeDelivered,
                    'originalMayBeDelivered',
                    isFalse,
                  )
                : isA<PayjoinSessionConflictException>(),
          ),
        );
        // A new attempt must retain the fresh URI's PQ advertisement; a
        // resumed lookup uses only the compatible identity and does no I/O.
        expect(posts, fetchesKeys ? 3 : 0);
        expect(resumed?.id, existing ? model.id : null);
        expect(
          await local.fetchSender(network: model.network, uri: legacyUri),
          existing ? model : null,
        );
        verifyNever(() => transactions.watchWallet(model.walletId));
        verifyNever(
          () => blockchain.broadcastTransaction(
            network: model.network,
            transaction: any(named: 'transaction'),
          ),
        );
      },
    );
  }

  test('duplicate sender is rejected before directory publication', () async {
    final model = sender();
    await local.storeSender(model);

    await expectLater(
      engine.createPayjoinSender(
        walletId: model.walletId,
        network: model.network,
        bip21: model.id,
        originalPsbt: model.originalPsbt,
        amountSat: model.amountSat,
        networkFeesSatPerVb: 1,
      ),
      throwsA(
        isA<PayjoinSessionConflictException>().having(
          (error) => error.id,
          'existing id',
          model.id,
        ),
      ),
    );
    verifyNever(
      () => pdk.createSender(
        walletId: model.walletId,
        network: model.network,
        request: any(named: 'request'),
        originalPsbt: model.originalPsbt,
        networkFeesSatPerVb: 1,
        amountSat: model.amountSat,
        expireAfterSec: null,
        persistBeforePost: any(named: 'persistBeforePost'),
      ),
    );
  });

  test('disabling removes idle receivers but preserves proposals', () async {
    final idle = receiver(id: 'idle');
    final proposed = receiver(
      id: 'proposed',
      proposalPsbt: 'cHNidP9wcm9wb3NhbA==',
    );
    await local.storeReceiver(idle);
    await local.storeReceiver(proposed);

    final disabled = await policy.setActionEnabled(
      PayjoinAction.receive,
      enabled: false,
    );
    await engine.settleReceiversNotPermittedBy(disabled);

    expect(
      await local.fetchReceiver(network: idle.network, id: idle.id),
      isNull,
    );
    expect(
      await local.fetchReceiver(network: proposed.network, id: proposed.id),
      isNotNull,
    );
    verify(() => pdk.stopPolling(network: idle.network, id: idle.id)).called(1);
  });

  test('sender polling waits for the row to hold the posted state', () async {
    final gated = await useGatedLocal();
    final prePost = sender().copyWith(sender: '["pre-post"]');
    final posted = prePost.copyWith(sender: '["posted"]');
    stubCreateSender(prePost, posted);
    gated.updateSenderGate = Completer<void>();

    final creation = engine.createPayjoinSender(
      walletId: posted.walletId,
      network: BitcoinNetwork.testnet,
      bip21: posted.id,
      originalPsbt: posted.originalPsbt,
      amountSat: posted.amountSat,
      networkFeesSatPerVb: 1,
    );
    await settle();
    verifyNever(() => pdk.startListeningForProposal(posted));

    gated.updateSenderGate?.complete();
    await creation;
    verify(() => pdk.startListeningForProposal(posted)).called(1);
    expect(
      (await local.fetchSender(
        network: posted.network,
        uri: posted.id,
      ))?.sender,
      posted.sender,
    );
  });

  test('a delivered original is recorded as network evidence', () async {
    final prePost = sender().copyWith(sender: '["pre-post"]');
    final posted = prePost.copyWith(sender: '["posted"]');
    stubCreateSender(prePost, posted);

    await engine.createPayjoinSender(
      walletId: posted.walletId,
      network: BitcoinNetwork.testnet,
      bip21: posted.id,
      originalPsbt: posted.originalPsbt,
      amountSat: posted.amountSat,
      networkFeesSatPerVb: 1,
    );

    // The receiver now holds a signed, broadcastable original that this
    // device cannot revoke: the row must never be released on expiry.
    expect(
      (await local.fetchSender(
        network: posted.network,
        uri: posted.id,
      ))?.hasNetworkEvidence,
      isTrue,
    );
  });

  test(
    'the reviewed original admits its persisted reservation before POST',
    () async {
      final model = sender();
      var admitted = false;
      stubCreateSender(model, model.copyWith(sender: '["posted"]'));

      await engine.createPayjoinSender(
        walletId: model.walletId,
        network: model.network,
        bip21: model.id,
        originalPsbt: model.originalPsbt,
        amountSat: model.amountSat,
        networkFeesSatPerVb: 1,
        admitOriginal: ({required sessionId, required persist}) async {
          expect(sessionId, model.id);
          expect(
            await local.fetchSender(network: model.network, uri: sessionId),
            isNull,
          );
          await persist();
          expect(
            (await local.fetchSender(
              network: model.network,
              uri: sessionId,
            ))?.originalPsbt,
            model.originalPsbt,
          );
          admitted = true;
          return const Ok(null);
        },
      );

      expect(admitted, isTrue);
      expect(
        (await local.fetchSender(
          network: model.network,
          uri: model.id,
        ))?.hasNetworkEvidence,
        isTrue,
      );
    },
  );

  test(
    'refusal after the write does not arm fallback for an unposted original',
    () async {
      final model = sender();
      stubCreateSender(model, model.copyWith(sender: '["posted"]'));
      await expectLater(
        engine.createPayjoinSender(
          walletId: model.walletId,
          network: model.network,
          bip21: model.id,
          originalPsbt: model.originalPsbt,
          amountSat: model.amountSat,
          networkFeesSatPerVb: 1,
          admitOriginal: ({required sessionId, required persist}) async {
            await persist();
            return const Err(PayjoinSpendBlockedFailure(busy: true));
          },
        ),
        throwsA(isA<PayjoinSpendBlockedException>()),
      );
      expect(
        (await local.fetchSender(
          network: model.network,
          uri: model.id,
        ))?.isAborted,
        isTrue,
      );
      verifyNever(() => pdk.startListeningForProposal(model));
    },
  );

  for (final throws in [true, false]) {
    test('a refused unposted sender cannot broadcast after restart '
        '(abort ${throws ? 'throws' : 'returns false'})', () async {
      await engine.dispose();
      final abortLocal = _RefusingAbortLocal(db: database, throws: throws);
      PayjoinRepositoryImpl open(LocalPayjoinDatasource storage) =>
          PayjoinRepositoryImpl(
            codec: const TestPayjoinCodec(),
            localPayjoinDatasource: storage,
            pdkPayjoinDatasource: pdk,
            log: PayjoinLogger(logs),
            wallet: wallet,
            blockchain: blockchain,
            transactions: transactions,
            policy: policy,
            labels: labels,
          );
      engine = open(abortLocal);
      final model = expiredSender();
      stubCreateSender(model, model.copyWith(sender: '["posted"]'));
      await expectLater(
        engine.createPayjoinSender(
          walletId: model.walletId,
          network: model.network,
          bip21: model.id,
          originalPsbt: model.originalPsbt,
          amountSat: model.amountSat,
          networkFeesSatPerVb: 1,
          admitOriginal: ({required sessionId, required persist}) async {
            await persist();
            expect(
              (await engine.getInputReservations()).single.sessionId,
              sessionId,
            );
            return const Err(PayjoinSpendBlockedFailure(busy: true));
          },
        ),
        throwsA(isA<PayjoinSpendBlockedException>()),
      );
      expect(
        (await local.fetchSender(
          network: model.network,
          uri: model.id,
        ))?.isAborted,
        isFalse,
      );
      await engine.dispose();
      engine = open(local);
      when(
        () => blockchain.broadcastPsbt(
          walletId: model.walletId,
          sessionId: model.id,
          network: BitcoinNetwork.testnet,
          psbt: model.originalPsbt,
        ),
      ).thenThrow(const PayjoinBroadcastNotAttemptedException());

      await engine.resumePayjoinsOnStartup();

      verifyNever(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      );
      expect(await engine.canManuallyBroadcastOriginal(model.id), isFalse);
      expect(
        await engine.tryBroadcastOriginalTransaction(model.toEntity()),
        isA<Err<internal.Payjoin, PayjoinFailure>>(),
      );
      verifyNever(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      );
    });
  }

  test('visibleCompetingTransaction reports the session spend the network '
      'knows and null for an unknown session', () async {
    final model = sender(
      originalPsbt: oneInputPsbt,
      originalTxId: psbtTxId(oneInputPsbt),
    );
    await local.storeSender(model);
    stubPresence((txid) => txid == psbtTxId(oneInputPsbt));

    expect(
      (await engine.visibleCompetingTransaction(model.id)).fold(
        (value) => value,
        (failure) => fail("Unexpected failure ${failure.runtimeType}"),
      ),
      model.originalTxId,
    );
    expect(
      (await engine.visibleCompetingTransaction('unknown-session')).fold(
        (value) => value,
        (failure) => fail("Unexpected failure ${failure.runtimeType}"),
      ),
      isNull,
    );
  });

  test('both competing spends travel in one presence read', () async {
    final model = sender(
      originalPsbt: oneInputPsbt,
      originalTxId: psbtTxId(oneInputPsbt),
    ).copyWith(proposalPsbt: secondInputPsbt, txId: psbtTxId(secondInputPsbt));
    await local.storeSender(model);

    expect(
      (await engine.visibleCompetingTransaction(model.id)).fold(
        (value) => value,
        (failure) => fail('Unexpected failure ${failure.runtimeType}'),
      ),
      isNull,
    );
    final asked = verify(
      () => transactions.transactionsPresence(
        walletId: model.walletId,
        transactions: captureAny(named: 'transactions'),
        refresh: true,
      ),
    );
    asked.called(1);
    expect(
      (asked.captured.single as List<PayjoinTransaction>).map(
        (candidate) => candidate.txid,
      ),
      unorderedEquals([psbtTxId(oneInputPsbt), psbtTxId(secondInputPsbt)]),
    );
  });

  test('a stored body the codec cannot read is never asked about', () async {
    final model = receiver(
      originalTransaction: Uint8List.fromList([1, 2, 3]),
      originalTransactionId: 'original-tx',
    );
    await local.storeReceiver(model);

    final result = await engine.tryBroadcastOriginalTransaction(
      model.toEntity(),
    );

    expect(
      (result as Err<internal.Payjoin, PayjoinFailure>).failure,
      isA<PayjoinUnavailableFailure>(),
      reason: 'its id alone names no script, so the pass proves nothing',
    );
    verifyNever(
      () => transactions.transactionsPresence(
        walletId: any(named: 'walletId'),
        transactions: any(named: 'transactions'),
        refresh: any(named: 'refresh'),
      ),
    );
    verifyNever(
      () => blockchain.broadcastTransaction(
        network: any(named: 'network'),
        transaction: any(named: 'transaction'),
      ),
    );
  });

  test('a body stored under another txid is never mapped nor broadcast', () async {
    // A sender's original PSBT is the ordinary case: its final signed txid can
    // differ from the stored one. Corrupt storage looks the same. Either way
    // the decoded answer must never be mapped onto the stored id.
    final model = receiver(
      originalTransaction: originalBody,
      originalTransactionId: 'original-tx',
    );
    await local.storeReceiver(model);
    stubPresence((txid) => txid == bodyTxId(originalBody));

    final result = await engine.tryBroadcastOriginalTransaction(
      model.toEntity(),
    );

    expect(
      (result as Err<internal.Payjoin, PayjoinFailure>).failure,
      isA<PayjoinUnavailableFailure>(),
      reason: 'a mismatched body leaves its stored id unproven, not absent',
    );
    // The mismatch is dropped before the pass, so nothing asks about the body
    // under either id.
    verifyNever(
      () => transactions.transactionsPresence(
        walletId: any(named: 'walletId'),
        transactions: any(named: 'transactions'),
        refresh: any(named: 'refresh'),
      ),
    );
    verifyNever(
      () => blockchain.broadcastTransaction(
        network: any(named: 'network'),
        transaction: any(named: 'transaction'),
      ),
    );
  });

  test(
    'visibleCompetingTransaction is null while neither spend is visible',
    () async {
      final model = sender(
        originalPsbt: oneInputPsbt,
        originalTxId: psbtTxId(oneInputPsbt),
      );
      await local.storeSender(model);
      stubPresence((_) => false);

      expect(
        (await engine.visibleCompetingTransaction(model.id)).fold(
          (value) => value,
          (failure) => fail("Unexpected failure ${failure.runtimeType}"),
        ),
        isNull,
      );
    },
  );

  for (final (name, mayBeDelivered) in [
    ('whose request never left the device leaves no evidence', false),
    ('with an unknown outcome keeps the evidence', true),
  ]) {
    test('a post that failed after the write-ahead $name', () async {
      final prePost = sender().copyWith(sender: '["pre-post"]');
      when(
        () => pdk.createSender(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          request: any(named: 'request'),
          originalPsbt: any(named: 'originalPsbt'),
          networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
          amountSat: any(named: 'amountSat'),
          expireAfterSec: any(named: 'expireAfterSec'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      ).thenAnswer((inv) async {
        final persist =
            inv.namedArguments[#persistBeforePost]
                as Future<void> Function(PayjoinSenderModel);
        await persist(prePost);
        throw SendCreationException(
          'relay down',
          originalMayBeDelivered: mayBeDelivered,
        );
      });

      await expectLater(
        engine.createPayjoinSender(
          walletId: prePost.walletId,
          network: BitcoinNetwork.testnet,
          bip21: prePost.id,
          originalPsbt: prePost.originalPsbt,
          amountSat: prePost.amountSat,
          networkFeesSatPerVb: 1,
        ),
        throwsA(
          isA<PayjoinSenderKeptException>().having(
            (error) => error.publicationUnknown,
            'publication unknown',
            mayBeDelivered,
          ),
        ),
      );

      // Only a request that provably never left the device lets expiry
      // release the inputs: nobody else can hold that original.
      final row = await local.fetchSender(
        network: prePost.network,
        uri: prePost.id,
      );
      expect(row, isNotNull);
      expect(row?.hasNetworkEvidence, mayBeDelivered);
    });
  }

  test('a kept session whose post outcome is unknown stays reserved past its '
      'window on resume', () async {
    final prePost = sender().copyWith(
      sender: '["pre-post"]',
      originalPsbt: oneInputPsbt,
    );
    when(
      () => pdk.createSender(
        walletId: any(named: 'walletId'),
        network: any(named: 'network'),
        request: any(named: 'request'),
        originalPsbt: any(named: 'originalPsbt'),
        networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
        amountSat: any(named: 'amountSat'),
        expireAfterSec: any(named: 'expireAfterSec'),
        persistBeforePost: any(named: 'persistBeforePost'),
      ),
    ).thenAnswer((inv) async {
      final persist =
          inv.namedArguments[#persistBeforePost]
              as Future<void> Function(PayjoinSenderModel);
      await persist(prePost);
      throw SendCreationException('relay down');
    });

    await expectLater(
      engine.createPayjoinSender(
        walletId: prePost.walletId,
        network: BitcoinNetwork.testnet,
        bip21: prePost.id,
        originalPsbt: prePost.originalPsbt,
        amountSat: prePost.amountSat,
        networkFeesSatPerVb: 1,
      ),
      throwsA(isA<PayjoinSenderKeptException>()),
    );
    expect(
      (await local.fetchSender(
        network: prePost.network,
        uri: prePost.id,
      ))?.hasNetworkEvidence,
      isTrue,
    );

    // Resumed after its window with the original possibly in the receiver's
    // hands: the row is not expired and its inputs stay reserved.
    await (database.update(
      database.payjoinSenders,
    )..where((r) => r.uri.equals(prePost.id))).write(
      PayjoinSendersCompanion(
        createdAt: Value(DateTime.now().millisecondsSinceEpoch ~/ 1000 - 7200),
      ),
    );
    when(
      () => blockchain.broadcastPsbt(
        walletId: any(named: 'walletId'),
        sessionId: any(named: 'sessionId'),
        network: any(named: 'network'),
        psbt: any(named: 'psbt'),
      ),
    ).thenThrow(const PayjoinBroadcastNotAttemptedException());
    await engine.resumePayjoinsOnStartup();
    final resumed = await local.fetchSender(
      network: prePost.network,
      uri: prePost.id,
    );
    expect(resumed?.hasNetworkEvidence, isTrue);
    expect(resumed?.isExpired, isFalse);
    expect(
      await engine.getUtxosFrozenByOngoingPayjoins(
        network: BitcoinNetwork.testnet,
      ),
      hasLength(1),
    );
  });

  test('a new sender replaces any poll a resume armed meanwhile', () async {
    final prePost = sender().copyWith(sender: '["pre-post"]');
    final posted = prePost.copyWith(sender: '["posted"]');
    stubCreateSender(prePost, posted);

    await engine.createPayjoinSender(
      walletId: posted.walletId,
      network: BitcoinNetwork.testnet,
      bip21: posted.id,
      originalPsbt: posted.originalPsbt,
      amountSat: posted.amountSat,
      networkFeesSatPerVb: 1,
    );

    // A resume during the POST can arm a poll on the stored pre-POST row,
    // and starting a polled id is a no-op: the creation must replace it.
    verifyInOrder([
      () => pdk.stopPolling(network: posted.network, id: posted.id),
      () => pdk.startListeningForProposal(posted),
    ]);
  });

  test('a failed post-POST update still polls the posted session', () async {
    final gated = await useGatedLocal();
    final prePost = sender().copyWith(sender: '["pre-post"]');
    final posted = prePost.copyWith(sender: '["posted"]');
    stubCreateSender(prePost, posted);
    gated.updateSenderError = StateError('storage unavailable');

    await expectLater(
      engine.createPayjoinSender(
        walletId: posted.walletId,
        network: BitcoinNetwork.testnet,
        bip21: posted.id,
        originalPsbt: posted.originalPsbt,
        amountSat: posted.amountSat,
        networkFeesSatPerVb: 1,
      ),
      throwsA(
        isA<PayjoinSenderKeptException>().having(
          (error) => error.publicationUnknown,
          'publication unknown',
          true,
        ),
      ),
    );

    // The original is already on the directory: the receiver's proposal must
    // still be read, from the in-memory posted session.
    verify(() => pdk.startListeningForProposal(posted)).called(1);
  });

  test('a failed POST after the write-ahead persist arms the stored '
      'session', () async {
    final prePost = sender().copyWith(sender: '["pre-post"]');
    when(
      () => pdk.createSender(
        walletId: any(named: 'walletId'),
        network: any(named: 'network'),
        request: any(named: 'request'),
        originalPsbt: any(named: 'originalPsbt'),
        networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
        amountSat: any(named: 'amountSat'),
        expireAfterSec: any(named: 'expireAfterSec'),
        persistBeforePost: any(named: 'persistBeforePost'),
      ),
    ).thenAnswer((inv) async {
      final persist =
          inv.namedArguments[#persistBeforePost]
              as Future<void> Function(PayjoinSenderModel);
      await persist(prePost);
      throw SendCreationException('directory unreachable');
    });

    await expectLater(
      engine.createPayjoinSender(
        walletId: prePost.walletId,
        network: BitcoinNetwork.testnet,
        bip21: prePost.id,
        originalPsbt: prePost.originalPsbt,
        amountSat: prePost.amountSat,
        networkFeesSatPerVb: 1,
      ),
      throwsA(isA<PayjoinSenderKeptException>()),
    );

    // The row is kept (the receiver may hold the original) and must not
    // wait for the next app resume to be driven: the poll carries the expiry
    // that broadcasts the original, and the fallback watcher catches a
    // receiver broadcasting it first.
    // The armed poll reads the stored row, written with its delivery
    // evidence by the write-ahead persist.
    final kept = prePost.copyWith(hasNetworkEvidence: true);
    expect(
      await local.fetchSender(network: prePost.network, uri: prePost.id),
      kept,
    );
    verify(() => pdk.startListeningForProposal(kept)).called(1);
    verify(() => transactions.watchWallet(prePost.walletId)).called(1);
  });

  test('a failed re-read after a failed POST reports an unknown '
      'publication without arming anything', () async {
    final gated = await useGatedLocal(log: PayjoinLogger(logs));
    final readError = StateError('storage unavailable');
    final prePost = sender().copyWith(sender: '["pre-post"]');
    registerFallbackValue(prePost);
    when(
      () => pdk.createSender(
        walletId: any(named: 'walletId'),
        network: any(named: 'network'),
        request: any(named: 'request'),
        originalPsbt: any(named: 'originalPsbt'),
        networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
        amountSat: any(named: 'amountSat'),
        expireAfterSec: any(named: 'expireAfterSec'),
        persistBeforePost: any(named: 'persistBeforePost'),
      ),
    ).thenAnswer((inv) async {
      final persist =
          inv.namedArguments[#persistBeforePost]
              as Future<void> Function(PayjoinSenderModel);
      await persist(prePost);
      gated.fetchSenderError = readError;
      throw SendCreationException('directory unreachable');
    });

    await expectLater(
      engine.createPayjoinSender(
        walletId: prePost.walletId,
        network: BitcoinNetwork.testnet,
        bip21: prePost.id,
        originalPsbt: prePost.originalPsbt,
        amountSat: prePost.amountSat,
        networkFeesSatPerVb: 1,
      ),
      throwsA(
        isA<PayjoinSenderKeptException>().having(
          (error) => error.publicationUnknown,
          'publication unknown',
          true,
        ),
      ),
    );

    // The row cannot be read back, so nothing proves it is this attempt's.
    // Arming a poll would drive a session the engine cannot check, and the
    // caller must fail closed instead of re-arming the payment.
    verifyNever(() => pdk.startListeningForProposal(any()));
    verifyNever(() => transactions.watchWallet(prePost.walletId));
    expect(logs.withCode(PayjoinLogCode.storageFailure), [
      isA<PayjoinLogEvent>()
          .having((event) => event.level, 'level', PayjoinLogLevel.warning)
          .having((event) => event.role, 'role', PayjoinLogRole.sender)
          .having(
            (event) => event.sessionRef,
            'reference',
            prePost.toEntity().logRef,
          )
          .having((event) => event.error, 'error', same(readError))
          .having((event) => event.trace, 'trace', isA<StackTrace>()),
    ]);
  });

  test('a failed POST that outlasted the session window still arms the '
      'stored session', () async {
    final prePost = sender().copyWith(
      sender: '["pre-post"]',
      createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 7200,
    );
    when(
      () => pdk.createSender(
        walletId: any(named: 'walletId'),
        network: any(named: 'network'),
        request: any(named: 'request'),
        originalPsbt: any(named: 'originalPsbt'),
        networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
        amountSat: any(named: 'amountSat'),
        expireAfterSec: any(named: 'expireAfterSec'),
        persistBeforePost: any(named: 'persistBeforePost'),
      ),
    ).thenAnswer((inv) async {
      final persist =
          inv.namedArguments[#persistBeforePost]
              as Future<void> Function(PayjoinSenderModel);
      await persist(prePost);
      throw SendCreationException('directory unreachable');
    });

    await expectLater(
      engine.createPayjoinSender(
        walletId: prePost.walletId,
        network: BitcoinNetwork.testnet,
        bip21: prePost.id,
        originalPsbt: prePost.originalPsbt,
        amountSat: prePost.amountSat,
        networkFeesSatPerVb: 1,
      ),
      throwsA(isA<PayjoinSenderKeptException>()),
    );

    // The row is live and holds a delivered original; nothing but the poll's
    // deadline drives it to the fallback, so it is armed even though that
    // deadline already passed.
    final kept = prePost.copyWith(hasNetworkEvidence: true);
    expect(
      await local.fetchSender(network: prePost.network, uri: prePost.id),
      kept,
    );
    verify(() => pdk.startListeningForProposal(kept)).called(1);
    verify(() => transactions.watchWallet(prePost.walletId)).called(1);
  });

  test('a failed start that persisted nothing leaves the expired row it '
      'found alone', () async {
    // A retry of an expired payment that fails before the write-ahead
    // persist (signing, builder rejection): the only row is the expired one,
    // which released its inputs and must not be driven again.
    final expired = sender().copyWith(isExpired: true);
    await local.storeSender(expired);
    when(
      () => pdk.createSender(
        walletId: any(named: 'walletId'),
        network: any(named: 'network'),
        request: any(named: 'request'),
        originalPsbt: any(named: 'originalPsbt'),
        networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
        amountSat: any(named: 'amountSat'),
        expireAfterSec: any(named: 'expireAfterSec'),
        persistBeforePost: any(named: 'persistBeforePost'),
      ),
    ).thenThrow(SendCreationException('signing failed'));

    await expectLater(
      engine.createPayjoinSender(
        walletId: expired.walletId,
        network: BitcoinNetwork.testnet,
        bip21: expired.id,
        originalPsbt: expired.originalPsbt,
        amountSat: expired.amountSat,
        networkFeesSatPerVb: 1,
      ),
      throwsA(isA<SendCreationException>()),
    );

    verifyNever(() => pdk.startListeningForProposal(expired));
    verifyNever(() => transactions.watchWallet(expired.walletId));
  });

  test('startup resumes sender proposal polling', () async {
    final model = sender();
    await local.storeSender(model);

    await engine.resumePayjoinsOnStartup();

    verify(() => pdk.startListeningForProposal(model)).called(1);
  });

  for (final expiredWhileClosed in [false, true]) {
    test(
      expiredWhileClosed
          ? 'startup watches and reconciles a finalized proposal after expiry fallback refusal'
          : 'startup watches and reconciles a finalized proposal after fallback refusal',
      () async {
        final txId = psbtTxId(oneInputPsbt);
        final journal = InMemoryJsonReceiverSessionPersister()
          ..save(jsonEncode({'FinalizedProposal': oneInputPsbt}));
        final finalized = receiver(
          id: 'resume-finalized-refusal',
          originalTransaction: originalBody,
          originalTransactionId: bodyTxId(originalBody),
          proposalPsbt: oneInputPsbt,
          transactionId: txId,
        ).copyWith(receiver: journal.toJson());
        final model = expiredWhileClosed
            ? finalized.copyWith(createdAt: 0)
            : finalized;
        await local.storeReceiver(model);
        final stored = await local.fetchReceiver(
          network: model.network,
          id: model.id,
        );
        expect(stored?.isExpiryTimePassed, expiredWhileClosed);
        // An elapsed deadline alone does not put this row in the expired sweep.
        expect(stored?.isExpired, isFalse);
        await engine.dispose();

        final dio = Dio();
        addTearDown(() => dio.close(force: true));
        final datasource = PdkPayjoinDatasource(
          dio: dio,
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger(logs),
        );
        engine = PayjoinRepositoryImpl(
          codec: const TestPayjoinCodec(),
          localPayjoinDatasource: local,
          pdkPayjoinDatasource: datasource,
          log: PayjoinLogger(logs),
          wallet: wallet,
          blockchain: blockchain,
          transactions: transactions,
          policy: policy,
          labels: labels,
        );
        expect(datasource.receiverProposalNeedsFallback(model), isTrue);
        final fallbackRefused = Completer<void>();
        when(
          () => blockchain.broadcastTransaction(
            network: model.network,
            transaction: any(named: 'transaction'),
          ),
        ).thenAnswer((_) async {
          fallbackRefused.complete();
          throw const PayjoinSpendBlockedException(busy: false);
        });
        when(
          () => labels.labelTransaction(
            walletId: model.walletId,
            transactionId: txId,
          ),
        ).thenAnswer((_) async {});
        final walletEvents = StreamController<void>.broadcast();
        addTearDown(walletEvents.close);
        final watchesArmed = Completer<void>();
        var watches = 0;
        when(() => transactions.watchWallet(model.walletId)).thenAnswer((_) {
          if (++watches == 2) watchesArmed.complete();
          return walletEvents.stream;
        });
        var proposalPresent = false;
        stubPresence((observed) => proposalPresent && observed == txId);

        verifyNever(() => transactions.watchWallet(model.walletId));
        await engine.resumePayjoinsOnStartup();

        verify(
          () => blockchain.broadcastTransaction(
            network: model.network,
            transaction: any(named: 'transaction'),
          ),
        ).called(1);
        await fallbackRefused.future;
        expect(logs.withCode(PayjoinLogCode.sessionResumed), hasLength(1));
        expect(
          logs.withCode(PayjoinLogCode.expiredMidNegotiation),
          hasLength(expiredWhileClosed ? 1 : 0),
        );
        final pending = await local.fetchReceiver(
          network: model.network,
          id: model.id,
        );
        expect(pending?.proposalPsbt, oneInputPsbt);
        expect(pending?.isCompleted, isFalse);
        expect(pending?.isAborted, isFalse);
        expect(pending?.isExpired, isFalse);
        expect(logs.withCode(PayjoinLogCode.fallbackBroadcast), isEmpty);
        expect(
          watches,
          2,
          reason:
              'Cold startup must register both observers after refusal '
              '(storageFailure count: '
              '${logs.withCode(PayjoinLogCode.storageFailure).length}).',
        );
        await watchesArmed.future;
        expect(logs.withCode(PayjoinLogCode.storageFailure), isEmpty);

        final completed = engine.payjoinStream.firstWhere(
          (session) =>
              session.id == model.id &&
              session.status == internal.PayjoinStatus.completed,
        );
        proposalPresent = true;
        walletEvents.add(null);
        await completed.timeout(const Duration(seconds: 5));
        final settled = await local.fetchReceiver(
          network: model.network,
          id: model.id,
        );
        expect(settled?.isCompleted, isTrue);
        expect(settled?.isAborted, isFalse);
        expect(settled?.txId, txId);
      },
    );
  }

  for (final alreadyMarkedExpired in [false, true]) {
    test(
      alreadyMarkedExpired
          ? 'startup watches a stored expired receiver after original fallback refusal'
          : 'startup watches a receiver expired while closed after original fallback refusal',
      () async {
        final txId = bodyTxId(originalBody);
        final model = receiver(
          id: 'resume-original-refusal',
          originalTransaction: originalBody,
          originalTransactionId: txId,
        ).copyWith(createdAt: 0, isExpired: alreadyMarkedExpired);
        await local.storeReceiver(model);
        final stored = await local.fetchReceiver(
          network: model.network,
          id: model.id,
        );
        expect(stored?.isExpiryTimePassed, isTrue);
        expect(stored?.isExpired, alreadyMarkedExpired);
        expect(stored?.proposalPsbt, isNull);

        await engine.dispose();
        final dio = Dio();
        addTearDown(() => dio.close(force: true));
        final datasource = PdkPayjoinDatasource(
          dio: dio,
          codec: const TestPayjoinCodec(),
          log: PayjoinLogger(logs),
        );
        expect(datasource.receiverProposalNeedsFallback(model), isFalse);
        engine = PayjoinRepositoryImpl(
          codec: const TestPayjoinCodec(),
          localPayjoinDatasource: local,
          pdkPayjoinDatasource: datasource,
          log: PayjoinLogger(logs),
          wallet: wallet,
          blockchain: blockchain,
          transactions: transactions,
          policy: policy,
          labels: labels,
        );
        when(
          () => blockchain.broadcastTransaction(
            network: model.network,
            transaction: any(named: 'transaction'),
          ),
        ).thenThrow(const PayjoinSpendBlockedException(busy: false));
        final walletEvents = StreamController<void>.broadcast();
        addTearDown(walletEvents.close);
        var watches = 0;
        when(() => transactions.watchWallet(model.walletId)).thenAnswer((_) {
          watches++;
          return walletEvents.stream;
        });
        var originalPresent = false;
        final observed = <String>[];
        stubPresence((candidate) {
          if (originalPresent) observed.add(candidate);
          return originalPresent && candidate == txId;
        });
        final statuses = <internal.PayjoinStatus>[];
        final aborted = Completer<void>();
        final subscription = engine.payjoinStream.listen((session) {
          statuses.add(session.status);
          if (session.id == model.id &&
              session.status == internal.PayjoinStatus.aborted) {
            aborted.complete();
          }
        });
        addTearDown(subscription.cancel);

        expect(watches, 0);
        await engine.resumePayjoinsOnStartup();
        await pumpEventQueue();

        verify(
          () => blockchain.broadcastTransaction(
            network: model.network,
            transaction: originalBody,
          ),
        ).called(1);
        final pending = await local.fetchReceiver(
          network: model.network,
          id: model.id,
        );
        expect(pending?.proposalPsbt, isNull);
        expect(pending?.isCompleted, isFalse);
        expect(pending?.isAborted, isFalse);
        expect(pending?.isExpired, alreadyMarkedExpired);
        expect(statuses, isEmpty);
        expect(logs.withCode(PayjoinLogCode.fallbackBroadcast), isEmpty);
        expect(
          watches,
          1,
          reason:
              'Original watch after typed refusal; storageFailure count: '
              '${logs.withCode(PayjoinLogCode.storageFailure).length}',
        );
        expect(logs.withCode(PayjoinLogCode.storageFailure), isEmpty);

        originalPresent = true;
        walletEvents.add(null);
        await aborted.future.timeout(const Duration(seconds: 5));
        final settled = await local.fetchReceiver(
          network: model.network,
          id: model.id,
        );
        expect(settled?.isCompleted, isFalse);
        expect(settled?.isAborted, isTrue);
        expect(settled?.isExpired, isFalse);
        expect(settled?.originalTxId, txId);
        expect(observed, [txId]);
        expect(statuses, [internal.PayjoinStatus.aborted]);
        expect(watches, 1);
        verifyNever(
          () => blockchain.broadcastTransaction(
            network: any(named: 'network'),
            transaction: any(named: 'transaction'),
          ),
        );
      },
    );
  }

  test('startup removes idle receivers while policy is disabled', () async {
    final model = receiver();
    await local.storeReceiver(model);
    await policy.save(PayjoinPolicy.defaults());

    await engine.resumePayjoinsOnStartup();

    expect(
      await local.fetchReceiver(network: model.network, id: model.id),
      isNull,
    );
    verifyNever(() => pdk.startListeningForRequest(model));
  });

  for (final postFails in [false, true]) {
    test(
      postFails
          ? 'a failed receiver proposal POST falls back to the original'
          : 'publishing a proposal gates manual fallback across fresh reads',
      () async {
        final model = receiver(
          originalTransaction: originalBody,
          originalTransactionId: bodyTxId(originalBody),
        );
        final proposal = model.copyWith(
          proposalPsbt: oneInputPsbt,
          txId: psbtTxId(oneInputPsbt),
        );
        await local.storeReceiver(model);
        registerFallbackValue(model);
        registerFallbackValue(<PayjoinInputPairModel>[]);
        registerFallbackValue((Outpoint _) => true);
        registerFallbackValue((Uint8List _) => true);
        registerFallbackValue((String psbt) => psbt);
        when(
          () => wallet.spendableUtxos(
            walletId: model.walletId,
            network: BitcoinNetwork.testnet,
          ),
        ).thenAnswer(
          (_) async => _candidates([
            PayjoinUtxo(
              outpoint: (txId: '11' * 32, vout: 0),
              value: Sats.fromInt(100000),
              scriptPubkey: Uint8List.fromList([0, 20]),
              confirmed: true,
            ),
          ]),
        );
        when(
          () => wallet.captureOwnership(
            walletId: model.walletId,
            network: BitcoinNetwork.testnet,
          ),
        ).thenAnswer(
          (_) async => PayjoinWalletOwnership(
            witness: _walletWitness,
            ownsScript: (_) => true,
            ownsOutpoint: (_) => true,
          ),
        );
        when(
          () => pdk.proposePayjoin(
            receiverModel: any(named: 'receiverModel'),
            ownsOutpoint: any(named: 'ownsOutpoint'),
            hasReceiverOutput: any(named: 'hasReceiverOutput'),
            inputPairs: any(named: 'inputPairs'),
            signPsbt: any(named: 'signPsbt'),
            persistBeforePost: any(named: 'persistBeforePost'),
          ),
        ).thenAnswer((invocation) async {
          final persist =
              invocation.namedArguments[#persistBeforePost]
                  as Future<void> Function(PayjoinReceiverModel);
          await persist(proposal);
          expect(
            (await local.fetchReceiver(
              network: model.network,
              id: model.id,
            ))?.proposalPsbt,
            oneInputPsbt,
          );
          if (postFails) {
            throw PayjoinNotFoundException('Proposal relay rejected the POST');
          }
          return proposal;
        });
        if (postFails) {
          when(
            () => blockchain.broadcastTransaction(
              network: BitcoinNetwork.testnet,
              transaction: any(named: 'transaction'),
            ),
          ).thenAnswer((_) async {});
        }
        final updates = <internal.Payjoin>[];
        final subscription = engine.payjoinStream.listen(updates.add);
        addTearDown(subscription.cancel);
        final next = !postFails
            ? engine.payjoinStream.firstWhere(
                (session) => session.status == internal.PayjoinStatus.proposed,
              )
            : null;
        requests.add(model);
        await settle();
        if (postFails) {
          final sent = verify(
            () => blockchain.broadcastTransaction(
              network: BitcoinNetwork.testnet,
              transaction: captureAny(named: 'transaction'),
            ),
          );
          sent.called(1);
          expect(sent.captured.single, model.originalTxBytes);
          expect(updates.last.status, internal.PayjoinStatus.aborted);
          expect(await engine.getInputReservations(), isEmpty);
          return;
        }
        await next?.timeout(const Duration(seconds: 5));
        final until = engine.receiverFallbackAvailableAt(
          network: model.network,
          id: model.id,
        );
        if (until == null) fail('no sender wait recorded for the session');
        expect(
          until.difference(DateTime.now()).inSeconds,
          inInclusiveRange(58, 60),
        );
        expect(await engine.canManuallyBroadcastOriginal(model.id), isFalse);
        final fresh = await engine.getPayjoinById(model.id);
        if (fresh == null) fail('the proposed session is not persisted');
        final result = await engine.tryBroadcastOriginalTransaction(fresh);
        expect(
          (result as Err<internal.Payjoin, PayjoinFailure>).failure,
          isA<PayjoinFallbackUnavailableFailure>(),
        );
        expect(
          engine.receiverFallbackAvailableAt(
            network: model.network,
            id: model.id,
          ),
          until,
        );
        verifyNever(
          () => blockchain.broadcastTransaction(
            network: any(named: 'network'),
            transaction: any(named: 'transaction'),
          ),
        );
      },
    );
  }

  test('manual fallback can replace a proposal that is not visible', () async {
    final model = receiver(
      originalTransaction: originalBody,
      originalTransactionId: bodyTxId(originalBody),
      proposalPsbt: oneInputPsbt,
      transactionId: psbtTxId(oneInputPsbt),
    );
    await local.storeReceiver(model);
    when(
      () => blockchain.broadcastTransaction(
        network: BitcoinNetwork.testnet,
        transaction: any(named: 'transaction'),
      ),
    ).thenAnswer((_) async {});
    final result = await engine.tryBroadcastOriginalTransaction(
      model.toEntity(),
    );

    expect(result, isA<Ok<internal.Payjoin, PayjoinFailure>>());
    expect(
      (result as Ok<internal.Payjoin, PayjoinFailure>).value.status,
      internal.PayjoinStatus.aborted,
    );
    verify(
      () => blockchain.broadcastTransaction(
        network: BitcoinNetwork.testnet,
        transaction: any(named: 'transaction'),
      ),
    ).called(1);
  });

  test('manual fallback records the plain transaction as aborted', () async {
    final model = receiver(
      originalTransaction: originalBody,
      originalTransactionId: bodyTxId(originalBody),
    );
    await local.storeReceiver(model);
    when(
      () => blockchain.broadcastTransaction(
        network: BitcoinNetwork.testnet,
        transaction: any(named: 'transaction'),
      ),
    ).thenAnswer((_) async {});

    final result = await engine.tryBroadcastOriginalTransaction(
      model.toEntity(),
    );

    expect(result, isA<Ok<internal.Payjoin, PayjoinFailure>>());
    expect(
      (result as Ok<internal.Payjoin, PayjoinFailure>).value.status,
      internal.PayjoinStatus.aborted,
    );
    final persisted = await local.fetchReceiver(
      network: model.network,
      id: model.id,
    );
    expect(persisted?.isAborted, isTrue);
    expect(persisted?.txId, isNull);
    verifyNever(
      () => labels.labelTransaction(
        walletId: any(named: 'walletId'),
        transactionId: any(named: 'transactionId'),
      ),
    );
  });

  test('manual fallback distinguishes a genuine broadcast failure', () async {
    final model = receiver(
      originalTransaction: originalBody,
      originalTransactionId: bodyTxId(originalBody),
    );
    await local.storeReceiver(model);
    when(
      () => blockchain.broadcastTransaction(
        network: BitcoinNetwork.testnet,
        transaction: any(named: 'transaction'),
      ),
    ).thenThrow(Exception('network unavailable'));

    final result = await engine.tryBroadcastOriginalTransaction(
      model.toEntity(),
    );

    expect(result, isA<Err<internal.Payjoin, PayjoinFailure>>());
    expect(
      (result as Err<internal.Payjoin, PayjoinFailure>).failure,
      isA<PayjoinBroadcastFailure>(),
    );
    final persisted = await local.fetchReceiver(
      network: model.network,
      id: model.id,
    );
    expect(persisted?.isAborted, isFalse);
  });

  for (final typed in [false, true]) {
    test(
      'an unavailable visibility check never attempts a fallback (typed=$typed)',
      () async {
        // A decodable body, so the candidate really reaches the pass: an
        // unknown answer to it must stay unknown, never absence.
        final originalTxId = bodyTxId(originalBody);
        final model = receiver(
          originalTransaction: originalBody,
          originalTransactionId: originalTxId,
        );
        await local.storeReceiver(model);
        final lookup = when(
          () => transactions.transactionsPresence(
            walletId: model.walletId,
            transactions: any(named: 'transactions'),
            refresh: true,
          ),
        );
        if (typed) {
          lookup.thenAnswer((_) async => <String, bool?>{originalTxId: null});
        } else {
          lookup.thenThrow(Exception('server unreachable'));
        }
        final result = await engine.tryBroadcastOriginalTransaction(
          model.toEntity(),
        );
        expect(
          (result as Err<internal.Payjoin, PayjoinFailure>).failure,
          isA<PayjoinUnavailableFailure>(),
        );
        expect(
          (await local.fetchReceiver(
            network: model.network,
            id: model.id,
          ))?.isAborted,
          isFalse,
        );
        verifyNever(
          () => blockchain.broadcastTransaction(
            network: any(named: 'network'),
            transaction: any(named: 'transaction'),
          ),
        );
      },
    );
  }

  test('manual fallback settles when the original is visible', () async {
    final model = receiver(
      originalTransaction: originalBody,
      originalTransactionId: bodyTxId(originalBody),
    );
    await local.storeReceiver(model);
    stubPresence((txid) => txid == bodyTxId(originalBody));

    expect(await engine.canManuallyBroadcastOriginal(model.id), isFalse);
    final result = await engine.tryBroadcastOriginalTransaction(
      model.toEntity(),
    );

    expect(
      (result as Ok<internal.Payjoin, PayjoinFailure>).value.isAborted,
      isTrue,
    );
    final persisted = await local.fetchReceiver(
      network: model.network,
      id: model.id,
    );
    expect(persisted?.isAborted, isTrue);
    expect(persisted?.txId, isNull);
    verifyNever(
      () => labels.labelTransaction(
        walletId: any(named: 'walletId'),
        transactionId: any(named: 'transactionId'),
      ),
    );
    verifyNever(
      () => blockchain.broadcastTransaction(
        network: any(named: 'network'),
        transaction: any(named: 'transaction'),
      ),
    );
  });

  test('manual fallback is unavailable when the payjoin is visible', () async {
    final model = expiredSender(
      proposalPsbt: secondInputPsbt,
      transactionId: psbtTxId(secondInputPsbt),
    );
    await local.storeSender(model.copyWith(isExpired: true));
    stubPresence((txid) => txid == psbtTxId(secondInputPsbt));

    expect(await engine.canManuallyBroadcastOriginal(model.id), isFalse);
  });

  test('a manual fallback completes a payjoin already visible', () async {
    final model = receiver(
      originalTransaction: originalBody,
      originalTransactionId: bodyTxId(originalBody),
      proposalPsbt: oneInputPsbt,
      transactionId: psbtTxId(oneInputPsbt),
    );
    await local.storeReceiver(model);
    stubPresence((txid) => txid == psbtTxId(oneInputPsbt));
    when(
      () => labels.labelTransaction(
        walletId: any(named: 'walletId'),
        transactionId: any(named: 'transactionId'),
      ),
    ).thenAnswer((_) async {});

    final result = await engine.tryBroadcastOriginalTransaction(
      model.toEntity(),
    );

    // The receiver is already paid: settle instead of reporting the fallback
    // as unavailable and leaving the user waiting on a watcher.
    expect(
      (result as Ok<internal.Payjoin, PayjoinFailure>).value.isCompleted,
      isTrue,
    );
    expect(
      (await local.fetchReceiver(
        network: model.network,
        id: model.id,
      ))?.isCompleted,
      isTrue,
    );
    verifyNever(
      () => blockchain.broadcastTransaction(
        network: any(named: 'network'),
        transaction: any(named: 'transaction'),
      ),
    );
  });

  test(
    'receiver retains its reservation until durable spend handoff succeeds',
    () async {
      final original = base64Decode(oneInputPsbt).sublist(8, 90)
        ..fillRange(5, 37, 0x22);
      final payjoinTxId = psbtTxId(oneInputPsbt);
      final model = receiver(
        originalTransaction: original,
        originalTransactionId: bodyTxId(original),
        proposalPsbt: oneInputPsbt,
        transactionId: payjoinTxId,
      );
      await local.storeReceiver(model);
      stubPresence((txid) => txid == payjoinTxId);
      when(
        () => transactions.protectObservedSpend(
          walletId: model.walletId,
          transactionId: payjoinTxId,
        ),
      ).thenAnswer((_) async => false);
      await engine.tryBroadcastOriginalTransaction(model.toEntity());
      expect(
        (await local.fetchReceiver(
          network: model.network,
          id: model.id,
        ))?.isCompleted,
        isFalse,
      );
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        isNotEmpty,
      );
      verifyNever(
        () => blockchain.broadcastTransaction(
          network: any(named: 'network'),
          transaction: any(named: 'transaction'),
        ),
      );
      when(
        () => transactions.protectObservedSpend(
          walletId: model.walletId,
          transactionId: payjoinTxId,
        ),
      ).thenAnswer((_) async => true);
      when(
        () => labels.labelTransaction(
          walletId: any(named: 'walletId'),
          transactionId: any(named: 'transactionId'),
        ),
      ).thenAnswer((_) async {});
      await engine.tryBroadcastOriginalTransaction(model.toEntity());
      expect(
        (await local.fetchReceiver(
          network: model.network,
          id: model.id,
        ))?.isCompleted,
        isTrue,
      );
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        isEmpty,
      );
    },
  );

  test(
    'a spend gate refusal never expires a sender or releases its inputs',
    () async {
      final model = expiredSender();
      await local.storeSender(model);
      when(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      ).thenThrow(const PayjoinSpendBlockedException());
      await engine.resumePayjoinsOnStartup();
      expect(
        (await local.fetchSender(
          network: model.network,
          uri: model.id,
        ))?.isExpired,
        isFalse,
      );
      expect(
        (await local.fetchSender(
          network: model.network,
          uri: model.id,
        ))?.isAborted,
        isFalse,
      );
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        isNotEmpty,
      );
    },
  );

  group('an expired sender without a proposal', () {
    void originalFailsWith(Object error) => when(
      () => blockchain.broadcastPsbt(
        walletId: any(named: 'walletId'),
        sessionId: any(named: 'sessionId'),
        network: any(named: 'network'),
        psbt: any(named: 'psbt'),
      ),
    ).thenThrow(error);

    test('is terminal and releases its inputs when the fallback provably '
        'sent nothing', () async {
      final model = expiredSender();
      await local.storeSender(model);
      originalFailsWith(const PayjoinBroadcastNotAttemptedException());

      await engine.resumePayjoinsOnStartup();

      // Holding the inputs hostage while the payment was never sent locks the
      // user out of their own coins for every send, not just this order.
      final row = await local.fetchSender(
        network: model.network,
        uri: model.id,
      );
      expect(row?.hasNetworkEvidence, isFalse);
      expect(row?.isExpired, isTrue);
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        isEmpty,
      );

      // Released inputs may already back a rebuilt payment: a second send of
      // this original could confirm alongside it.
      await engine.resumePayjoinsOnStartup();
      verify(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      ).called(1);
    });

    test('stays reserved when its original was delivered to the receiver '
        'and the fallback provably sent nothing', () async {
      final model = expiredSender().copyWith(hasNetworkEvidence: true);
      await local.storeSender(model);
      originalFailsWith(const PayjoinBroadcastNotAttemptedException());

      await engine.resumePayjoinsOnStartup();

      // The receiver holds a signed original it may broadcast at any time
      // (BIP 77): releasing these inputs would let a rebuilt payment confirm
      // alongside it.
      final row = await local.fetchSender(
        network: model.network,
        uri: model.id,
      );
      expect(row?.hasNetworkEvidence, isTrue);
      expect(row?.isExpired, isFalse);
      expect(row?.isAborted, isFalse);
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        hasLength(1),
      );
      expect(
        engine.proposalSpendFailure(network: model.network, id: model.id),
        isA<PayjoinSpendBlockedFailure>(),
      );
    });

    test('holding a proposal past its expiry stays reserved once its '
        'original was delivered', () async {
      final model = expiredSender(
        proposalPsbt: oneInputPsbt,
        transactionId: 'proposal-tx',
      ).copyWith(hasNetworkEvidence: true);
      await local.storeSender(model);

      await engine.resumePayjoinsOnStartup();

      // Neither transaction is on the network, and the receiver still holds
      // the signed original: the inputs stay reserved instead of released.
      final row = await local.fetchSender(
        network: model.network,
        uri: model.id,
      );
      expect(row?.isExpired, isFalse);
      expect(row?.isAborted, isFalse);
      expect(row?.isCompleted, isFalse);
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        hasLength(1),
      );
      expect(
        engine.proposalSpendFailure(network: model.network, id: model.id),
        isA<PayjoinSpendBlockedFailure>(),
      );
    });

    test('stays reserved when the fallback failed with an unknown '
        'outcome', () async {
      final model = expiredSender();
      await local.storeSender(model);
      originalFailsWith(StateError('response lost'));

      await engine.resumePayjoinsOnStartup();

      // The original may be on its way: releasing its inputs would let a
      // rebuilt payment confirm alongside it and pay twice.
      final row = await local.fetchSender(
        network: model.network,
        uri: model.id,
      );
      expect(row?.hasNetworkEvidence, isTrue);
      expect(row?.isExpired, isFalse);
      expect(row?.isAborted, isFalse);
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        hasLength(1),
      );
      expect(
        engine.proposalSpendFailure(network: model.network, id: model.id),
        isA<PayjoinSpendBlockedFailure>(),
      );
    });

    /// The PSBTs handed to the network, in order.
    List<String> sentPsbts() => verify(
      () => blockchain.broadcastPsbt(
        walletId: any(named: 'walletId'),
        sessionId: any(named: 'sessionId'),
        network: any(named: 'network'),
        psbt: captureAny(named: 'psbt'),
      ),
    ).captured.cast<String>();

    PayjoinRepositoryImpl coldStart() => PayjoinRepositoryImpl(
      codec: const TestPayjoinCodec(),
      localPayjoinDatasource: local,
      pdkPayjoinDatasource: pdk,
      log: PayjoinLogger(logs),
      wallet: wallet,
      blockchain: blockchain,
      transactions: transactions,
      policy: policy,
      labels: labels,
    );

    test('with an unknown outcome is sent once per run, always as the '
        'recorded original, and stays reserved', () async {
      final model = expiredSender();
      await local.storeSender(model);
      originalFailsWith(StateError('response lost'));

      await engine.resumePayjoinsOnStartup();
      await engine.resumePayjoinsOnStartup();
      await engine.resumePayjoinsOnStartup();
      // Nothing held in memory by the first engine is left.
      await engine.dispose();
      engine = coldStart();
      await engine.resumePayjoinsOnStartup();
      await engine.resumePayjoinsOnStartup();

      // One send per run: the first attempt, then one replay after restart.
      final sent = sentPsbts();
      expect(sent, [model.originalPsbt, model.originalPsbt]);
      expect(
        {
          for (final psbt in sent)
            const TestPayjoinCodec().decodePsbt(psbt).txid,
        },
        {const TestPayjoinCodec().decodePsbt(model.originalPsbt).txid},
      );
      final row = await local.fetchSender(
        network: model.network,
        uri: model.id,
      );
      expect(row?.originalPsbt, model.originalPsbt);
      expect(row?.originalTxId, model.originalTxId);
      expect(row?.hasNetworkEvidence, isTrue);
      expect(row?.isExpired, isFalse);
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        hasLength(1),
      );
    });

    test('with an unknown outcome settles once its original is '
        'seen', () async {
      final model = expiredSender();
      await local.storeSender(model);
      originalFailsWith(StateError('response lost'));
      await engine.resumePayjoinsOnStartup();

      stubPresence((txid) => txid == psbtTxId(oneInputPsbt));
      await engine.resumePayjoinsOnStartup();

      final row = await local.fetchSender(
        network: model.network,
        uri: model.id,
      );
      expect(row?.isAborted, isTrue);
      expect(row?.isExpired, isFalse);
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        isEmpty,
      );
      verify(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      ).called(1);
    });

    test('whose fallback succeeded but could not be recorded stays '
        'reserved', () async {
      final failing = _FailingAbortLocal(db: database);
      final failingEngine = PayjoinRepositoryImpl(
        codec: const TestPayjoinCodec(),
        localPayjoinDatasource: failing,
        pdkPayjoinDatasource: pdk,
        log: PayjoinLogger(logs),
        wallet: wallet,
        blockchain: blockchain,
        transactions: transactions,
        policy: policy,
        labels: labels,
      );
      addTearDown(failingEngine.dispose);
      final model = expiredSender();
      await local.storeSender(model);
      when(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async {});

      await failingEngine.resumePayjoinsOnStartup();

      final row = await local.fetchSender(
        network: model.network,
        uri: model.id,
      );
      expect(row?.hasNetworkEvidence, isTrue);
      expect(row?.isExpired, isFalse);
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        hasLength(1),
      );
    });

    group('holding evidence since before schema 3', () {
      // Migrated rows hold evidence: schema 2 could not tell an original that
      // went out without a recorded outcome from one never sent.
      late PayjoinSenderModel model;

      setUp(() async {
        model = expiredSender().copyWith(hasNetworkEvidence: true);
        await local.storeSender(model);
      });

      test('replays the recorded original once and settles', () async {
        when(
          () => blockchain.broadcastPsbt(
            walletId: any(named: 'walletId'),
            sessionId: any(named: 'sessionId'),
            network: any(named: 'network'),
            psbt: any(named: 'psbt'),
          ),
        ).thenAnswer((_) async {});

        await engine.resumePayjoinsOnStartup();
        await engine.resumePayjoinsOnStartup();

        expect(sentPsbts(), [model.originalPsbt]);
        final row = await local.fetchSender(
          network: model.network,
          uri: model.id,
        );
        expect(row?.isAborted, isTrue);
        expect(row?.isExpired, isFalse);
        expect(row?.originalPsbt, model.originalPsbt);
        expect(row?.originalTxId, model.originalTxId);
        expect(
          await engine.getUtxosFrozenByOngoingPayjoins(
            network: BitcoinNetwork.testnet,
          ),
          isEmpty,
        );
      });

      for (final (name, Object error) in [
        ('an unknown outcome', StateError('response lost')),
        ('a spend refusal', const PayjoinSpendBlockedException()),
        (
          'a send that reached nothing',
          const PayjoinBroadcastNotAttemptedException(),
        ),
      ]) {
        test('stays reserved with its evidence after a replay ending in '
            '$name', () async {
          originalFailsWith(error);

          await engine.resumePayjoinsOnStartup();
          await engine.resumePayjoinsOnStartup();

          expect(sentPsbts(), [model.originalPsbt]);
          final row = await local.fetchSender(
            network: model.network,
            uri: model.id,
          );
          expect(row?.hasNetworkEvidence, isTrue);
          expect(row?.isExpired, isFalse);
          expect(row?.isAborted, isFalse);
          expect(
            await engine.getUtxosFrozenByOngoingPayjoins(
              network: BitcoinNetwork.testnet,
            ),
            hasLength(1),
          );
        });
      }

      test('settles without sending when its original is already '
          'visible', () async {
        stubPresence((txid) => txid == psbtTxId(oneInputPsbt));

        await engine.resumePayjoinsOnStartup();

        expect(
          (await local.fetchSender(
            network: model.network,
            uri: model.id,
          ))?.isAborted,
          isTrue,
        );
        verifyNever(
          () => blockchain.broadcastPsbt(
            walletId: any(named: 'walletId'),
            sessionId: any(named: 'sessionId'),
            network: any(named: 'network'),
            psbt: any(named: 'psbt'),
          ),
        );
      });

      for (final (name, visible) in [
        ('visibility is unknown', null),
        ('its seen original could not be settled yet', true),
      ]) {
        test('is not replayed while $name', () async {
          stubPresence((_) => visible ?? (throw Exception('offline')));
          when(
            () => transactions.protectObservedSpend(
              walletId: any(named: 'walletId'),
              transactionId: any(named: 'transactionId'),
            ),
          ).thenAnswer((_) async => false);

          await engine.resumePayjoinsOnStartup();

          verifyNever(
            () => blockchain.broadcastPsbt(
              walletId: any(named: 'walletId'),
              sessionId: any(named: 'sessionId'),
              network: any(named: 'network'),
              psbt: any(named: 'psbt'),
            ),
          );
          expect(
            (await local.fetchSender(
              network: model.network,
              uri: model.id,
            ))?.isExpired,
            isFalse,
          );
          expect(
            await engine.getUtxosFrozenByOngoingPayjoins(
              network: BitcoinNetwork.testnet,
            ),
            hasLength(1),
          );
        });
      }
    });

    test('an expired sender with evidence is observed and reserved, never sent again', () async {
      final model = expiredSender().copyWith(
        isExpired: true,
        hasNetworkEvidence: true,
      );
      await local.storeSender(model);

      await engine.resumePayjoinsOnStartup();
      await engine.dispose();
      engine = coldStart();
      await engine.resumePayjoinsOnStartup();

      verifyNever(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      );
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        hasLength(1),
      );
    });

    test('a later resume never broadcasts an abandoned proposal', () async {
      final model = expiredSender(proposalPsbt: 'cHNidP9wcm9wb3NhbA==');
      await local.storeSender(model);

      await engine.resumePayjoinsOnStartup();
      await engine.resumePayjoinsOnStartup();

      verifyNever(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      );
    });

    test('the receiver keeps retrying its anti-probing fallback', () async {
      // Asymmetry on purpose: the original a receiver holds is the *sender's*
      // payment, and BIP78 makes broadcasting it the receiver's duty. Dropping
      // that retry would strand the counterparty.
      final model = receiver(
        originalTransaction: Uint8List.fromList([1, 2, 3]),
        originalTransactionId: 'original-tx',
      );
      await local.storeReceiver(model);
      when(
        () => blockchain.broadcastTransaction(
          network: any(named: 'network'),
          transaction: any(named: 'transaction'),
        ),
      ).thenThrow(StateError('electrum unavailable'));

      await engine.resumePayjoinsOnStartup();

      expect(
        (await local.fetchReceiver(
          network: model.network,
          id: model.id,
        ))?.isExpired,
        isFalse,
        reason: 'the row must stay unfinished so the fallback is retried',
      );
    });

    test('resumes the payjoin-txid watch from the proposal and reconciles when it '
        'lands', () async {
      // Regression: a sender that failed BOTH broadcasts — its payjoin reached
      //  the mempool though the client saw an error, and its original was a
      //  lower-fee conflict —
      //  is persisted expired with txId cleared for display hygiene, while the
      //  payjoin transaction is actually live on-chain. The in-memory
      //  broadcast watcher dies with the app. On the next start the sweep must
      //  re-derive the payjoin txid from the retained proposal PSBT and re-arm
      //  the watcher, so the session reconciles to COMPLETED on the real
      //  payjoin txid instead of being stranded forever showing the
      //  never-broadcast original.
      final payjoinTxId = const TestPayjoinCodec()
          .decodePsbt(oneInputPsbt)
          .txid;
      final stranded = expiredSender(proposalPsbt: oneInputPsbt);
      await local.storeSender(stranded.copyWith(isExpired: true, txId: null));

      final walletEvents = StreamController<void>.broadcast();
      addTearDown(walletEvents.close);
      when(() => transactions.watchWallet(any()))
          .thenAnswer((_) => walletEvents.stream);
      stubPresence((txid) => txid == payjoinTxId);

      await engine.resumePayjoinsOnStartup();
      walletEvents.add(null);

      final deadline = DateTime.now().add(const Duration(seconds: 5));
      PayjoinSenderModel? row;
      while (DateTime.now().isBefore(deadline)) {
        row = await local.fetchSender(
          network: stranded.network,
          uri: stranded.id,
        );
        if (row?.isCompleted == true) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(
        row?.isCompleted,
        isTrue,
        reason: 'the live payjoin tx must complete the stranded session',
      );
      expect(
        row?.txId,
        payjoinTxId,
        reason: 'reconciliation must record the real payjoin txid',
      );
    });

    test('an unreadable proposal is logged, not silently ignored', () async {
      final stranded = expiredSender(proposalPsbt: 'cHNidP9wcm9wb3NhbA==');
      await local.storeSender(stranded.copyWith(isExpired: true, txId: null));

      await engine.resumePayjoinsOnStartup();

      final warning = logs.withCode(PayjoinLogCode.watchFailure).single;
      expect(warning.level, PayjoinLogLevel.warning);
      expect(warning.sessionRef, stranded.toEntity().logRef);
      expect(
        warning.error,
        isNull,
        reason: 'the parse error may quote the PSBT, which must not be logged',
      );
    });

    test('labels the payjoin when a stranded sender reconciles', () async {
      // The live broadcast path labels the sender's payjoin itself. A sender
      //  reconciled by the watcher never goes through it, so the payment would
      //  otherwise show in history without the payjoin label.
      final payjoinTxId = const TestPayjoinCodec()
          .decodePsbt(oneInputPsbt)
          .txid;
      final stranded = expiredSender(proposalPsbt: oneInputPsbt);
      await local.storeSender(stranded.copyWith(isExpired: true, txId: null));

      final labelled = Completer<String>();
      when(
        () => labels.labelTransaction(
          walletId: any(named: 'walletId'),
          transactionId: any(named: 'transactionId'),
        ),
      ).thenAnswer((inv) async {
        labelled.complete(inv.namedArguments[#transactionId] as String);
      });
      final walletEvents = StreamController<void>.broadcast();
      addTearDown(walletEvents.close);
      when(() => transactions.watchWallet(any()))
          .thenAnswer((_) => walletEvents.stream);
      stubPresence((txid) => txid == payjoinTxId);

      await engine.resumePayjoinsOnStartup();
      walletEvents.add(null);

      expect(
        await labelled.future.timeout(
          const Duration(seconds: 5),
          onTimeout: () => 'never labelled',
        ),
        payjoinTxId,
      );
    });

    test(
      'without a proposal, an expired sender arms no broadcast watcher',
      () async {
        // The counterpart to the regression test: no proposal was ever
        //  exchanged, so no payjoin transaction can exist. The sweep must not
        //  fabricate a broadcast watch (only the fallback observer applies).
        final stranded = sender();
        await local.storeSender(stranded.copyWith(isExpired: true, txId: null));

        final walletEvents = StreamController<void>.broadcast();
        addTearDown(walletEvents.close);
        when(() => transactions.watchWallet(any()))
            .thenAnswer((_) => walletEvents.stream);
        stubPresence((_) => true);

        await engine.resumePayjoinsOnStartup();
        walletEvents.add(null);
        await Future<void>.delayed(const Duration(milliseconds: 100));

        // A sender with no proposal must never be "completed" as a payjoin,
        //  even if some unrelated transaction is visible.
        expect(
          (await local.fetchSender(
            network: stranded.network,
            uri: stranded.id,
          ))?.isCompleted,
          isFalse,
        );
      },
    );
  });

  test(
    'a retry keeps watching the superseded payjoin and completes on it',
    () async {
      // A retry replaces the stranded row under the same id. If the first
      //  attempt's payjoin then lands, the payment is made: the retried session
      //  must complete on it, which also stops its own fallback from
      //  broadcasting a second payment on possibly different inputs.
      final payjoinTxId = const TestPayjoinCodec()
          .decodePsbt(oneInputPsbt)
          .txid;
      final stranded = expiredSender(proposalPsbt: oneInputPsbt);
      await local.storeSender(stranded.copyWith(isExpired: true, txId: null));

      final walletEvents = StreamController<void>.broadcast();
      addTearDown(walletEvents.close);
      when(() => transactions.watchWallet(any()))
          .thenAnswer((_) => walletEvents.stream);
      await engine.resumePayjoinsOnStartup();

      final retried = sender().copyWith(originalTxId: 'retried-tx');
      when(
        () => pdk.createSender(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          request: any(named: 'request'),
          originalPsbt: any(named: 'originalPsbt'),
          networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
          amountSat: any(named: 'amountSat'),
          expireAfterSec: any(named: 'expireAfterSec'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      ).thenAnswer((inv) async {
        final persist =
            inv.namedArguments[#persistBeforePost]
                as Future<void> Function(PayjoinSenderModel);
        await persist(retried);
        return retried;
      });
      await engine.createPayjoinSender(
        walletId: retried.walletId,
        network: BitcoinNetwork.testnet,
        bip21: retried.id,
        originalPsbt: retried.originalPsbt,
        amountSat: retried.amountSat,
        networkFeesSatPerVb: 1,
      );

      stubPresence((txid) => txid == payjoinTxId);
      walletEvents.add(null);

      final deadline = DateTime.now().add(const Duration(seconds: 5));
      PayjoinSenderModel? row;
      while (DateTime.now().isBefore(deadline)) {
        row = await local.fetchSender(
          network: retried.network,
          uri: retried.id,
        );
        if (row?.isCompleted == true) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(row?.isCompleted, isTrue);
      expect(row?.txId, payjoinTxId);
    },
  );

  test(
    'transient spend refusal resumes the same proposal on wallet refresh',
    () async {
      final txid = const TestPayjoinCodec().decodePsbt(oneInputPsbt).txid;
      final live = sender(
        originalPsbt: oneInputPsbt,
        originalTxId: txid,
      ).copyWith(proposalPsbt: oneInputPsbt, txId: txid);
      await local.storeSender(live);
      final walletEvents = StreamController<void>.broadcast();
      addTearDown(walletEvents.close);
      when(() => transactions.watchWallet(any()))
          .thenAnswer((_) => walletEvents.stream);
      var blocked = true;
      var attempts = 0;
      when(
        () => wallet.signPsbt(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async {
        attempts++;
        if (blocked) throw const PayjoinSpendBlockedException();
        return oneInputPsbt;
      });
      when(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async {});
      await engine.resumePayjoinsOnStartup();
      expect(attempts, 1);
      blocked = false;
      walletEvents.add(null);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      walletEvents.add(null);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final row = await local.fetchSender(network: live.network, uri: live.id);
      expect(
        attempts,
        2,
        reason:
            'Refresh must retry the retained proposal after admission recovers',
      );
      expect(row?.isCompleted, isTrue);
      expect(row?.isAborted, isFalse);
      expect(row?.txId, txid);
      verify(
        () => blockchain.broadcastPsbt(
          walletId: live.walletId,
          sessionId: any(named: 'sessionId'),
          network: BitcoinNetwork.testnet,
          psbt: oneInputPsbt,
        ),
      ).called(1);
    },
  );

  group('paused proposal recovery', () {
    late StreamController<void> walletEvents;
    late PayjoinSenderModel model;
    var blocked = true;
    var attempts = 0;
    var broadcasts = 0;
    var failBroadcast = false;

    setUp(() async {
      blocked = true;
      attempts = 0;
      broadcasts = 0;
      failBroadcast = false;
      walletEvents = StreamController<void>.broadcast();
      addTearDown(walletEvents.close);
      model = sender(
        originalPsbt: oneInputPsbt,
        originalTxId: psbtTxId(oneInputPsbt),
      ).copyWith(proposalPsbt: oneInputPsbt, txId: psbtTxId(oneInputPsbt));
      when(() => transactions.watchWallet(any()))
          .thenAnswer((_) => walletEvents.stream);
      when(
        () => wallet.signPsbt(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((inv) async {
        attempts++;
        expect(inv.namedArguments[#psbt], oneInputPsbt);
        if (blocked) throw const PayjoinSpendBlockedException();
        return oneInputPsbt;
      });
      when(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async {
        broadcasts++;
        if (failBroadcast) throw Exception('offline');
      });
    });

    Future<void> refresh() async {
      walletEvents.add(null);
      await pumpEventQueue(times: 40);
    }

    Future<void> expectReserved() async {
      final row = await local.fetchSender(
        network: model.network,
        uri: model.id,
      );
      expect(row?.isExpired, isFalse);
      expect(row?.isCompleted, isFalse);
      expect(row?.isAborted, isFalse);
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        hasLength(1),
      );
      expect(
        engine.proposalSpendFailure(network: model.network, id: model.id),
        isA<PayjoinSpendBlockedFailure>(),
      );
    }

    test('budget survives refresh bursts and foreground; explicit retry uses same proposal', () async {
      await local.storeSender(model);
      await engine.resumePayjoinsOnStartup();
      for (var i = 0; i < 8; i++) {
        await refresh();
      }
      expect(attempts, PayjoinRepositoryImpl.proposalRetryLimit);
      await expectReserved();
      blocked = false;
      await engine.resumePayjoinsOnStartup();
      await refresh();
      expect(broadcasts, 0);
      final result = await engine.retryProposal(model.id);
      expect(result, isA<Ok<internal.Payjoin, PayjoinFailure>>());
      expect(broadcasts, 1);
      expect(
        (await local.fetchSender(
          network: model.network,
          uri: model.id,
        ))?.isCompleted,
        isTrue,
      );
      expect(
        engine.proposalSpendFailure(network: model.network, id: model.id),
        isNull,
      );
    });

    Future<void> expectReleased() async {
      final row = await local.fetchSender(
        network: model.network,
        uri: model.id,
      );
      expect(row?.isExpired, isTrue);
      expect(row?.isCompleted, isFalse);
      expect(row?.isAborted, isFalse);
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        isEmpty,
      );
      expect(
        engine.proposalSpendFailure(network: model.network, id: model.id),
        isNull,
      );
    }

    test('proposal received at expiry is recorded, then released without any broadcast', () async {
      final expired = expiredSender();
      await local.storeSender(expired);
      model = expired.copyWith(proposalPsbt: oneInputPsbt, txId: model.txId);
      proposals.add(model);
      await pumpEventQueue(times: 40);
      expect(
        (await local.fetchSender(
          network: model.network,
          uri: model.id,
        ))?.proposalPsbt,
        oneInputPsbt,
      );
      await expectReserved();
      await engine.resumePayjoinsOnStartup();
      expect(attempts, 0);
      expect(broadcasts, 0);
      await expectReleased();
    });

    test('deadline stops retries without releasing inputs', () async {
      engine.proposalRetryWindow = const Duration(milliseconds: 20);
      await local.storeSender(model);
      await engine.resumePayjoinsOnStartup();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      blocked = false;
      await refresh();
      expect(attempts, 1);
      expect(broadcasts, 0);
      await expectReserved();
    });

    test(
      'retry broadcast error keeps reservation and never falls back',
      () async {
        await local.storeSender(model);
        await engine.resumePayjoinsOnStartup();
        blocked = false;
        failBroadcast = true;
        await refresh();
        expect(attempts, 2);
        expect(broadcasts, 1);
        await expectReserved();
        await refresh();
        expect(attempts, 2);
        // An original fallback would sign the original a third time.
      },
    );

    test('visibility uncertainty pauses before signing', () async {
      await local.storeSender(model);
      await engine.resumePayjoinsOnStartup();
      blocked = false;
      when(
        () => transactions.transactionsPresence(
          walletId: any(named: 'walletId'),
          transactions: any(named: 'transactions'),
          refresh: any(named: 'refresh'),
        ),
      ).thenThrow(Exception('offline'));
      await refresh();
      expect(attempts, 1);
      expect(broadcasts, 0);
      await expectReserved();
    });

    test(
      'observed original settles without signing the proposal again',
      () async {
        // Distinct bodies: the pass judges each candidate separately. The
        // proposal stays as stored so signing still sees the same PSBT.
        model = model.copyWith(
          originalPsbt: secondInputPsbt,
          originalTxId: psbtTxId(secondInputPsbt),
        );
        await local.storeSender(model);
        await engine.resumePayjoinsOnStartup();
        stubPresence((txid) => txid == psbtTxId(secondInputPsbt));
        blocked = false;
        await refresh();
        expect(attempts, 1);
        expect(broadcasts, 0);
        expect(
          (await local.fetchSender(
            network: model.network,
            uri: model.id,
          ))?.isAborted,
          isTrue,
        );
      },
    );

    test(
      'restart after protocol expiry releases the inputs without any broadcast',
      () async {
        model = expiredSender(
          proposalPsbt: oneInputPsbt,
          transactionId: model.txId,
        );
        await local.storeSender(model);
        await engine.resumePayjoinsOnStartup();
        blocked = false;
        await refresh();
        final result = await engine.retryProposal(model.id);
        expect(result, isA<Err<internal.Payjoin, PayjoinFailure>>());
        expect(attempts, 0);
        expect(broadcasts, 0);
        await expectReleased();
      },
    );

    test('a released session is not resumed again on later starts', () async {
      model = expiredSender(
        proposalPsbt: oneInputPsbt,
        transactionId: model.txId,
      );
      await local.storeSender(model);
      await engine.resumePayjoinsOnStartup();
      await engine.resumePayjoinsOnStartup();
      await engine.resumePayjoinsOnStartup();
      expect(logs.withCode(PayjoinLogCode.sessionResumed), hasLength(1));
      expect(await local.fetchAll(onlyUnfinished: true), isEmpty);
      // One grouped pass in total, from the single expiry decision.
      verify(
        () => transactions.transactionsPresence(
          walletId: any(named: 'walletId'),
          transactions: any(named: 'transactions'),
          refresh: true,
        ),
      ).called(1);
      expect(attempts, 0);
      expect(broadcasts, 0);
    });

    test('a paused proposal stays reserved until the session expires, then is released', () async {
      // Expires between one and two seconds from now.
      model = model.copyWith(
        createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 3598,
      );
      engine.proposalRetryWindow = const Duration(milliseconds: 20);
      await local.storeSender(model);
      await engine.resumePayjoinsOnStartup();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await engine.resumePayjoinsOnStartup();
      expect(attempts, 1);
      await expectReserved();
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      await pumpEventQueue(times: 40);
      blocked = false;
      await refresh();
      expect(attempts, 1);
      expect(broadcasts, 0);
      await expectReleased();
    });

    test('an expired session whose payjoin is on the network completes '
        'instead of expiring', () async {
      model = expiredSender(
        proposalPsbt: oneInputPsbt,
        transactionId: model.txId,
      );
      await local.storeSender(model);
      stubPresence((txid) => txid == model.txId);
      await engine.resumePayjoinsOnStartup();
      final row = await local.fetchSender(
        network: model.network,
        uri: model.id,
      );
      expect(row?.isCompleted, isTrue);
      expect(row?.isExpired, isFalse);
      expect(attempts, 0);
      expect(broadcasts, 0);
    });

    test('an expired session whose original is on the network aborts '
        'instead of expiring', () async {
      model = expiredSender(
        proposalPsbt: secondInputPsbt,
        transactionId: psbtTxId(secondInputPsbt),
      );
      await local.storeSender(model);
      stubPresence((txid) => txid == psbtTxId(oneInputPsbt));
      await engine.resumePayjoinsOnStartup();
      final row = await local.fetchSender(
        network: model.network,
        uri: model.id,
      );
      expect(row?.isAborted, isTrue);
      expect(row?.isExpired, isFalse);
      expect(attempts, 0);
      expect(broadcasts, 0);
    });

    group('evidence of a payment outlives a later negative lookup', () {
      // Expires between one and two seconds from now; the strict whole-second
      // expiry getter needs up to one more second before a resume sees it.
      const pastExpiry = Duration(milliseconds: 3100);

      setUp(() {
        model = model.copyWith(
          createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 3598,
        );
      });

      test('a broadcast that succeeded but could not be recorded is never '
          'expired', () async {
        final failing = _FailingCompleteLocal(db: database);
        final failingEngine = PayjoinRepositoryImpl(
          codec: const TestPayjoinCodec(),
          localPayjoinDatasource: failing,
          pdkPayjoinDatasource: pdk,
          log: PayjoinLogger(logs),
          wallet: wallet,
          blockchain: blockchain,
          transactions: transactions,
          policy: policy,
          labels: labels,
        );
        addTearDown(failingEngine.dispose);
        await local.storeSender(model);
        blocked = false;
        await failingEngine.resumePayjoinsOnStartup();
        expect(broadcasts, 1);
        expect(logs.withCode(PayjoinLogCode.payjoinBroadcast), hasLength(1));
        expect(
          (await local.fetchSender(
            network: model.network,
            uri: model.id,
          ))?.isCompleted,
          isFalse,
        );
        await Future<void>.delayed(pastExpiry);
        // A cold start: nothing held in memory by the first engine is left.
        await failingEngine.dispose();
        await engine.resumePayjoinsOnStartup();
        expect(broadcasts, 1);
        await expectReserved();
      });

      test('a broadcast with an unknown outcome is never expired', () async {
        await local.storeSender(model);
        blocked = false;
        failBroadcast = true;
        await engine.resumePayjoinsOnStartup();
        expect(broadcasts, 1);
        await Future<void>.delayed(pastExpiry);
        await engine.resumePayjoinsOnStartup();
        expect(broadcasts, 1);
        await expectReserved();
      });

      for (final (name, Exception refusal) in [
        ('refused by the spend gate', const PayjoinSpendBlockedException()),
        (
          'refused by a busy wallet',
          const PayjoinSpendBlockedException(busy: true),
        ),
        (
          'that never reached the network',
          const PayjoinBroadcastNotAttemptedException(),
        ),
      ]) {
        test('a broadcast $name leaves no evidence and is released', () async {
          await local.storeSender(model);
          blocked = false;
          when(
            () => blockchain.broadcastPsbt(
              walletId: any(named: 'walletId'),
              sessionId: any(named: 'sessionId'),
              network: any(named: 'network'),
              psbt: any(named: 'psbt'),
            ),
          ).thenThrow(refusal);
          await engine.resumePayjoinsOnStartup();
          expect(attempts, 1);
          expect(
            (await local.fetchSender(
              network: model.network,
              uri: model.id,
            ))?.hasNetworkEvidence,
            isFalse,
          );
          await expectReserved();
          await Future<void>.delayed(pastExpiry);
          await engine.resumePayjoinsOnStartup();
          await expectReleased();
        });

        test('a broadcast $name keeps evidence recorded earlier', () async {
          await local.storeSender(model.copyWith(hasNetworkEvidence: true));
          blocked = false;
          when(
            () => blockchain.broadcastPsbt(
              walletId: any(named: 'walletId'),
              sessionId: any(named: 'sessionId'),
              network: any(named: 'network'),
              psbt: any(named: 'psbt'),
            ),
          ).thenThrow(refusal);
          await engine.resumePayjoinsOnStartup();
          expect(
            (await local.fetchSender(
              network: model.network,
              uri: model.id,
            ))?.hasNetworkEvidence,
            isTrue,
          );
        });
      }

      test('a first attempt whose payjoin and original both fail with an '
          'unknown outcome stays reserved', () async {
        await local.storeSender(model.copyWith(proposalPsbt: null, txId: null));
        blocked = false;
        failBroadcast = true;
        proposals.add(model);
        await pumpEventQueue(times: 100);
        expect(broadcasts, 2);
        final row = await local.fetchSender(
          network: model.network,
          uri: model.id,
        );
        expect(row?.hasNetworkEvidence, isTrue);
        expect(row?.txId, model.txId);
        await expectReserved();
      });

      test('a first attempt that never reached the network fails as '
          'before', () async {
        await local.storeSender(model.copyWith(proposalPsbt: null, txId: null));
        blocked = false;
        when(
          () => blockchain.broadcastPsbt(
            walletId: any(named: 'walletId'),
            sessionId: any(named: 'sessionId'),
            network: any(named: 'network'),
            psbt: any(named: 'psbt'),
          ),
        ).thenThrow(const PayjoinBroadcastNotAttemptedException());
        proposals.add(model);
        await pumpEventQueue(times: 100);
        final row = await local.fetchSender(
          network: model.network,
          uri: model.id,
        );
        expect(row?.hasNetworkEvidence, isFalse);
        expect(row?.isExpired, isTrue);
        expect(row?.txId, isNull);
        expect(
          await engine.getUtxosFrozenByOngoingPayjoins(
            network: BitcoinNetwork.testnet,
          ),
          isEmpty,
        );
      });

      for (final (name, send) in [
        (
          'automatic at expiry',
          (PayjoinSenderModel _) => engine.resumePayjoinsOnStartup(),
        ),
        (
          'manual',
          (PayjoinSenderModel live) =>
              engine.tryBroadcastOriginalTransaction(live.toEntity()),
        ),
      ]) {
        test('the original, $name, records evidence before the wire', () async {
          final unproposed = name == 'manual'
              ? model.copyWith(proposalPsbt: null, txId: null)
              : expiredSender();
          await local.storeSender(unproposed);
          bool? evidenceAtWire;
          when(
            () => blockchain.broadcastPsbt(
              walletId: any(named: 'walletId'),
              sessionId: any(named: 'sessionId'),
              network: any(named: 'network'),
              psbt: any(named: 'psbt'),
            ),
          ).thenAnswer((_) async {
            evidenceAtWire = (await local.fetchSender(
              network: unproposed.network,
              uri: unproposed.id,
            ))?.hasNetworkEvidence;
            throw Exception('unknown original outcome');
          });
          await send(unproposed);
          expect(evidenceAtWire, isTrue);
          final row = await local.fetchSender(
            network: unproposed.network,
            uri: unproposed.id,
          );
          expect(row?.hasNetworkEvidence, isTrue);
          expect(row?.isExpired, isFalse);
        });
      }

      for (final (name, observed, seen) in [
        ('payjoin', (PayjoinSenderModel m) => m.txId, psbtTxId(oneInputPsbt)),
        (
          'original',
          (PayjoinSenderModel m) => m.originalTxId,
          psbtTxId(secondInputPsbt),
        ),
      ]) {
        test('an observed $name whose settlement was refused is never '
            'expired, then settles', () async {
          // Distinct bodies: the pass judges each candidate separately.
          model = model.copyWith(
            originalPsbt: secondInputPsbt,
            originalTxId: psbtTxId(secondInputPsbt),
          );
          final observedId = observed(model);
          if (observedId == null) fail('Missing fixture txid');
          await local.storeSender(model);
          await engine.resumePayjoinsOnStartup();
          when(
            () => transactions.protectObservedSpend(
              walletId: any(named: 'walletId'),
              transactionId: any(named: 'transactionId'),
            ),
          ).thenAnswer((_) async => false);
          stubPresence((txid) => txid == seen);
          await refresh();
          verify(
            () => transactions.protectObservedSpend(
              walletId: model.walletId,
              transactionId: observedId,
            ),
          ).called(greaterThan(0));
          stubPresence((_) => false);
          await Future<void>.delayed(pastExpiry);
          await engine.resumePayjoinsOnStartup();
          expect(attempts, 1);
          expect(broadcasts, 0);
          await expectReserved();

          // Reconciliation: the transaction is seen again and the gate lets go.
          when(
            () => transactions.protectObservedSpend(
              walletId: any(named: 'walletId'),
              transactionId: any(named: 'transactionId'),
            ),
          ).thenAnswer((_) async => true);
          stubPresence((txid) => txid == seen);
          await engine.resumePayjoinsOnStartup();
          final row = await local.fetchSender(
            network: model.network,
            uri: model.id,
          );
          expect(row?.isExpired, isFalse);
          expect(name == 'payjoin' ? row?.isCompleted : row?.isAborted, isTrue);
          expect(
            await engine.getUtxosFrozenByOngoingPayjoins(
              network: BitcoinNetwork.testnet,
            ),
            isEmpty,
          );
        });
      }
    });

    test('an expired session stays reserved while visibility is unknown, '
        'then is released once it is known', () async {
      model = expiredSender(
        proposalPsbt: oneInputPsbt,
        transactionId: model.txId,
      );
      await local.storeSender(model);
      when(
        () => transactions.transactionsPresence(
          walletId: any(named: 'walletId'),
          transactions: any(named: 'transactions'),
          refresh: any(named: 'refresh'),
        ),
      ).thenThrow(Exception('offline'));
      await engine.resumePayjoinsOnStartup();
      await expectReserved();
      stubPresence((_) => false);
      await engine.resumePayjoinsOnStartup();
      expect(attempts, 0);
      expect(broadcasts, 0);
      await expectReleased();
    });
  });

  group('a retried sender', () {
    // A second proposal for the same payment, on a payjoin of its own.
    const retriedProposalPsbt =
        'cHNidP8BAFICAAAAARERERERERERERERERERERERERERERERERERERERERERAAAAAAD9////'
        'AZCGAQAAAAAAFgAUIiIiIiIiIiIiIiIiIiIiIiIiIiIAAAAAAAEBH2iHAQAAAAAAFgAUMzMz'
        'MzMzMzMzMzMzMzMzMzMzMzMAAA==';
    late StreamController<void> walletEvents;
    late String supersededTxId;
    late String retriedTxId;

    /// Strands a sender on [oneInputPsbt], resumes it so its payjoin is
    /// watched, then retries the payment under the same id.
    Future<PayjoinSenderModel> strandAndRetry() async {
      supersededTxId = const TestPayjoinCodec().decodePsbt(oneInputPsbt).txid;
      retriedTxId = const TestPayjoinCodec()
          .decodePsbt(retriedProposalPsbt)
          .txid;
      final stranded = expiredSender(proposalPsbt: oneInputPsbt);
      await local.storeSender(stranded.copyWith(isExpired: true, txId: null));
      walletEvents = StreamController<void>.broadcast();
      addTearDown(walletEvents.close);
      when(() => transactions.watchWallet(any()))
          .thenAnswer((_) => walletEvents.stream);
      await engine.resumePayjoinsOnStartup();

      final retried = sender().copyWith(originalTxId: 'retried-tx');
      when(
        () => pdk.createSender(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          request: any(named: 'request'),
          originalPsbt: any(named: 'originalPsbt'),
          networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
          amountSat: any(named: 'amountSat'),
          expireAfterSec: any(named: 'expireAfterSec'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      ).thenAnswer((inv) async {
        final persist =
            inv.namedArguments[#persistBeforePost]
                as Future<void> Function(PayjoinSenderModel);
        await persist(retried);
        return retried;
      });
      await engine.createPayjoinSender(
        walletId: retried.walletId,
        network: BitcoinNetwork.testnet,
        bip21: retried.id,
        originalPsbt: retried.originalPsbt,
        amountSat: retried.amountSat,
        networkFeesSatPerVb: 1,
      );
      return retried;
    }

    void onlyVisible(String txId) => stubPresence((txid) => txid == txId);

    Future<PayjoinSenderModel?> completedRow(PayjoinSenderModel model) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      PayjoinSenderModel? row;
      while (DateTime.now().isBefore(deadline)) {
        row = await local.fetchSender(network: model.network, uri: model.id);
        if (row?.isCompleted == true) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      return row;
    }

    test('watches its own payjoin alongside the superseded one', () async {
      // The retried payjoin reaches the network but our client sees an error,
      //  and the wallet has not synced it yet, so the session stays paused. Its own
      //  payjoin watcher must still be armed despite the superseded one.
      final retried = await strandAndRetry();
      await local.recordSenderProposal(
        retried.copyWith(proposalPsbt: retriedProposalPsbt, txId: retriedTxId),
      );
      when(
        () => wallet.signPsbt(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async => 'c2lnbmVk');
      when(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: any(named: 'network'),
          psbt: any(named: 'psbt'),
        ),
      ).thenThrow(StateError('connection reset after send'));
      await engine.resumePayjoinsOnStartup();
      expect(
        (await local.fetchSender(
          network: retried.network,
          uri: retried.id,
        ))?.isExpired,
        isFalse,
      );
      expect(
        engine.proposalSpendFailure(network: retried.network, id: retried.id),
        isA<PayjoinSpendBlockedFailure>(),
      );

      onlyVisible(retriedTxId);
      walletEvents.add(null);

      final row = await completedRow(retried);
      expect(row?.isCompleted, isTrue);
      expect(row?.txId, retriedTxId);
    });

    test('records the payjoin actually seen, not its own proposal', () async {
      // The retried session already holds its new proposal's txid when the
      //  superseded payjoin lands: the row must name the transaction that is
      //  on the network.
      final retried = await strandAndRetry();
      await local.recordSenderProposal(
        retried.copyWith(proposalPsbt: retriedProposalPsbt, txId: retriedTxId),
      );

      onlyVisible(supersededTxId);
      walletEvents.add(null);

      final row = await completedRow(retried);
      expect(row?.isCompleted, isTrue);
      expect(row?.txId, supersededTxId);
    });
  });

  test('a payjoin broadcast that errors after reaching the network completes '
      'the sender without the original fallback', () async {
    // Only the sender can sign its own inputs, so a payjoin already on the
    //  network while our broadcast reports an error is our own broadcast that
    //  got through (a dropped Tor circuit, an Electrum timeout). The original
    //  can only be a losing conflict then, and the session must not expire.
    final payjoinTxId = const TestPayjoinCodec().decodePsbt(oneInputPsbt).txid;
    final live = sender().copyWith(
      proposalPsbt: oneInputPsbt,
      txId: payjoinTxId,
    );
    await local.storeSender(live);

    when(
      () => wallet.signPsbt(
        walletId: any(named: 'walletId'),
        network: any(named: 'network'),
        psbt: any(named: 'psbt'),
      ),
    ).thenAnswer((_) async => 'c2lnbmVk');
    when(
      () => blockchain.broadcastPsbt(
        walletId: any(named: 'walletId'),
        sessionId: any(named: 'sessionId'),
        network: any(named: 'network'),
        psbt: any(named: 'psbt'),
      ),
    ).thenThrow(StateError('connection reset after send'));
    when(
      () => labels.labelTransaction(
        walletId: any(named: 'walletId'),
        transactionId: any(named: 'transactionId'),
      ),
    ).thenAnswer((_) async {});
    stubPresence((txid) => txid == payjoinTxId);

    await engine.resumePayjoinsOnStartup();

    final row = await local.fetchSender(network: live.network, uri: live.id);
    expect(row?.isCompleted, isTrue);
    expect(row?.isExpired, isFalse);
    expect(row?.txId, payjoinTxId);
    verifyNever(
      () => blockchain.broadcastPsbt(
        walletId: any(named: 'walletId'),
        sessionId: any(named: 'sessionId'),
        network: any(named: 'network'),
        psbt: live.originalPsbt,
      ),
    );
  });

  test(
    'disabling continues with later receivers after one settlement fails',
    () async {
      final failing = receiver(
        id: 'failing',
        originalTransaction: Uint8List.fromList([1, 2, 3]),
        originalTransactionId: 'failing-original',
      );
      final idle = receiver(id: 'idle-after-failure');
      await local.storeReceiver(failing);
      await local.storeReceiver(idle);
      engine.fallbackRetryDelay = Duration.zero;
      when(() => pdk.declineReceiverSession(failing)).thenReturn('[]');
      when(
        () => blockchain.broadcastTransaction(
          network: BitcoinNetwork.testnet,
          transaction: any(named: 'transaction'),
        ),
      ).thenThrow(StateError('electrum unavailable'));

      final disabled = await policy.setActionEnabled(
        PayjoinAction.receive,
        enabled: false,
      );
      await expectLater(
        engine.settleReceiversNotPermittedBy(disabled),
        throwsStateError,
      );

      expect(
        await local.fetchReceiver(network: idle.network, id: idle.id),
        isNull,
        reason: 'one failed receiver must not abort the rest of the sweep',
      );
      verify(
        () => blockchain.broadcastTransaction(
          network: BitcoinNetwork.testnet,
          transaction: any(named: 'transaction'),
        ),
      ).called(3);
    },
  );

  group('audit reproducers (H1, H2)', () {
    test(
      'manual fallback broadcasts the persisted entity, not the caller copy',
      () async {
        // The persisted row is the fresh session — e.g. after an
        // expired-sender retry swapped in a new original PSBT.
        final fresh = sender(
          originalPsbt: oneInputPsbt,
          originalTxId: psbtTxId(oneInputPsbt),
        );
        await local.storeSender(fresh);
        when(
          () => blockchain.broadcastPsbt(
            walletId: any(named: 'walletId'),
            sessionId: any(named: 'sessionId'),
            network: any(named: 'network'),
            psbt: any(named: 'psbt'),
          ),
        ).thenAnswer((_) async {});

        // The caller holds a STALE snapshot of the same session: same id,
        // but the superseded original PSBT.
        final stale = (fresh.toEntity() as internal.PayjoinSender).copyWith(
          originalPsbt: 'b2xkc3RhbGU=',
        );

        await engine.tryBroadcastOriginalTransaction(stale);

        final captured = verify(
          () => blockchain.broadcastPsbt(
            walletId: any(named: 'walletId'),
            sessionId: any(named: 'sessionId'),
            network: any(named: 'network'),
            psbt: captureAny(named: 'psbt'),
          ),
        ).captured;
        expect(
          captured.single,
          fresh.originalPsbt,
          reason:
              'broadcasting the caller\'s stale entity sends the SUPERSEDED '
              'original while the fresh session gets marked aborted against '
              'it — old and new need not conflict, so both can confirm',
        );
      },
    );

    test('a retried sender watches its own new original transaction', () async {
      // First attempt: a live sender, whose fallback watcher arms on its
      // original txid at creation.
      final first = sender();
      when(
        () => pdk.createSender(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          request: any(named: 'request'),
          originalPsbt: any(named: 'originalPsbt'),
          networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
          amountSat: any(named: 'amountSat'),
          expireAfterSec: any(named: 'expireAfterSec'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      ).thenAnswer((inv) async {
        // Mirror the real datasource: the write-ahead persist runs before
        // the (mocked) directory publication.
        final persist =
            inv.namedArguments[#persistBeforePost]
                as Future<void> Function(PayjoinSenderModel);
        await persist(first);
        return first;
      });
      final walletEvents = StreamController<void>.broadcast();
      addTearDown(walletEvents.close);
      when(() => transactions.watchWallet(any()))
          .thenAnswer((_) => walletEvents.stream);

      await engine.createPayjoinSender(
        walletId: first.walletId,
        network: BitcoinNetwork.testnet,
        bip21: first.id,
        originalPsbt: first.originalPsbt,
        amountSat: first.amountSat,
        networkFeesSatPerVb: 1,
      );

      // The first attempt expires with its automatic fallback broadcast
      // having definitively failed before any delivery. Only absent network
      // evidence makes it retryable; the earlier observer stays armed.
      expect(
        await local.setSenderNetworkEvidence(first, present: false),
        isTrue,
      );
      await local.markExpired(first.copyWith(isExpired: true));

      // Retry: a NEW original PSBT, hence a NEW original txid.
      final retried = sender().copyWith(originalTxId: 'retried-tx');
      when(
        () => pdk.createSender(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          request: any(named: 'request'),
          originalPsbt: any(named: 'originalPsbt'),
          networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
          amountSat: any(named: 'amountSat'),
          expireAfterSec: any(named: 'expireAfterSec'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      ).thenAnswer((inv) async {
        final persist =
            inv.namedArguments[#persistBeforePost]
                as Future<void> Function(PayjoinSenderModel);
        await persist(retried);
        return retried;
      });

      await engine.createPayjoinSender(
        walletId: retried.walletId,
        network: BitcoinNetwork.testnet,
        bip21: retried.id,
        originalPsbt: retried.originalPsbt,
        amountSat: retried.amountSat,
        networkFeesSatPerVb: 1,
      );

      // Same id as the first attempt: starting a polled id is a no-op, so the
      // retry must replace the old poll explicitly before arming its own.
      verifyInOrder([
        () => pdk.stopPolling(network: retried.network, id: retried.id),
        () => pdk.startListeningForProposal(retried),
      ]);

      // The new original lands on-chain (the receiver broadcasts it, as
      // BIP78's fallback allows). The retried session must converge to
      // aborted — it can only do so if its OWN txid is being watched.
      stubPresence((txid) => txid == 'retried-tx');
      walletEvents.add(null);

      final deadline = DateTime.now().add(const Duration(seconds: 5));
      PayjoinSenderModel? row;
      while (DateTime.now().isBefore(deadline)) {
        row = await local.fetchSender(network: first.network, uri: first.id);
        if (row?.isAborted == true) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(
        row?.isAborted,
        isTrue,
        reason:
            'a fallback watcher deduped on the session id alone keeps '
            'watching the SUPERSEDED original and never arms the new one',
      );
    });

    test(
      'the persisted sender session state matches the returned model',
      () async {
        // The write-ahead persist stores the PRE-POST session state; the
        // datasource returns the model refreshed to the POST-POST state
        // (PollingForProposal). The engine must bring the row to that same
        // live state, or a resume replays the pre-POST state and the
        // proposal poll never advances (the stall this guards).
        final model = sender();
        when(
          () => pdk.createSender(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            request: any(named: 'request'),
            originalPsbt: any(named: 'originalPsbt'),
            networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
            amountSat: any(named: 'amountSat'),
            expireAfterSec: any(named: 'expireAfterSec'),
            persistBeforePost: any(named: 'persistBeforePost'),
          ),
        ).thenAnswer((inv) async {
          final persist =
              inv.namedArguments[#persistBeforePost]
                  as Future<void> Function(PayjoinSenderModel);
          await persist(model);
          return model;
        });

        await engine.createPayjoinSender(
          walletId: model.walletId,
          network: model.network,
          bip21: model.id,
          originalPsbt: model.originalPsbt,
          amountSat: model.amountSat,
          networkFeesSatPerVb: 1,
        );

        final persisted = await local.fetchSender(
          network: model.network,
          uri: model.id,
        );
        expect(persisted, isNotNull);
        expect(persisted!.sender, model.sender);
      },
    );
  });

  group('input reservations', () {
    test('name the session, wallet and network holding each input', () async {
      await local.storeReceiver(receiver(proposalPsbt: oneInputPsbt));
      final sender = expiredSender(
        uri: 'bitcoin:tb1qother?pj=https://payjo.in',
      );
      await local.storeSender(sender);

      final reservations = await engine.getInputReservations();

      expect(reservations, hasLength(2));
      final byRole = {for (final held in reservations) held.role: held};
      final recipient = byRole[PayjoinParty.recipient];
      expect(recipient?.sessionId, 'receiver-1');
      expect(recipient?.status, PayjoinStatus.proposed);
      final paying = byRole[PayjoinParty.sender];
      expect(paying?.sessionId, sender.id);
      expect(paying?.status, PayjoinStatus.requested);
      for (final held in reservations) {
        expect(held.outpoint, (txId: '11' * 32, vout: 0));
        expect(held.walletId, 'wallet-1');
        expect(held.network, BitcoinNetwork.testnet);
      }
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        [for (final held in reservations) held.outpoint],
      );
    });

    test('a receiver without a proposal holds nothing yet', () async {
      await local.storeReceiver(receiver());

      expect(await engine.getInputReservations(), isEmpty);
    });

    test('expiry releases a receiver proposal reservation', () async {
      // Extract the unsigned transaction from the fixture's PSBT global
      // map, then make the sender's original spend a different input.
      final original = base64Decode(oneInputPsbt).sublist(8, 90)
        ..fillRange(5, 37, 0x22);
      final model = receiver(
        originalTransaction: original,
        originalTransactionId: bodyTxId(original),
        proposalPsbt: oneInputPsbt,
        transactionId: psbtTxId(oneInputPsbt),
      ).copyWith(createdAt: 0);
      await local.storeReceiver(model);

      expect(await engine.getInputReservations(), isEmpty);
      await engine.resumePayjoinsOnStartup();

      expect(
        (await local.fetchReceiver(
          network: model.network,
          id: model.id,
        ))?.isExpired,
        isTrue,
      );
      expect(await engine.getInputReservations(), isEmpty);
    });

    test('restart falls back for an expired unacknowledged proposal', () async {
      final original = Uint8List.fromList([1, 2, 3]);
      final model = receiver(
        originalTransaction: original,
        originalTransactionId: 'original-tx',
        proposalPsbt: oneInputPsbt,
        transactionId: psbtTxId(oneInputPsbt),
      ).copyWith(createdAt: 0);
      await local.storeReceiver(model);
      when(() => pdk.receiverProposalNeedsFallback(model)).thenReturn(true);
      when(
        () => blockchain.broadcastTransaction(
          network: BitcoinNetwork.testnet,
          transaction: original,
        ),
      ).thenAnswer((_) async {});

      await engine.resumePayjoinsOnStartup();

      verify(
        () => blockchain.broadcastTransaction(
          network: BitcoinNetwork.testnet,
          transaction: original,
        ),
      ).called(1);
      expect(
        (await local.fetchReceiver(
          network: model.network,
          id: model.id,
        ))?.isAborted,
        isTrue,
      );
      expect(await engine.getInputReservations(), isEmpty);
    });

    test('an undecodable session is a failure, never no reservation', () async {
      await local.storeSender(sender());

      expect(engine.getInputReservations(), throwsFormatException);
    });
  });

  group('network isolation', () {
    PayjoinReceiverModel receiverOn(
      BitcoinNetwork network, {
      String id = 'shared',
    }) => PayjoinModel.receiver(
      id: id,
      address: 'address-${network.persistenceCode}',
      network: network,
      receiver: '[]',
      walletId: 'wallet-1',
      pjUri: 'bitcoin:${network.persistenceCode}?pj=https://payjo.in/$id',
      maxFeeRateSatPerVb: BigInt.from(10000),
      createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      expireAfterSec: 3600,
      amountSat: 50000,
    ) as PayjoinReceiverModel;

    const networks = [
      BitcoinNetwork.mainnet,
      BitcoinNetwork.testnet,
      BitcoinNetwork.regtest,
    ];

    test('one id lives on three networks at once', () async {
      for (final network in networks) {
        await local.storeReceiver(receiverOn(network));
      }

      for (final network in networks) {
        final stored = await local.fetchReceiver(
          network: network,
          id: 'shared',
        );
        expect(stored?.network, network);
        expect(stored?.address, 'address-${network.persistenceCode}');
      }
      final all = await engine.getPayjoins();
      expect(all.map((session) => session.network), networks);
      for (final network in networks) {
        final scoped = await engine.getPayjoins(network: network);
        expect(scoped.single.network, network);
      }
    });

    test('a write on one network never touches another', () async {
      for (final network in networks) {
        await local.storeReceiver(receiverOn(network));
      }

      final mainnet = await local.fetchReceiver(
        network: BitcoinNetwork.mainnet,
        id: 'shared',
      );
      if (mainnet == null) fail('The mainnet receiver must exist');
      expect(await local.markCompleted(mainnet), isTrue);

      final completed = await local.fetchAll();
      for (final row in completed) {
        expect(
          row.isCompleted,
          row.network == BitcoinNetwork.mainnet,
          reason: 'only the mainnet session was completed',
        );
      }
    });

    test('a reservation freezes only the network that holds it', () async {
      // The same txid/vout exists on both chains as soon as a transaction is
      // replayed: each network's coin selection must only see the sessions
      // stored on that network.
      await local.storeReceiver(
        receiverOn(
          BitcoinNetwork.mainnet,
          id: 'mainnet-session',
        ).copyWith(proposalPsbt: oneInputPsbt),
      );
      await local.storeReceiver(
        receiverOn(
          BitcoinNetwork.testnet,
          id: 'testnet-session',
        ).copyWith(proposalPsbt: secondInputPsbt),
      );

      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.mainnet,
        ),
        [(txId: '11' * 32, vout: 0)],
      );
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.testnet,
        ),
        [(txId: '22' * 32, vout: 0)],
      );
      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.regtest,
        ),
        isEmpty,
      );
    });

    test('the same outpoint is not frozen on another network', () async {
      await local.storeReceiver(
        receiverOn(
          BitcoinNetwork.mainnet,
          id: 'mainnet-session',
        ).copyWith(proposalPsbt: oneInputPsbt),
      );

      expect(
        await engine.getUtxosFrozenByOngoingPayjoins(
          network: BitcoinNetwork.mainnet,
        ),
        [(txId: '11' * 32, vout: 0)],
      );
      for (final other in [BitcoinNetwork.testnet, BitcoinNetwork.regtest]) {
        expect(
          await engine.getUtxosFrozenByOngoingPayjoins(network: other),
          isEmpty,
          reason: 'a mainnet session holds nothing on $other',
        );
      }
    });

    test('a proposal ignores another network\'s reservation', () async {
      final model = receiverOn(BitcoinNetwork.testnet, id: 'receiver-1');
      final proposal = model.copyWith(
        proposalPsbt: oneInputPsbt,
        txId: psbtTxId(oneInputPsbt),
      );
      // A mainnet session holds the very outpoint the testnet wallet will
      // spend: only a reservation of the session's own network may hide it.
      await local.storeReceiver(
        receiverOn(
          BitcoinNetwork.mainnet,
          id: 'mainnet-holder',
        ).copyWith(proposalPsbt: oneInputPsbt),
      );
      await local.storeReceiver(model);
      registerFallbackValue(model);
      registerFallbackValue(<PayjoinInputPairModel>[]);
      registerFallbackValue((Outpoint _) => true);
      registerFallbackValue((Uint8List _) => true);
      registerFallbackValue((String psbt) => psbt);
      when(
        () => wallet.spendableUtxos(
          walletId: model.walletId,
          network: BitcoinNetwork.testnet,
        ),
      ).thenAnswer(
        (_) async => _candidates([
          PayjoinUtxo(
            outpoint: (txId: '11' * 32, vout: 0),
            value: Sats.fromInt(100000),
            scriptPubkey: Uint8List.fromList([0, 20]),
            confirmed: true,
          ),
        ]),
      );
      when(
        () => wallet.captureOwnership(
          walletId: model.walletId,
          network: BitcoinNetwork.testnet,
        ),
      ).thenAnswer(
        (_) async => PayjoinWalletOwnership(
          witness: _walletWitness,
          ownsScript: (_) => true,
          ownsOutpoint: (_) => true,
        ),
      );
      when(
        () => pdk.proposePayjoin(
          receiverModel: any(named: 'receiverModel'),
          ownsOutpoint: any(named: 'ownsOutpoint'),
          hasReceiverOutput: any(named: 'hasReceiverOutput'),
          inputPairs: any(named: 'inputPairs'),
          signPsbt: any(named: 'signPsbt'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      ).thenAnswer((invocation) async {
        final persist =
            invocation.namedArguments[#persistBeforePost]
                as Future<void> Function(PayjoinReceiverModel);
        await persist(proposal);
        return proposal;
      });

      requests.add(
        model.copyWith(
          originalTxBytes: originalBody,
          originalTxId: bodyTxId(originalBody),
        ),
      );
      await settle();

      verify(
        () => pdk.proposePayjoin(
          receiverModel: any(named: 'receiverModel'),
          ownsOutpoint: any(named: 'ownsOutpoint'),
          hasReceiverOutput: any(named: 'hasReceiverOutput'),
          inputPairs: any(named: 'inputPairs'),
          signPsbt: any(named: 'signPsbt'),
          persistBeforePost: any(named: 'persistBeforePost'),
        ),
      ).called(1);
      final proposed = await engine.getPayjoinById(model.id);
      expect(proposed?.status, internal.PayjoinStatus.proposed);
    });

    test('deleting an idle receiver keeps the other networks', () async {
      for (final network in networks) {
        await local.storeReceiver(receiverOn(network));
      }

      expect(
        await local.deleteIdleReceiver(
          network: BitcoinNetwork.testnet,
          id: 'shared',
        ),
        isTrue,
      );
      expect(
        await local.fetchReceiver(
          network: BitcoinNetwork.testnet,
          id: 'shared',
        ),
        isNull,
      );
      for (final network in [BitcoinNetwork.mainnet, BitcoinNetwork.regtest]) {
        expect(
          await local.fetchReceiver(network: network, id: 'shared'),
          isNotNull,
        );
      }
    });

    test('an id-only lookup refuses an ambiguous session', () async {
      await local.storeReceiver(receiverOn(BitcoinNetwork.mainnet));
      await local.storeReceiver(receiverOn(BitcoinNetwork.regtest));

      await expectLater(
        engine.getPayjoinById('shared'),
        throwsA(
          isA<PayjoinEngineException>().having(
            (error) => error.message,
            'message',
            contains('ambiguous across networks'),
          ),
        ),
      );
      await expectLater(
        engine.cancelReceiver('shared'),
        throwsA(isA<PayjoinEngineException>()),
      );

      await local.deleteIdleReceiver(
        network: BitcoinNetwork.regtest,
        id: 'shared',
      );
      final resolved = await engine.getPayjoinById('shared');
      expect(resolved?.network, BitcoinNetwork.mainnet);
    });

    test('a resume acts on each session\'s own network', () async {
      // The same payment request on two networks: the ids collide, only the
      // stored network decides where each session's expiry is handled.
      for (final network in [BitcoinNetwork.mainnet, BitcoinNetwork.regtest]) {
        await local.storeSender(
          (PayjoinModel.sender(
            uri: 'bitcoin:shared?pj=https://payjo.in',
            network: network,
            sender: '[]',
            walletId: 'wallet-1',
            originalPsbt: oneInputPsbt,
            originalTxId: psbtTxId(oneInputPsbt),
            amountSat: 50000,
            createdAt: 0,
            expireAfterSec: 300,
          ) as PayjoinSenderModel),
        );
      }

      await engine.resumePayjoinsOnStartup();
      await settle();

      // Each row's fallback went out on the network that row names, and
      // nowhere else.
      for (final network in [BitcoinNetwork.mainnet, BitcoinNetwork.regtest]) {
        verify(
          () => blockchain.broadcastPsbt(
            walletId: 'wallet-1',
            sessionId: 'bitcoin:shared?pj=https://payjo.in',
            network: network,
            psbt: any(named: 'psbt'),
          ),
        ).called(1);
      }
      verifyNever(
        () => blockchain.broadcastPsbt(
          walletId: any(named: 'walletId'),
          sessionId: any(named: 'sessionId'),
          network: BitcoinNetwork.testnet,
          psbt: any(named: 'psbt'),
        ),
      );
    });
  });
}
