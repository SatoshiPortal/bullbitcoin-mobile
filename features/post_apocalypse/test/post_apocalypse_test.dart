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

class _W extends Fake implements HashcoverWallet {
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
}
