import 'package:backups/src/presentation/cubit/backup_settings_cubit.dart';
import 'package:backups/src/views/backup_settings_view.dart';
import 'package:backups/backups.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullGlyph, BullGlyphShape, BullListRow, BullThemeX;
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
    ThemeData? theme,
    ValueListenable<bool>? available,
    BackupSettingsState? state,
    ({String status, String? detail})? Function(BuildContext)? summary,
  }) => tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('es'), Locale('de')],
      theme: theme ?? ThemeData(extensions: testBullExtensions),
      localizationsDelegates: [
        BackupsFeature.localizationsDelegate,
        ...RecoverBullFeature.localizationsDelegates,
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

  for (final (status, hasVault) in [
    (BackupSettingsStatus.initial, false),
    (BackupSettingsStatus.loading, false),
    (BackupSettingsStatus.error, false),
    (BackupSettingsStatus.success, true),
    (BackupSettingsStatus.success, false),
  ]) {
    testWidgets(
      'vault opens encrypted vault hub for $status (vault: $hasVault)',
      (tester) async {
        var openedHub = false;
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
              name: 'encryptedVault',
              path: '/encrypted-vault',
              builder: (_, _) {
                openedHub = true;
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
            localizationsDelegates: const [
              BackupsFeature.localizationsDelegate,
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(entryWithTitle('Encrypted vault'));
        await tester.pumpAndSettle();
        expect(openedHub, isTrue);
      },
    );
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

  testWidgets('money backup keeps only Recovery phrase and Encrypted vault', (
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
      expect(find.text('Test backup'), findsNothing);
      expect(find.text('Vault key'), findsNothing);
      expect(find.text('Requires PIN'), findsNothing);
      expect(find.text('BIP329'), findsNothing);
      expect(find.text('CSV'), findsNothing);
      final rows = [
        find.text('Recovery phrase'),
        find.text('Encrypted vault'),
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
      final colors = tester.element(firstStatus).bull;
      final styleWithoutColor = tester
          .widget<Text>(firstStatus)
          .style
          ?.copyWith(color: colors.text);
      final expectedColors = [colors.error, colors.success, colors.text];
      for (var i = 0; i < statuses.length; i++) {
        final row = statuses[i];
        final status = statusOf(row);
        expect(tester.getTopRight(status).dx, statusRight, reason: row.$1);
        expect(tester.getTopLeft(status).dx, greaterThan(firstTitle));
        expect(statusRight, lessThan(chevronRight(row.$1)));
        final actualStyle = tester.widget<Text>(status).style;
        expect(
          actualStyle?.copyWith(color: colors.text),
          styleWithoutColor,
          reason: row.$1,
        );
        expect(actualStyle?.color, expectedColors[i], reason: row.$1);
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

  for (final themeType in AppThemeType.values) {
    testWidgets(
      'backup row status colors use theme success, error and warning in $themeType',
      (tester) async {
        final theme = AppTheme.themeData(themeType);
        await pumpScreen(
          tester,
          theme: theme,
          state: BackupSettingsState(
            status: BackupSettingsStatus.success,
            isDefaultPhysicalBackupTested: true,
            isDefaultEncryptedBackupTested: false,
          ),
        );

        final colors = tester.element(entryWithTitle('Recovery phrase')).bull;
        final phraseTested = find.descendant(
          of: entryWithTitle('Recovery phrase'),
          matching: find.text('Tested'),
        );
        final vaultNotTested = find.descendant(
          of: entryWithTitle('Encrypted vault'),
          matching: find.text('Not tested'),
        );
        expect(tester.widget<Text>(phraseTested).style?.color, colors.success);
        expect(tester.widget<Text>(vaultNotTested).style?.color, colors.error);

        await pumpScreen(
          tester,
          theme: theme,
          state: BackupSettingsState(
            status: BackupSettingsStatus.success,
            isDefaultPhysicalBackupTested: false,
            isDefaultEncryptedBackupTested: true,
          ),
        );

        final phraseNotTested = find.descendant(
          of: entryWithTitle('Recovery phrase'),
          matching: find.text('Not tested'),
        );
        final vaultTested = find.descendant(
          of: entryWithTitle('Encrypted vault'),
          matching: find.text('Tested'),
        );
        expect(tester.widget<Text>(phraseNotTested).style?.color, colors.error);
        expect(tester.widget<Text>(vaultTested).style?.color, colors.success);

        await pumpScreen(
          tester,
          theme: theme,
          state: BackupSettingsState(
            status: BackupSettingsStatus.success,
            isDefaultPhysicalBackupTested: false,
            isDefaultEncryptedBackupTested: false,
            isDefaultEncryptedBackupHistorical: true,
          ),
        );

        final vaultUnknown = find.descendant(
          of: entryWithTitle('Encrypted vault'),
          matching: find.text('Unknown'),
        );
        expect(tester.widget<Text>(vaultUnknown).style?.color, colors.warning);
      },
    );
  }
}
