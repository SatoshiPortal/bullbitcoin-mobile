import 'dart:async';
import 'dart:io';

import 'package:backup_metadata/src/data/backup_metadata_store.dart';
import 'package:backup_metadata/src/data/data_backup_availability.dart';
import 'package:backup_metadata/src/data/data_backup_flag_repository.dart';
import 'package:backup_metadata/src/domain/backup_metadata_failure.dart';
import 'package:backup_metadata/src/domain/usecases/read_data_backup_flag_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/set_data_backup_flag_usecase.dart';
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_backup_secrets.dart' show testJournalKey;

void main() {
  late Directory directory;
  late String path;
  late StreamController<bool> developer;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('data_backup_flag');
    path = '${directory.path}/journal.sqlite';
    developer = StreamController<bool>.broadcast();
  });

  tearDown(() async {
    await developer.close();
    await directory.delete(recursive: true);
  });

  BackupMetadataStore store() =>
      BackupMetadataStore(path: path, key: testJournalKey);

  DataBackupAvailability build(
    BackupMetadataStore store, {
    required bool developerOptions,
  }) {
    final flag = DataBackupFlagRepository(store);
    return DataBackupAvailability(
      ReadDataBackupFlagUsecase(flag),
      SetDataBackupFlagUsecase(flag),
      developerOptions: developerOptions,
      developerOptionsChanges: developer.stream,
    );
  }

  Future<DataBackupAvailability> open({required bool developerOptions}) async {
    final availability = build(store(), developerOptions: developerOptions);
    await availability.load();
    addTearDown(availability.dispose);
    return availability;
  }

  test('is off by default and reading never creates the journal', () async {
    final availability = await open(developerOptions: true);
    expect(availability.listenable.value, isFalse);
    expect(File(path).existsSync(), isFalse);
  });

  test(
    'the stored switch is not enough without the developer options',
    () async {
      final availability = await open(developerOptions: false);
      await availability.setEnabled(true);
      expect(availability.enabled, isTrue);
      expect(availability.listenable.value, isFalse);
      developer.add(true);
      await pumpEventQueue();
      expect(availability.listenable.value, isTrue);
    },
  );

  test(
    'turning the developer options off hides it and keeps the switch',
    () async {
      final availability = await open(developerOptions: true);
      await availability.setEnabled(true);
      expect(availability.listenable.value, isTrue);
      developer.add(false);
      await pumpEventQueue();
      expect(availability.listenable.value, isFalse);
      developer.add(true);
      await pumpEventQueue();
      expect(availability.listenable.value, isTrue);
    },
  );

  test('one persistent switch serves every consumer after a restart', () async {
    final first = await open(developerOptions: true);
    await first.setEnabled(true);
    final second = await open(developerOptions: true);
    expect(second.enabled, isTrue);
    expect(second.listenable.value, isTrue);
    await second.setEnabled(false);
    final third = await open(developerOptions: true);
    expect(third.listenable.value, isFalse);
  });

  test('notifies listeners once per effective change', () async {
    final availability = await open(developerOptions: true);
    final seen = <bool>[];
    availability.listenable.addListener(
      () => seen.add(availability.listenable.value),
    );
    await availability.setEnabled(true);
    await availability.setEnabled(true);
    developer.add(false);
    developer.add(false);
    await pumpEventQueue();
    expect(seen, [true, false]);
  });

  test('loading is not disabled: a flow waits for the stored switch', () async {
    final stored = store();
    await stored.writeFeatureEnabled(true);
    final availability = build(stored, developerOptions: true);
    addTearDown(availability.dispose);
    expect(availability.isLoaded, isFalse);
    expect(availability.listenable.value, isFalse);

    final resolved = availability.resolve();
    await availability.load();
    expect(availability.isLoaded, isTrue);
    expect(await resolved, isTrue);
  });

  test(
    'a journal that never answers falls back to off after the timeout',
    () async {
      final availability = build(store(), developerOptions: true);
      addTearDown(availability.dispose);
      expect(
        await availability.resolve(timeout: const Duration(milliseconds: 10)),
        isFalse,
      );
      expect(availability.isLoaded, isFalse);
    },
  );

  test(
    'a failed write keeps the last confirmed switch and reports it',
    () async {
      await File(path).writeAsString('not a database');
      final availability = build(store(), developerOptions: true);
      addTearDown(availability.dispose);
      final written = await availability.setEnabled(true);
      expect(written, isA<Err<void, BackupMetadataFailure>>());
      expect(availability.enabled, isFalse);
      expect(availability.listenable.value, isFalse);
    },
  );

  test('disposing releases the developer subscription and notifiers', () async {
    final availability = build(store(), developerOptions: true);
    expect(developer.hasListener, isTrue);
    await availability.dispose();
    expect(developer.hasListener, isFalse);
    expect(
      () => availability.listenable.addListener(() {}),
      throwsA(isA<Error>()),
    );
  });

  test(
    'opening an old journal without the flag table is safe when concurrent',
    () async {
      final prepared = store();
      await prepared.locked((_) async {}, view: 'scope');
      final database = sqlite3.open(path)
        ..execute("PRAGMA cipher = 'chacha20'")
        ..execute('PRAGMA key = "${await testJournalKey()}"');
      final before = database.select(
        "SELECT name FROM sqlite_master WHERE name = 'feature_flag'",
      );
      database.close();
      expect(before, isEmpty);

      final results = await Future.wait(
        [
          for (var i = 0; i < 4; i++) store().readFeatureEnabled(),
          store().writeFeatureEnabled(true),
          store().writeFeatureEnabled(true),
        ].map<Future<Object?>>((future) => future),
      );
      expect(results, hasLength(6));
      expect(await store().readFeatureEnabled(), isTrue);
      await prepared.locked((state) async {
        expect(state.selection.destination, isNull);
      }, view: 'scope');
    },
  );
}
