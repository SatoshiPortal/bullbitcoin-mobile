import 'dart:async';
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

const scenarioKeyHex =
    '0123456789abcdef0123456789abcdef0123456789abcdef'
    '0123456789abcdef0123456789abcdef0123456789abcdef';
const _addr = 'bcrt1qexampleaddress000000000000000000000';
const _net = BitcoinNetwork.regtest;

final class ScenarioCrashError extends Error {}

class _Prep extends Fake implements PreparedSend {
  @override
  SpendPath path;
  @override
  BigInt amountSat = BigInt.from(10000);
  @override
  BigInt feeSat;
  @override
  int shrincsInputs;
  _Prep(this.path, this.shrincsInputs)
    : feeSat = BigInt.from(path == SpendPath.stateful ? 313 : 1592);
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

class ScenarioWalletFake extends Fake implements HashcoverWallet {
  String keyHex = scenarioKeyHex;
  int capacity = 256;
  CounterState state = const CounterState.unknown();
  int? highestUsed;
  int nextShrincsInputs = 1;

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
    if (path == SpendPath.stateful) {
      switch (state) {
        case CounterState_Unknown() || CounterState_Exhausted():
          throw const HashcoverError.noStatefulState('unavailable');
        case CounterState_Next(:final field0) when field0.toInt() >= capacity:
          throw const HashcoverError.notEnoughCounters('used up');
        case CounterState_Next():
      }
      return _Prep(SpendPath.stateful, nextShrincsInputs);
    }
    return _Prep(path, path == SpendPath.stateless ? nextShrincsInputs : 0);
  }

  @override
  Future<CounterReservation> reserveCounters({
    required PreparedSend prepared,
  }) async {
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

final class ScenarioDestination {
  final String name;
  final Map<BitcoinNetwork, BackupHashcoverState?> _states = {};
  final List<int?> writeHistory = [];
  ScenarioDestination(this.name);

  BackupHashcoverState? read([BitcoinNetwork n = _net]) => _states[n];

  void write(BitcoinNetwork n, BackupHashcoverState? s) {
    _states[n] = s;
    writeHistory.add(s?.nextCounter);
  }

  ScenarioDestination copy(String copyName) =>
      ScenarioDestination(copyName).._states.addAll(_states);

  List<String> decreases() {
    final out = <String>[];
    int? prev;
    for (final next in writeHistory) {
      if (prev != null && (next == null || next < prev)) {
        out.add('$name decreased $prev->$next');
      }
      prev = next;
    }
    return out;
  }
}

final class ScenarioChain {
  final List<List<int>> published = [];
  final Map<int, List<String>> signedBy = {};

  int? get highestOnChain => published.fold<int?>(
    null,
    (best, tx) =>
        tx.fold<int?>(best, (acc, c) => acc == null || c > acc ? c : acc),
  );

  void record(String phone, List<int> counters, {required bool publish}) {
    for (final c in counters) {
      (signedBy[c] ??= []).add(phone);
    }
    if (publish) published.add(counters);
  }

  List<String> reuseReasons() => [
    for (final e in signedBy.entries)
      if (e.value.length > 1) 'counter ${e.key} signed by ${e.value.join(',')}',
  ];

  void expectSafe({ScenarioDestination? monotonicDest}) {
    final problems = [...reuseReasons(), ...?monotonicDest?.decreases()];
    expect(problems, isEmpty, reason: problems.join('; '));
  }
}

final class ScenarioPhone {
  final String name;
  final Fingerprint fp;
  final ScenarioChain chain;
  final SharedPreferencesAsync prefsAsync;
  final PostApocalypsePreferencesRepository prefs;
  final ScenarioWalletFake wallet;
  final HashcoverWalletRepository wallets;
  final PostApocalypseBackupSource source;
  late final PostApocalypseStatefulSigning statefulSigning;
  ScenarioDestination? destination;
  bool backupOn;
  bool crashBeforeConfirm = false;
  StreamSubscription<void>? _sub;
  Future<void> _pendingWrite = Future<void>.value();

  ScenarioPhone._({
    required this.name,
    required this.fp,
    required this.chain,
    required this.prefsAsync,
    required this.prefs,
    required this.wallet,
    required this.wallets,
    required this.source,
    this.destination,
    this.backupOn = false,
  }) {
    _sub = source.changes.listen((_) {
      _pendingWrite = _pendingWrite.then((_) async {
        final dest = destination;
        if (backupOn && dest != null) {
          dest.write(_net, await source.current(_net));
        }
      });
    });
    statefulSigning = PostApocalypseStatefulSigning(
      read: (net) async {
        await Future<void>.delayed(Duration.zero);
        final dest = destination;
        if (!backupOn || dest == null) {
          return const Err(BackupMetadataNotReadyFailure());
        }
        return Ok(dest.read(net));
      },
      confirm: (net, st) async {
        await Future<void>.delayed(Duration.zero);
        if (crashBeforeConfirm) throw ScenarioCrashError();
        final dest = destination;
        if (!backupOn || dest == null) {
          return const Err(BackupMetadataNotReadyFailure());
        }
        if (await source.current(net) != st) {
          return const Err(BackupMetadataIncompatibleFailure());
        }
        final written = await source.current(net);
        dest.write(net, written);
        if (written != null &&
            written.key == st.key &&
            written.holder == st.holder &&
            written.nextCounter >= st.nextCounter) {
          return const Ok(null);
        }
        return const Err(BackupMetadataUnexpectedFailure());
      },
      source: source,
    );
  }

  void setDataBackup(ScenarioDestination? dest, {bool enabled = true}) {
    destination = dest;
    backupOn = enabled && dest != null;
  }

  void sync() => wallet.highestUsed = chain.highestOnChain;

  Future<void> flushWrites() async {
    await Future<void>.delayed(Duration.zero);
    await _pendingWrite;
  }

  Future<void> activate() async {
    final hc = hashcoverNetworkFor(_net);
    if (hc == null) throw StateError('Unsupported network: $_net');
    await wallets.open(_net, hc, fp);
    await prefs.saveFingerprint(_net, fp);
    await source.claimOnce(_net, wallet);
    await flushWrites();
  }

  Future<void> restoreBackup(BackupHashcoverState state) async {
    await source.restore(_net, state);
    await flushWrites();
  }

  Future<void> takeOver() async {
    await source.takeOver(_net, wallet);
    await flushWrites();
  }

  Future<void> backgroundWrite() async {
    final dest = destination;
    if (backupOn && dest != null) {
      dest.write(_net, await source.current(_net));
    }
  }

  Future<PostQuantumSpend> prepare({int shrincsInputs = 1}) async {
    wallet.nextShrincsInputs = shrincsInputs;
    final res = await statefulSigning.prepare(
      network: _net,
      wallet: wallet,
      address: _addr,
      amountSat: BigInt.from(10000),
      feeRateSatPerVb: BigInt.from(2),
    );
    return switch (res) {
      Ok(:final value) => value,
      Err(:final failure) => throw StateError('Prepare failed: $failure'),
    };
  }

  Future<List<int>> sign(PostQuantumSpend spend, {bool publish = true}) async {
    final res = spend.reservation;
    if (!spend.stateful || res == null) return const [];
    final counters = [
      for (
        var i = (await res.first()).toInt();
        i < (await res.nextAfter()).toInt();
        i++
      )
        i,
    ];
    chain.record(name, counters, publish: publish);
    return counters;
  }

  Future<({bool stateful, List<int> counters})> pay({
    bool publish = true,
    int shrincsInputs = 1,
  }) async {
    final spend = await prepare(shrincsInputs: shrincsInputs);
    return (
      stateful: spend.stateful,
      counters: await sign(spend, publish: publish),
    );
  }

  Future<List<({bool stateful, List<int> counters})>> payMany(
    int count, {
    bool Function(int i)? publishAt,
  }) async => [
    for (var i = 0; i < count; i++)
      await pay(publish: publishAt == null || publishAt(i)),
  ];

  Future<Map<String, Object>> snapshotPrefs() async => {
    for (final e in (await prefsAsync.getAll()).entries) e.key: ?e.value,
  };

  Future<void> dispose() async {
    await _sub?.cancel();
    wallets.dispose();
    source.dispose();
  }
}

final class ScenarioRig {
  final Directory root;
  final Secrets secrets;
  final Fingerprint fp;
  final ScenarioChain chain = ScenarioChain();
  final List<ScenarioPhone> _phones = [];
  final SharedPreferencesAsyncPlatform? _prevPlatform;
  ScenarioRig._(this.root, this.secrets, this.fp, this._prevPlatform);

  static Future<ScenarioRig> create() async {
    final prev = SharedPreferencesAsyncPlatform.instance;
    FakeSecureStoragePlatform().install();
    final root = Directory.systemTemp.createTempSync('pa_recovery_');
    final secrets = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => root.path,
    );
    final imported = await secrets.import(
      words: '${'abandon ' * 11}about'.split(' '),
      language: Language.english,
    );
    final fp = switch (imported) {
      Ok(:final value) => value.id,
      Err(:final failure) => throw StateError('Import failed: $failure'),
    };
    return ScenarioRig._(root, secrets, fp, prev);
  }

  Future<ScenarioPhone> addPhone(
    String name, {
    ScenarioDestination? destination,
    bool backupOn = false,
    int capacity = 256,
    Map<String, Object>? initialPrefs,
  }) async {
    final platform = initialPrefs == null
        ? InMemorySharedPreferencesAsync.empty()
        : InMemorySharedPreferencesAsync.withData(initialPrefs);
    SharedPreferencesAsyncPlatform.instance = platform;
    final prefsAsync = SharedPreferencesAsync();
    final prefs = PostApocalypsePreferencesRepository(prefsAsync);
    final wallet = ScenarioWalletFake()..capacity = capacity;
    final phoneDir = Directory('${root.path}/$name')..createSync();
    final wallets = HashcoverWalletRepository(
      secrets: secrets,
      supportDir: () async => phoneDir,
      opener: (_, _, _, _) async => Ok(wallet),
    );
    final source = PostApocalypseBackupSource(prefs: prefs, wallets: wallets);
    final phone = ScenarioPhone._(
      name: name,
      fp: fp,
      chain: chain,
      prefsAsync: prefsAsync,
      prefs: prefs,
      wallet: wallet,
      wallets: wallets,
      source: source,
      destination: destination,
      backupOn: backupOn && destination != null,
    );
    _phones.add(phone);
    return phone;
  }

  Future<ScenarioPhone> clonePhone(ScenarioPhone from, String name) async {
    final cloned = await addPhone(
      name,
      destination: from.destination,
      backupOn: from.backupOn,
      capacity: from.wallet.capacity,
      initialPrefs: await from.snapshotPrefs(),
    );
    cloned.wallet
      ..keyHex = from.wallet.keyHex
      ..state = from.wallet.state
      ..highestUsed = from.wallet.highestUsed
      ..nextShrincsInputs = from.wallet.nextShrincsInputs;
    if ((await cloned.prefs.readFingerprint(_net)) case Ok(value: final f?)) {
      final hc = hashcoverNetworkFor(_net);
      if (hc != null) await cloned.wallets.open(_net, hc, f);
    }
    return cloned;
  }

  Future<void> dispose() async {
    for (final p in _phones) {
      await p.dispose();
    }
    SharedPreferencesAsyncPlatform.instance = _prevPlatform;
    if (root.existsSync()) root.deleteSync(recursive: true);
  }
}
