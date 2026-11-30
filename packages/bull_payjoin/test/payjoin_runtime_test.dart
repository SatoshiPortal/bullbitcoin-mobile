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
    ownsScript: (_) => false,
    ownsOutpoint: (_) => false,
  );

  @override
  Future<String> signPsbt({
    required String walletId,
    required BitcoinNetwork network,
    required String psbt,
  }) async => psbt;

  @override
  Future<List<PayjoinUtxo>> spendableUtxos({
    required String walletId,
    required BitcoinNetwork network,
  }) async => const [];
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
  }) async {
    signs++;
    if (!entered.isCompleted) entered.complete();
    await hold?.future;
    return psbt;
  }
}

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
    RegtestHostProfile? host,
    PayjoinLegacyDataPort? legacy,
    Future<bool> Function()? isCurrent,
    OhttpKeysFetcher? ohttpKeysFetcher,
  }) {
    return openPayjoinForTesting(
      regtestProfile: profile,
      regtestHostProfile: host,
      isCurrent: isCurrent,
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
    'regtest opens a separate store without reading or changing production',
    () async {
      final production = switch (await open()) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      await production.dispose();
      final path = File('${directory.path}/payjoin.sqlite');
      final before = await path.readAsBytes();
      final legacy = _CountingLegacy();
      final isolated = switch (await open(
        profile: fixture.profile,
        legacy: legacy,
      )) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      await isolated.dispose();
      expect(legacy.reads, 0);
      expect(
        await File('${directory.path}/payjoin-regtest.sqlite').exists(),
        isTrue,
      );
      expect(await path.readAsBytes(), before);
    },
  );

  test('reopened regtest sessions retain their concrete network', () async {
    final initial = switch (await open(profile: fixture.profile)) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    await initial.dispose();
    final database = openPayjoinDatabaseForTesting(
      '${directory.path}/payjoin-regtest.sqlite',
    );
    final model = PayjoinSenderModel(
      uri: 'bitcoin:bcrt1fixture?pj=https://localhost:8040/fixture',
      isTestnet: true,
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

  test('a hosted regtest stack keeps Payjoin typed unavailable', () async {
    final production = File('${directory.path}/payjoin.sqlite');
    final legacy = _CountingLegacy();
    final hosted = RegtestHostProfile.forNetwork(
      NetworkEnv.regtest,
      host: '',
      hosted: const RegtestHostedDefines(
        electrumBitcoin: 'ssl://electrum.example:443',
        electrumLiquid: 'ssl://electrum.example:8443',
        esploraBitcoin: 'https://esplora.example',
        esploraLiquid: 'https://liquid.example',
        boltzApi: 'https://boltz.example/v2',
        boltzWebSocket: 'wss://boltz.example/v2/ws',
        recoverBull: 'http://keyserver.onion',
      ),
    );
    final runtime = switch (await open(host: hosted, legacy: legacy)) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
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
    await runtime.dispose();
    expect(legacy.reads, 0);
    expect(await production.exists(), isFalse);
    expect(
      await File('${directory.path}/payjoin-regtest.sqlite').exists(),
      isTrue,
    );
  });

  test('without usable fixture trust coin selection works and Payjoin is typed unavailable', () async {
    final production = File('${directory.path}/payjoin.sqlite');
    final legacy = _CountingLegacy();
    final runtime = switch (await open(
      host: fixture.profile.hostProfile,
      legacy: legacy,
    )) {
      Ok(:final value) => value,
      Err(:final failure) => throw failure,
    };
    final resumed = await runtime.resume();
    expect(resumed, isA<Err<void, PayjoinFailure>>());
    expect(
      (resumed as Err<void, PayjoinFailure>).failure,
      isA<PayjoinUnavailableFailure>(),
    );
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
    expect(
      (await runtime.payjoin.diagnostics.relayHealth()
              as Err<PayjoinRelayHealth, PayjoinFailure>)
          .failure,
      isA<PayjoinUnavailableFailure>(),
    );
    await runtime.dispose();
    expect(legacy.reads, 0);
    expect(await production.exists(), isFalse);
    final database = openPayjoinDatabaseForTesting(
      '${directory.path}/payjoin-regtest.sqlite',
    );
    // Existing public synthetic PSBT: one input whose txid is 0x11 repeated.
    const psbt =
        'cHNidP8BAFICAAAAARERERERERERERERERERERERERERERERERERERERERERAAAAAAD9////'
        'AaCGAQAAAAAAFgAUIiIiIiIiIiIiIiIiIiIiIiIiIiIAAAAAAAEBH2iHAQAAAAAAFgAUMzMz'
        'MzMzMzMzMzMzMzMzMzMzMzMAAA==';
    await LocalPayjoinDatasource(db: database).storeSender(
      PayjoinSenderModel(
        uri: 'bitcoin:bcrt1fixture?pj=https://localhost:8040/session',
        isTestnet: true,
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
      host: fixture.profile.hostProfile,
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
        await reopened.payjoin.sessions.reservedOutpoints(),
        isA<Ok<Set<Outpoint>, PayjoinFailure>>(),
      );
    } finally {
      await reopened.dispose();
    }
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

  for (final capturedRegtest in [false, true]) {
    test(
      'stale raw runtime refuses before wallet signing regtest=$capturedRegtest',
      () async {
        var activeRegtest = capturedRegtest;
        final lifecycle = switch (await open(
          profile: capturedRegtest ? fixture.profile : null,
          wallet: _BusyWalletPort(),
          isCurrent: () async => activeRegtest == capturedRegtest,
        )) {
          Ok(:final value) => value,
          Err(:final failure) => throw failure,
        };
        try {
          activeRegtest = !capturedRegtest;
          final result = await lifecycle.payjoin.sender.start(
            StartPayjoinSender(
              walletId: 'wallet',
              network: capturedRegtest
                  ? BitcoinNetwork.regtest
                  : BitcoinNetwork.mainnet,
              bip21Uri: 'bitcoin:fixture?pj=https://localhost:8040/fixture',
              unsignedOriginalPsbt: 'unused',
              amount: Sats.fromInt(10000),
              feeRate: FeeRate(1),
            ),
          );
          expect(
            (result as Err<PayjoinSenderSession, PayjoinFailure>).failure,
            isA<PayjoinUnavailableFailure>(),
          );
        } finally {
          await lifecycle.dispose();
        }
      },
    );
  }

  for (final isolated in [false, true]) {
    test(
      'runtime rejects foreign network before wallet signing regtest=$isolated',
      () async {
        final lifecycle = switch (await open(
          profile: isolated ? fixture.profile : null,
          wallet: _BusyWalletPort(),
        )) {
          Ok(:final value) => value,
          Err(:final failure) => throw failure,
        };
        try {
          final result = await lifecycle.payjoin.sender.start(
            StartPayjoinSender(
              walletId: 'wallet',
              network: isolated
                  ? BitcoinNetwork.testnet
                  : BitcoinNetwork.regtest,
              bip21Uri: 'bitcoin:fixture?pj=https://localhost:8040/fixture',
              unsignedOriginalPsbt: 'unused',
              amount: Sats.fromInt(10000),
              feeRate: FeeRate(1),
            ),
          );
          expect(
            (result as Err<PayjoinSenderSession, PayjoinFailure>).failure,
            isA<PayjoinInvalidInputFailure>(),
          );
        } finally {
          await lifecycle.dispose();
        }
      },
    );
  }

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
        isTestnet: true,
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
      Future<bool> Function()? isCurrent,
      PayjoinFeesPort? fees,
      OhttpKeysFetcher? ohttpKeysFetcher,
    }) async {
      final lifecycle = switch (await openPayjoinForTesting(
        isCurrent: isCurrent,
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
      )) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      final runtime = RecoverablePayjoin(() async => Ok(lifecycle));
      addTearDown(runtime.dispose);
      return runtime;
    }

    test(
      'a lock while the sender waits before signing signs nothing',
      () async {
        final family = Completer<bool>();
        final wallet = _SigningWallet();
        final runtime = await wrapped(
          wallet: wallet,
          isCurrent: () => family.future,
        );

        final starting = runtime.payjoin.sender.start(senderRequest());
        await pumpEventQueue();
        final suspending = runtime.suspend();
        family.complete(true);

        final result = await starting;
        expect(
          (result as Err<PayjoinSenderSession, PayjoinFailure>).failure,
          isA<PayjoinUnavailableFailure>(),
        );
        await suspending;
        expect(wallet.signs, 0, reason: 'revoked before the first signature');
      },
    );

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
      Future<bool> Function()? isCurrent,
      required OhttpKeysFetcher ohttpKeysFetcher,
      PayjoinLogPort? log,
    }) async {
      final lifecycle = switch (await open(
        profile: fixture.profile,
        fees: fees,
        isCurrent: isCurrent,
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

    StartPayjoinReceiver receiverRequest() => StartPayjoinReceiver(
      walletId: 'wallet-1',
      network: BitcoinNetwork.regtest,
      // BIP 173 test vector: a valid bech32 P2WPKH address the PDK accepts.
      address: 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx',
    );

    String regtestDatabasePath() => '${directory.path}/payjoin-regtest.sqlite';

    /// The cap the created session was stored with, read back from its row.
    Future<BigInt?> storedMaxFeeRate(String id) async {
      final database = openPayjoinDatabaseForTesting(regtestDatabasePath());
      try {
        final model = await LocalPayjoinDatasource(db: database)
            .fetchReceiver(id);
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

      final starting = lifecycle.payjoin.receiver.start(receiverRequest());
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

      final starting = lifecycle.payjoin.receiver.start(receiverRequest());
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

    test('a fee estimate that never answers gives up at the floor', () async {
      // The preparation budget is a wall-clock deadline, so the test runs the
      // runtime on fake time: in-memory storage keeps every await in this
      // isolate, and therefore in the fake zone.
      final database = PayjoinDatabase.forTesting(NativeDatabase.memory());
      final policy = PayjoinPolicyStore(database);
      await policy.ensureDefaults();
      await policy.setActionEnabled(PayjoinAction.receive, enabled: true);

      final fees = _GatedFees();
      final opened = await openPayjoinWithStorage(
        openStorage: (_) async => Ok((database: database, close: () async {})),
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
        lifecycle.payjoin.receiver.start(receiverRequest()).then((result) {
          outcome = result;
        });
        async.elapse(Duration.zero);

        expect(fees.started, isTrue);
        expect(outcome, isNull, reason: 'the fee estimate is still in flight');

        async.elapse(const Duration(seconds: 31));

        expect(outcome, isA<Ok<PayjoinReceiverSession, PayjoinFailure>>());
        final session =
            (outcome as Ok<PayjoinReceiverSession, PayjoinFailure>).value;
        LocalPayjoinDatasource(db: database)
            .fetchReceiver(session.id)
            .then((model) => storedMaxFeeRate = model?.maxFeeRateSatPerVb);
        async.elapse(Duration.zero);

        // The runtime and its storage were opened in this fake zone, so their
        // close futures only settle on fake time: teardown runs here.
        unawaited(lifecycle.dispose());
        unawaited(database.close());
        async.flushMicrotasks();
      });

      expect(
        storedMaxFeeRate,
        BigInt.from(PayjoinConstants.minMaxFeeRateSatPerVb),
      );
    }, timeout: const Timeout(Duration(seconds: 30)));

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

    test('a stale runtime during preparation creates no session', () async {
      var current = true;
      final fees = _GatedFees();
      final discovery = _GatedDiscovery();
      final lifecycle = await openReceiving(
        fees: fees,
        isCurrent: () async => current,
        ohttpKeysFetcher: discovery.fetcher,
      );

      final starting = lifecycle.payjoin.receiver.start(receiverRequest());
      await until(() => discovery.started, 'key discovery never started');

      current = false;
      discovery.gate.complete(_ohttpKeys());
      fees.gate.complete();

      final result = await starting;
      expect(
        (result as Err<PayjoinReceiverSession, PayjoinFailure>).failure,
        isA<PayjoinUnavailableFailure>().having(
          (failure) => failure.logMessage,
          'revocation',
          contains('family changed'),
        ),
      );
      expect(await storedReceivers(), isEmpty);
    });
  });
}
