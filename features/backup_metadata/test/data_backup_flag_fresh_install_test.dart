import 'dart:io';

import 'package:backup_metadata/src/data/backup_metadata_store.dart';
import 'package:backup_metadata/src/data/data_backup_availability.dart';
import 'package:backup_metadata/src/data/data_backup_flag_repository.dart';
import 'package:backup_metadata/src/domain/usecases/read_data_backup_flag_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/set_data_backup_flag_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show Language;

import 'support/open_inventory.dart';
import 'support/round_trip_support.dart';

/// A fresh installation has no wallet while the wizard's choice is applied:
/// the flag must still be writable, with the key the app really uses.
void main() {
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('fresh_flag'));
  tearDown(() => directory.deleteSync(recursive: true));

  DataBackupAvailability open(Phone phone, {required bool developer}) {
    final keys = phone.secrets.databaseKeys(module: 'backup_metadata');
    final flag = DataBackupFlagRepository(
      BackupMetadataStore(
        path: phone.journalPath,
        key: () async => switch (await keys.getOrCreate(name: 'journal')) {
          Ok(:final value) => value.pragma,
          Err() => null,
        },
      ),
    );
    return DataBackupAvailability(
      ReadDataBackupFlagUsecase(flag),
      SetDataBackupFlagUsecase(flag),
      developerOptions: developer,
      developerOptionsChanges: const Stream.empty(),
    );
  }

  test('the journal is created and written before any wallet exists', () async {
    final phone = await Phone.open(directory);
    addTearDown(phone.close);
    expect(valueOf(await phone.inventory.hasWallets()), isFalse);
    expect(File(phone.journalPath).existsSync(), isFalse);

    final first = open(phone, developer: true);
    addTearDown(first.dispose);
    expect(await first.load(), isA<Ok>());
    expect(first.enabled, isFalse);
    expect(await first.setEnabled(true), isA<Ok>());
    expect(File(phone.journalPath).existsSync(), isTrue);

    // The next launch reads the same encrypted journal with the same key.
    final next = open(phone, developer: true);
    addTearDown(next.dispose);
    expect(await next.load(), isA<Ok>());
    expect(next.enabled, isTrue);
    expect(next.listenable.value, isTrue);
  });

  test(
    'a journal created for the flag still serves the first wallet',
    () async {
      final phone = await Phone.open(directory);
      addTearDown(phone.close);
      final availability = open(phone, developer: true);
      addTearDown(availability.dispose);
      expect(await availability.setEnabled(true), isA<Ok>());

      final seed = valueOf(
        await phone.secrets.import(
          words: seedWords.split(' '),
          language: Language.english,
          passphrase: null,
        ),
      );
      expect(seed.id, isNotNull);
      final keys = phone.secrets.databaseKeys(module: 'backup_metadata');
      final store = BackupMetadataStore(
        path: phone.journalPath,
        key: () async => switch (await keys.getOrCreate(name: 'journal')) {
          Ok(:final value) => value.pragma,
          Err() => null,
        },
      );
      await store.locked((_) async {}, view: 'all');
      expect(await store.readFeatureEnabled(), isTrue);
    },
  );
}
