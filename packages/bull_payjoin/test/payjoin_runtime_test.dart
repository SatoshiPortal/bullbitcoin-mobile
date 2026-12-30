import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_payjoin/src/data/local_payjoin_datasource.dart';
import 'package:bull_payjoin/src/data/payjoin_database.dart';
import 'package:bull_payjoin/src/data/payjoin_model.dart';
import 'package:bull_payjoin/src/data/payjoin_policy_store.dart';
import 'package:bull_payjoin/src/engine/payjoin_runtime.dart';
import 'package:bull_payjoin/src/engine/pdk_payjoin_datasource.dart';
import 'package:bull_payjoin/testing.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:payjoin/payjoin.dart' show OhttpKeys;
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import 'support/test_codec.dart';
import 'support/regtest_transport_fixture.dart';

base class _WalletPort implements PayjoinWalletPort {
  @override
  Future<PayjoinWalletOwnership> captureOwnership({
    required String walletId,
    required BitcoinNetwork network,
  }) async => PayjoinWalletOwnership(
    witness: 'test wallet state',
    ownsScript: (_) => false,
    ownsOutpoint: (_) => false,
  );

  @override
  Future<String> signPsbt({
    required String walletId,
    required BitcoinNetwork network,
    required String psbt,
    Object? witness,
  }) async => psbt;

  @override
  Future<PayjoinWalletCandidates> spendableUtxos({
    required String walletId,
    required BitcoinNetwork network,
  }) async => const (coins: <PayjoinUtxo>[], witness: 'test wallet state');
}

final class _BlockchainPort implements PayjoinBlockchainPort {
  @override
  Future<void> broadcastPsbt({
    required String walletId,
    required String sessionId,
    required BitcoinNetwork network,
    required String psbt,
  }) async {}

  @override
  Future<void> broadcastTransaction({
    required BitcoinNetwork network,
    required Uint8List transaction,
  }) async {}
}

final class _TransactionPort implements PayjoinTransactionPort {
  final bool offline;

  _TransactionPort({this.offline = false});

  @override
  Future<bool> protectObservedSpend({
    required String walletId,
    required String transactionId,
  }) async => true;

  @override
  Future<Map<String, bool?>> transactionsPresence({
    required String walletId,
    required List<PayjoinTransaction> transactions,
    bool refresh = false,
  }) async => {
    for (final transaction in transactions)
      transaction.txid: offline ? throw StateError('offline') : false,
  };

  @override
  Future<void> refreshWallet(String walletId) async {}

  @override
  Stream<void> watchWallet(String walletId) => const Stream.empty();
}

final class _FeesPort implements PayjoinFeesPort {
  @override
  Future<FeeRate> fastestFeeRate({required BitcoinNetwork network}) async =>
      FeeRate(10);
}

final class _LabelsPort implements PayjoinLabelsPort {
  @override
  Future<void> labelTransaction({
    required String walletId,
    required String transactionId,
  }) async {}
}

final class _LegacyData implements PayjoinLegacyDataPort {
  const _LegacyData();

  @override
  Future<PayjoinLegacySnapshot> readSnapshot() async =>
      const PayjoinLegacySnapshot(
        sourceSchemaVersion: 14,
        senders: [],
        receivers: [],
      );
}

final class _BusyWalletPort extends _WalletPort {
  @override
  Future<String> signPsbt({
    required String walletId,
    required BitcoinNetwork network,
    required String psbt,
    Object? witness,
  }) async => throw const PayjoinSpendBlockedException(busy: true);
}

final class _LogPort implements PayjoinLogPort {
  final List<PayjoinLogEvent> events = [];

  @override
  void write(PayjoinLogEvent event) => events.add(event);
}

final class _CountingLegacy implements PayjoinLegacyDataPort {
  int reads = 0;
  @override
  Future<PayjoinLegacySnapshot> readSnapshot() async {
    reads++;
    return const PayjoinLegacySnapshot(
      sourceSchemaVersion: 14,
      senders: [],
      receivers: [],
    );
  }
}

final class _SigningWallet extends _WalletPort {
  int signs = 0;
  final entered = Completer<void>();
  Completer<void>? hold;

  @override
  Future<String> signPsbt({
    required String walletId,
    required BitcoinNetwork network,
    required String psbt,
    Object? witness,
  }) async {
    signs++;
    if (!entered.isCompleted) entered.complete();
    await hold?.future;
    return psbt;
  }
}

/// Explicit services without a local host carry no Payjoin fixture transport.
RegtestProfile? _explicitProfile() => RegtestProfile.forNetwork(
  NetworkEnv.regtest,
  host: '',
  defines: const {
    'BULL_REGTEST_ELECTRUM_BITCOIN': 'ssl://electrum.example:443',
    'BULL_REGTEST_ELECTRUM_LIQUID': 'ssl://electrum.example:8443',
    'BULL_REGTEST_ESPLORA_BITCOIN': 'https://esplora.example',
    'BULL_REGTEST_ESPLORA_LIQUID': 'https://liquid.example',
    'BULL_REGTEST_BOLTZ_API': 'https://boltz.example/v2',
    'BULL_REGTEST_BOLTZ_WS': 'wss://boltz.example/v2/ws',
    'BULL_REGTEST_RECOVERBULL': 'http://keyserver.onion',
  },
);

final class _GatedFees extends _FeesPort {
  final gate = Completer<void>();
  bool started = false;

  @override
  Future<FeeRate> fastestFeeRate({required BitcoinNetwork network}) async {
    started = true;
    await gate.future;
    return FeeRate(10);
  }
}

// Public OHTTP key configuration from payjoin-test-utils.
const _ohttpKeyConfig =
    'AQAWBFJz2qj2TN+Ajx6UA5gJ9kf8Icposr0x5zCpxX3zaISy54JuL6GtK58jiBV2WqZ7H1bMcsZpg0BpiYaHgO5Zmx8ABAABAAM=';

OhttpKeys _ohttpKeys() =>
    OhttpKeys.decode(bytes: base64Decode(_ohttpKeyConfig));

/// Holds key discovery open and records the directories it was asked for, so a
/// test can see when discovery started and decide when and how it answers.
final class _GatedDiscovery {
  final List<String> directories = [];
  final gate = Completer<OhttpKeys>();

  bool get started => directories.isNotEmpty;

  OhttpKeysFetcher get fetcher =>
      ({required ohttpRelayUrl, required directoryUrl, required timeout}) {
        directories.add(directoryUrl);
        return gate.future;
      };
}

/// A discovery that reaches no directory, as an offline device's would.
OhttpKeysFetcher _unreachableDiscovery() =>
    ({required ohttpRelayUrl, required directoryUrl, required timeout}) async {
      throw const SocketException('no directory');
    };

void main() {
  // These tests read a created session's row through a second connection.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory directory;
  late RegtestTlsFixture fixture;
  setUpAll(() async {
    fixture = await RegtestTlsFixture.create();
  });
  tearDownAll(() => fixture.dispose());

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('payjoin-runtime-');
  });

  tearDown(() => directory.delete(recursive: true));

  Future<Result<PayjoinLifecycle, PayjoinFailure>> open({
    PayjoinLogPort? log,
    bool offline = false,
    PayjoinWalletPort? wallet,
    PayjoinFeesPort? fees,
    PayjoinRegtestProfile? profile,
    RegtestProfile? host,
    PayjoinLegacyDataPort? legacy,
    OhttpKeysFetcher? ohttpKeysFetcher,
  }) {
    return openPayjoinForTesting(
      regtestProfile: profile,
      buildRegtestProfile: host,
      ohttpKeysFetcher: ohttpKeysFetcher,
      codec: const TestPayjoinCodec(),
      databasePath: '${directory.path}/payjoin.sqlite',
      wallet: wallet ?? _WalletPort(),
      blockchain: _BlockchainPort(),
      fees: fees ?? _FeesPort(),
      transactions: _TransactionPort(offline: offline),
      labels: _LabelsPort(),
      legacyData: legacy ?? const _LegacyData(),
      log: log ?? _LogPort(),
    );
  }

  test(
    'a regtest build reads and keeps the same store as production',
    () async {
      final production = switch (await open()) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      await production.dispose();
      final path = File('${directory.path}/payjoin.sqlite');
      final database = openPayjoinDatabaseForTesting(path.path);
      final model = PayjoinReceiverModel(
        id: 'production-receiver',
        address: 'tb1qproduction',
        network: BitcoinNetwork.mainnet,
        receiver: '[]',
        walletId: 'production-wallet',
        pjUri: 'bitcoin:tb1qproduction?pj=https://payjo.in/production',
        maxFeeRateSatPerVb: BigInt.from(100),
        createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        expireAfterSec: 3600,
      );
      await LocalPayjoinDatasource(db: database).storeReceiver(model);
      await database.close();

      final legacy = _CountingLegacy();
      final regtestBuild = switch (await open(
        profile: fixture.profile,
        legacy: legacy,
      )) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      try {
        // The first open already imported and recorded its receipt, so this
        // regtest build reads the same file instead of migrating it again.
        expect(legacy.reads, 0);
        final mainnet = switch (await regtestBuild.payjoin.sessions.list(
          PayjoinSessionFilter(network: BitcoinNetwork.mainnet),
        )) {
          Ok(:final value) => value,
          Err(:final failure) => throw failure,
        };
        expect(mainnet.single.id, 'production-receiver');
        final regtest = await regtestBuild.payjoin.sessions.list(
          PayjoinSessionFilter(network: BitcoinNetwork.regtest),
        );
        expect(
          (regtest as Ok<List<PayjoinSession>, PayjoinFailure>).value,
          isEmpty,
        );
      } finally {
        await regtestBuild.dispose();
      }
      expect(
        await File('${directory.path}/payjoin-regtest.sqlite').exists(),
        isFalse,
        reason: 'a regtest build no longer gets a store of its own',
      );
    },
  );

  test('reopened regtest sessions retain their concrete network', () async {
    final initial = switch (await open(profile: fixture.profile)) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    await initial.dispose();
    final database = openPayjoinDatabaseForTesting(
      '${directory.path}/payjoin.sqlite',
    );
    final model = PayjoinSenderModel(
      uri: 'bitcoin:bcrt1fixture?pj=https://localhost:8040/fixture',
      network: BitcoinNetwork.regtest,
      sender: '[]',
      walletId: 'regtest-wallet',
      originalPsbt: 'unused',
      originalTxId: 'original',
      amountSat: 10000,
      createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      expireAfterSec: 3600,
    );
    await LocalPayjoinDatasource(db: database).storeSender(model);
    await database.close();
    final lifecycle = switch (await open(profile: fixture.profile)) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    try {
      final sessions = switch (await lifecycle.payjoin.sessions.list(
        PayjoinSessionFilter(network: BitcoinNetwork.regtest),
      )) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      expect(sessions, hasLength(1));
      expect(sessions.single.network, BitcoinNetwork.regtest);
      for (final network in [BitcoinNetwork.mainnet, BitcoinNetwork.testnet]) {
        final result = await lifecycle.payjoin.sessions.list(
          PayjoinSessionFilter(network: network),
        );
        expect(
          (result as Ok<List<PayjoinSession>, PayjoinFailure>).value,
          isEmpty,
        );
      }
    } finally {
      await lifecycle.dispose();
    }
  });

  test(
    'explicit regtest services without a host leave other networks available',
    () async {
      final log = _LogPort();
      final runtime = switch (await open(host: _explicitProfile(), log: log)) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      addTearDown(runtime.dispose);

      // The explicit profile has no local Payjoin host, which says nothing
      // about the production directories this build still serves.
      final mainnet = await runtime.payjoin.receiver.start(
        StartPayjoinReceiver(
          walletId: 'wallet',
          network: BitcoinNetwork.mainnet,
          address: 'bc1qfixture',
        ),
      );
      expect(
        (mainnet as Err<PayjoinReceiverSession, PayjoinFailure>).failure,
        isNot(isA<PayjoinUnavailableFailure>()),
        reason: 'mainnet is not refused because regtest cannot reach its stack',
      );
      final testnet = await runtime.payjoin.sender.start(
        StartPayjoinSender(
          walletId: 'wallet',
          network: BitcoinNetwork.testnet,
          bip21Uri: 'bitcoin:tb1qnopayjoinendpoint?amount=0.001',
          unsignedOriginalPsbt: 'cHNidP8=',
          amount: Sats.fromInt(100000),
          feeRate: FeeRate(2),
        ),
      );
      // A request without a Payjoin endpoint is invalid input, not a rejection from the server.
      expect(
        (testnet as Err<PayjoinSenderSession, PayjoinFailure>).failure,
        isA<PayjoinInvalidInputFailure>(),
        reason: 'the engine answered for testnet, not the regtest stack',
      );
      // Both operations reached the engine, which recorded why they failed.
      expect(
        log.events.where(
          (event) => event.code == PayjoinLogCode.sessionStartFailed,
        ),
        hasLength(2),
      );
    },
  );

  test(
    'the built-in regtest is asked for its keys through its own relay',
    () async {
      final asked = <(String, String)>[];
      final runtime = switch (await open(
        host: RegtestProfile.fromBuildEnvironment(),
        ohttpKeysFetcher:
            ({
              required ohttpRelayUrl,
              required directoryUrl,
              required timeout,
            }) async {
              asked.add((ohttpRelayUrl, directoryUrl));
              throw const FormatException('no keys in this test');
            },
      )) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      addTearDown(runtime.dispose);

      expect(
        await runtime.payjoin.policy.setActionEnabled(
          PayjoinAction.receive,
          enabled: true,
        ),
        isA<Ok>(),
      );
      final receiver = await runtime.payjoin.receiver.start(
        StartPayjoinReceiver(
          walletId: 'wallet',
          network: BitcoinNetwork.regtest,
          address: 'bcrt1fixture',
        ),
      );

      expect(
        (receiver as Err<PayjoinReceiverSession, PayjoinFailure>).failure,
        isNot(isA<PayjoinUnavailableFailure>()),
      );
      expect(asked, isNotEmpty);
      expect(asked.toSet(), {
        (
          'https://payjoin-relay.regtest.bull-wallet.com:8041',
          'https://payjoin.regtest.bull-wallet.com',
        ),
      });
    },
  );

  test(
    'a profile without a local host refuses regtest operations, not the store',
    () async {
      final production = File('${directory.path}/payjoin.sqlite');
      final legacy = _CountingLegacy();
      final runtime = switch (await open(
        host: _explicitProfile(),
        legacy: legacy,
      )) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      addTearDown(runtime.dispose);
      // Only the operations that need the transport the stack does not serve
      // are refused, both roles included.
      final receiver = await runtime.payjoin.receiver.start(
        StartPayjoinReceiver(
          walletId: 'wallet',
          network: BitcoinNetwork.regtest,
          address: 'bcrt1fixture',
        ),
      );
      expect(
        (receiver as Err<PayjoinReceiverSession, PayjoinFailure>).failure,
        isA<PayjoinUnavailableFailure>().having(
          (failure) => failure.logMessage,
          'message',
          'Payjoin is unavailable without a local regtest stack',
        ),
      );
      final sender = await runtime.payjoin.sender.start(
        StartPayjoinSender(
          walletId: 'wallet',
          network: BitcoinNetwork.regtest,
          bip21Uri: 'bitcoin:bcrt1fixture?pj=https://localhost:8040/session',
          unsignedOriginalPsbt: 'cHNidP8=',
          amount: Sats.fromInt(100000),
          feeRate: FeeRate(2),
        ),
      );
      expect(
        (sender as Err<PayjoinSenderSession, PayjoinFailure>).failure,
        isA<PayjoinUnavailableFailure>(),
      );
      // Refused before its first effect: the sender wrote no session row.
      final regtest = await runtime.payjoin.sessions.list(
        PayjoinSessionFilter(network: BitcoinNetwork.regtest),
      );
      expect(
        (regtest as Ok<List<PayjoinSession>, PayjoinFailure>).value,
        isEmpty,
      );
      // The store itself opened and keeps answering; recovery is no failure.
      expect(await runtime.payjoin.sessions.inputReservations(), isA<Ok>());
      expect(await runtime.resume(), isA<Ok<void, PayjoinFailure>>());
      await runtime.dispose();
      expect(legacy.reads, 1);
      expect(await production.exists(), isTrue);
      expect(
        await File('${directory.path}/payjoin-regtest.sqlite').exists(),
        isFalse,
      );
    },
  );

  test('without usable fixture trust coin selection works and regtest operations are refused', () async {
    final production = File('${directory.path}/payjoin.sqlite');
    final legacy = _CountingLegacy();
    final runtime = switch (await open(
      host: fixture.profile.buildProfile,
      legacy: legacy,
    )) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    // Opening and recovering the store are not transport operations.
    expect(await runtime.resume(), isA<Ok<void, PayjoinFailure>>());
    final empty = await runtime.payjoin.sessions.inputReservations();
    expect(
      (empty as Ok<List<PayjoinInputReservation>, PayjoinFailure>).value,
      isEmpty,
    );
    final result = await runtime.payjoin.receiver.start(
      StartPayjoinReceiver(
        walletId: 'wallet',
        network: BitcoinNetwork.regtest,
        address: 'bcrt1fixture',
      ),
    );
    expect(
      (result as Err<PayjoinReceiverSession, PayjoinFailure>).failure,
      isA<PayjoinUnavailableFailure>(),
    );
    final sender = await runtime.payjoin.sender.start(
      StartPayjoinSender(
        walletId: 'wallet',
        network: BitcoinNetwork.regtest,
        bip21Uri: 'bitcoin:bcrt1fixture?pj=https://localhost:8040/session',
        unsignedOriginalPsbt: 'cHNidP8=',
        amount: Sats.fromInt(100000),
        feeRate: FeeRate(2),
      ),
    );
    expect(
      (sender as Err<PayjoinSenderSession, PayjoinFailure>).failure,
      isA<PayjoinUnavailableFailure>(),
    );
    await runtime.dispose();
    expect(legacy.reads, 1);
    expect(await production.exists(), isTrue);
    final database = openPayjoinDatabaseForTesting(
      '${directory.path}/payjoin.sqlite',
    );
    // Existing public synthetic PSBT: one input whose txid is 0x11 repeated.
    const psbt =
        'cHNidP8BAFICAAAAARERERERERERERERERERERERERERERERERERERERERERAAAAAAD9////'
        'AaCGAQAAAAAAFgAUIiIiIiIiIiIiIiIiIiIiIiIiIiIAAAAAAAEBH2iHAQAAAAAAFgAUMzMz'
        'MzMzMzMzMzMzMzMzMzMzMzMAAA==';
    await LocalPayjoinDatasource(db: database).storeSender(
      PayjoinSenderModel(
        uri: 'bitcoin:bcrt1fixture?pj=https://localhost:8040/session',
        network: BitcoinNetwork.regtest,
        sender: '[]',
        walletId: 'regtest-wallet',
        originalPsbt: psbt,
        originalTxId: 'original',
        amountSat: 10000,
        createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        expireAfterSec: 3600,
      ),
    );
    await database.close();
    final reopened = switch (await open(
      host: fixture.profile.buildProfile,
      legacy: legacy,
    )) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    try {
      final held = await reopened.payjoin.sessions.inputReservations();
      final reservations =
          (held as Ok<List<PayjoinInputReservation>, PayjoinFailure>).value;
      expect(reservations, hasLength(1));
      expect(reservations.single.network, BitcoinNetwork.regtest);
      expect(reservations.single.outpoint, (txId: '11' * 32, vout: 0));
      expect(
        await reopened.payjoin.sessions.reservedOutpoints(
          network: BitcoinNetwork.regtest,
        ),
        isA<Ok<Set<Outpoint>, PayjoinFailure>>(),
      );
    } finally {
      await reopened.dispose();
    }
  });

  test('watch narrows an id to the network it belongs to', () async {
    // Two rows share one id: only the stored network separates them. Both are
    // idle and expired, so a resume drops them and publishes each outcome on
    // its own network.
    final first = switch (await open()) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    await first.dispose();
    final seed = openPayjoinDatabaseForTesting(
      '${directory.path}/payjoin.sqlite',
    );
    final datasource = LocalPayjoinDatasource(db: seed);
    for (final network in [BitcoinNetwork.mainnet, BitcoinNetwork.testnet]) {
      await datasource.storeReceiver(
        PayjoinReceiverModel(
          id: 'shared',
          address: 'address-${network.persistenceCode}',
          network: network,
          receiver: '[]',
          walletId: 'wallet-1',
          pjUri: 'bitcoin:${network.persistenceCode}?pj=https://payjo.in/x',
          maxFeeRateSatPerVb: BigInt.from(100),
          createdAt: 0,
          expireAfterSec: 60,
          // An exchange order is permitted by default; receiving from another
          // user is not, and a disabled receiver is settled without an
          // outcome event.
          isTrade: true,
        ),
      );
    }
    await seed.close();

    final lifecycle = switch (await open()) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    addTearDown(lifecycle.dispose);
    final heard = <PayjoinSession>[];
    final subscription = lifecycle.payjoin.sessions
        .watch(sessionIds: {'shared'}, network: BitcoinNetwork.mainnet)
        .listen((result) {
          if (result case Ok(:final value)) heard.add(value);
        });
    addTearDown(subscription.cancel);

    expect(await lifecycle.resume(), isA<Ok<void, PayjoinFailure>>());
    await pumpEventQueue();

    expect(
      heard.map((session) => session.network),
      everyElement(BitcoinNetwork.mainnet),
    );
    expect(heard, isNotEmpty, reason: 'the mainnet outcome was published');
    final remaining = await lifecycle.payjoin.sessions.list(
      PayjoinSessionFilter(),
    );
    expect(
      (remaining as Ok<List<PayjoinSession>, PayjoinFailure>).value,
      isEmpty,
      reason: 'both idle sessions were retired, one per network',
    );
  });

  test('regtest reopening preserves the stored policy', () async {
    final first = switch (await open(profile: fixture.profile)) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    expect(
      await first.payjoin.policy.setActionEnabled(
        PayjoinAction.send,
        enabled: false,
      ),
      isA<Ok>(),
    );
    await first.dispose();
    final second = switch (await open(profile: fixture.profile)) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    try {
      final policy = await second.payjoin.policy.load();
      expect(
        (policy as Ok<PayjoinPolicy, PayjoinFailure>).value.sendEnabled,
        isFalse,
      );
    } finally {
      await second.dispose();
    }
  });

  test('a sender refused by a busy wallet says so', () async {
    final lifecycle = switch (await open(wallet: _BusyWalletPort())) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    addTearDown(lifecycle.dispose);

    final result = await lifecycle.payjoin.sender.start(
      StartPayjoinSender(
        walletId: 'wallet-1',
        network: BitcoinNetwork.testnet,
        bip21Uri: 'bitcoin:tb1qnopayjoinendpoint?amount=0.001',
        unsignedOriginalPsbt: 'cHNidP8=',
        amount: Sats.fromInt(100000),
        feeRate: FeeRate(2),
      ),
    );

    expect(
      result,
      isA<Err<PayjoinSenderSession, PayjoinFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<PayjoinSpendBlockedFailure>().having((f) => f.busy, 'busy', isTrue),
      ),
    );
  });

  test('a sender that cannot start says why in the log', () async {
    final log = _LogPort();
    final lifecycle = switch (await open(log: log)) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    addTearDown(lifecycle.dispose);

    final result = await lifecycle.payjoin.sender.start(
      StartPayjoinSender(
        walletId: 'wallet-1',
        network: BitcoinNetwork.testnet,
        bip21Uri: 'bitcoin:tb1qnopayjoinendpoint?amount=0.001',
        unsignedOriginalPsbt: 'cHNidP8=',
        amount: Sats.fromInt(100000),
        feeRate: FeeRate(2),
      ),
    );

    expect(result, isA<Err<PayjoinSenderSession, PayjoinFailure>>());
    final event = log.events.singleWhere(
      (event) => event.code == PayjoinLogCode.sessionStartFailed,
    );
    expect(event.level, PayjoinLogLevel.warning);
    expect(event.role, PayjoinLogRole.sender);
    expect(event.error, isNotNull);
  });

  group('sender request lookup', () {
    const address = '2N47mmrWXsNBvQR6k78hWJoTji57zXwNcU7';
    const alias = 'bitcoin:$address?pjos=1&pj=https://payjo.in/Path';
    const canonical = 'bitcoin:$address?pj=HTTPS://PAYJO.IN/Path';
    late PayjoinDatabase database;
    late LocalPayjoinDatasource local;
    late PayjoinLifecycle lifecycle;
    late _LogPort log;

    setUp(() async {
      database = PayjoinDatabase.forTesting(NativeDatabase.memory());
      final policy = PayjoinPolicyStore(database);
      await policy.ensureDefaults();
      local = LocalPayjoinDatasource(db: database);
      log = _LogPort();
      final opened = await openPayjoinWithStorage(
        openStorage: () async =>
            Ok((database: database, close: database.close)),
        wallet: _WalletPort(),
        blockchain: _BlockchainPort(),
        fees: _FeesPort(),
        transactions: _TransactionPort(),
        labels: _LabelsPort(),
        log: log,
        codec: const TestPayjoinCodec(),
      );
      lifecycle = switch (opened) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      addTearDown(lifecycle.dispose);
    });

    Future<void> seed(BitcoinNetwork network) => local.storeSender(
      PayjoinSenderModel(
        uri: canonical,
        network: network,
        sender: '[]',
        walletId: 'wallet-${network.name}',
        originalPsbt: 'cHNidP8=',
        originalTxId: 'original-${network.name}',
        amountSat: 50000,
        createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        expireAfterSec: 3600,
      ),
    );

    Future<Result<PayjoinSenderSession, PayjoinFailure>> start(String uri) =>
        lifecycle.payjoin.sender.start(
          StartPayjoinSender(
            walletId: 'wallet-testnet',
            network: BitcoinNetwork.testnet,
            bip21Uri: uri,
            unsignedOriginalPsbt: 'cHNidP8=',
            amount: Sats.fromInt(50000),
            feeRate: FeeRate(2),
          ),
        );

    test(
      'finds the same session by alias without changing exact byId',
      () async {
        await seed(BitcoinNetwork.testnet);
        final sessions = lifecycle.payjoin.sessions;
        final exact = switch (await sessions.byId(canonical)) {
          Ok(:final value?) => value,
          final result => fail('missing canonical row: ${result.runtimeType}'),
        };
        expect(
          await sessions.byId(alias),
          isA<Ok<PayjoinSession?, PayjoinFailure>>().having(
            (result) => result.value,
            'exact lookup of the alias',
            isNull,
          ),
        );
        expect(
          await sessions.senderByRequestUri(
            network: BitcoinNetwork.testnet,
            requestUri: alias,
          ),
          isA<Ok<PayjoinSenderSession?, PayjoinFailure>>().having(
            (result) => (
              result.value?.id,
              result.value?.network,
              result.value?.originalTxId,
            ),
            'stored identity',
            (exact.id, exact.network, exact.originalTxId),
          ),
        );
      },
    );

    test('resolves aliases within their requested network', () async {
      await seed(BitcoinNetwork.testnet);
      await seed(BitcoinNetwork.regtest);
      final sessions = lifecycle.payjoin.sessions;
      expect(
        await sessions.byId(canonical),
        isA<Err<PayjoinSession?, PayjoinFailure>>(),
      );
      for (final network in [BitcoinNetwork.testnet, BitcoinNetwork.regtest]) {
        expect(
          await sessions.senderByRequestUri(
            network: network,
            requestUri: alias,
          ),
          isA<Ok<PayjoinSenderSession?, PayjoinFailure>>().having(
            (result) => result.value?.walletId,
            'wallet on ${network.name}',
            'wallet-${network.name}',
          ),
        );
      }
    });

    test(
      'invalid requests are not found and storage errors remain failures',
      () async {
        final sessions = lifecycle.payjoin.sessions;
        await database.customStatement('DROP TABLE payjoin_senders');
        expect(
          await sessions.senderByRequestUri(
            network: BitcoinNetwork.testnet,
            requestUri: 'not a bitcoin request',
          ),
          isA<Ok<PayjoinSenderSession?, PayjoinFailure>>().having(
            (result) => result.value,
            'session',
            isNull,
          ),
        );
        expect(
          await sessions.senderByRequestUri(
            network: BitcoinNetwork.testnet,
            requestUri: alias,
          ),
          isA<Err<PayjoinSenderSession?, PayjoinFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<PayjoinStorageFailure>(),
          ),
        );
      },
    );

    test(
      'sender start maps invalid input without including the request',
      () async {
        const invalid = 'not a bitcoin request';
        expect(
          await start(invalid),
          isA<Err<PayjoinSenderSession, PayjoinFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<PayjoinInvalidInputFailure>().having(
              (failure) => failure.logMessage,
              'message',
              isNot(contains(invalid)),
            ),
          ),
        );
      },
    );

    test(
      'sender start maps a canonical duplicate to a typed transition failure',
      () async {
        await seed(BitcoinNetwork.testnet);
        expect(
          await start(alias),
          isA<Err<PayjoinSenderSession, PayjoinFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<PayjoinInvalidSessionTransitionFailure>().having(
              (failure) => failure.logMessage,
              'message',
              isNot(contains(canonical)),
            ),
          ),
        );
      },
    );
  });

  test(
    'recovered paused proposal is typed in both session reads and events',
    () async {
      final initial = switch (await open()) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      await initial.dispose();
      final database = openPayjoinDatabaseForTesting(
        '${directory.path}/payjoin.sqlite',
      );
      final model = PayjoinSenderModel(
        uri: 'bitcoin:tb1qsender?pj=https://payjo.in',
        network: BitcoinNetwork.testnet,
        sender: '[]',
        walletId: 'wallet-1',
        originalPsbt: 'cHNidP8=',
        originalTxId: 'original-tx',
        amountSat: 50000,
        createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 7200,
        expireAfterSec: 3600,
        proposalPsbt: 'cHNidP8=',
        txId: 'proposal-tx',
      );
      await LocalPayjoinDatasource(db: database).storeSender(model);
      await database.close();
      // Unknown visibility keeps an expired proposal paused, not released.
      final lifecycle = switch (await open(offline: true)) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      addTearDown(lifecycle.dispose);
      final event = lifecycle.payjoin.sessions
          .watch(sessionIds: {model.id})
          .first;
      expect(await lifecycle.resume(), isA<Ok<void, PayjoinFailure>>());
      final update = switch (await event) {
        Ok(:final value) => value as PayjoinSenderSession,
        Err(:final failure) => throw failure,
      };
      expect(update.spendFailure, isA<PayjoinSpendBlockedFailure>());
      expect(update.isOngoing, isTrue);
      expect(update.canRetryProposal, isFalse);
      final read = switch (await lifecycle.payjoin.sessions.byId(model.id)) {
        Ok(:final value) => value as PayjoinSenderSession,
        Err(:final failure) => throw failure,
      };
      expect(read.spendFailure, isA<PayjoinSpendBlockedFailure>());
      expect(
        await lifecycle.payjoin.sender.retryProposal(model.id),
        isA<Err<PayjoinSession, PayjoinFailure>>(),
      );
    },
  );

  test('opens roles over the seeded policy and disposes cleanly', () async {
    final result = await open();
    final lifecycle = switch (result) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };

    final policy = await lifecycle.payjoin.policy.load();

    // Nothing to migrate: the root settings payjoin columns only existed in
    // the unreleased schema 14, so a freshly opened payjoin database starts on
    // the defaults, receiving from users disabled.
    final loaded = switch (policy) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    final defaults = PayjoinPolicy.defaults();
    expect(loaded.receiveEnabled, defaults.receiveEnabled);
    expect(loaded.receiveEnabled, isFalse);
    expect(loaded.sendEnabled, isTrue);
    expect(loaded.buyEnabled, isTrue);
    expect(loaded.sellEnabled, isTrue);
    expect(loaded.minimumAmount.value, defaults.minimumAmount.value);
    expect(loaded.sessionLifetime, defaults.sessionLifetime);

    final invalidMinimum = await lifecycle.payjoin.policy.setMinimumAmount(
      Sats.fromInt(500),
    );
    expect(switch (invalidMinimum) {
      Ok() => null,
      Err(:final failure) => failure,
    }, isA<PayjoinInvalidInputFailure>());
    await lifecycle.dispose();
  });

  group('a lock across the first signature or publication', () {
    StartPayjoinSender senderRequest() => StartPayjoinSender(
      walletId: 'wallet-1',
      network: BitcoinNetwork.testnet,
      bip21Uri: 'bitcoin:tb1qnopayjoinendpoint?amount=0.001',
      unsignedOriginalPsbt: 'cHNidP8=',
      amount: Sats.fromInt(100000),
      feeRate: FeeRate(2),
    );

    Future<RecoverablePayjoin> wrapped({
      PayjoinWalletPort? wallet,
      PayjoinFeesPort? fees,
      OhttpKeysFetcher? ohttpKeysFetcher,
      Completer<void>? holdOpen,
    }) async {
      Future<Result<PayjoinLifecycle, PayjoinFailure>> opener() async {
        return await openPayjoinForTesting(
          ohttpKeysFetcher: ohttpKeysFetcher,
          codec: const TestPayjoinCodec(),
          databasePath: '${directory.path}/payjoin.sqlite',
          wallet: wallet ?? _WalletPort(),
          blockchain: _BlockchainPort(),
          fees: fees ?? _FeesPort(),
          transactions: _TransactionPort(),
          labels: _LabelsPort(),
          legacyData: const _LegacyData(),
          log: _LogPort(),
        );
      }

      final runtime = holdOpen == null
          ? RecoverablePayjoin(opener)
          : RecoverablePayjoin(() async {
              await holdOpen.future;
              return opener();
            });
      addTearDown(runtime.dispose);
      return runtime;
    }

    test('a lock while the sender is not yet admitted signs nothing', () async {
      final holdOpen = Completer<void>();
      final wallet = _SigningWallet();
      final runtime = await wrapped(wallet: wallet, holdOpen: holdOpen);

      final starting = runtime.payjoin.sender.start(senderRequest());
      await pumpEventQueue();
      final suspending = runtime.suspend();
      holdOpen.complete();

      final result = await starting;
      expect(
        (result as Err<PayjoinSenderSession, PayjoinFailure>).failure,
        isA<PayjoinUnavailableFailure>(),
      );
      await suspending;
      expect(wallet.signs, 0, reason: 'revoked before the first signature');
    });

    test(
      'a signature already engaged returns its real result and defers the stop',
      () async {
        final wallet = _SigningWallet()..hold = Completer<void>();
        final runtime = await wrapped(wallet: wallet);

        final starting = runtime.payjoin.sender.start(senderRequest());
        await wallet.entered.future.timeout(const Duration(seconds: 5));
        var confirmed = false;
        final suspending = runtime.suspend().whenComplete(
          () => confirmed = true,
        );
        await pumpEventQueue();
        expect(confirmed, isFalse, reason: 'the signature is still running');

        wallet.hold?.complete();
        final result = await starting;
        expect(
          (result as Err<PayjoinSenderSession, PayjoinFailure>).failure,
          isNot(
            isA<PayjoinUnavailableFailure>().having(
              (failure) => failure.logMessage,
              'revocation',
              contains('suspended'),
            ),
          ),
          reason: 'the engine answered, not the lock',
        );
        await suspending;
        expect(confirmed, isTrue);
        expect(wallet.signs, 1);
      },
    );

    test(
      'a lock while the receiver waits for fees creates no session',
      () async {
        final fees = _GatedFees();
        final discovery = _GatedDiscovery();
        final runtime = await wrapped(
          fees: fees,
          ohttpKeysFetcher: discovery.fetcher,
        );
        // The receiver has to be permitted, or key discovery would refuse it
        // before the lock is even observable.
        expect(
          await runtime.payjoin.policy.setActionEnabled(
            PayjoinAction.receive,
            enabled: true,
          ),
          isA<Ok>(),
        );

        final starting = runtime.payjoin.receiver.start(
          StartPayjoinReceiver(
            walletId: 'wallet-1',
            network: BitcoinNetwork.testnet,
            address: 'tb1qnopayjoinendpoint',
          ),
        );
        await pumpEventQueue();
        final suspending = runtime.suspend();
        discovery.gate.complete(_ohttpKeys());
        fees.gate.complete();

        final result = await starting;
        expect(
          (result as Err<PayjoinReceiverSession, PayjoinFailure>).failure,
          isA<PayjoinUnavailableFailure>().having(
            (failure) => failure.logMessage,
            'revocation',
            contains('suspended'),
          ),
        );
        await suspending;
      },
    );
  });

  group('receiver preparation', () {
    /// Pumps the event loop until [ready] holds, failing after a bounded number
    /// of turns so a preparation that never gets there fails instead of hanging.
    Future<void> until(
      bool Function() ready,
      String what, {
      int attempts = 200,
    }) async {
      for (var attempt = 0; attempt < attempts; attempt++) {
        if (ready()) return;
        await pumpEventQueue();
      }
      fail(what);
    }

    /// Opens a regtest runtime with receiving enabled. The fixture profile's
    /// directories are local, so a poll armed by a created session cannot leave
    /// the machine, and key discovery is replaced by [ohttpKeysFetcher] so a
    /// test decides when it answers.
    Future<PayjoinLifecycle> openReceiving({
      PayjoinFeesPort? fees,
      required OhttpKeysFetcher ohttpKeysFetcher,
      PayjoinLogPort? log,
    }) async {
      final lifecycle = switch (await open(
        profile: fixture.profile,
        fees: fees,
        ohttpKeysFetcher: ohttpKeysFetcher,
        log: log,
      )) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      addTearDown(lifecycle.dispose);
      final enabled = await lifecycle.payjoin.policy.setActionEnabled(
        PayjoinAction.receive,
        enabled: true,
      );
      expect(enabled, isA<Ok>());
      return lifecycle;
    }

    StartPayjoinReceiver receiverRequest({bool isTrade = false}) =>
        StartPayjoinReceiver(
          walletId: 'wallet-1',
          network: BitcoinNetwork.regtest,
          // BIP 173 test vector: a valid bech32 P2WPKH address the PDK accepts.
          address: 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx',
          isTrade: isTrade,
        );

    String regtestDatabasePath() => '${directory.path}/payjoin.sqlite';

    /// The cap the created session was stored with, read back from its row.
    Future<BigInt?> storedMaxFeeRate(String id) async {
      final database = openPayjoinDatabaseForTesting(regtestDatabasePath());
      try {
        final model = await LocalPayjoinDatasource(db: database)
            .fetchReceiver(network: BitcoinNetwork.regtest, id: id);
        return model?.maxFeeRateSatPerVb;
      } finally {
        await database.close();
      }
    }

    Future<List<PayjoinReceiverModel>> storedReceivers() async {
      final database = openPayjoinDatabaseForTesting(regtestDatabasePath());
      try {
        return await LocalPayjoinDatasource(db: database).fetchReceivers();
      } finally {
        await database.close();
      }
    }

    test('the fee estimate and key discovery are both in flight before either '
        'answers, and the receiver keeps the fee-derived cap', () async {
      final fees = _GatedFees();
      final discovery = _GatedDiscovery();
      final lifecycle = await openReceiving(
        fees: fees,
        ohttpKeysFetcher: discovery.fetcher,
      );

      final starting = lifecycle.payjoin.receiver.start(
        receiverRequest(isTrade: true),
      );
      await until(() => fees.started, 'the fee estimate never went out');
      await until(
        () => discovery.started,
        'key discovery did not start while the fee estimate was pending',
      );

      discovery.gate.complete(_ohttpKeys());
      fees.gate.complete();

      final result = await starting;
      final session = switch (result) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      expect(session, isA<PayjoinReceiverSession>());
      expect(await storedMaxFeeRate(session.id), BigInt.from(30));
    });

    test('a fee estimate answered first still caps the receiver', () async {
      final fees = _GatedFees();
      final discovery = _GatedDiscovery();
      final lifecycle = await openReceiving(
        fees: fees,
        ohttpKeysFetcher: discovery.fetcher,
      );

      final starting = lifecycle.payjoin.receiver.start(
        receiverRequest(isTrade: true),
      );
      await until(() => discovery.started, 'key discovery never started');

      fees.gate.complete();
      discovery.gate.complete(_ohttpKeys());

      final result = await starting;
      final session = switch (result) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      expect(await storedMaxFeeRate(session.id), BigInt.from(30));
    });

    test(
      'no reachable directory fails the receiver without waiting for the fee',
      () async {
        final log = _LogPort();
        final fees = _GatedFees();
        final lifecycle = await openReceiving(
          fees: fees,
          log: log,
          ohttpKeysFetcher: _unreachableDiscovery(),
        );

        final result = await lifecycle.payjoin.receiver.start(
          receiverRequest(),
        );

        expect(
          (result as Err<PayjoinReceiverSession, PayjoinFailure>).failure,
          isA<PayjoinProtocolRejectedFailure>(),
        );
        expect(fees.started, isTrue, reason: 'the fee estimate did go out');
        expect(
          fees.gate.isCompleted,
          isFalse,
          reason: 'the failure did not wait for the fee estimate',
        );
        final failed = log.events.singleWhere(
          (event) => event.code == PayjoinLogCode.sessionStartFailed,
        );
        expect(failed.role, PayjoinLogRole.receiver);
        expect(failed.error, isNotNull);
        expect(await storedReceivers(), isEmpty);

        // Release the abandoned fee estimate so its deadline timer is dropped.
        fees.gate.complete();
      },
      timeout: const Timeout(Duration(seconds: 15)),
    );

    for (final isTrade in [true, false]) {
      test(
        isTrade
            ? 'a stalled fee estimate falls back to the floor for a trade receiver'
            : 'a stalled fee estimate leaves no budget for the receiver key post',
        () async {
          // The preparation budget is a wall-clock deadline, so the test runs the
          // runtime on fake time: in-memory storage keeps every await in this
          // isolate, and therefore in the fake zone.
          final database = PayjoinDatabase.forTesting(NativeDatabase.memory());
          final policy = PayjoinPolicyStore(database);
          await policy.ensureDefaults();
          await policy.setActionEnabled(PayjoinAction.receive, enabled: true);

          final fees = _GatedFees();
          final opened = await openPayjoinWithStorage(
            openStorage: () async =>
                Ok((database: database, close: () async {})),
            wallet: _WalletPort(),
            blockchain: _BlockchainPort(),
            fees: fees,
            transactions: _TransactionPort(),
            labels: _LabelsPort(),
            log: _LogPort(),
            codec: const TestPayjoinCodec(),
            regtestProfile: fixture.profile,
            ohttpKeysFetcher: ({
              required ohttpRelayUrl,
              required directoryUrl,
              required timeout,
            }) async => _ohttpKeys(),
          );
          final lifecycle = switch (opened) {
            Ok(:final value) => value,
            Err(:final failure) => throw failure,
          };

          BigInt? storedMaxFeeRate;
          fakeAsync((async) {
            Result<PayjoinReceiverSession, PayjoinFailure>? outcome;
            lifecycle.payjoin.receiver
                .start(receiverRequest(isTrade: isTrade))
                .then((result) {
                  outcome = result;
                });
            async.elapse(Duration.zero);

            expect(fees.started, isTrue);
            expect(
              outcome,
              isNull,
              reason: 'the fee estimate is still in flight',
            );

            async.elapse(const Duration(seconds: 31));

            if (isTrade) {
              expect(
                outcome,
                isA<Ok<PayjoinReceiverSession, PayjoinFailure>>(),
              );
              final session =
                  (outcome as Ok<PayjoinReceiverSession, PayjoinFailure>).value;
              LocalPayjoinDatasource(db: database)
                  .fetchReceiver(
                    network: BitcoinNetwork.regtest,
                    id: session.id,
                  )
                  .then(
                    (model) => storedMaxFeeRate = model?.maxFeeRateSatPerVb,
                  );
            } else {
              expect(
                outcome,
                isA<Err<PayjoinReceiverSession, PayjoinFailure>>().having(
                  (result) => result.failure.logMessage,
                  'reason',
                  'Receiver preparation timed out',
                ),
              );
            }
            async.elapse(Duration.zero);

            // The runtime and its storage were opened in this fake zone, so their
            // close futures only settle on fake time: teardown runs here.
            unawaited(lifecycle.dispose());
            unawaited(database.close());
            async.flushMicrotasks();
          });

          expect(
            storedMaxFeeRate,
            isTrade
                ? BigInt.from(PayjoinConstants.minMaxFeeRateSatPerVb)
                : null,
          );
        },
        timeout: const Timeout(Duration(seconds: 30)),
      );
    }

    test('a suspension during preparation creates no session', () async {
      final fees = _GatedFees();
      final discovery = _GatedDiscovery();
      final lifecycle = switch (await open(
        profile: fixture.profile,
        fees: fees,
        ohttpKeysFetcher: discovery.fetcher,
      )) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      final runtime = RecoverablePayjoin(() async => Ok(lifecycle));
      addTearDown(runtime.dispose);
      expect(
        await lifecycle.payjoin.policy.setActionEnabled(
          PayjoinAction.receive,
          enabled: true,
        ),
        isA<Ok>(),
      );

      final starting = runtime.payjoin.receiver.start(receiverRequest());
      await until(() => discovery.started, 'key discovery never started');
      final suspending = runtime.suspend();
      discovery.gate.complete(_ohttpKeys());
      fees.gate.complete();

      final result = await starting;
      expect(
        (result as Err<PayjoinReceiverSession, PayjoinFailure>).failure,
        isA<PayjoinUnavailableFailure>().having(
          (failure) => failure.logMessage,
          'revocation',
          contains('suspended'),
        ),
      );
      await suspending;
      expect(await storedReceivers(), isEmpty);
    });

    for (final mode in ['suspension', 'policy withdrawal', 'disposal']) {
      test('receiver key post stops on $mode before publishing', () async {
        final database = PayjoinDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);
        final policy = PayjoinPolicyStore(database);
        await policy.ensureDefaults();
        await policy.setActionEnabled(PayjoinAction.receive, enabled: true);
        final started = Completer<RequestOptions>();
        var contacts = 0;
        final dio = Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, _) {
                contacts++;
                if (!started.isCompleted) started.complete(options);
              },
            ),
          );
        addTearDown(() => dio.close(force: true));
        final runtime = RecoverablePayjoin(
          () => openPayjoinWithStorage(
            openStorage: () async =>
                Ok((database: database, close: () async {})),
            wallet: _WalletPort(),
            blockchain: _BlockchainPort(),
            fees: _FeesPort(),
            transactions: _TransactionPort(),
            labels: _LabelsPort(),
            log: _LogPort(),
            codec: const TestPayjoinCodec(),
            ohttpKeysFetcher: ({
              required ohttpRelayUrl,
              required directoryUrl,
              required timeout,
            }) async => _ohttpKeys(),
            sessionDio: dio,
          ),
        );
        addTearDown(runtime.dispose);
        final starting = runtime.payjoin.receiver.start(
          StartPayjoinReceiver(
            walletId: 'wallet-1',
            network: BitcoinNetwork.testnet,
            address: 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx',
          ),
        );
        final post = await started.future;
        final local = LocalPayjoinDatasource(db: database);
        expect(await local.fetchReceivers(), isEmpty);
        switch (mode) {
          case 'suspension':
            await runtime.suspend();
          case 'disposal':
            await runtime.dispose();
          default:
            expect(
              await runtime.payjoin.policy.setActionEnabled(
                PayjoinAction.receive,
                enabled: false,
              ),
              isA<Ok>(),
            );
        }
        final result = await starting;
        final failure =
            (result as Err<PayjoinReceiverSession, PayjoinFailure>).failure;
        expect(
          failure,
          mode == 'policy withdrawal'
              ? isA<PayjoinProtocolRejectedFailure>()
              : isA<PayjoinUnavailableFailure>(),
        );
        expect(post.cancelToken?.isCancelled, isTrue);
        expect(await local.fetchReceivers(), isEmpty);
        expect(contacts, 1);
      }, timeout: const Timeout(Duration(seconds: 5)));
    }
  });
}
