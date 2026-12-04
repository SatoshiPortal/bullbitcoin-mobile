import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:primitives/primitives.dart';
import 'package:rust_bindings/lwk.dart' as lwk;
import 'package:test/test.dart';
import 'package:sync/src/data/lease_diagnostics.dart';
import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/sqlite_wallet_revision_reader.dart';
import 'package:sync/src/data/write/writer_lock.dart';
import 'package:sync/src/data/write/writer_session.dart';
import 'package:sync/src/data/write/writer_sync_operation.dart';
import 'package:sync/sync.dart' hide Sync;

import 'native_wallet_writer_test.dart'
    show Catalog, Sessions, Sync, descriptor, key;

/// Blocks inside the native step until [finish] completes.
final class _HeldSync implements WriterSyncOperation {
  final started = Completer<void>();
  final finish = Completer<void>();
  @override
  Future<Result<void, SyncFailure>> execute(
    PublicWalletDescriptor descriptor, {
    required int? issuedReceiveIndex,
  }) async {
    started.complete();
    await finish.future;
    return const Ok(null);
  }
}

final class _NonMutatingSync
    implements
        WriterDetachedSyncOperation,
        WriterSyncMutation,
        WriterSyncChanges {
  final Result<void, SyncFailure> result;

  @override
  final bool rejectedFetchedUpdate;

  _NonMutatingSync(this.result, {this.rejectedFetchedUpdate = false});

  @override
  bool get mayHaveMutated => false;
  @override
  bool get hasChanges => false;

  @override
  Future<Result<void, SyncFailure>> execute(
    PublicWalletDescriptor descriptor, {
    required int? issuedReceiveIndex,
  }) async => result;
}

final class _StagedSync
    implements WriterDetachedSyncOperation, WriterSyncMutation {
  final bool uncertainPersist;
  _StagedSync({required this.uncertainPersist});

  @override
  bool get mayHaveMutated => true;

  @override
  bool get rejectedFetchedUpdate => !uncertainPersist;

  @override
  Future<Result<void, SyncFailure>> execute(
    PublicWalletDescriptor descriptor, {
    required int? issuedReceiveIndex,
  }) async {
    if (uncertainPersist) throw const WriterRefusal(SyncBusyFailure());
    return const Err(SyncBusyFailure());
  }
}

/// Tries the reader admission from a separate isolate and connection.
Future<bool> _admittedElsewhere(String directory, WalletKey wallet) =>
    Isolate.run(() {
      final lock = WriterLock.acquire(
        directory,
        wallet,
        diagnostics: LeaseDiagnostics(
          role: LeaseRole.reader,
          intent: LeaseIntent.snapshot,
          sink: (_, _) {},
        ),
      );
      if (lock case Ok(:final value)) {
        value.release();
        return true;
      }
      return false;
    });

void main() {
  late Directory dir;
  late RevisionStoreDatasource store;
  late SqliteWalletRevisionReader reader;
  late Sessions sessions;

  WriterSession worker({PublicWalletDescriptor? given}) => WriterSession.worker(
    documentsDirectory: dir.path,
    revisions: store,
    reader: reader,
    sessions: sessions,
    descriptor: given ?? descriptor,
    diagnostics: (_, _) {},
    leaseScope: LeaseScope.compute,
  );

  WriterSession app() => WriterSession.app(
    documentsDirectory: dir.path,
    revisions: store,
    reader: reader,
    sessions: sessions,
    catalog: Catalog(),
    diagnostics: (_, _) {},
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('writer-session-');
    store = RevisionStoreDatasource.openForeground(
      '${dir.path}/revisions.sqlite',
    );
    reader = SqliteWalletRevisionReader(store);
    sessions = Sessions()..exists = true;
  });
  tearDown(() async {
    await reader.close();
    store.close();
    dir.deleteSync(recursive: true);
  });

  test('the worker entry adopts an existing native store', () async {
    final adopted = await worker().create(
      key,
      expectedGeneration: 0,
      existingOnly: true,
    );
    expect(adopted, isA<Ok<WriterOutcome, SyncFailure>>());
    expect(store.record(key)?.state.lifecycle, WalletLifecycle.active);
    expect(store.record(key)?.intent, isNull);
  });

  test('preparation owns the lock without recording an intent', () async {
    expect(await app().create(key, expectedGeneration: 0), isA<Ok>());
    final before = store.record(key)?.state.stamp;
    final prepared = await worker().prepareSync(
      key,
      expectedGeneration: 1,
      reconcile: true,
      prepare: (_, record) async {
        expect(record.state.stamp, before);
        expect(store.record(key)?.state.lifecycle, WalletLifecycle.active);
        expect(store.record(key)?.intent, isNull);
        expect(await _admittedElsewhere(dir.path, key), isFalse);
        return 'prepared';
      },
    );
    expect(prepared, isA<Ok<String, SyncFailure>>());
    expect(store.record(key)?.state.stamp, before);
    expect(store.record(key)?.state.lifecycle, WalletLifecycle.active);
    expect(store.record(key)?.intent, isNull);
    expect(await _admittedElsewhere(dir.path, key), isTrue);
  });

  test('a Liquid replay conflict during preparation persists repair', () async {
    expect(await app().create(key, expectedGeneration: 0), isA<Ok>());
    final before = store.record(key)?.state.stamp;
    final prepared = await worker().prepareSync<void>(
      key,
      expectedGeneration: 1,
      reconcile: true,
      prepare: (_, _) async =>
          throw const lwk.LwkError(msg: 'UpdateOnDifferentStatus'),
    );
    expect(
      prepared,
      isA<Err<void, SyncFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<SyncNeedsRepairFailure>(),
      ),
    );
    expect(await _admittedElsewhere(dir.path, key), isTrue);
    final reopened = RevisionStoreDatasource.openExisting(
      '${dir.path}/revisions.sqlite',
    );
    try {
      final record = reopened.record(key);
      expect(record?.state.stamp, before);
      expect(record?.state.lifecycle, WalletLifecycle.pendingWrite);
      expect(record?.intent, WriteIntent.repair);
      expect(record?.needsSync, isTrue);
    } finally {
      reopened.close();
    }
  });

  for (final wasStale in [false, true]) {
    test('explicit non-mutating retry preserves stale=$wasStale', () async {
      expect(await app().create(key, expectedGeneration: 0), isA<Ok>());
      final writer = worker();
      final before = store.record(key)?.state.stamp;
      if (wasStale) {
        // An ordinary non-mutating failure (even Busy) is still a failure.
        expect(
          await writer.commitDetached(
            key,
            expectedGeneration: 1,
            operation: _NonMutatingSync(const Err(SyncBusyFailure())),
            reconcile: true,
          ),
          isA<DetachedSyncFailed>().having(
            (verdict) => verdict.failure,
            'failure',
            isA<SyncBusyFailure>(),
          ),
        );
        expect(store.record(key)?.state.syncFailed, isTrue);
      }
      expect(
        await writer.commitDetached(
          key,
          expectedGeneration: 1,
          operation: _NonMutatingSync(
            const Err(SyncBusyFailure()),
            rejectedFetchedUpdate: true,
          ),
          reconcile: true,
        ),
        isA<DetachedSyncRefetchAllowed>().having(
          (verdict) => verdict.failure,
          'failure',
          isA<SyncBusyFailure>(),
        ),
      );
      expect(await _admittedElsewhere(dir.path, key), isTrue);
      final record = store.record(key);
      expect(record?.intent, isNull);
      expect(record?.state.lifecycle, WalletLifecycle.active);
      expect(record?.state.stamp, before);
      expect(record?.state.syncFailed, wasStale);
      if (!wasStale) {
        final retry = await writer.sync(
          key,
          expectedGeneration: 1,
          operation: _NonMutatingSync(const Ok(null)),
        );
        expect(
          retry,
          isA<Ok<WriterOutcome, SyncFailure>>().having(
            (result) => result.value,
            'outcome',
            isA<WriterUnchanged>(),
          ),
        );
        expect(store.record(key)?.state.stamp, before);
      }
    });
  }

  for (final uncertainPersist in [false, true]) {
    test(
      'staged detached apply after lease release (uncertain persist=$uncertainPersist)',
      () async {
        expect(await app().create(key, expectedGeneration: 0), isA<Ok>());
        final before = store.record(key)?.state.stamp.revision;
        expect(before, isNotNull);
        final verdict = await worker().commitDetached(
          key,
          expectedGeneration: 1,
          operation: _StagedSync(uncertainPersist: uncertainPersist),
          reconcile: true,
        );
        expect(await _admittedElsewhere(dir.path, key), isTrue);
        final record = store.record(key);
        if (uncertainPersist) {
          expect(
            verdict,
            isA<DetachedSyncFailed>().having(
              (verdict) => verdict.failure,
              'failure',
              isA<SyncBusyFailure>(),
            ),
          );
          expect(record?.intent, WriteIntent.sync);
          expect(record?.state.stamp.revision, before);
        } else {
          expect(verdict, isA<DetachedSyncRefetchAllowed>());
          expect(record?.intent, isNull);
          expect(
            record?.state.stamp.revision,
            (before ?? fail('Missing revision')) + 1,
          );
          expect(record?.state.syncFailed, isTrue);
        }
      },
    );
  }

  test('the worker adopts and syncs under one lock acquisition', () async {
    final events = <String>[];
    WriterSession traced() => WriterSession.worker(
      documentsDirectory: dir.path,
      revisions: store,
      reader: reader,
      sessions: sessions,
      descriptor: descriptor,
      diagnostics: (_, message) => events.add(message),
      leaseScope: LeaseScope.compute,
    );
    // A stale generation is refused before adoption.
    expect(
      await traced().sync(
        key,
        expectedGeneration: 1,
        operation: Sync((_) {}),
        adopt: true,
      ),
      isA<Err<WriterOutcome, SyncFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<SyncNotFoundFailure>(),
      ),
    );
    expect(store.record(key), isNull);
    events.clear();
    var synced = false;
    final result = await traced().sync(
      key,
      expectedGeneration: 0,
      operation: Sync((_) => synced = true),
      adopt: true,
    );
    expect(result, isA<Ok<WriterOutcome, SyncFailure>>());
    expect(synced, isTrue);
    expect(store.record(key)?.state.lifecycle, WalletLifecycle.active);
    expect(store.record(key)?.intent, isNull);
    expect(
      events.where((event) => event.startsWith('event=lease_acquire')),
      hasLength(1),
    );
  });

  test('a foreground worker sync resumes every interrupted intent', () async {
    expect(await app().create(key, expectedGeneration: 0), isA<Ok>());
    for (final (intent, candidate) in [
      (WriteIntent.receive, 4),
      (WriteIntent.load, null),
      (WriteIntent.sync, null),
    ]) {
      store.begin(key, intent, candidate: candidate);
      expect(
        await worker().sync(
          key,
          expectedGeneration: 1,
          operation: Sync((_) {}),
        ),
        isA<Ok>(),
        reason: intent.name,
      );
      expect(store.record(key)?.intent, isNull, reason: intent.name);
    }
    expect(sessions.revealed, contains(4));
    expect(store.record(key)?.issued, 4);
  });

  test('a headless worker sync never resumes an interrupted intent', () async {
    expect(await app().create(key, expectedGeneration: 0), isA<Ok>());
    store.begin(key, WriteIntent.receive, candidate: 4);
    final result = await worker().sync(
      key,
      expectedGeneration: 1,
      operation: Sync((_) {}),
      reconcile: false,
    );
    expect(
      (result as Err<WriterOutcome, SyncFailure>).failure,
      isA<SyncBusyFailure>(),
    );
    expect(store.record(key)?.intent, WriteIntent.receive);
    expect(sessions.revealed, isEmpty);
  });

  test('a descriptor whose hash differs from the store is refused', () async {
    expect(await app().create(key, expectedGeneration: 0), isA<Ok>());
    final other = LiquidWalletDescriptor(
      key: key,
      scriptType: ScriptType.bip84,
      origin: 'test',
      combinedCtDescriptor: 'ct(slip77(other),wpkh(public))',
    );
    var ran = false;
    final result = await worker(given: other)
        .sync(key, expectedGeneration: 1, operation: Sync((_) => ran = true));
    expect(
      (result as Err<WriterOutcome, SyncFailure>).failure,
      isA<SyncInvalidCatalogFailure>(),
    );
    expect(ran, isFalse);
  });

  test('an object neither Exception nor Error escapes the session', () async {
    expect(await app().create(key, expectedGeneration: 0), isA<Ok>());
    const sentinel = #sentinel;
    Object? thrown;
    StackTrace? trace;
    try {
      await worker().sync(
        key,
        expectedGeneration: 1,
        operation: Sync((_) => throw sentinel),
      );
    } catch (error, stack) {
      thrown = error;
      trace = stack;
    }
    expect(thrown, same(sentinel));
    // Rethrown with the trace of the throwing operation, not a new one.
    expect(trace.toString(), contains('writer_session_test.dart'));
    expect(await _admittedElsewhere(dir.path, key), isTrue);
  });

  test('another isolate is excluded until the native step completes', () async {
    expect(await app().create(key, expectedGeneration: 0), isA<Ok>());
    final held = _HeldSync();
    final pass = worker().sync(key, expectedGeneration: 1, operation: held);
    await held.started.future;
    expect(await _admittedElsewhere(dir.path, key), isFalse);
    // The app entry waits its bounded time, then reports busy.
    expect(
      await app().create(key, expectedGeneration: 1),
      isA<Err<WriterOutcome, SyncFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<SyncBusyFailure>(),
      ),
    );
    held.finish.complete();
    expect(await pass, isA<Ok>());
    expect(await _admittedElsewhere(dir.path, key), isTrue);
  });
}
