import 'package:backups/src/presentation/cubit/backup_settings_cubit.dart';
import 'package:backups/src/views/backup_settings_view.dart';
import 'package:backups/backups.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart' show RecoverBullFlow;
import 'package:bull_recoverbull/testing.dart' show RecoverBullFlowRequest;
import 'package:bull_ui/bull_ui.dart'
    show BullGlyph, BullGlyphShape, BullListRow;
import 'package:bull_ui/testing.dart';
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class _BackupCubit extends Fake implements BackupSettingsCubit {
  _BackupCubit(this.state);

  @override
  final BackupSettingsState state;

  @override
  Stream<BackupSettingsState> get stream => const Stream.empty();
}

void main() {
  Finder entryWithTitle(String title) => find.byWidgetPredicate(
    (widget) => widget is BullListRow && widget.title == title,
  );

  Future<void> pumpScreen(
    WidgetTester tester, {
    VoidCallback? open,
    Locale? locale,
    ValueListenable<bool>? available,
    BackupSettingsState? state,
    ({String status, String? detail})? Function(BuildContext)? summary,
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
        value: _BackupCubit(state ?? BackupSettingsState()),
        child: BackupSettingsView(
          onExportTransactions: () {},
          onOpenAutomaticBackup: open,
          dataBackupAvailable: available,
          automaticBackupSummary: summary,
        ),
      ),
    ),
  );

  testWidgets('data backup stays hidden before host setup', (tester) async {
    await pumpScreen(tester);

    expect(entryWithTitle('Metadata'), findsNothing);
    expect(find.text('MONEY BACKUP'), findsOneWidget);
    expect(find.text('DATA BACKUP'), findsOneWidget);
    expect(find.text('Labels'), findsOneWidget);
    expect(find.text('Transactions'), findsOneWidget);
  });

  for (final (status, hasVault, flow) in [
    (BackupSettingsStatus.initial, false, RecoverBullFlow.settings),
    (BackupSettingsStatus.loading, false, RecoverBullFlow.settings),
    (BackupSettingsStatus.error, false, RecoverBullFlow.settings),
    (BackupSettingsStatus.success, true, RecoverBullFlow.settings),
    (BackupSettingsStatus.success, false, RecoverBullFlow.secureVault),
  ]) {
    testWidgets('vault opens $flow for $status (vault: $hasVault)', (
      tester,
    ) async {
      RecoverBullFlow? opened;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => BlocProvider<BackupSettingsCubit>.value(
              value: _BackupCubit(
                BackupSettingsState(
                  status: status,
                  lastEncryptedBackup: hasVault ? DateTime.utc(2026) : null,
                ),
              ),
              child: BackupSettingsView(onExportTransactions: () {}),
            ),
          ),
          GoRoute(
            name: 'recoverbullFlows',
            path: '/vault',
            builder: (_, state) {
              opened = switch (state.extra) {
                RecoverBullFlowRequest(:final flow) => flow,
                _ => null,
              };
              return const SizedBox();
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: const [BackupsFeature.localizationsDelegate],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(entryWithTitle('Encrypted vault'));
      await tester.pumpAndSettle();
      expect(opened, flow);
    });
  }

  for (final status in [
    BackupSettingsStatus.loading,
    BackupSettingsStatus.error,
  ]) {
    testWidgets('money backup shows no status while $status', (tester) async {
      await pumpScreen(tester, state: BackupSettingsState(status: status));
      for (final title in ['Recovery phrase', 'Encrypted vault']) {
        expect(
          tester.widget<BullListRow>(entryWithTitle(title)).trailing,
          isNull,
          reason: title,
        );
      }
    });
  }

  testWidgets('money backup actions follow the existing backup types', (
    tester,
  ) async {
    final time = DateTime.utc(2026, 12, 16);
    for (final (phrase, vault) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ]) {
      await pumpScreen(
        tester,
        open: () {},
        state: BackupSettingsState(
          lastPhysicalBackup: phrase ? time : null,
          lastEncryptedBackup: vault ? time : null,
        ),
      );
      expect(
        find.text('Test backup'),
        phrase || vault ? findsOneWidget : findsNothing,
      );
      expect(find.text('Vault key'), vault ? findsOneWidget : findsNothing);
      expect(find.text('Requires PIN'), findsNothing);
      expect(find.text('BIP329'), findsNothing);
      expect(find.text('CSV'), findsNothing);
      final rows = [
        find.text('Recovery phrase'),
        find.text('Encrypted vault'),
        if (vault) find.text('Vault key'),
        if (phrase || vault) find.text('Test backup'),
        find.text('DATA BACKUP'),
        entryWithTitle('Metadata'),
        find.text('Labels'),
        find.text('Transactions'),
      ];
      final centers = rows.map((row) => tester.getCenter(row).dy).toList();
      expect(centers, orderedEquals([...centers]..sort()));
    }
  });

  testWidgets('data backup follows its availability, live', (tester) async {
    final available = ValueNotifier(false);
    addTearDown(available.dispose);
    await pumpScreen(tester, open: () {}, available: available);
    expect(entryWithTitle('Metadata'), findsNothing);

    available.value = true;
    await tester.pump();
    expect(entryWithTitle('Metadata'), findsOneWidget);

    available.value = false;
    await tester.pump();
    expect(entryWithTitle('Metadata'), findsNothing);
  });

  testWidgets(
    'vault and data backup align with every title, icon and chevron',
    (tester) async {
      await pumpScreen(
        tester,
        open: () {},
        summary: (_) => (status: 'On', detail: null),
        state: BackupSettingsState(
          status: BackupSettingsStatus.success,
          lastEncryptedBackup: DateTime.utc(2026, 12, 16),
          isDefaultEncryptedBackupTested: true,
        ),
      );
      final titles = [
        'Recovery phrase',
        'Encrypted vault',
        'Vault key',
        'Test backup',
        'Metadata',
        'Labels',
        'Transactions',
      ];
      double chevronRight(String title) => tester
          .getTopRight(
            find.descendant(
              of: entryWithTitle(title),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is BullGlyph &&
                    widget.shape == BullGlyphShape.chevronRight,
              ),
            ),
          )
          .dx;
      final firstTitle = tester.getTopLeft(find.text(titles.first)).dx;
      final firstChevron = chevronRight(titles.first);
      final firstIcon = tester
          .getTopLeft(
            find.descendant(
              of: entryWithTitle(titles.first),
              matching: find.byType(Icon),
            ),
          )
          .dx;
      for (final title in titles) {
        expect(
          tester.getTopLeft(find.text(title)).dx,
          firstTitle,
          reason: title,
        );
        expect(chevronRight(title), firstChevron, reason: title);
        expect(
          tester
              .getTopLeft(
                find.descendant(
                  of: entryWithTitle(title),
                  matching: find.byType(Icon),
                ),
              )
              .dx,
          firstIcon,
          reason: title,
        );
      }
      final statuses = [
        ('Recovery phrase', 'Not tested'),
        ('Encrypted vault', 'Tested'),
        ('Metadata', 'On'),
      ];
      Finder statusOf((String, String) row) => find.descendant(
        of: entryWithTitle(row.$1),
        matching: find.text(row.$2),
      );
      final firstStatus = statusOf(statuses.first);
      final statusRight = tester.getTopRight(firstStatus).dx;
      final style = tester.widget<Text>(firstStatus).style;
      for (final row in statuses) {
        final status = statusOf(row);
        expect(tester.getTopRight(status).dx, statusRight, reason: row.$1);
        expect(tester.getTopLeft(status).dx, greaterThan(firstTitle));
        expect(statusRight, lessThan(chevronRight(row.$1)));
        expect(tester.widget<Text>(status).style, style);
      }
    },
  );

  testWidgets('opens the supplied data backup action', (tester) async {
    var opens = 0;
    await pumpScreen(tester, open: () => opens++);

    final entry = entryWithTitle('Metadata');
    expect(tester.widget<BullListRow>(entry).trailing, isNull);
    await tester.ensureVisible(entry);
    await tester.tap(entry);

    expect(opens, 1);
  });

  testWidgets('data backup details stay beneath the title', (tester) async {
    const detail = 'Google Drive · Last backup 4:43 PM';
    await pumpScreen(
      tester,
      open: () {},
      summary: (_) => (status: 'On', detail: detail),
    );
    final row = entryWithTitle('Metadata');
    final titlePosition = tester.getTopLeft(find.text('Metadata'));
    final details = tester.getTopLeft(
      find.descendant(of: row, matching: find.text(detail)),
    );
    final status = tester.getTopLeft(
      find.descendant(of: row, matching: find.text('On')),
    );
    expect(details.dx, titlePosition.dx);
    expect(details.dy, greaterThan(titlePosition.dy));
    expect(status.dx, greaterThan(titlePosition.dx));
  });

  for (final (locale, title) in [
    (const Locale('es'), 'Metadatos'),
    (const Locale('de'), 'Metadaten'),
  ]) {
    testWidgets('the entry uses the data backup name in $locale', (
      tester,
    ) async {
      await pumpScreen(tester, open: () {}, locale: locale);

      expect(entryWithTitle(title), findsOneWidget);
      expect(entryWithTitle('Metadata'), findsNothing);
    });
  }
}
