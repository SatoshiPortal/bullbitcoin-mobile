import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sync/sync.dart';
import 'package:sync/write.dart';

import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/datasources/spend_gate_store_datasource.dart';
import 'package:sync/src/data/lease_diagnostics.dart';
import 'package:sync/src/data/native_store_paths.dart';
import 'package:sync/src/data/sqlite_wallet_revision_reader.dart';
import 'package:sync/src/data/write/native_write_session.dart';
import 'package:sync/src/data/write/writer_lock.dart';
import 'package:sync/src/data/write/writer_session.dart';

import '../../../tools/testing/sqlite_test_timing.dart';

const _revisionPasses = 200;
const _gatePasses = 100;
const _obligations = 50;
const _held = Duration(milliseconds: 2500);

BitcoinWalletDescriptor _descriptor(String id) => BitcoinWalletDescriptor(
  key: WalletKey(id: id, network: BitcoinNetwork.testnet),
  scriptType: ScriptType.bip84,
  origin: 'public-fixture',
  externalDescriptor: 'wpkh(public/$id/0)',
  internalDescriptor: 'wpkh(public/$id/1)',
);

String _txid(int seed) => seed.toRadixString(16).padLeft(64, '0');

String _seededTxid(String id) =>
    _txid(id.codeUnits.fold(1, (sum, unit) => sum * 31 + unit) & 0xffffffff);

final class _Catalog implements WalletCatalogPort {
  final List<PublicWalletDescriptor> wallets;

  _Catalog(this.wallets);

  @override
  Future<Result<PublicWalletDescriptor, SyncFailure>> find(
    WalletKey key,
  ) async => Ok(wallets.singleWhere((wallet) => wallet.key == key));

  @override
  Future<Result<List<PublicWalletDescriptor>, SyncFailure>> list() async =>
      Ok(wallets);
}

Future<WriterLock> _writerLock(String root, WalletKey key) async {
  final acquired = await WriterLock.acquireWriter(
    root,
    key,
    diagnostics: LeaseDiagnostics(
      role: LeaseRole.writer,
      intent: LeaseIntent.sync,
    ),
  );
  return switch (acquired) {
    Ok(:final value) => value,
    Err(:final failure) => throw StateError('writer lock: $failure'),
  };
}

void _revisionWriter((String, String, SendPort) args) async {
  final (root, id, reply) = args;
  final key = _descriptor(id).key;
  final failures = <String>[];
  final commands = ReceivePort();
  final go = commands.first;
  final revisions = RevisionStoreDatasource.openExisting(
    revisionStorePath(root),
  );
  try {
    for (var pass = 0; pass < _revisionPasses; pass++) {
      final lock = await _writerLock(root, key);
      try {
        revisions.begin(key, WriteIntent.sync);
        if (pass == 0) {
          reply.send(commands.sendPort);
          await go;
        }
        await Future<void>.delayed(Duration.zero);
        revisions.finish(key, needsSync: false);
      } on SqliteException catch (error) {
        failures.add('${error.resultCode}');
      } finally {
        lock.release();
      }
    }
  } finally {
    revisions.close();
  }
  reply.send(failures);
}

final class _GateTally {
  final Map<String, int> busy = {};
  final Map<String, int> other = {};
  int passes = 0;
  int completed = 0;
  int expectedObserved = 0;

  void fail(String step, Object error) {
    final code = switch (error) {
      SqliteException(:final resultCode) => resultCode,
      _ => null,
    };
    if (code == 5 || error is BitcoinSpendGateUnavailable) {
      busy.update(step, (count) => count + 1, ifAbsent: () => 1);
    } else {
      other.update(
        '$step:${error.runtimeType}:$code',
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
  }

  (Map<String, int>, Map<String, int>, int, int, int) get message =>
      (busy, other, passes, completed, expectedObserved);
}

Future<void> _gatePass(
  String root,
  BitcoinWalletDescriptor descriptor,
  String txid,
  _GateTally tally,
) async {
  final key = descriptor.key;
  final path = spendGateStorePath(root);
  tally.passes++;
  final lock = await _writerLock(root, key);
  try {
    final SpendGateStoreDatasource before;
    try {
      before = SpendGateStoreDatasource.openExisting(path);
    } on BitcoinSpendGateUnavailable catch (error) {
      tally.fail('open-before', error);
      return;
    }
    try {
      before.trackedInputs(descriptor);
    } on Exception catch (error) {
      tally.fail('trackedInputs', error);
      before.close();
      return;
    }
    try {
      before.requireValidation(key);
      tally.expectedObserved = 0;
    } on Exception catch (error) {
      tally.fail('requireValidation', error);
      return;
    } finally {
      before.close();
    }
    await Future<void>.delayed(Duration.zero);
    final SpendGateStoreDatasource after;
    try {
      after = SpendGateStoreDatasource.openExisting(path);
    } on BitcoinSpendGateUnavailable catch (error) {
      tally.fail('open-after', error);
      return;
    }
    try {
      after.observed(descriptor, 1, {txid});
      tally.expectedObserved = 1;
      tally.completed++;
    } on Exception catch (error) {
      tally.fail('observed', error);
    } finally {
      after.close();
    }
  } finally {
    lock.release();
  }
}

void _gateWriter((String, String, SendPort) args) async {
  final (root, id, reply) = args;
  final descriptor = _descriptor(id);
  final tally = _GateTally();
  final commands = ReceivePort();
  reply.send(commands.sendPort);
  await commands.first;
  for (var pass = 0; pass < _gatePasses; pass++) {
    await _gatePass(root, descriptor, _seededTxid(id), tally);
  }
  reply.send(tally.message);
}

void _gateLooper((String, String, SendPort) args) async {
  final (root, id, reply) = args;
  final descriptor = _descriptor(id);
  final tally = _GateTally();
  final commands = ReceivePort();
  var stopped = false;
  final stop = commands.listen((_) => stopped = true);
  await _gatePass(root, descriptor, _seededTxid(id), tally);
  reply.send(commands.sendPort);
  while (!stopped) {
    await _gatePass(root, descriptor, _seededTxid(id), tally);
    await Future<void>.delayed(Duration.zero);
  }
  await stop.cancel();
  commands.close();
  reply.send(tally.message);
}

final class _NoNativeSessions implements NativeWriteSessions {
  @override
  Future<NativeWriteSession> open(
    PublicWalletDescriptor descriptor, {
    required bool create,
  }) => throw StateError('no native store in this test');

  @override
  Future<void> delete(WalletKey key) =>
      throw StateError('no native store in this test');
}

/// Another wallet's connection: runs [begin] on the spend gate, reports it
/// holds the lock, keeps the transaction open for the given time, then ends it.
void _holdSpendGate((String, String, int, SendPort) args) async {
  final (path, begin, holdMs, reply) = args;
  final db = sqlite3.open(path);
  try {
    db.execute(begin);
    reply.send('held');
    await Future<void>.delayed(Duration(milliseconds: holdMs));
    db.execute('COMMIT');
  } finally {
    db.close();
  }
  reply.send('released');
}

String _format(Map<String, int> counts) =>
    counts.isEmpty ? '{}' : counts.toString();

void main() {
  late Directory root;
  late RevisionStoreDatasource revisions;

  void seed(List<BitcoinWalletDescriptor> wallets) {
    for (final wallet in wallets) {
      revisions.begin(wallet.key, WriteIntent.create);
      revisions.finish(wallet.key, initializedDescriptor: wallet);
    }
  }

  void seedObligations(List<BitcoinWalletDescriptor> wallets) {
    final store = SpendGateStoreDatasource.openExisting(
      spendGateStorePath(root.path),
    );
    try {
      for (final wallet in wallets) {
        store.accepted(wallet, 1, _seededTxid(wallet.key.id));
      }
    } finally {
      store.close();
    }
  }

  String spendGateJournalMode() {
    final db = sqlite3.open(spendGateStorePath(root.path));
    try {
      return db.select('PRAGMA journal_mode').single.values.single as String;
    } finally {
      db.close();
    }
  }

  Future<List<Object?>> spawnAll(
    void Function((String, String, SendPort)) entry,
    List<String> ids, {
    void Function()? whileAllReady,
  }) async {
    final inboxes = <StreamIterator<Object?>>[];
    final starts = <SendPort>[];
    for (final id in ids) {
      final port = ReceivePort();
      final inbox = StreamIterator<Object?>(port);
      final isolate = await Isolate.spawn(entry, (
        root.path,
        id,
        port.sendPort,
      ), onError: port.sendPort);
      addTearDown(() async {
        isolate.kill(priority: Isolate.immediate);
        await inbox.cancel();
      });
      inboxes.add(inbox);
    }
    for (final (index, inbox) in inboxes.indexed) {
      expect(await inbox.moveNext(), isTrue);
      expect(inbox.current, isA<SendPort>(), reason: ids[index]);
      starts.add(inbox.current as SendPort);
    }
    whileAllReady?.call();
    for (final start in starts) {
      start.send('go');
    }
    return [
      for (final inbox in inboxes)
        if (await inbox.moveNext()) inbox.current else null,
    ];
  }

  Future<StreamIterator<Object?>> holdSpendGate(
    String begin,
    Duration hold,
  ) async {
    final port = ReceivePort();
    final inbox = StreamIterator<Object?>(port);
    final isolate = await Isolate.spawn(_holdSpendGate, (
      spendGateStorePath(root.path),
      begin,
      hold.inMilliseconds,
      port.sendPort,
    ), onError: port.sendPort);
    addTearDown(() async {
      isolate.kill(priority: Isolate.immediate);
      await inbox.cancel();
    });
    expect(await inbox.moveNext(), isTrue);
    expect(inbox.current, 'held');
    return inbox;
  }

  Future<void> released(StreamIterator<Object?> holder) async {
    expect(await holder.moveNext(), isTrue);
    expect(holder.current, 'released');
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('shared-store-contention-');
    revisions = RevisionStoreDatasource.openForeground(
      revisionStorePath(root.path),
    );
    SpendGateStoreDatasource.provision(spendGateStorePath(root.path));
  });

  tearDown(() {
    revisions.close();
    root.deleteSync(recursive: true);
  });

  test(
    'five isolates write revisions for five wallets without SqliteException',
    () async {
      final wallets = [for (var i = 0; i < 5; i++) _descriptor('revision-$i')];
      seed(wallets);

      final results = await spawnAll(
        _revisionWriter,
        [for (final wallet in wallets) wallet.key.id],
        whileAllReady: () {
          for (final wallet in wallets) {
            expect(
              revisions.record(wallet.key)?.intent,
              WriteIntent.sync,
              reason: wallet.key.id,
            );
          }
        },
      );

      for (final (index, failures) in results.indexed) {
        expect(failures, isEmpty, reason: wallets[index].key.id);
      }
      for (final wallet in wallets) {
        final record = revisions.record(wallet.key);
        expect(record, isNotNull, reason: wallet.key.id);
        if (record == null) continue;
        expect(record.intent, isNull);
        expect(record.needsSync, isFalse);
        expect(record.state.lifecycle, WalletLifecycle.active);
        expect(record.state.stamp.generation, 1);
        expect(record.state.stamp.revision, 1 + _revisionPasses);
      }
      final check = sqlite3.open(revisionStorePath(root.path));
      try {
        expect(
          check.select('PRAGMA integrity_check').single.values.single,
          'ok',
        );
        expect(
          check.select('SELECT COUNT(*) AS n FROM revisions').single['n'],
          wallets.length,
        );
      } finally {
        check.close();
      }
    },
    skip: sqliteTimingSkipReason,
  );

  test('five isolates run the worker spend-gate sequence in WAL mode without '
      'a busy failure or a corrupted row', () async {
    final wallets = [for (var i = 0; i < 5; i++) _descriptor('gate-$i')];
    seed(wallets);
    seedObligations(wallets);
    expect(spendGateJournalMode(), 'wal');

    final results = await spawnAll(_gateWriter, [
      for (final wallet in wallets) wallet.key.id,
    ]);

    final busy = <String, int>{};
    final other = <String, int>{};
    final store = SpendGateStoreDatasource.openExisting(
      spendGateStorePath(root.path),
    );
    try {
      for (final (index, result) in results.indexed) {
        final (walletBusy, walletOther, passes, completed, expected) =
            result as (Map<String, int>, Map<String, int>, int, int, int);
        final wallet = wallets[index];
        for (final entry in walletBusy.entries) {
          busy.update(
            entry.key,
            (count) => count + entry.value,
            ifAbsent: () => entry.value,
          );
        }
        for (final entry in walletOther.entries) {
          other.update(
            entry.key,
            (count) => count + entry.value,
            ifAbsent: () => entry.value,
          );
        }
        expect(passes, _gatePasses, reason: wallet.key.id);
        expect(walletOther, isEmpty, reason: wallet.key.id);
        expect(walletBusy, isEmpty, reason: wallet.key.id);
        expect(completed, _gatePasses, reason: wallet.key.id);
        expect(store.tracked(wallet), [_seededTxid(wallet.key.id)]);
        expect(
          store.isObserved(wallet.key, _seededTxid(wallet.key.id)),
          expected == 1,
          reason: wallet.key.id,
        );
      }
    } finally {
      store.close();
    }
    expect(busy, isEmpty, reason: 'busy=${_format(busy)}');
    expect(other, isEmpty, reason: 'other=${_format(other)}');
    final check = sqlite3.open(spendGateStorePath(root.path));
    try {
      expect(check.select('PRAGMA integrity_check').single.values.single, 'ok');
      final rows = check.select(
        'SELECT wallet, network, generation, txid, observed FROM broadcasts '
        'ORDER BY wallet',
      );
      expect(rows.length, wallets.length);
      for (final (index, row) in rows.indexed) {
        final wallet = wallets[index];
        expect(row['wallet'], wallet.key.id);
        expect(row['network'], wallet.key.network.env.name);
        expect(row['generation'], 1);
        expect(row['txid'], _seededTxid(wallet.key.id));
        expect(row['observed'], anyOf(0, 1));
      }
    } finally {
      check.close();
    }
  }, skip: sqliteTimingSkipReason);

  test(
    'every post-broadcast obligation is durable while four wallets sync',
    () async {
      final target = _descriptor('obligation-target');
      final syncing = [
        for (var i = 0; i < 4; i++) _descriptor('obligation-$i'),
      ];
      seed([target, ...syncing]);
      seedObligations(syncing);
      expect(spendGateJournalMode(), 'wal');
      final gate = BitcoinSpendGate(
        revisions: revisions,
        documentsDirectory: root.path,
        catalog: _Catalog([target, ...syncing]),
      );

      final inboxes = <StreamIterator<Object?>>[];
      final stops = <SendPort>[];
      for (final wallet in syncing) {
        final port = ReceivePort();
        final inbox = StreamIterator<Object?>(port);
        final isolate = await Isolate.spawn(_gateLooper, (
          root.path,
          wallet.key.id,
          port.sendPort,
        ), onError: port.sendPort);
        addTearDown(() async {
          isolate.kill(priority: Isolate.immediate);
          await inbox.cancel();
        });
        expect(await inbox.moveNext(), isTrue);
        stops.add(inbox.current as SendPort);
        inboxes.add(inbox);
      }

      var durable = 0;
      var notDurable = 0;
      final refused = <BitcoinSpendStatus, int>{};
      final acceptedMs = <int>[];
      for (var attempt = 0; attempt < _obligations; attempt++) {
        final admission = await gate.acquire(target.key, handoff: true);
        switch (admission) {
          case BitcoinSpendAdmission():
            try {
              final watch = Stopwatch()..start();
              final receipt = admission.accepted(_txid(1000 + attempt));
              acceptedMs.add(watch.elapsedMilliseconds);
              if (receipt.durable) {
                durable++;
              } else {
                notDurable++;
              }
            } finally {
              admission.close();
            }
          case BitcoinSpendRefused(:final status):
            refused.update(status, (count) => count + 1, ifAbsent: () => 1);
        }
      }

      for (final stop in stops) {
        stop.send('stop');
      }
      final syncPasses = <int>[];
      final syncBusy = <String, int>{};
      for (final inbox in inboxes) {
        expect(await inbox.moveNext(), isTrue);
        final (walletBusy, _, passes, _, _) =
            inbox.current
                as (Map<String, int>, Map<String, int>, int, int, int);
        syncPasses.add(passes);
        for (final entry in walletBusy.entries) {
          syncBusy.update(
            entry.key,
            (count) => count + entry.value,
            ifAbsent: () => entry.value,
          );
        }
      }

      final summary =
          'durable=$durable not_durable=$notDurable refused=$refused '
          'sync_passes=$syncPasses sync_busy=${_format(syncBusy)} '
          'accepted_ms_max=${acceptedMs.fold(0, (a, b) => a > b ? a : b)}';
      expect(
        durable + notDurable + refused.values.fold(0, (a, b) => a + b),
        _obligations,
      );
      expect(durable, _obligations, reason: summary);
      expect(syncPasses, everyElement(greaterThan(0)));
    },
    skip: sqliteTimingSkipReason,
  );

  test(
    "an obligation commits at once while another wallet's connection reads",
    () async {
      final target = _descriptor('obligation-target');
      final other = _descriptor('obligation-reader');
      seed([target, other]);
      seedObligations([other]);
      final gate = BitcoinSpendGate(
        revisions: revisions,
        documentsDirectory: root.path,
        catalog: _Catalog([target, other]),
      );
      final admission = await gate.acquire(target.key, handoff: true);
      expect(admission, isA<BitcoinSpendAdmission>());
      if (admission is! BitcoinSpendAdmission) return;
      try {
        final reader = await holdSpendGate(
          'BEGIN; SELECT COUNT(*) FROM broadcasts;',
          const Duration(milliseconds: 1500),
        );
        final watch = Stopwatch()..start();
        final receipt = admission.accepted(_txid(2000));
        final elapsed = watch.elapsedMilliseconds;
        expect(receipt.durable, isTrue, reason: 'accepted after ${elapsed}ms');
        expect(elapsed, lessThan(500));
        await released(reader);
      } finally {
        admission.close();
      }
      final store = SpendGateStoreDatasource.openExisting(
        spendGateStorePath(root.path),
      );
      try {
        expect(store.tracked(target), [_txid(2000)]);
      } finally {
        store.close();
      }
    },
    skip: sqliteTimingSkipReason,
  );

  group('spend gate busy wait', () {
    final wallet = _descriptor('busy-wallet');
    const writing =
        'BEGIN IMMEDIATE; UPDATE broadcasts SET observed = observed;';

    WriterSession worker() => WriterSession.worker(
      documentsDirectory: root.path,
      revisions: revisions,
      reader: SqliteWalletRevisionReader(revisions),
      sessions: _NoNativeSessions(),
      descriptor: wallet,
      diagnostics: (_, _) {},
      leaseScope: LeaseScope.compute,
    );

    WriterSession app() => WriterSession.app(
      documentsDirectory: root.path,
      revisions: revisions,
      reader: SqliteWalletRevisionReader(revisions),
      sessions: _NoNativeSessions(),
      catalog: _Catalog([wallet]),
      diagnostics: (_, _) {},
    );

    setUp(() {
      seed([wallet]);
      seedObligations([wallet]);
    });

    test("a sync worker's spend-gate write waits out another wallet's "
        'transaction longer than one second', () async {
      final holder = await holdSpendGate(writing, _held);
      final watch = Stopwatch()..start();
      final gates = worker().openSpendGate();
      try {
        gates.requireValidation(wallet.key);
      } finally {
        gates.close();
      }
      expect(watch.elapsedMilliseconds, greaterThan(1500));
      expect(watch.elapsedMilliseconds, lessThan(5000));
      await released(holder);
    }, skip: sqliteTimingSkipReason);

    for (final (name, open) in <(String, SpendGateStoreDatasource Function())>[
      ('the app writer session', () => app().openSpendGate()),
      (
        'a default existing-store open',
        () => SpendGateStoreDatasource.openExisting(
          spendGateStorePath(root.path),
        ),
      ),
    ]) {
      test(
        '$name still gives up after about one second on the UI isolate',
        () async {
          final holder = await holdSpendGate(writing, _held);
          final watch = Stopwatch()..start();
          final gates = open();
          try {
            expect(
              () => gates.requireValidation(wallet.key),
              throwsA(
                isA<SqliteException>().having(
                  (error) => error.resultCode,
                  'resultCode',
                  5,
                ),
              ),
            );
          } finally {
            gates.close();
          }
          expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(900));
          expect(watch.elapsedMilliseconds, lessThan(2000));
          await released(holder);
        },
        skip: sqliteTimingSkipReason,
      );
    }

    test(
      'the post-broadcast write still gives up after about one second on the '
      'UI isolate',
      () async {
        final target = _descriptor('busy-target');
        seed([target]);
        final gate = BitcoinSpendGate(
          revisions: revisions,
          documentsDirectory: root.path,
          catalog: _Catalog([wallet, target]),
        );
        final admission = await gate.acquire(target.key, handoff: true);
        expect(admission, isA<BitcoinSpendAdmission>());
        if (admission is! BitcoinSpendAdmission) return;
        try {
          final holder = await holdSpendGate(writing, _held);
          final watch = Stopwatch()..start();
          final receipt = admission.accepted(_txid(3000));
          expect(receipt.durable, isFalse);
          expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(900));
          expect(watch.elapsedMilliseconds, lessThan(2000));
          await released(holder);
        } finally {
          admission.close();
        }
      },
      skip: sqliteTimingSkipReason,
    );
  });
}
