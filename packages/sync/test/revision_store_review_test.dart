import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';
import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/sqlite_wallet_revision_reader.dart';
import 'package:sync/src/domain/wallet_revision.dart'
    show internalWalletRevisionNumbers;

void main() {
  test('revision watch stays silent until a new stamp is committed', () async {
    final directory = Directory.systemTemp.createTempSync('revision-watch-');
    final store = RevisionStoreDatasource.openForeground(
      '${directory.path}/revisions.sqlite',
    );
    final reader = SqliteWalletRevisionReader(store);
    final key = WalletKey(id: 'fixture', network: BitcoinNetwork.testnet);
    final stamps = <WalletRevision>[];
    final subscription = reader.watch(key).listen((state) {
      stamps.add(state.stamp);
    });
    addTearDown(() async {
      await subscription.cancel();
      await reader.close();
      store.close();
      directory.deleteSync(recursive: true);
    });

    store.begin(key, WriteIntent.create);
    final initial = store.finish(key).stamp;
    expect(await reader.read(key), isA<Ok<WalletRevisionState, SyncFailure>>());
    await Future<void>.delayed(Duration.zero);
    expect(stamps, [initial]);
    stamps.clear();

    final previous = store.record(key);
    store.begin(key, WriteIntent.load);
    expect(
      (await reader.read(
        key,
      ) as Ok<WalletRevisionState, SyncFailure>).value.lifecycle,
      WalletLifecycle.pendingWrite,
    );
    final restored = store.cancelUnchanged(key, previous);
    if (restored == null) throw StateError('Expected the active revision');
    expect(restored.stamp, initial);
    reader.publish(restored);
    await Future<void>.delayed(Duration.zero);
    final noOp = stamps.toList();

    store.begin(key, WriteIntent.sync);
    expect(await reader.read(key), isA<Ok<WalletRevisionState, SyncFailure>>());
    await Future<void>.delayed(Duration.zero);
    stamps.clear();
    store.requireRepair(key);
    expect(await reader.read(key), isA<Ok<WalletRevisionState, SyncFailure>>());
    await Future<void>.delayed(Duration.zero);
    final intentOnly = stamps.toList();
    stamps.clear();

    final committed = store.finish(key);
    expect(
      internalWalletRevisionNumbers(committed.stamp).revision,
      greaterThan(internalWalletRevisionNumbers(initial).revision),
    );
    expect(await reader.read(key), isA<Ok<WalletRevisionState, SyncFailure>>());
    await Future<void>.delayed(Duration.zero);
    expect(stamps, [committed.stamp]);
    // Both assertions are evaluated even on the unchanged implementation.
    expect(
      [noOp, intentOnly],
      [isEmpty, isEmpty],
      reason:
          'neither a no-op writer nor a sync-to-repair escalation '
          'commits a revision',
    );
  });

  test(
    'opening current metadata does not acquire a writer transaction',
    () async {
      final directory = Directory.systemTemp.createTempSync('revision-open-');
      final path = '${directory.path}/revisions.sqlite';
      final initial = RevisionStoreDatasource.openForeground(path);
      final writer = sqlite3.open(path);
      RevisionStoreDatasource? reader;
      try {
        writer.execute('BEGIN IMMEDIATE');
        reader = RevisionStoreDatasource.openExisting(path);
        expect(reader, isNotNull);
      } finally {
        writer.close();
        reader?.close();
        initial.close();
        directory.deleteSync(recursive: true);
      }
    },
  );

  test(
    'metadata finish commits while another connection holds a read',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'revision-concurrent-',
      );
      final path = '${directory.path}/revisions.sqlite';
      final store = RevisionStoreDatasource.openForeground(path);
      final reader = SqliteWalletRevisionReader(store);
      final key = WalletKey(id: 'fixture', network: BitcoinNetwork.testnet);
      final observer = sqlite3.open(path);
      try {
        store.begin(key, WriteIntent.create);
        store.finish(key);
        store.begin(key, WriteIntent.load);
        observer.execute('BEGIN');
        expect(
          observer.select('SELECT revision FROM revisions').single['revision'],
          1,
        );
        store.finish(key);
        expect(
          observer.select('SELECT revision FROM revisions').single['revision'],
          1,
        );
        observer.execute('COMMIT');
        expect(
          observer.select('SELECT revision FROM revisions').single['revision'],
          2,
        );
        final readState = (await reader.read(
          key,
        ) as Ok<WalletRevisionState, SyncFailure>).value;
        expect(internalWalletRevisionNumbers(readState.stamp).revision, 2);
      } finally {
        observer.close();
        await reader.close();
        store.close();
        directory.deleteSync(recursive: true);
      }
    },
  );

  test(
    'initialization marker is committed with create load repair and deletion',
    () async {
      final directory = Directory.systemTemp.createTempSync('revision-schema-');
      final path = '${directory.path}/revisions.sqlite';
      final store = RevisionStoreDatasource.openForeground(path);
      final reader = SqliteWalletRevisionReader(store);
      final key = WalletKey(id: 'fixture', network: BitcoinNetwork.testnet);
      final observer = sqlite3.open(path);
      try {
        expect(
          observer
              .select('PRAGMA table_info(revisions)')
              .map((row) => row['name']),
          contains('initialized_schema'),
        );
        for (final intent in [
          WriteIntent.create,
          WriteIntent.load,
          WriteIntent.repair,
          WriteIntent.delete,
        ]) {
          store.begin(key, intent);
          final committed = store.finish(key);
          final expected = intent == WriteIntent.delete
              ? 0
              : writerSchemaVersion;
          expect(committed.initializedSchema, expected);
          expect(
            (await reader.read(
              key,
            ) as Ok<WalletRevisionState, SyncFailure>).value.initializedSchema,
            expected,
          );
          expect(
            observer
                .select('SELECT initialized_schema FROM revisions')
                .single['initialized_schema'],
            intent == WriteIntent.delete ? 0 : 1,
          );
        }
      } finally {
        observer.close();
        await reader.close();
        store.close();
        directory.deleteSync(recursive: true);
      }
    },
  );

  test('v1 revision store without local_broadcasts is rejected with RevisionStoreUnavailable', () {
    final directory = Directory.systemTemp.createTempSync('revision-v1-');
    final path = '${directory.path}/revisions.sqlite';
    final legacyDb = sqlite3.open(path);
    try {
      legacyDb.execute('''CREATE TABLE revisions (
          wallet TEXT NOT NULL, network TEXT NOT NULL,
          generation INTEGER NOT NULL, revision INTEGER NOT NULL,
          lifecycle TEXT NOT NULL, intent TEXT, candidate INTEGER,
          issued INTEGER, needs_sync INTEGER NOT NULL DEFAULT 0,
          initialized_schema INTEGER NOT NULL DEFAULT 0,
          descriptor_hash TEXT, liquid_cache_path TEXT,
          sync_failed INTEGER NOT NULL DEFAULT 0,
          PRIMARY KEY(wallet, network))''');
      legacyDb.userVersion = 1;
    } finally {
      legacyDb.close();
    }
    try {
      expect(
        () => RevisionStoreDatasource.openForeground(path),
        throwsA(isA<RevisionStoreUnavailable>()),
      );
      expect(
        () => RevisionStoreDatasource.openExisting(path),
        throwsA(isA<RevisionStoreUnavailable>()),
      );
    } finally {
      directory.deleteSync(recursive: true);
    }
  });
}
