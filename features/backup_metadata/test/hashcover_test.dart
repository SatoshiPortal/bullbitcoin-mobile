import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_metadata/setup.dart' hide MetadataBackupInventory;
import 'package:backup_metadata/src/domain/repositories/backup_metadata_repository.dart';
import 'package:backup_metadata/src/domain/usecases/apply_restore_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/configure_backup_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/discover_backups_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/get_backup_summary_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/preview_restore_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/run_backup_usecase.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:labels/backup.dart';
import 'package:primitives/primitives.dart';

import 'support/fake_backup_secrets.dart';
import 'support/memory_backup_storage.dart';
import 'support/round_trip_support.dart';

const _k =
    '0123456789abcdef0123456789abcdef0123456789abcdef'
    '0123456789abcdef0123456789abcdef0123456789abcdef';
const _h1 = 'abcdef0123456789abcdef0123456789';
const _h2 = '11111111111111111111111111111111';
const _sp =
    'tsp1qqdpels3srq45dlezqvk20t3dlueftry6p5thc7msjm0s6jm3g84jzq5rxzzunfck'
    '6d45va2jcqxk429agt3e4klf3vzmcgp3zqthryhhqgnz4k3n';
const _xp =
    'tpubDC5FSnBiZDMmhiuCmWAYsLwgLYrrT9rAqvTySfuCCrgsWz8wxMXUS9Tb9iVMvcRbvF'
    'cAHGkMD5Kx8koh4GquNGNTfohfk7pgjhaPCdXpoba';
const _net = BitcoinNetwork.testnet;

typedef _F<T> = Future<Result<T, BackupMetadataFailure>>;

BackupHashcoverState _hc(int n, [String h = _h1]) =>
    BackupHashcoverState(key: _k, nextCounter: n, holder: h);

Map<String, Object?> _hcM(int n) => {
  'key': _k,
  'next_counter': n,
  'holder': _h1,
};

BackupGroup _g([bool d = true]) {
  final p = d ? 'd34db33f' : 'cafebabe', w = d ? 'w1' : 'w2';
  final e = 'wpkh([$p/84h/1h/0h]$_xp/0/*)', i = 'wpkh([$p/84h/1h/0h]$_xp/1/*)';
  return BackupGroup(
    id: d ? 'group' : 'other',
    displayName: d ? 'g' : 'o',
    network: _net,
    bitcoinWalletIds: [w],
    liquidWalletIds: const [],
    seedBackupVerified: true,
    bitcoinPublicDescriptors: [e, i],
    isDefault: d,
    secretReference: d ? '01234567' : '89abcdef',
    wallets: [
      BackupWallet(
        walletId: w,
        network: _net,
        scriptType: ScriptType.bip84,
        externalDescriptor: e,
        internalDescriptor: i,
        watchOnly: false,
      ),
    ],
  );
}

BackupContent _c({BackupSilentAccount? s, BackupHashcoverState? hc}) =>
    BackupContent(
      labels: LabelsSnapshot(
        records: const [],
        unattributedCount: 0,
        skippedCount: 0,
      ),
      wallets: _g().wallets,
      derivations: const [],
      silentAccount: s,
      hashcover: hc,
    );

T _ok<T>(Result<T, BackupMetadataFailure> r) =>
    (r as Ok<T, BackupMetadataFailure>).value;

Map<String, dynamic> _doc(Uint8List f) => jsonDecode(
  utf8.decode(f.sublist(4, 4 + ByteData.sublistView(f).getUint32(0))),
) as Map<String, dynamic>;

Map _bull(Map<String, dynamic> d) => (d['proprietary'] as Map)['bull'] as Map;

Uint8List _frame(Map<String, dynamic> doc) {
  final b = utf8.encode(jsonEncode(doc));
  var sz = 256;
  while (sz < b.length + 4) {
    sz *= 2;
  }
  final out = Uint8List(sz)..setRange(4, b.length + 4, b);
  ByteData.sublistView(out).setUint32(0, b.length);
  return out;
}

final class _Unauth extends Fake implements BackupSecretsPort {
  final _i = FakeBackupSecrets();
  @override
  _F<BackupSessionRef> session() => _i.session();
  @override
  _F<({List<OpenedBackup?> entries, bool incomplete})> open(
    BackupSessionRef s,
    List<Uint8List> e,
    Set<String> p,
  ) async => Ok((entries: List.filled(e.length, null), incomplete: false));
}

final class _Source implements BackupHashcoverSource {
  final Map<BitcoinNetwork, BackupHashcoverState> states = {};
  final events = StreamController<void>.broadcast();
  final List<(BitcoinNetwork, BackupHashcoverState)> restored = [];
  @override
  Future<BackupHashcoverState?> current(BitcoinNetwork n) async => states[n];
  @override
  Stream<void> get changes => events.stream;
  @override
  Future<void> restore(BitcoinNetwork n, BackupHashcoverState s) async =>
      restored.add((n, s));
}

final class _Inventory implements BackupInventoryPort {
  List<BackupGroup> groups;
  _Inventory(this.groups);
  @override
  _F<BackupInventory> read() async =>
      Ok(BackupInventory(groups: groups, unsupported: const []));
}

final class _Attention implements BackupAttentionPort {
  @override
  Future<void> announce(BackupSessionRef session) async {}
}

void main() {
  const codec = SeedBackupMetadataCodec();
  final s7 = _hc(7);

  group('codec', () {
    test('v5 round trip and v3/v4 unchanged', () async {
      final g = _g();
      const sa = BackupSilentAccount(address: _sp, scanFloor: 42);
      for (final s in [null, sa]) {
        final p = _ok(await codec.prepare(g, _c(s: s, hc: s7))).plaintext;
        final b = _bull(_doc(p));
        expect((b['v'], b.containsKey('silent')), (5, s != null));
        expect(b['hashcover'], _hcM(7));
        final dec = _ok(codec.decode(g, p));
        expect((dec?.hashcover, dec?.silentAccount?.address), (s7, s?.address));
        final u = _bull(_doc(_ok(await codec.prepare(g, _c(s: s))).plaintext));
        expect(
          (u['v'], u.containsKey('hashcover')),
          (s == null ? 3 : 4, false),
        );
      }
      for (final counter in [0, 65536]) {
        final state = _hc(counter);
        final p = _ok(await codec.prepare(g, _c(hc: state))).plaintext;
        final dec = _ok(codec.decode(g, p));
        expect(dec?.hashcover, state);
      }
    });

    test('rejects invalid hashcover objects and versions', () async {
      final g = _g();
      final bytes = _ok(await codec.prepare(g, _c(hc: s7))).plaintext;
      Map<String, dynamic> hc(Map<String, dynamic> d) =>
          _bull(d)['hashcover'] as Map<String, dynamic>;
      for (final fn in <void Function(Map<String, dynamic>)>[
        (d) => hc(d)['extra'] = 1,
        (d) => hc(d).remove('holder'),
        (d) => hc(d)['key'] = _k.substring(0, 95),
        (d) => hc(d)['key'] = _k.toUpperCase(),
        (d) => hc(d)['next_counter'] = -1,
        (d) => hc(d)['next_counter'] = 65537,
        (d) => hc(d)['holder'] = 'z' * 32,
        (d) => _bull(d).remove('hashcover'),
        (d) => _bull(d)['v'] = 4,
      ]) {
        final d = _doc(bytes);
        fn(d);
        expect(codec.decode(g, _frame(d)), isA<Err>());
      }
      const sa = BackupSilentAccount(address: _sp, scanFloor: 0);
      final v4 = _doc(_ok(await codec.prepare(g, _c(s: sa))).plaintext);
      _bull(v4)['hashcover'] = _hcM(0);
      expect(codec.decode(g, _frame(v4)), isA<Err>());
    });
  });

  group('feature integration', () {
    late Directory dir;
    late MemoryBackupStorage storage;
    late FakeBackupSecrets secrets;
    late MemoryLabels labels;
    late _Inventory inventory;
    late _Source source;

    (GetIt, BackupMetadataFeature) setup({
      _Source? src,
      String sub = 'a',
      BackupSecretsPort? customSecrets,
      Duration timeout = const Duration(seconds: 60),
    }) {
      final l = GetIt.asNewInstance();
      final j = File('${dir.path}/$sub.sqlite');
      BackupMetadataLocator.setup(
        locator: l,
        store: BackupMetadataStore(path: j.path, key: testJournalKey),
        inventory: inventory,
        labels: labels,
        codec: codec,
        secrets: customSecrets ?? secrets,
        storages: [storage],
        attention: _Attention(),
        hashcover: src,
      );
      final run = l<RunBackupUsecase>();
      late final BackupMetadataFeature f;
      f = BackupMetadataFeature.forTesting(
        l,
        [storage.destination],
        BackupMetadataTrigger(
          run: run,
          changes: [labels.changes, if (src != null) src.changes],
          hasJournal: j.existsSync,
          afterRun: () => f.refreshSummary(),
          debounce: const Duration(milliseconds: 20),
        ),
        l<GetBackupSummaryUsecase>(),
        run,
        l<BackupMetadataRepository>(),
        src,
        timeout,
        j.existsSync,
      );
      return (l, f);
    }

    Future<void> enable(GetIt l, [Set<String> gs = const {'group'}]) =>
        l<ConfigureBackupUsecase>().execute(
          destination: storage.destination,
          groups: gs,
        );
    Future<void> boot(GetIt l, [Set<String> gs = const {'group'}]) async {
      await enable(l, gs);
      await l<RunBackupUsecase>().execute();
    }

    _F<void> conf(BackupMetadataFeature f, BackupHashcoverState s) =>
        f.confirmHashcoverState(_net, s);
    _F<BackupHashcoverState?> rd(BackupMetadataFeature f) =>
        f.readHashcoverState(_net);
    Completer<void> gate() {
      final c = Completer<void>();
      addTearDown(() => c.isCompleted ? null : c.complete());
      return c;
    }

    Future<void> putRemote(int yr, {BackupHashcoverState? hc}) async {
      final p = _ok(await codec.prepare(_g(), _c(hc: hc))).plaintext;
      storage.objects[StoredObject(
            id: '$yr',
            name: 'bull-data-$yr.bullmeta',
            size: p.length,
            createdAt: DateTime.utc(yr),
            durability: Durability.durable,
          )] =
          p;
    }

    Future<void> applyRestore(GetIt l) async {
      final d = _ok(
        await l<DiscoverBackupsUsecase>().execute(storage.destination),
      ).single;
      final p = _ok(await l<PreviewRestoreUsecase>().execute(d));
      await l<ApplyRestoreUsecase>().execute(d, p, MergeChoices({}));
    }

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('hashcover-test');
      storage = MemoryBackupStorage();
      secrets = FakeBackupSecrets();
      labels = MemoryLabels();
      inventory = _Inventory([_g()]);
      source = _Source()..states[_net] = s7;
    });

    tearDown(() async {
      await source.events.close();
      await dir.delete(recursive: true);
    });

    test('writes default only, none without source, and triggers', () async {
      final (l0, _) = setup(sub: 'nosrc');
      await boot(l0);
      final b0 = _bull(_doc(storage.objects.values.single));
      expect((b0['v'], b0.containsKey('hashcover')), (3, false));

      storage = MemoryBackupStorage();
      inventory.groups = [_g(), _g(false)];
      final (l1, f1) = setup(src: source);
      f1.trigger.start();
      addTearDown(f1.trigger.dispose);
      await boot(l1, {'group', 'other'});
      final vs = [for (final b in storage.objects.values) _bull(_doc(b))['v']];
      expect(vs..sort(), [3, 5]);

      source.states[_net] = _hc(8);
      source.events.add(null);
      for (var i = 0; i < 40 && storage.created < 3; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(storage.created, 3);
    });

    test('confirmHashcoverState ok, off, write-fail, disagree', () async {
      final (loc, f) = setup(src: source);
      expect(await conf(f, s7), isA<Err>());
      await enable(loc);
      expect(await conf(f, s7), isA<Ok>());
      expect(await conf(f, _hc(6)), isA<Err>());
      storage.failCreate = true;
      source.states[_net] = _hc(8);
      expect(await conf(f, _hc(8)), isA<Err>());
    });

    test('confirmHashcoverState times out and waits on active runs', () async {
      final g0 = gate();
      storage.onList = () => g0.future;
      const ms40 = Duration(milliseconds: 40);
      final (locT, fast) = setup(src: source, sub: 't', timeout: ms40);
      await enable(locT);
      expect(await conf(fast, s7), isA<Err>());
      storage.onList = null;
      g0.complete();
      await locT<RunBackupUsecase>().activeRun;

      storage = MemoryBackupStorage();
      final (loc, f) = setup(src: source, sub: 'w');
      await enable(loc);
      Future<void> duringRun(int init, Future<void> Function() body) async {
        source.states[_net] = _hc(init);
        final entered = gate(), release = gate();
        storage.onRead = () {
          if (!entered.isCompleted) entered.complete();
          return release.future;
        };
        final run = loc<RunBackupUsecase>().execute();
        await entered.future;
        await body();
        storage.onRead = null;
        release.complete();
        await run;
      }

      late Future<Result<void, BackupMetadataFailure>> pending;
      await duringRun(4, () async {
        source.states[_net] = _hc(5);
        pending = conf(f, _hc(5));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(storage.created, 1, reason: 'never start two runs at once');
        source.states[_net] = _hc(6);
      });
      expect(await pending, isA<Ok>());
      expect(storage.created, 2);

      await duringRun(7, () async {
        pending = conf(f, s7);
      });
      expect(await pending, isA<Ok>());
      expect(storage.created, 3);
    });

    test('readHashcoverState reads destination despite journal', () async {
      final (loc, f) = setup(src: source);
      expect(await rd(f), isA<Err>());
      await boot(loc);

      final newer = _hc(12, _h2);
      await putRemote(2027, hc: newer);
      expect(_ok(await rd(f)), newer);
      await putRemote(2028);
      expect(_ok(await rd(f)), isNull);

      storage.failAuthorize = const BackupStorageUnavailableFailure();
      expect(await rd(f), isA<Err>());
      storage.failAuthorize = null;
      final (_, badOpen) = setup(src: source, customSecrets: _Unauth());
      expect(await rd(badOpen), isA<Err>());
    });

    test('restore calls source once and keeps object without source', () async {
      final (locA, _) = setup(src: source);
      await boot(locA);

      final srcB = _Source();
      addTearDown(srcB.events.close);
      final (locB, _) = setup(src: srcB, sub: 'b');
      labels.failApply = true;
      await applyRestore(locB);
      expect(srcB.restored, isEmpty);
      labels.failApply = false;
      await applyRestore(locB);
      expect(srcB.restored, [(_net, s7)]);

      final (locC, _) = setup(sub: 'c');
      await applyRestore(locC);
      storage.objects.clear();
      await boot(locC);
      expect(_bull(_doc(storage.objects.values.single))['hashcover'], _hcM(7));
    });
  });
}
