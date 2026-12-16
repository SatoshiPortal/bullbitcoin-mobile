import 'dart:async';
import 'dart:io';

import 'package:backup_metadata/src/data/backup_metadata_store.dart';
import 'package:backup_metadata/src/data/data_backup_availability.dart';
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

  Future<DataBackupAvailability> open({required bool developerOptions}) async {
    final availability = DataBackupAvailability(
      store(),
      developerOptions: developerOptions,
      developerOptionsChanges: developer.stream,
    );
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
}
