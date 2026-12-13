import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hashcover/hashcover.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/src/data/post_apocalypse_storage.dart';
import 'package:post_apocalypse/src/post_apocalypse.dart';
import 'package:preferences/preferences.dart' hide Language;
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Inv extends Fake implements WalletInventory {
  final Map<Network, List<WalletRegistration>> byNetwork = {};
  final List<Network> requested = [];

  @override
  Future<Result<WalletSelection, SecretFailure>> walletsForNetwork(
    Network network,
  ) async {
    requested.add(network);
    return Ok(walletSelectionForTesting(byNetwork[network] ?? const []));
  }
}

class _Env extends Fake implements ActiveEnvironmentReader {
  Environment env = Environment.testnet;

  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => Ok(env);
}

class _W extends Fake implements HashcoverWallet {
  final HashcoverNetwork network;
  bool disposed = false;
  int syncCalls = 0;
  String? lastSyncUrl;
  CounterState state = CounterState.next(BigInt.from(3));

  _W(this.network);

  @override
  Future<void> sync_({required String electrumUrl}) async {
    syncCalls++;
    lastSyncUrl = electrumUrl;
  }

  @override
  Future<String> shrincsPublicKeyHex() async => '0' * 96;

  @override
  Future<BigInt> statefulCapacity() async => BigInt.from(256);

  @override
  Future<CounterState> counterState() async => state;

  @override
  void dispose() {
    disposed = true;
  }
}

void main() {
  final words = '${'abandon ' * 11}about'.split(' ');
  late _Inv inv;
  late _Env env;
  late Secrets secrets;
  late PostApocalypsePreferencesRepository prefs;
  late List<(HashcoverNetwork, String)> opened;
  late Map<HashcoverNetwork, _W> handles;
  late HashcoverWalletRepository repo;
  late PostApocalypseCapability facade;

  setUp(() {
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final root = Directory.systemTemp.createTempSync('pa_testnet_');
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
    opened = [];
    handles = {
      HashcoverNetwork.shrincsnet: _W(HashcoverNetwork.shrincsnet),
      HashcoverNetwork.regtest: _W(HashcoverNetwork.regtest),
    };
    repo = HashcoverWalletRepository(
      secrets: secrets,
      supportDir: () async => root,
      opener: (_, network, dataDir, statePath) async {
        opened.add((network, dataDir));
        return Ok(handles[network] ?? _W(network));
      },
    );
    facade = PostApocalypseCapability(
      env: env,
      inv: inv,
      wallets: repo,
      prefs: prefs,
      electrumUrl: () async => 'ssl://hashcover.space:50002',
    );
  });

  WalletRegistration reg(BitcoinNetwork net, Fingerprint id) =>
      walletRegistrationForTesting(
        id: 'w_${net.name}',
        network: net,
        isDefault: true,
        secretFingerprint: id,
      );

  Future<Fingerprint> importFp() async => (await secrets.import(
    words: words,
    language: Language.english,
  ) as Ok<Secret, SecretFailure>).value.info.id;

  Future<Fingerprint?> savedFp(BitcoinNetwork net) async =>
      ((await prefs.readFingerprint(
        net,
      )) as Ok<Fingerprint?, PostApocalypseFailure>).value;

  test(
    'activates on testnet using SHRINCSnet and isolates per network',
    () async {
      final fp = await importFp();
      inv.byNetwork[BitcoinNetwork.testnet] = [reg(BitcoinNetwork.testnet, fp)];
      inv.byNetwork[BitcoinNetwork.regtest] = [reg(BitcoinNetwork.regtest, fp)];

      env.env = Environment.mainnet;
      expect(await facade.refresh(), isFalse);
      expect(
        (await facade.activate() as Err).failure,
        isA<PostApocalypseUnsupportedNetwork>(),
      );
      expect(
        (await facade.wallet() as Err).failure,
        isA<PostApocalypseUnsupportedNetwork>(),
      );

      env.env = Environment.testnet;
      await facade.refresh();
      expect(facade.activated.value, isFalse);
      expect(
        (await facade.wallet() as Err).failure,
        isA<PostApocalypseNoDefaultWallet>(),
      );

      expect(await facade.activate(), isA<Ok<void, PostApocalypseFailure>>());
      expect(inv.requested, [BitcoinNetwork.testnet]);
      expect(opened.single.$1, HashcoverNetwork.shrincsnet);
      expect(facade.activated.value, isTrue);
      expect(await savedFp(BitcoinNetwork.testnet), fp);
      expect(await savedFp(BitcoinNetwork.regtest), isNull);

      final testnetWallet = await facade.wallet();
      expect(
        (testnetWallet as Ok<HashcoverWallet, PostApocalypseFailure>).value,
        same(handles[HashcoverNetwork.shrincsnet]),
      );
      expect(opened, hasLength(1));
      final synced = await facade.syncedWallet();
      expect(
        (synced as Ok<HashcoverWallet, PostApocalypseFailure>).value,
        same(handles[HashcoverNetwork.shrincsnet]),
      );
      expect(handles[HashcoverNetwork.shrincsnet]?.syncCalls, 1);
      expect(
        handles[HashcoverNetwork.shrincsnet]?.lastSyncUrl,
        'ssl://hashcover.space:50002',
      );

      env.env = Environment.regtest;
      await facade.refresh();
      expect(facade.activated.value, isFalse);
      expect(
        (await facade.wallet() as Err).failure,
        isA<PostApocalypseNoDefaultWallet>(),
      );

      expect(await facade.activate(), isA<Ok<void, PostApocalypseFailure>>());
      expect(inv.requested.last, BitcoinNetwork.regtest);
      expect(opened.last.$1, HashcoverNetwork.regtest);
      expect(facade.activated.value, isTrue);
      expect(await savedFp(BitcoinNetwork.regtest), fp);

      final regtestWallet = await facade.wallet();
      expect(
        (regtestWallet as Ok<HashcoverWallet, PostApocalypseFailure>).value,
        same(handles[HashcoverNetwork.regtest]),
      );

      env.env = Environment.mainnet;
      expect(await facade.refresh(), isFalse);
      expect(facade.activated.value, isFalse);

      env.env = Environment.testnet;
      expect(await facade.refresh(), isTrue);
      expect(facade.activated.value, isTrue);
    },
  );

  test(
    'wallet cache distinguishes HashcoverNetwork on the same BitcoinNetwork',
    () async {
      final fp = await importFp();

      final first = await repo.open(
        BitcoinNetwork.testnet,
        HashcoverNetwork.shrincsnet,
        fp,
      );
      final second = await repo.open(
        BitcoinNetwork.testnet,
        HashcoverNetwork.regtest,
        fp,
      );

      expect(
        (first as Ok<HashcoverWallet, PostApocalypseFailure>).value,
        same(handles[HashcoverNetwork.shrincsnet]),
      );
      expect(
        (second as Ok<HashcoverWallet, PostApocalypseFailure>).value,
        same(handles[HashcoverNetwork.regtest]),
      );
      expect(opened.map((e) => e.$1).toList(), [
        HashcoverNetwork.shrincsnet,
        HashcoverNetwork.regtest,
      ]);
    },
  );

  test('PostApocalypseBackupSource maps testnet to SHRINCSnet through the shared mapping', () async {
    await prefs.saveFingerprint(BitcoinNetwork.testnet, await importFp());
    final source = PostApocalypseBackupSource(prefs: prefs, wallets: repo);
    addTearDown(source.dispose);

    final cur = await source.current(BitcoinNetwork.testnet);
    expect(cur?.nextCounter, 3);
    expect(opened.single.$1, HashcoverNetwork.shrincsnet);
    expect(await source.current(BitcoinNetwork.mainnet), isNull);
  });

  test('activatedFingerprint returns stored fingerprint on testnet (SHRINCSnet) and regtest', () async {
    final fp = await importFp();
    inv.byNetwork[BitcoinNetwork.testnet] = [reg(BitcoinNetwork.testnet, fp)];

    env.env = Environment.testnet;
    expect(await facade.activatedFingerprint(), isNull);
    expect(await facade.activate(), isA<Ok<void, PostApocalypseFailure>>());
    expect(await facade.activatedFingerprint(), fp);

    env.env = Environment.regtest;
    expect(await facade.activatedFingerprint(), isNull);
    final regtestFp = Fingerprint('73c5da0a');
    await prefs.saveFingerprint(BitcoinNetwork.regtest, regtestFp);
    expect(await facade.activatedFingerprint(), regtestFp);

    env.env = Environment.testnet;
    expect(await facade.activatedFingerprint(), fp);
    env.env = Environment.mainnet;
    expect(await facade.activatedFingerprint(), isNull);
  });
}
