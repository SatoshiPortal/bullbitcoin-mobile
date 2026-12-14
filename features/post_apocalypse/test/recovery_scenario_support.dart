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
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const scenarioKeyHex =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _net = BitcoinNetwork.regtest;

class _Env extends Fake implements ActiveEnvironmentReader {
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => const Ok(Environment.regtest);
}

class _Inv extends Fake implements WalletInventory {
  final Fingerprint fp;
  _Inv(this.fp);
  @override
  Future<Result<WalletSelection, SecretFailure>> walletsForNetwork(
    Network _,
  ) async => Ok(
    walletSelectionForTesting([
      walletRegistrationForTesting(
        id: 'w',
        network: _net,
        isDefault: true,
        secretFingerprint: fp,
      ),
    ]),
  );
}

class _Prep extends Fake implements PreparedSend {
  @override
  final SpendPath path;
  @override
  final int shrincsInputs;
  @override
  BigInt amountSat = BigInt.from(10000);
  @override
  BigInt get feeSat => BigInt.from(path == SpendPath.stateful ? 313 : 1592);
  _Prep(this.path, this.shrincsInputs);
}

class _Res extends Fake implements CounterReservation {
  final int _first, _count;
  _Res(this._first, this._count);
  @override
  Future<BigInt> first() async => BigInt.from(_first);
  @override
  Future<BigInt> nextAfter() async => BigInt.from(_first + _count);
}

class _Electrum implements PostApocalypseElectrum {
  @override
  Future<Result<T, PostApocalypseFailure>> run<T>({
    required BitcoinNetwork network,
    required Future<T> Function(ElectrumConnection connection) operation,
  }) async => Ok(
    await operation(
      const ElectrumConnection(
        url: 'ssl://electrum.example:50002',
        retry: 1,
        validateDomain: true,
      ),
    ),
  );
}

class ScenarioWalletFake extends Fake implements HashcoverWallet {
  final ScenarioChain chain;
  String keyHex = scenarioKeyHex;
  int capacity = 256, nextInputs = 1, _txCount = 0;
  CounterState state = const CounterState.unknown();
  int? highestUsed;
  ScenarioWalletFake(this.chain);

  @override
  Future<void> sync_({required ElectrumConnection connection}) async {
    highestUsed = chain.highestOnChain;
    _txCount = chain.txCount;
  }

  @override
  Future<List<HashcoverTx>> transactions() async => List.generate(
    _txCount,
    (i) => HashcoverTx(
      txid: 'tx_$i',
      receivedSat: BigInt.zero,
      sentSat: BigInt.zero,
    ),
  );
  @override
  Future<String> shrincsPublicKeyHex() async => keyHex;
  @override
  Future<BigInt> statefulCapacity() async => BigInt.from(capacity);
  @override
  Future<CounterState> counterState() async => state;
  @override
  Future<BigInt?> highestUsedCounter() async =>
      highestUsed == null ? null : BigInt.from(highestUsed ?? 0);
  @override
  Future<CounterState> resumeCounter({required BigInt next}) async =>
      state = next.toInt() >= capacity
      ? const CounterState.exhausted()
      : CounterState.next(next);

  @override
  Future<PreparedSend> prepareSend({
    required String address,
    BigInt? amountSat,
    required BigInt feeRateSatPerVb,
    required SpendPath path,
  }) async {
    return switch (path) {
      SpendPath.stateful => switch (state) {
        CounterState_Next(:final field0) when field0.toInt() < capacity =>
          _Prep(path, nextInputs),
        _ => throw const HashcoverError.noStatefulState('unavailable'),
      },
      _ => _Prep(path, path == SpendPath.stateless ? nextInputs : 0),
    };
  }

  @override
  Future<CounterReservation> reserveCounters({
    required PreparedSend prepared,
  }) async {
    if (state case CounterState_Next(:final field0)) {
      final first = field0.toInt(), next = first + prepared.shrincsInputs;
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

final class ScenarioChain {
  int txCount = 0;
  int? highestOnChain;
  final Map<int, List<String>> signedBy = {};

  void fund() => txCount++;

  void record(String phone, List<int> counters, {required bool publish}) {
    for (final c in counters) {
      (signedBy[c] ??= []).add(phone);
    }
    if (!publish) return;
    txCount++;
    for (final c in counters) {
      highestOnChain = (highestOnChain ?? -1) < c ? c : highestOnChain;
    }
  }

  void expectSafe() {
    final p = [
      for (final e in signedBy.entries)
        if (e.value.length > 1)
          'counter ${e.key} signed by ${e.value.join(',')}',
    ];
    expect(p, isEmpty, reason: p.join('; '));
  }
}

final class ScenarioPhone {
  final String name;
  final SharedPreferencesAsync prefsAsync = SharedPreferencesAsync();
  late final prefs = PostApocalypsePreferencesRepository(prefsAsync);
  late final signing = PostApocalypseStatefulSigning(prefs: prefs);
  final ScenarioWalletFake wallet;
  late final PostApocalypseCapability cap;

  ScenarioPhone._(this.name, ScenarioRig rig, int capacity)
    : wallet = ScenarioWalletFake(rig.chain)..capacity = capacity {
    final dir = Directory('${rig.root.path}/$name')..createSync();
    final wallets = HashcoverWalletRepository(
      secrets: rig.secrets,
      supportDir: () async => dir,
      opener: (_, _, _, _) async => Ok(wallet),
    );
    cap = PostApocalypseCapability(
      env: _Env(),
      inv: _Inv(rig.fp),
      wallets: wallets,
      prefs: prefs,
      electrum: _Electrum(),
    );
  }

  Future<void> activate() async {
    expect(await cap.activate(), isA<Ok<void, PostApocalypseFailure>>());
    await sync();
  }

  Future<void> sync() async => expect(
    await cap.syncedWallet(),
    isA<Ok<HashcoverWallet, PostApocalypseFailure>>(),
  );

  Future<PostQuantumSpend> prepare({int shrincsInputs = 1}) async {
    wallet.nextInputs = shrincsInputs;
    final r = await signing.prepare(
      network: _net,
      wallet: wallet,
      address: 'bcrt1qexampleaddress000000000000000000000',
      amountSat: BigInt.from(10000),
      feeRateSatPerVb: BigInt.from(2),
    );
    return (r as Ok<PostQuantumSpend, PostApocalypseHashcoverFailure>).value;
  }

  Future<CounterReservation?> reserve(PostQuantumSpend s) => s.stateful
      ? signing.reserve(network: _net, wallet: wallet, prepared: s.prepared)
      : Future<CounterReservation?>.value(null);

  Future<List<int>> sign(PostQuantumSpend s, {bool publish = true}) async {
    final r = await reserve(s);
    final c = <int>[];
    if (s.stateful && r != null) {
      final lo = (await r.first()).toInt(), hi = (await r.nextAfter()).toInt();
      for (var i = lo; i < hi; i++) {
        c.add(i);
      }
    }
    wallet.chain.record(name, c, publish: publish);
    return c;
  }

  Future<({bool stateful, List<int> counters})> pay({
    bool publish = true,
    int shrincsInputs = 1,
  }) async {
    final s = await prepare(shrincsInputs: shrincsInputs);
    return (stateful: s.stateful, counters: await sign(s, publish: publish));
  }

  Future<List<({bool stateful, List<int> counters})>> payMany(
    int n, {
    bool Function(int i)? publishAt,
  }) async => [
    for (var i = 0; i < n; i++)
      await pay(publish: publishAt == null || publishAt(i)),
  ];
}

final class ScenarioRig {
  final Directory root;
  final Secrets secrets;
  final Fingerprint fp;
  final ScenarioChain chain = ScenarioChain();
  final List<ScenarioPhone> _phones = [];
  final SharedPreferencesAsyncPlatform? _prev;
  ScenarioRig._(this.root, this.secrets, this.fp, this._prev);

  static Future<ScenarioRig> create() async {
    final prev = SharedPreferencesAsyncPlatform.instance;
    FakeSecureStoragePlatform().install();
    final root = Directory.systemTemp.createTempSync('pa_recovery_');
    final secrets = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => root.path,
    );
    final res = await secrets.import(
      words: '${'abandon ' * 11}about'.split(' '),
      language: Language.english,
    );
    return ScenarioRig._(
      root,
      secrets,
      (res as Ok<Secret, SecretFailure>).value.id,
      prev,
    );
  }

  ScenarioPhone addPhone(
    String name, {
    int capacity = 256,
    Map<String, Object>? initialPrefs,
  }) {
    SharedPreferencesAsyncPlatform.instance = initialPrefs == null
        ? InMemorySharedPreferencesAsync.empty()
        : InMemorySharedPreferencesAsync.withData(initialPrefs);
    final phone = ScenarioPhone._(name, this, capacity);
    _phones.add(phone);
    return phone;
  }

  Future<ScenarioPhone> join(String name, {int capacity = 256}) async {
    final p = addPhone(name, capacity: capacity);
    await p.activate();
    return p;
  }

  /// Models a cloned install: prefs copy over, counter folder is absent.
  Future<ScenarioPhone> clonePhone(ScenarioPhone from, String name) async {
    final snap = {
      for (final e in (await from.prefsAsync.getAll()).entries) e.key: ?e.value,
    };
    return addPhone(name, capacity: from.wallet.capacity, initialPrefs: snap)
      ..wallet.keyHex = from.wallet.keyHex;
  }

  void dispose() {
    for (final p in _phones) {
      p.cap.dispose();
    }
    SharedPreferencesAsyncPlatform.instance = _prev;
    if (root.existsSync()) root.deleteSync(recursive: true);
  }
}
