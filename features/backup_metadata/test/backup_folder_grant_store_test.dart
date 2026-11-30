import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:backup_metadata/setup.dart';
import 'package:backup_storage/backup_storage.dart' show BackupDestination;
import 'package:backup_metadata/src/data/backup_folder_grant_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/fake_backup_secrets.dart';

void main() {
  late Directory directory;
  late String path;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('folder_grant');
    path = '${directory.path}/journal.sqlite';
  });

  tearDown(() => directory.delete(recursive: true));

  BackupFolderGrantStore open() => BackupFolderGrantStore(
    BackupMetadataStore(path: path, key: testJournalKey),
  );

  test('the grant survives a new store and can be deleted', () async {
    expect(await open().read(), isNull);

    await open().write('{"token":"a"}');
    await open().write('{"token":"b"}');
    expect(await open().read(), '{"token":"b"}');

    await open().write(null);
    expect(await open().read(), isNull);
  });

  test('a journal prepared without the grant table gains it', () async {
    final store = BackupMetadataStore(path: path, key: testJournalKey);
    await store.locked((_) async {}, view: 'scope');
    final database = sqlite3.open(path)
      ..execute("PRAGMA cipher = 'chacha20'")
      ..execute('PRAGMA key = "${await testJournalKey()}"')
      ..execute('DROP TABLE folder_grant');
    database.close();

    await open().write('grant');
    expect(await open().read(), 'grant');
    await store.locked((state) async {
      expect(state.selection.destination, isNull);
    }, view: 'scope');
  });

  test('a journal prepared without the staged pick column gains it', () async {
    final store = BackupMetadataStore(path: path, key: testJournalKey);
    await store.locked((_) async {}, view: 'scope');
    final database = sqlite3.open(path)
      ..execute("PRAGMA cipher = 'chacha20'")
      ..execute('PRAGMA key = "${await testJournalKey()}"')
      ..execute('ALTER TABLE selection DROP COLUMN pending_pick');
    database.close();

    await store.locked((state) async {
      final token = state.stage(BackupDestination.folder, 'account', {
        'group',
      }, pick: 'pick');
      expect(state.selection.pendingToken, token);
      expect(state.selection.pendingPick, 'pick');
      state.clearStaged();
      expect(state.selection.pendingPick, isNull);
    }, view: 'scope');
  });

  test('exclusive operations never overlap', () async {
    final first = open();
    final second = open();
    final release = Completer<void>();
    final events = <String>[];

    final holding = first.exclusive(() async {
      events.add('first in');
      await release.future;
      events.add('first out');
    });
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final waiting = second.exclusive(() async => events.add('second in'));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(events, ['first in']);

    release.complete();
    await Future.wait([holding, waiting]);
    expect(events, ['first in', 'first out', 'second in']);
  });

  test('a folder operation runs inside a journal operation', () async {
    final store = BackupMetadataStore(path: path, key: testJournalKey);
    final grants = BackupFolderGrantStore(store);
    final read = await store.locked(
      (_) => grants.exclusive(() async {
        await grants.write('inside');
        return grants.read();
      }),
      view: 'scope',
    );
    expect(read, 'inside');
  });

  test(
    'first use from several isolates never fails the schema creation',
    () async {
      for (var round = 0; round < 3; round++) {
        final fresh = '${directory.path}/race$round/journal.sqlite';
        final results = await Future.wait([
          for (var i = 0; i < 3; i++)
            Isolate.run(() async {
              final store = BackupMetadataStore(
                path: fresh,
                key: testJournalKey,
              );
              // As the storage does: every grant operation holds the folder guard.
              await BackupFolderGrantStore(
                store,
              ).exclusive(() => BackupFolderGrantStore(store).write('grant'));
              await store.locked((_) async {}, view: 'scope');
              return true;
            }),
        ]);
        expect(results, everyElement(isTrue));
      }
    },
  );
}
