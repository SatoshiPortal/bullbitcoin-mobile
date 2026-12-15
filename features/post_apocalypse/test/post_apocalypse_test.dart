import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hashcover/hashcover.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/src/data/post_apocalypse_storage.dart';
import 'package:post_apocalypse/src/home_card.dart';
import 'package:post_apocalypse/src/post_apocalypse.dart';
import 'package:preferences/preferences.dart' hide Language;
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:swap_feature/swap_feature.dart';

class _Inv extends Fake implements WalletInventory {
  List<WalletRegistration> list = const [];
  @override
  Future<Result<WalletSelection, SecretFailure>> walletsForNetwork(
    Network _,
  ) async => Ok(walletSelectionForTesting(list));
}

class _Env extends Fake implements ActiveEnvironmentReader {
  Environment env = Environment.regtest;
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => Ok(env);
}

class _Electrum implements PostApocalypseElectrum {
  ElectrumConnection connection = const ElectrumConnection(
    url: 'ssl://electrum.example:50002',
    socks5: '127.0.0.1:9050',
    timeoutSecs: 15,
    retry: 3,
    validateDomain: false,
  );
  bool available = true;
  BitcoinNetwork? lastNetwork;
  int runCalls = 0;

  @override
  Future<Result<T, PostApocalypseFailure>> run<T>({
    required BitcoinNetwork network,
    required Future<T> Function(ElectrumConnection connection) operation,
  }) async {
    runCalls++;
    lastNetwork = network;
    if (!available) return const Err(PostApocalypseSyncFailure());
    try {
      return Ok(await operation(connection));
    } on Exception {
      return const Err(PostApocalypseSyncFailure());
    }
  }
}

class _W extends Fake implements HashcoverWallet {
  int syncCalls = 0;
  ElectrumConnection? lastSyncConnection;
  Future<void> Function(ElectrumConnection connection)? onSync;
  HashcoverBalance currentBalance = HashcoverBalance(
    confirmedSat: BigInt.from(1500),
    pendingSat: BigInt.from(250),
  );
  final List<String> addresses = ['bc1pfirst', 'bc1psecond'];
  int nextCalls = 0;
  CounterState state = const CounterState.unknown();
  List<HashcoverTx> txs = const [];
  String keyHex =
      '0123456789abcdef0123456789abcdef0123456789abcdef'
      '0123456789abcdef0123456789abcdef0123456789abcdef';
  final List<BigInt> resumed = [];
  Object? onCounterStateError;
  Object? onTransactionsError;
  Object? onResumeCounterError;

  @override
  Future<void> sync_({required ElectrumConnection connection}) async {
    syncCalls++;
    lastSyncConnection = connection;
    await onSync?.call(connection);
  }

  @override
  Future<HashcoverBalance> balance() async => currentBalance;

  @override
  Future<String> nextAddress() async => addresses[nextCalls++];

  @override
  Future<String> shrincsPublicKeyHex() async => keyHex;

  @override
  Future<CounterState> counterState() async {
    if (onCounterStateError case final err?) throw err;
    return state;
  }

  @override
  Future<List<HashcoverTx>> transactions() async {
    if (onTransactionsError case final err?) throw err;
    return txs;
  }

  @override
  Future<CounterState> resumeCounter({required BigInt next}) async {
    if (onResumeCounterError case final err?) throw err;
    resumed.add(next);
    return state = CounterState.next(next);
  }

  @override
  void dispose() {}
}

void main() {
  final words = '${'abandon ' * 11}about'.split(' ');
  late _Inv inv;
  late _Env env;
  late Secrets secrets;
  late PostApocalypsePreferencesRepository prefs;
  late int opens;
  late _W wallet;
  late _Electrum electrum;
  late PostApocalypseCapability facade;

  setUp(() {
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final root = Directory.systemTemp.createTempSync('pa_');
    addTearDown(() {
      SharedPreferencesAsyncPlatform.instance = prev;
      root.deleteSync(recursive: true);
    });
    FakeSecureStoragePlatform().install();
    secrets = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => Directory.systemTemp.path,
    );
    inv = _Inv();
    env = _Env();
    prefs = PostApocalypsePreferencesRepository();
    opens = 0;
    wallet = _W();
    electrum = _Electrum();
    final repo = HashcoverWalletRepository(
      secrets: secrets,
      supportDir: () async => root,
      opener: (_, n, d, s) async {
        opens++;
        expect(
          [
            n,
            d.endsWith('post_apocalypse/data'),
            s.endsWith('post_apocalypse/state'),
          ],
          [HashcoverNetwork.regtest, true, true],
        );
        return Ok(wallet);
      },
    );
    facade = PostApocalypseCapability(
      env: env,
      inv: inv,
      wallets: repo,
      prefs: prefs,
      electrum: electrum,
    );
  });

  Future<Fingerprint?> fp([BitcoinNetwork n = BitcoinNetwork.regtest]) async =>
      (await prefs.readFingerprint(
        n,
      ) as Ok<Fingerprint?, PostApocalypseFailure>).value;
  WalletRegistration reg(Fingerprint id) => walletRegistrationForTesting(
    id: 'w',
    network: BitcoinNetwork.regtest,
    isDefault: true,
    secretFingerprint: id,
  );

  test('fails closed and activates per network', () async {
    await facade.refresh();
    expect(facade.activated.value, isFalse);
    expect(
      (await facade.activate() as Err).failure,
      isA<PostApocalypseNoDefaultWallet>(),
    );
    expect((facade.activated.value, await fp()), (false, null));
    env.env = Environment.mainnet;
    expect(
      (await facade.activate() as Err).failure,
      isA<PostApocalypseUnsupportedNetwork>(),
    );
    env.env = Environment.regtest;
    inv.list = [reg(Fingerprint('73c5da0a'))];
    expect(
      (await facade.activate() as Err).failure,
      isA<PostApocalypseSecretFailure>(),
    );
    expect((facade.activated.value, await fp()), (false, null));

    final sec = (await secrets.import(
      words: words,
      language: Language.english,
    ) as Ok<Secret, SecretFailure>).value;
    inv.list = [reg(sec.id)];
    expect(await facade.activate(), isA<Ok<void, PostApocalypseFailure>>());
    expect(
      (facade.activated.value, await fp(), await fp(BitcoinNetwork.mainnet)),
      (true, sec.id, null),
    );
    expect((await facade.wallet() as Ok).value, same(wallet));
    expect((await facade.wallet() as Ok).value, same(wallet));
    expect(opens, 1);
  });

  test(
    'syncedWallet syncs, deduplicates concurrent calls, and masks sync errors',
    () async {
      expect(
        (await facade.syncedWallet() as Err).failure,
        isA<PostApocalypseNoDefaultWallet>(),
      );
      expect(wallet.syncCalls, 0);

      env.env = Environment.mainnet;
      expect(
        (await facade.syncedWallet() as Err).failure,
        isA<PostApocalypseUnsupportedNetwork>(),
      );
      expect(wallet.syncCalls, 0);

      env.env = Environment.regtest;
      final sec = (await secrets.import(
        words: words,
        language: Language.english,
      ) as Ok<Secret, SecretFailure>).value;
      inv.list = [reg(sec.id)];
      expect(await facade.activate(), isA<Ok<void, PostApocalypseFailure>>());

      final synced = await facade.syncedWallet();
      expect((synced as Ok).value, same(wallet));
      expect(wallet.syncCalls, 1);
      expect(electrum.runCalls, 1);
      expect(electrum.lastNetwork, BitcoinNetwork.regtest);
      expect(wallet.lastSyncConnection, electrum.connection);

      electrum.available = false;
      final nullErr = (await facade.syncedWallet() as Err).failure;
      expect(nullErr, isA<PostApocalypseSyncFailure>());
      expect(wallet.syncCalls, 1);

      electrum.available = true;
      electrum.connection = const ElectrumConnection(
        url: 'tcp://secret-host:50001',
        socks5: null,
        timeoutSecs: 10,
        retry: 1,
        validateDomain: false,
      );
      wallet.onSync = (_) async =>
          throw const HashcoverError.electrum('tcp://secret-host:50001 down');
      final syncErr = (await facade.syncedWallet() as Err).failure;
      expect(syncErr, isA<PostApocalypseSyncFailure>());
      expect(syncErr.logMessage, 'Sync failed');
      expect(syncErr.toString(), isNot(contains('secret-host')));
      expect(syncErr.toString(), isNot(contains('50001')));
      expect(syncErr.toString(), isNot(contains('regtest')));

      wallet.onSync = (_) async =>
          throw const FormatException('unexpected failure');
      expect(
        (await facade.syncedWallet() as Err).failure,
        isA<PostApocalypseSyncFailure>(),
      );

      final gate = Completer<void>();
      var callsBefore = wallet.syncCalls;
      wallet.onSync = (_) => gate.future;
      final first = facade.syncedWallet();
      final second = facade.syncedWallet();
      await Future<void>.delayed(Duration.zero);
      expect(wallet.syncCalls, callsBefore + 1);
      gate.complete();
      final both = await Future.wait([first, second]);
      expect((both[0] as Ok).value, same(wallet));
      expect((both[1] as Ok).value, same(wallet));
      expect(wallet.syncCalls, callsBefore + 1);
    },
  );

  test(
    'starts counter at 0 only on successful sync of unknown empty wallet',
    () async {
      final res = await secrets.import(
        words: words,
        language: Language.english,
      );
      inv.list = [reg((res as Ok<Secret, SecretFailure>).value.id)];
      expect(await facade.activate(), isA<Ok<void, PostApocalypseFailure>>());

      Future<void> syncOk() async => expect(
        await facade.syncedWallet(),
        isA<Ok<HashcoverWallet, PostApocalypseFailure>>(),
      );

      wallet.onSync = (_) async => throw const HashcoverError.electrum('down');
      expect(
        (await facade.syncedWallet() as Err).failure,
        isA<PostApocalypseSyncFailure>(),
      );
      expect(wallet.resumed, isEmpty);

      wallet.onSync = null;
      wallet.txs = [
        HashcoverTx(
          txid: 'tx0',
          receivedSat: BigInt.from(1000),
          sentSat: BigInt.zero,
        ),
      ];
      await syncOk();
      expect(wallet.resumed, isEmpty);

      wallet.txs = const [];
      wallet.state = CounterState.next(BigInt.from(3));
      await syncOk();
      expect(wallet.resumed, isEmpty);

      wallet.state = const CounterState.exhausted();
      await syncOk();
      expect(wallet.resumed, isEmpty);

      wallet.state = const CounterState.unknown();
      wallet.onCounterStateError = const HashcoverError.stateStore('busy');
      await syncOk();
      expect(wallet.resumed, isEmpty);
      wallet.onCounterStateError = null;

      wallet.onTransactionsError = const HashcoverError.storage('busy');
      await syncOk();
      expect(wallet.resumed, isEmpty);
      wallet.onTransactionsError = null;

      wallet.onResumeCounterError = const HashcoverError.stateStore('busy');
      await syncOk();
      expect(wallet.resumed, isEmpty);
      expect(wallet.state, const CounterState.unknown());

      wallet.onResumeCounterError = null;
      await syncOk();
      expect(wallet.resumed, [BigInt.zero]);

      await syncOk();
      expect(wallet.resumed, [BigInt.zero]);
    },
  );

  test(
    'destination syncs, reads balance, and tracks handed-out addresses',
    () async {
      final sec = (await secrets.import(
        words: words,
        language: Language.english,
      ) as Ok<Secret, SecretFailure>).value;
      inv.list = [reg(sec.id)];
      expect(await facade.activate(), isA<Ok<void, PostApocalypseFailure>>());

      final TransferDestination dest = facade.destination(
        env.env.bitcoinNetwork,
      );
      expect(
        (dest.id, dest.label, dest.network),
        ('post_apocalypse', 'Post-Apocalypse wallet', env.env.bitcoinNetwork),
      );
      expect(await dest.balanceSat(), BigInt.from(1750));
      expect(wallet.syncCalls, 1);
      await dest.synchronize();
      expect(wallet.syncCalls, 2);
      electrum.available = false;
      expect(await dest.balanceSat(), isNull);
      expect(facade.handedOut('bc1pfirst'), isFalse);
      expect(await dest.nextReceiveAddress(), 'bc1pfirst');
      expect(await dest.nextReceiveAddress(), 'bc1psecond');
      expect(
        (
          facade.handedOut('bc1pfirst'),
          facade.handedOut('bc1psecond'),
          facade.handedOut('bc1pstranger'),
        ),
        (true, true, false),
      );
    },
  );

  test('activatedFingerprint returns stored fingerprint only when active and supported', () async {
    expect(await facade.activatedFingerprint(), isNull);

    final sec = (await secrets.import(
      words: words,
      language: Language.english,
    ) as Ok<Secret, SecretFailure>).value;
    inv.list = [reg(sec.id)];
    expect(await facade.activate(), isA<Ok<void, PostApocalypseFailure>>());
    expect(await facade.activatedFingerprint(), sec.id);

    env.env = Environment.mainnet;
    expect(await facade.activatedFingerprint(), isNull);
  });

  test('balanceSat reads null before activation and clears on reset', () async {
    expect(facade.balanceSat.value, isNull);
    rememberPostApocalypseBalance(facade, 900);
    expect(facade.balanceSat.value, isNull);
    final res = await secrets.import(words: words, language: Language.english);
    inv.list = [reg((res as Ok<Secret, SecretFailure>).value.id)];
    expect(await facade.activate(), isA<Ok<void, PostApocalypseFailure>>());
    expect(facade.balanceSat.value, isNull);
    rememberPostApocalypseBalance(facade, 99986);
    expect(facade.balanceSat.value, 99986);
    env.env = Environment.mainnet;
    expect(await facade.refresh(), isFalse);
    expect(facade.balanceSat.value, isNull);
  });

  test(
    'anotherPhoneSigned checks active network and matching key only',
    () async {
      expect(await facade.anotherPhoneSigned(), isFalse);
      final res = await secrets.import(
        words: words,
        language: Language.english,
      );
      inv.list = [reg((res as Ok<Secret, SecretFailure>).value.id)];
      expect(await facade.activate(), isA<Ok<void, PostApocalypseFailure>>());
      expect(await facade.anotherPhoneSigned(), isFalse);

      await prefs.saveOtherPhoneSigned(BitcoinNetwork.regtest, 'f' * 96);
      expect(await facade.anotherPhoneSigned(), isFalse);

      await prefs.saveOtherPhoneSigned(BitcoinNetwork.testnet, wallet.keyHex);
      expect(await facade.anotherPhoneSigned(), isFalse);

      await prefs.saveOtherPhoneSigned(BitcoinNetwork.regtest, wallet.keyHex);
      expect(await facade.anotherPhoneSigned(), isTrue);

      env.env = Environment.mainnet;
      expect(await facade.anotherPhoneSigned(), isFalse);
    },
  );

  test('source exposes TransferSource identity, balance, fresh refund address, and synchronize', () async {
    final res = await secrets.import(words: words, language: Language.english);
    inv.list = [reg((res as Ok<Secret, SecretFailure>).value.id)];
    expect(await facade.activate(), isA<Ok<void, PostApocalypseFailure>>());

    final TransferSource src = facade.source(env.env.bitcoinNetwork);
    expect(
      (src.id, src.label, src.network),
      ('post_apocalypse', 'Post-Apocalypse wallet', env.env.bitcoinNetwork),
    );
    expect(await src.balanceSat(), BigInt.from(1750));
    expect(wallet.syncCalls, 1);
    wallet.currentBalance = HashcoverBalance(
      confirmedSat: BigInt.from(75000),
      pendingSat: BigInt.from(5000),
    );
    await src.synchronize();
    expect(wallet.syncCalls, 2);
    expect(await src.balanceSat(), BigInt.from(80000));
    expect(wallet.syncCalls, 3);

    final refund1 = await src.refundAddress();
    final refund2 = await src.refundAddress();
    expect(refund1, 'bc1pfirst');
    expect(refund2, 'bc1psecond');

    env.env = Environment.mainnet;
    expect(await src.refundAddress(), isNull);
    expect(await src.balanceSat(), isNull);
  });
}
