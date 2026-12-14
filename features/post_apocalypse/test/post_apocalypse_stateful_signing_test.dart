import 'package:flutter_test/flutter_test.dart';
import 'package:hashcover/hashcover.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/src/data/post_apocalypse_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _k1 =
    '0123456789abcdef0123456789abcdef0123456789abcdef'
    '0123456789abcdef0123456789abcdef0123456789abcdef';
const _k2 =
    'fedcba9876543210fedcba9876543210fedcba9876543210'
    'fedcba9876543210fedcba9876543210fedcba9876543210';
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
  HashcoverError? counterStateErr;
  int? highestUsed;
  HashcoverError? statelessErr;
  final List<int> resumed = [];
  final List<SpendPath> paths = [];
  int reserveCalls = 0;
  bool throwOnReserve = false;

  _W(this.calls);

  @override
  Future<String> shrincsPublicKeyHex() async => keyHex;
  @override
  Future<BigInt> statefulCapacity() async => BigInt.from(capacity);
  @override
  Future<CounterState> counterState() async {
    if (counterStateErr case final err?) throw err;
    return state;
  }

  @override
  Future<BigInt?> highestUsedCounter() async => switch (highestUsed) {
    final h? => BigInt.from(h),
    null => null,
  };

  @override
  Future<CounterState> resumeCounter({required BigInt next}) async {
    calls.add('resume');
    resumed.add(next.toInt());
    return state = CounterState.next(next);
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
    if (throwOnReserve) {
      throw const HashcoverError.notEnoughCounters('used up');
    }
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
  late PostApocalypsePreferencesRepository prefs;
  late List<String> calls;
  late _W wallet;
  late PostApocalypseStatefulSigning signing;

  setUp(() {
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = prev);
    prefs = PostApocalypsePreferencesRepository();
    calls = <String>[];
    wallet = _W(calls);
    signing = PostApocalypseStatefulSigning(prefs: prefs);
  });

  Future<Result<PostQuantumSpend, PostApocalypseHashcoverFailure>> runPrepare({
    BitcoinNetwork network = BitcoinNetwork.regtest,
    bool sendAll = false,
  }) => signing.prepare(
    network: network,
    wallet: wallet,
    address: _addr,
    amountSat: sendAll ? null : BigInt.from(10000),
    feeRateSatPerVb: BigInt.from(2),
  );

  Future<PostQuantumSpend> okPrepare({
    BitcoinNetwork network = BitcoinNetwork.regtest,
  }) async => (await runPrepare(
    network: network,
  ) as Ok<PostQuantumSpend, PostApocalypseHashcoverFailure>).value;

  void expectStateless(PostQuantumSpend spend) => expect(
    (spend.stateful, spend.reservation, spend.prepared.path),
    (false, null, SpendPath.stateless),
  );

  test('unknown signs stateless and resumeCounter is never called', () async {
    wallet.state = const CounterState.unknown();
    final spend = await okPrepare();
    expectStateless(spend);
    expect(wallet.resumed, isEmpty);
    expect(wallet.reserveCalls, 0);
    expect(wallet.paths, [SpendPath.stateless]);
  });

  test('counterState throwing StateStore makes canSignStateful false and prepare stateless without reserving', () async {
    wallet.counterStateErr = const HashcoverError.stateStore(
      'SHRINCS state file is corrupt',
    );
    expect(
      await signing.canSignStateful(
        network: BitcoinNetwork.regtest,
        wallet: wallet,
      ),
      isFalse,
    );
    final spend = await okPrepare();
    expectStateless(spend);
    expect(wallet.reserveCalls, 0);
    expect(wallet.resumed, isEmpty);
    expect(wallet.paths, [SpendPath.stateless]);
    expect(
      await prefs.readOtherPhoneSigned(BitcoinNetwork.regtest, _k1),
      isFalse,
    );
  });

  test(
    'Next(n) with highest < n or null prepares stateful without reserving',
    () async {
      wallet.state = CounterState.next(BigInt.from(5));
      wallet.highestUsed = null;
      final s1 = await okPrepare();
      expect(
        (s1.stateful, s1.reservation, s1.prepared.path),
        (true, null, SpendPath.stateful),
      );
      expect(wallet.reserveCalls, 0);
      expect(wallet.resumed, isEmpty);
    },
  );

  test('highest == n and highest > n go stateless and save flag', () async {
    Future<bool> flagged(BitcoinNetwork n) =>
        prefs.readOtherPhoneSigned(n, _k1);
    wallet.state = CounterState.next(BigInt.from(5));
    wallet.highestUsed = 5;
    expectStateless(await okPrepare());
    expect(
      (wallet.reserveCalls, await flagged(BitcoinNetwork.regtest)),
      (0, true),
    );
    expect(await flagged(BitcoinNetwork.testnet), isFalse);

    wallet.highestUsed = 8;
    expectStateless(await okPrepare(network: BitcoinNetwork.testnet));
    expect(
      (wallet.reserveCalls, await flagged(BitcoinNetwork.testnet)),
      (0, true),
    );
  });

  test(
    'flag set for this key forces stateless even when highest < n',
    () async {
      await prefs.saveOtherPhoneSigned(BitcoinNetwork.regtest, _k1);
      wallet.state = CounterState.next(BigInt.from(5));
      wallet.highestUsed = 2;

      expectStateless(await okPrepare());
      expect(wallet.reserveCalls, 0);
      expect(wallet.paths, [SpendPath.stateless]);
    },
  );

  test(
    'flag set for another key prepares stateful without reserving',
    () async {
      await prefs.saveOtherPhoneSigned(BitcoinNetwork.regtest, _k2);
      wallet.keyHex = _k1;
      wallet.state = CounterState.next(BigInt.from(5));
      wallet.highestUsed = 4;

      final spend = await okPrepare();
      expect((spend.stateful, spend.reservation), (true, null));
      expect(wallet.reserveCalls, 0);
    },
  );

  test(
    'n == capacity and exhausted go stateless without setting flag',
    () async {
      wallet.capacity = 8;
      wallet.state = CounterState.next(BigInt.from(8));
      expectStateless(await okPrepare());
      wallet.state = const CounterState.exhausted();
      expectStateless(await okPrepare());
      expect(wallet.reserveCalls, 0);
      expect(
        await prefs.readOtherPhoneSigned(BitcoinNetwork.regtest, _k1),
        isFalse,
      );
    },
  );

  test(
    'stateless prepare failure returns Err keeping HashcoverError cause',
    () async {
      const err = HashcoverError.insufficientFunds('Not enough funds.');
      wallet.statelessErr = err;
      final f = (await runPrepare(
        sendAll: true,
      ) as Err<PostQuantumSpend, PostApocalypseHashcoverFailure>).failure;
      expect((f.cause, f.logMessage), (err, 'Not enough funds.'));
    },
  );

  test('canSignStateful mirrors checks, sets flag on tripwire, and never reserves or resumes', () async {
    Future<bool> canSign() => signing.canSignStateful(
      network: BitcoinNetwork.regtest,
      wallet: wallet,
    );
    wallet.state = const CounterState.unknown();
    expect(await canSign(), isFalse);

    wallet.state = CounterState.next(BigInt.from(5));
    wallet.highestUsed = 4;
    expect(await canSign(), isTrue);

    wallet.state = CounterState.next(BigInt.from(8));
    wallet.capacity = 8;
    expect(await canSign(), isFalse);

    wallet.state = const CounterState.exhausted();
    expect(await canSign(), isFalse);

    wallet.capacity = 256;
    wallet.state = CounterState.next(BigInt.from(5));
    wallet.highestUsed = 5;
    expect(await canSign(), isFalse);
    expect(
      await prefs.readOtherPhoneSigned(BitcoinNetwork.regtest, _k1),
      isTrue,
    );

    wallet.highestUsed = null;
    expect(await canSign(), isFalse);
    expect(wallet.reserveCalls, 0);
    expect(wallet.resumed, isEmpty);
  });

  test('prepare never reserves across repeated calls', () async {
    wallet.state = CounterState.next(BigInt.from(5));
    wallet.highestUsed = 4;
    for (var i = 0; i < 3; i++) {
      final spend = await okPrepare();
      expect((spend.stateful, spend.reservation), (true, null));
    }
    expect(wallet.reserveCalls, 0);
    expect(wallet.state, CounterState.next(BigInt.from(5)));
  });

  test('reserve reserves once and returns reservation', () async {
    wallet.state = CounterState.next(BigInt.from(5));
    wallet.highestUsed = 4;
    final spend = await okPrepare();
    expect(wallet.reserveCalls, 0);

    final res = await signing.reserve(
      network: BitcoinNetwork.regtest,
      wallet: wallet,
      prepared: spend.prepared,
    );
    expect(res, isNotNull);
    expect(await res?.first(), BigInt.from(5));
    expect(await res?.nextAfter(), BigInt.from(6));
    expect(wallet.reserveCalls, 1);
    expect(wallet.state, CounterState.next(BigInt.from(6)));
  });

  test('reserve returns null with flag set, highest >= next, or reserveCounters throwing', () async {
    wallet.state = CounterState.next(BigInt.from(5));
    wallet.highestUsed = 4;
    final spend = await okPrepare();

    await prefs.saveOtherPhoneSigned(BitcoinNetwork.regtest, _k1);
    expect(
      await signing.reserve(
        network: BitcoinNetwork.regtest,
        wallet: wallet,
        prepared: spend.prepared,
      ),
      isNull,
    );
    expect(wallet.reserveCalls, 0);

    await prefs.saveOtherPhoneSigned(BitcoinNetwork.testnet, _k2);
    wallet.keyHex = _k2;
    wallet.highestUsed = 5;
    expect(
      await signing.reserve(
        network: BitcoinNetwork.regtest,
        wallet: wallet,
        prepared: spend.prepared,
      ),
      isNull,
    );
    expect(wallet.reserveCalls, 0);
    expect(
      await prefs.readOtherPhoneSigned(BitcoinNetwork.regtest, _k2),
      isTrue,
    );

    wallet.keyHex = _k1;
    wallet.highestUsed = 4;
    wallet.throwOnReserve = true;
    expect(
      await signing.reserve(
        network: BitcoinNetwork.testnet,
        wallet: wallet,
        prepared: spend.prepared,
      ),
      isNull,
    );
    expect(wallet.reserveCalls, 1);
    expect(
      await prefs.readOtherPhoneSigned(BitcoinNetwork.testnet, _k1),
      isFalse,
    );
  });
}
