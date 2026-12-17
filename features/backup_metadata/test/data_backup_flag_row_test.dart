import 'dart:async';
import 'dart:io';

import 'package:backup_metadata/backup_metadata_ui.dart';
import 'package:backup_metadata/src/data/backup_metadata_store.dart';
import 'package:backup_metadata/src/data/data_backup_availability.dart';
import 'package:backup_metadata/src/data/data_backup_flag_repository.dart';
import 'package:backup_metadata/src/domain/usecases/read_data_backup_flag_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/set_data_backup_flag_usecase.dart';
import 'package:backup_metadata/src/views/data_backup_flag_row.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backup_secrets.dart' show testJournalKey;

void main() {
  late Directory directory;
  late String path;
  late StreamController<bool> developer;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('data_backup_flag_row');
    path = '${directory.path}/journal.sqlite';
    developer = StreamController<bool>.broadcast();
  });

  tearDown(() async {
    await developer.close();
    await directory.delete(recursive: true);
  });

  BackupMetadataStore store() =>
      BackupMetadataStore(path: path, key: testJournalKey);

  Future<DataBackupAvailability> availability(
    WidgetTester tester, {
    required bool developerOptions,
  }) async {
    final flag = DataBackupFlagRepository(store());
    final value = DataBackupAvailability(
      ReadDataBackupFlagUsecase(flag),
      SetDataBackupFlagUsecase(flag),
      developerOptions: developerOptions,
      developerOptionsChanges: developer.stream,
    );
    await tester.runAsync(value.load);
    addTearDown(value.dispose);
    return value;
  }

  Future<void> pumpRow(
    WidgetTester tester,
    DataBackupAvailability availability,
  ) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: const [
        backupMetadataLocalizationsDelegate,
        ...bullUiLocalizationsDelegates,
      ],
      supportedLocales: const [Locale('en'), Locale('fr')],
      home: Scaffold(body: DataBackupFlagRow(availability: availability)),
    ),
  );

  Finder named() => find.bySemanticsLabel('Metadata backup');

  testWidgets('the row is named, exposes its state and persists the switch', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final value = await availability(tester, developerOptions: true);
    await pumpRow(tester, value);

    expect(named(), findsWidgets);
    expect(
      tester
          .getSemantics(named().last)
          .flagsCollection
          .isToggled
          .toBoolOrNull(),
      isFalse,
    );

    await tester.tap(find.byType(BullSwitch));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(
      tester
          .getSemantics(named().last)
          .flagsCollection
          .isToggled
          .toBoolOrNull(),
      isTrue,
    );
    expect(await tester.runAsync(store().readFeatureEnabled), isTrue);
    handle.dispose();
  });

  testWidgets('the row exists only with the developer options', (tester) async {
    final value = await availability(tester, developerOptions: false);
    await pumpRow(tester, value);
    expect(find.byType(BullSwitch), findsNothing);

    developer.add(true);
    await tester.pump();
    await tester.pump();
    expect(find.byType(BullSwitch), findsOneWidget);

    developer.add(false);
    await tester.pump();
    await tester.pump();
    expect(find.byType(BullSwitch), findsNothing);
  });

  testWidgets('a choice stored by the wizard is the one every consumer reads', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    // The shell stores the wizard's choice before any screen exists.
    final writer = await availability(tester, developerOptions: true);
    await tester.runAsync(() => writer.setEnabled(true));

    // The app then opens its own availability over the same journal.
    final app = await availability(tester, developerOptions: true);
    expect(app.listenable.value, isTrue, reason: 'Backups reads this value');
    await pumpRow(tester, app);
    expect(
      tester
          .getSemantics(named().last)
          .flagsCollection
          .isToggled
          .toBoolOrNull(),
      isTrue,
      reason: 'App Settings shows the same value',
    );

    // Without superuser and the developer network it is not effective.
    final hidden = await availability(tester, developerOptions: false);
    expect(hidden.listenable.value, isFalse);
    handle.dispose();
  });
}
