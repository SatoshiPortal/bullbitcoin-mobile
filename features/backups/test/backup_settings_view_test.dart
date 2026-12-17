import 'package:backups/src/presentation/cubit/backup_settings_cubit.dart';
import 'package:backups/src/views/backup_settings_view.dart';
import 'package:backups/backups.dart';
import 'package:bull_ui/bull_ui.dart' show BullSettingsEntryItem;
import 'package:bull_ui/testing.dart';
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _BackupCubit extends Fake implements BackupSettingsCubit {
  @override
  BackupSettingsState get state => BackupSettingsState();

  @override
  Stream<BackupSettingsState> get stream => const Stream.empty();
}

void main() {
  Finder entryWithTitle(String title) => find.byWidgetPredicate(
    (widget) => widget is BullSettingsEntryItem && widget.title == title,
  );

  Future<void> pumpScreen(
    WidgetTester tester, {
    VoidCallback? open,
    Locale? locale,
    ValueListenable<bool>? available,
  }) => tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('es'), Locale('de')],
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: const [
        BackupsFeature.localizationsDelegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: BlocProvider<BackupSettingsCubit>.value(
        value: _BackupCubit(),
        child: BackupSettingsView(
          onExportTransactions: () {},
          onOpenAutomaticBackup: open,
          dataBackupAvailable: available,
        ),
      ),
    ),
  );

  testWidgets('data backup stays hidden before host setup', (tester) async {
    await pumpScreen(tester);

    expect(entryWithTitle('Metadata backup'), findsNothing);
    expect(find.text('Money backup'), findsOneWidget);
    expect(find.text('Data backup'), findsOneWidget);
    expect(find.text('Labels'), findsOneWidget);
    expect(find.text('Transaction History'), findsOneWidget);
  });

  testWidgets('data backup follows its availability, live', (tester) async {
    final available = ValueNotifier(false);
    addTearDown(available.dispose);
    await pumpScreen(tester, open: () {}, available: available);
    expect(entryWithTitle('Metadata backup'), findsNothing);

    available.value = true;
    await tester.pump();
    expect(entryWithTitle('Metadata backup'), findsOneWidget);

    available.value = false;
    await tester.pump();
    expect(entryWithTitle('Metadata backup'), findsNothing);
  });

  testWidgets('opens the supplied data backup action', (tester) async {
    var opens = 0;
    await pumpScreen(tester, open: () => opens++);

    final entry = entryWithTitle('Metadata backup');
    expect(find.text('Unknown'), findsOneWidget);
    await tester.ensureVisible(entry);
    await tester.tap(entry);

    expect(opens, 1);
  });

  for (final (locale, title) in [
    (const Locale('es'), 'Copia de seguridad de metadatos'),
    (const Locale('de'), 'Metadatensicherung'),
  ]) {
    testWidgets('the entry uses the data backup name in $locale', (
      tester,
    ) async {
      await pumpScreen(tester, open: () {}, locale: locale);

      expect(entryWithTitle(title), findsOneWidget);
      expect(entryWithTitle('Metadata backup'), findsNothing);
    });
  }
}
