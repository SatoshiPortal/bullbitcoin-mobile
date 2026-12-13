import 'dart:io';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hashcover/hashcover.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/src/data/post_apocalypse_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _k1 =
    '0123456789abcdef0123456789abcdef0123456789abcdef'
    '0123456789abcdef0123456789abcdef0123456789abcdef';
const _k2 =
    'fedcba9876543210fedcba9876543210fedcba9876543210'
    'fedcba9876543210fedcba9876543210fedcba9876543210';
const _otherHolder = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _thirdHolder = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

class _FakeWallet extends Fake implements HashcoverWallet {
  String keyHex = _k1;
  int capacity = 256;
  CounterState state = const CounterState.unknown();
  final List<int> resumed = [];

  @override
  Future<String> shrincsPublicKeyHex() async => keyHex;

  @override
  Future<BigInt> statefulCapacity() async => BigInt.from(capacity);

  @override
  Future<CounterState> counterState() async => state;

  @override
  Future<CounterState> resumeCounter({required BigInt next}) async {
    resumed.add(next.toInt());
    final value = next.toInt();
    state = value >= capacity
        ? const CounterState.exhausted()
        : CounterState.next(next);
    return state;
  }

  @override
  void dispose() {}
}

void main() {
  final words = '${'abandon ' * 11}about'.split(' ');
  late Secrets secrets;
  late Fingerprint fp;
  late PostApocalypsePreferencesRepository prefs;
  late HashcoverWalletRepository wallets;
  late _FakeWallet wallet;
  late PostApocalypseBackupSource source;

  setUp(() async {
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final root = Directory.systemTemp.createTempSync('pa_src_');
    addTearDown(() {
      SharedPreferencesAsyncPlatform.instance = prev;
      root.deleteSync(recursive: true);
    });
    FakeSecureStoragePlatform().install();
    secrets = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => Directory.systemTemp.path,
    );
    fp = (await secrets.import(
      words: words,
      language: Language.english,
    ) as Ok<Secret, SecretFailure>).value.id;
    prefs = PostApocalypsePreferencesRepository();
    wallet = _FakeWallet();
    wallets = HashcoverWalletRepository(
      secrets: secrets,
      supportDir: () async => root,
      opener: (_, _, _, _) async => Ok(wallet),
    );
    source = PostApocalypseBackupSource(prefs: prefs, wallets: wallets);
    addTearDown(() {
      wallets.dispose();
      source.dispose();
    });
  });

  test(
    'current handles Unknown, Next(5), and Exhausted using capacity',
    () async {
      await prefs.saveFingerprint(BitcoinNetwork.regtest, fp);
      wallet.capacity = 512;

      wallet.state = const CounterState.unknown();
      final u = await source.current(BitcoinNetwork.regtest);
      expect(u?.key, _k1);
      expect(u?.nextCounter, 0);
      expect(u?.holder, matches(RegExp(r'^[0-9a-f]{32}$')));

      wallet.state = CounterState.next(BigInt.from(5));
      final n5 = await source.current(BitcoinNetwork.regtest);
      expect(n5?.nextCounter, 5);
      expect(n5?.holder, u?.holder);

      wallet.state = const CounterState.exhausted();
      final ex = await source.current(BitcoinNetwork.regtest);
      expect(ex?.nextCounter, 512);
      expect(ex?.holder, u?.holder);
    },
  );

  test(
    'stored higher counter and stored holder win when key matches',
    () async {
      await source.restore(
        BitcoinNetwork.regtest,
        const BackupHashcoverState(
          key: _k1,
          nextCounter: 9,
          holder: _otherHolder,
        ),
      );
      await prefs.saveFingerprint(BitcoinNetwork.regtest, fp);
      wallet.state = CounterState.next(BigInt.from(3));

      final cur = await source.current(BitcoinNetwork.regtest);
      expect(
        cur,
        const BackupHashcoverState(
          key: _k1,
          nextCounter: 9,
          holder: _otherHolder,
        ),
      );

      wallet.state = CounterState.next(BigInt.from(12));
      final advanced = await source.current(BitcoinNetwork.regtest);
      expect(
        advanced,
        const BackupHashcoverState(
          key: _k1,
          nextCounter: 12,
          holder: _otherHolder,
        ),
      );

      wallet.keyHex = _k2;
      wallet.state = CounterState.next(BigInt.from(2));
      final differentKey = await source.current(BitcoinNetwork.regtest);
      expect(differentKey?.key, _k2);
      expect(differentKey?.nextCounter, 2);
      expect(differentKey?.holder, isNot(_otherHolder));
    },
  );

  test('not activated returns stored state after restore and null when nothing stored', () async {
    expect(await source.current(BitcoinNetwork.regtest), isNull);

    const restored = BackupHashcoverState(
      key: _k1,
      nextCounter: 7,
      holder: _otherHolder,
    );
    await source.restore(BitcoinNetwork.regtest, restored);

    expect(await source.current(BitcoinNetwork.regtest), restored);
    expect(await source.current(BitcoinNetwork.mainnet), isNull);
  });

  test('restore keeps higher counter, takes backup holder, resumes when open, and emits changes', () async {
    final events = <void>[];
    final sub = source.changes.listen(events.add);
    addTearDown(sub.cancel);

    await source.restore(
      BitcoinNetwork.regtest,
      const BackupHashcoverState(
        key: _k1,
        nextCounter: 10,
        holder: _otherHolder,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(wallet.resumed, isEmpty);
    expect(events, hasLength(1));

    await prefs.saveFingerprint(BitcoinNetwork.regtest, fp);
    await wallets.open(BitcoinNetwork.regtest, HashcoverNetwork.regtest, fp);

    await source.restore(
      BitcoinNetwork.regtest,
      const BackupHashcoverState(
        key: _k1,
        nextCounter: 4,
        holder: _thirdHolder,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(wallet.resumed, [10]);
    expect(events, hasLength(2));
    expect(
      await source.current(BitcoinNetwork.regtest),
      const BackupHashcoverState(
        key: _k1,
        nextCounter: 10,
        holder: _thirdHolder,
      ),
    );

    wallet.keyHex = _k2;
    await source.restore(
      BitcoinNetwork.regtest,
      const BackupHashcoverState(
        key: _k1,
        nextCounter: 15,
        holder: _otherHolder,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(wallet.resumed, [10]);
    expect(events, hasLength(3));

    source.notifyChanged();
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(4));
  });

  test(
    'holder id is created once in post_apocalypse.holder and kept',
    () async {
      await prefs.saveFingerprint(BitcoinNetwork.regtest, fp);
      final first = await source.current(BitcoinNetwork.regtest);
      final holder = first?.holder;
      expect(holder, matches(RegExp(r'^[0-9a-f]{32}$')));

      final storedRaw = await SharedPreferencesAsync().getString(
        'post_apocalypse.holder',
      );
      expect(storedRaw, holder);

      final secondSource = PostApocalypseBackupSource(
        prefs: PostApocalypsePreferencesRepository(),
        wallets: wallets,
      );
      addTearDown(secondSource.dispose);
      final second = await secondSource.current(BitcoinNetwork.regtest);
      expect(second?.holder, holder);
    },
  );

  test(
    'phoneId and stored read holder and state without opening wallet',
    () async {
      var opens = 0;
      final repo = HashcoverWalletRepository(
        secrets: secrets,
        supportDir: () async => Directory.systemTemp,
        opener: (_, _, _, _) async {
          opens++;
          return Ok(wallet);
        },
      );
      final local = PostApocalypseBackupSource(prefs: prefs, wallets: repo);
      addTearDown(() {
        repo.dispose();
        local.dispose();
      });

      final id1 = await local.phoneId();
      expect(id1, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(await local.phoneId(), id1);
      expect(await local.stored(BitcoinNetwork.regtest), isNull);

      const state = BackupHashcoverState(
        key: _k1,
        nextCounter: 11,
        holder: _otherHolder,
      );
      await prefs.saveBackupState(BitcoinNetwork.regtest, state);
      expect(await local.stored(BitcoinNetwork.regtest), state);
      expect(opens, 0);
    },
  );

  test(
    'takeOver stores phone id, keeps higher stored counter, and emits change',
    () async {
      final events = <void>[];
      final sub = source.changes.listen(events.add);
      addTearDown(sub.cancel);
      final myId = await source.phoneId();

      wallet.state = CounterState.next(BigInt.from(6));
      await source.takeOver(BitcoinNetwork.regtest, wallet);
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      expect(
        await source.stored(BitcoinNetwork.regtest),
        BackupHashcoverState(key: _k1, nextCounter: 6, holder: myId),
      );

      await source.restore(
        BitcoinNetwork.regtest,
        const BackupHashcoverState(
          key: _k1,
          nextCounter: 20,
          holder: _otherHolder,
        ),
      );
      wallet.state = const CounterState.unknown();
      await source.takeOver(BitcoinNetwork.regtest, wallet);
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(3));
      expect(
        await source.stored(BitcoinNetwork.regtest),
        BackupHashcoverState(key: _k1, nextCounter: 20, holder: myId),
      );

      wallet.keyHex = _k2;
      wallet.state = const CounterState.exhausted();
      await source.takeOver(BitcoinNetwork.regtest, wallet);
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(4));
      expect(
        await source.stored(BitcoinNetwork.regtest),
        BackupHashcoverState(
          key: _k2,
          nextCounter: wallet.capacity,
          holder: myId,
        ),
      );
    },
  );

  test('claimOnce takes over only once per key on a network', () async {
    final events = <void>[];
    final sub = source.changes.listen(events.add);
    addTearDown(sub.cancel);
    final myId = await source.phoneId();

    wallet.state = CounterState.next(BigInt.from(3));
    await source.claimOnce(BitcoinNetwork.regtest, wallet);
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(1));
    expect(
      await source.stored(BitcoinNetwork.regtest),
      BackupHashcoverState(key: _k1, nextCounter: 3, holder: myId),
    );
    expect(
      await SharedPreferencesAsync().getString(
        'post_apocalypse.claimed.regtest',
      ),
      _k1,
    );

    await source.restore(
      BitcoinNetwork.regtest,
      const BackupHashcoverState(
        key: _k1,
        nextCounter: 9,
        holder: _otherHolder,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    await source.claimOnce(BitcoinNetwork.regtest, wallet);
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(2));
    expect((await source.stored(BitcoinNetwork.regtest))?.holder, _otherHolder);

    final restarted = PostApocalypseBackupSource(
      prefs: PostApocalypsePreferencesRepository(),
      wallets: wallets,
    );
    addTearDown(restarted.dispose);
    await restarted.claimOnce(BitcoinNetwork.regtest, wallet);
    expect(
      (await restarted.stored(BitcoinNetwork.regtest))?.holder,
      _otherHolder,
    );

    wallet.keyHex = _k2;
    wallet.state = CounterState.next(BigInt.from(1));
    await source.claimOnce(BitcoinNetwork.regtest, wallet);
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(3));
    expect(
      await source.stored(BitcoinNetwork.regtest),
      BackupHashcoverState(key: _k2, nextCounter: 1, holder: myId),
    );
    expect(
      await SharedPreferencesAsync().getString(
        'post_apocalypse.claimed.regtest',
      ),
      _k2,
    );
  });
}
