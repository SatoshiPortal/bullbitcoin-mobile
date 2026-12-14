import 'dart:io';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hashcover/hashcover.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/src/data/post_apocalypse_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _k1 =
    '0123456789abcdef0123456789abcdef0123456789abcdef'
    '0123456789abcdef0123456789abcdef0123456789abcdef';
const _k2 =
    'fedcba9876543210fedcba9876543210fedcba9876543210'
    'fedcba9876543210fedcba9876543210fedcba9876543210';
const _other = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _addr = 'bcrt1qexampleaddress000000000000000000000';

class _Prep extends Fake implements PreparedSend {
  @override
  SpendPath path;
  @override
  BigInt amountSat;
  @override
  BigInt feeSat;
  @override
  int shrincsInputs;
  _Prep(this.path, this.shrincsInputs)
    : amountSat = BigInt.from(10000),
      feeSat = BigInt.from(path == SpendPath.stateful ? 313 : 1592);
  @override
  void dispose() {}
}

class _Res extends Fake implements CounterReservation {
  final int _first, _count;
  _Res(this._first, this._count);
  @override
  Future<BigInt> first() async => BigInt.from(_first);
  @override
  Future<BigInt> nextAfter() async => BigInt.from(_first + _count);
  @override
  void dispose() {}
}

class _W extends Fake implements HashcoverWallet {
  final List<String> calls;
  String keyHex = _k1;
  int capacity = 256;
  CounterState state = const CounterState.unknown();
  int? highestUsed;
  HashcoverError? statelessErr;
  final List<int> resumed = [];
  final List<SpendPath> paths = [];
  int reserveCalls = 0;

  _W(this.calls);

  @override
  Future<String> shrincsPublicKeyHex() async => keyHex;
  @override
  Future<BigInt> statefulCapacity() async => BigInt.from(capacity);
  @override
  Future<CounterState> counterState() async => state;
  @override
  Future<BigInt?> highestUsedCounter() async => switch (highestUsed) {
    final h? => BigInt.from(h),
    null => null,
  };

  @override
  Future<CounterState> resumeCounter({required BigInt next}) async {
    calls.add('resume');
    resumed.add(next.toInt());
    final v = next.toInt();
    final cur = switch (state) {
      CounterState_Unknown() => v,
      CounterState_Next(:final field0) =>
        v > field0.toInt() ? v : field0.toInt(),
      CounterState_Exhausted() => capacity,
    };
    return state = cur >= capacity
        ? const CounterState.exhausted()
        : CounterState.next(BigInt.from(cur));
  }

  @override
  Future<PreparedSend> prepareSend({
    required String address,
    BigInt? amountSat,
    required BigInt feeRateSatPerVb,
    required SpendPath path,
  }) async {
    calls.add('prepare:${path.name}');
    paths.add(path);
    if (path == SpendPath.stateful) {
      switch (state) {
        case CounterState_Unknown() || CounterState_Exhausted():
          throw const HashcoverError.noStatefulState('unavailable');
        case CounterState_Next(:final field0) when field0.toInt() >= capacity:
          throw const HashcoverError.notEnoughCounters('used up');
        case CounterState_Next():
      }
      return _Prep(SpendPath.stateful, 1);
    }
    if (path == SpendPath.stateless) {
      if (statelessErr case final err?) throw err;
      return _Prep(SpendPath.stateless, 1);
    }
    return _Prep(path, 0);
  }

  @override
  Future<CounterReservation> reserveCounters({
    required PreparedSend prepared,
  }) async {
    reserveCalls++;
    calls.add('reserve');
    if (state case CounterState_Next(:final field0)) {
      final first = field0.toInt();
      final next = first + prepared.shrincsInputs;
      if (next > capacity) {
        throw const HashcoverError.notEnoughCounters('used up');
      }
      state = next >= capacity
          ? const CounterState.exhausted()
          : CounterState.next(BigInt.from(next));
      return _Res(first, prepared.shrincsInputs);
    }
    throw const HashcoverError.noStatefulState('not ready');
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
  late PostApocalypseBackupSource source;
  late List<String> calls;
  late _W wallet;
  late String myId;

  setUp(() async {
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final root = Directory.systemTemp.createTempSync('pa_sign_');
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
    await prefs.saveFingerprint(BitcoinNetwork.regtest, fp);
    calls = <String>[];
    wallet = _W(calls);
    wallets = HashcoverWalletRepository(
      secrets: secrets,
      supportDir: () async => root,
      opener: (_, _, _, _) async => Ok(wallet),
    );
    source = PostApocalypseBackupSource(prefs: prefs, wallets: wallets);
    myId = await source.phoneId();
    addTearDown(() {
      wallets.dispose();
      source.dispose();
    });
  });

  BackupHashcoverState hc(int n, {String key = _k1, String? holder}) =>
      BackupHashcoverState(key: key, nextCounter: n, holder: holder ?? myId);

  Future<Result<PostQuantumSpend, PostApocalypseHashcoverFailure>> runPrepare({
    required Result<BackupHashcoverState?, BackupMetadataFailure> Function(int)
    read,
    Result<void, BackupMetadataFailure> Function(BackupHashcoverState)? confirm,
    bool sendAll = false,
  }) {
    var count = 0;
    return PostApocalypseStatefulSigning(
      read: (_) async {
        calls.add('read');
        return read(++count);
      },
      confirm: (_, st) async {
        calls.add('confirm');
        return confirm?.call(st) ?? fail('confirm must not be called');
      },
      source: source,
    ).prepare(
      network: BitcoinNetwork.regtest,
      wallet: wallet,
      address: _addr,
      amountSat: sendAll ? null : BigInt.from(10000),
      feeRateSatPerVb: BigInt.from(2),
    );
  }

  Future<PostQuantumSpend> okPrepare({
    required Result<BackupHashcoverState?, BackupMetadataFailure> Function(int)
    read,
    Result<void, BackupMetadataFailure> Function(BackupHashcoverState)? confirm,
  }) async => (await runPrepare(
    read: read,
    confirm: confirm,
  ) as Ok<PostQuantumSpend, PostApocalypseHashcoverFailure>).value;

  void expectStateless(PostQuantumSpend spend) => expect(
    (spend.stateful, spend.reservation, spend.prepared.path),
    (false, null, SpendPath.stateless),
  );

  test(
    'data backup off returns stateless without reserving counters',
    () async {
      wallet.state = CounterState.next(BigInt.from(3));
      final spend = await okPrepare(
        read: (_) => const Err(BackupMetadataNotReadyFailure()),
      );
      expectStateless(spend);
      expect(wallet.reserveCalls, 0);
      expect(wallet.paths, [SpendPath.stateless]);
    },
  );

  test('happy path signs stateful with reservation in read, resume, reserve, confirm, read order', () async {
    wallet.state = CounterState.next(BigInt.from(5));
    BackupHashcoverState? confirmed;
    final spend = await okPrepare(
      read: (n) => Ok(hc(n == 1 ? 5 : 6)),
      confirm: (st) {
        confirmed = st;
        return const Ok(null);
      },
    );
    expect(
      (spend.stateful, spend.prepared.path, confirmed),
      (true, SpendPath.stateful, hc(6)),
    );
    expect(await spend.reservation?.first(), BigInt.from(5));
    expect(await spend.reservation?.nextAfter(), BigInt.from(6));
    expect(calls.where((c) => !c.startsWith('prepare:')), [
      'read',
      'resume',
      'reserve',
      'confirm',
      'read',
    ]);
    expect(calls, [
      'read',
      'resume',
      'prepare:stateful',
      'reserve',
      'confirm',
      'read',
    ]);
  });

  test('backup holder is another phone falls back to stateless', () async {
    wallet.state = CounterState.next(BigInt.from(5));
    expectStateless(await okPrepare(read: (_) => Ok(hc(5, holder: _other))));
    expect(wallet.reserveCalls, 0);
  });

  test('confirm failure falls back to a fresh stateless prepare', () async {
    wallet.state = CounterState.next(BigInt.from(5));
    final spend = await okPrepare(
      read: (_) => Ok(hc(5)),
      confirm: (_) => const Err(BackupMetadataUnexpectedFailure()),
    );
    expectStateless(spend);
    expect(wallet.paths, [SpendPath.stateful, SpendPath.stateless]);
  });

  test(
    'confirm Err falls back to stateless even when second read would pass',
    () async {
      wallet.state = CounterState.next(BigInt.from(5));
      final spend = await okPrepare(
        read: (n) => Ok(hc(n == 1 ? 5 : 6)),
        confirm: (_) => const Err(BackupMetadataUnexpectedFailure()),
      );
      expectStateless(spend);
      expect(wallet.paths, [SpendPath.stateful, SpendPath.stateless]);
      expect(calls, [
        'read',
        'resume',
        'prepare:stateful',
        'reserve',
        'confirm',
        'prepare:stateless',
      ]);
    },
  );

  test('second read with another holder, lower counter, wrong key, null, or Err goes stateless', () async {
    for (final second in [
      Ok<BackupHashcoverState?, BackupMetadataFailure>(hc(10, holder: _other)),
      Ok<BackupHashcoverState?, BackupMetadataFailure>(hc(5)),
      Ok<BackupHashcoverState?, BackupMetadataFailure>(hc(10, key: _k2)),
      const Ok<BackupHashcoverState?, BackupMetadataFailure>(null),
      const Err<BackupHashcoverState?, BackupMetadataFailure>(
        BackupMetadataNotReadyFailure(),
      ),
    ]) {
      wallet.state = CounterState.next(BigInt.from(5));
      wallet.paths.clear();
      final spend = await okPrepare(
        read: (n) => n == 1 ? Ok(hc(5)) : second,
        confirm: (_) => const Ok(null),
      );
      expectStateless(spend);
      expect(wallet.paths, [SpendPath.stateful, SpendPath.stateless]);
    }
  });

  test('counters used up falls back to stateless', () async {
    wallet.state = const CounterState.exhausted();
    expectStateless(await okPrepare(read: (_) => Ok(hc(256))));
    expect(wallet.reserveCalls, 0);
  });

  test('starts from Unknown: highest used 9 and no backup resumes at 14; backup 20 wins', () async {
    wallet.state = const CounterState.unknown();
    wallet.highestUsed = 9;
    final s1 = await okPrepare(
      read: (n) => Ok(n == 1 ? null : hc(15)),
      confirm: (_) => const Ok(null),
    );
    expect(wallet.resumed, [14]);
    expect(s1.stateful, isTrue);
    expect(await s1.reservation?.first(), BigInt.from(14));

    wallet.state = const CounterState.unknown();
    wallet.resumed.clear();
    final s2 = await okPrepare(
      read: (n) => Ok(hc(n == 1 ? 20 : 21)),
      confirm: (_) => const Ok(null),
    );
    expect(wallet.resumed, [20]);
    expect(s2.stateful, isTrue);
    expect(await s2.reservation?.first(), BigInt.from(20));

    wallet.state = const CounterState.unknown();
    wallet.resumed.clear();
    await prefs.saveBackupState(BitcoinNetwork.regtest, hc(30));
    final s3 = await okPrepare(
      read: (n) => Ok(hc(n == 1 ? 20 : 31)),
      confirm: (_) => const Ok(null),
    );
    expect(wallet.resumed, [30]);
    expect(s3.stateful, isTrue);
    expect(await s3.reservation?.first(), BigInt.from(30));
  });

  test('non-Unknown without matching backup key skips resume, and source exception goes stateless', () async {
    wallet.state = CounterState.next(BigInt.from(4));
    final s1 = await okPrepare(
      read: (n) => Ok(n == 1 ? null : hc(5)),
      confirm: (_) => const Ok(null),
    );
    expect(s1.stateful, isTrue);
    expect(wallet.resumed, isEmpty);

    await prefs.saveFingerprint(
      BitcoinNetwork.regtest,
      Fingerprint('73c5da0a'),
    );
    expectStateless(
      await okPrepare(read: (_) => Ok(hc(5)), confirm: (_) => const Ok(null)),
    );
  });

  test(
    'stateless prepare failure returns Err keeping HashcoverError cause',
    () async {
      const err = HashcoverError.insufficientFunds('Not enough funds.');
      wallet.statelessErr = err;
      final r = await runPrepare(
        read: (_) => const Err(BackupMetadataNotReadyFailure()),
        sendAll: true,
      );
      final f =
          (r as Err<PostQuantumSpend, PostApocalypseHashcoverFailure>).failure;
      expect((f.cause, f.logMessage), (err, 'Not enough funds.'));
    },
  );

  test(
    'canSignStateful checks backup, holder, and counters without reserving',
    () async {
      PostApocalypseStatefulSigning makeService(
        Result<BackupHashcoverState?, BackupMetadataFailure> Function() read,
      ) => PostApocalypseStatefulSigning(
        read: (_) async {
          calls.add('read');
          return read();
        },
        confirm: (_, _) => fail('confirm must not be called'),
        source: source,
      );

      wallet.state = CounterState.next(BigInt.from(5));
      expect(
        await makeService(() => Ok(hc(5)))
            .canSignStateful(network: BitcoinNetwork.regtest, wallet: wallet),
        isTrue,
      );
      expect(wallet.reserveCalls, 0);

      expect(
        await makeService(() => const Err(BackupMetadataNotReadyFailure()))
            .canSignStateful(network: BitcoinNetwork.regtest, wallet: wallet),
        isFalse,
      );

      expect(
        await makeService(() => Ok(hc(5, holder: _other)))
            .canSignStateful(network: BitcoinNetwork.regtest, wallet: wallet),
        isFalse,
      );

      wallet.state = const CounterState.exhausted();
      expect(
        await makeService(() => Ok(hc(256)))
            .canSignStateful(network: BitcoinNetwork.regtest, wallet: wallet),
        isFalse,
      );

      wallet.state = const CounterState.unknown();
      wallet.resumed.clear();
      wallet.highestUsed = 9;
      expect(
        await makeService(() => Ok(hc(14)))
            .canSignStateful(network: BitcoinNetwork.regtest, wallet: wallet),
        isTrue,
      );
      expect(wallet.resumed, [14]);
      expect(wallet.reserveCalls, 0);
    },
  );
}
