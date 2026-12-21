import 'package:backups/backups.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:backups/src/presentation/cubit/backup_settings_cubit.dart';
import 'package:backups/src/views/encrypted_vault_view.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullListRow, BullStatusDot, BullThemeX;
import 'package:bull_ui/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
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

  Future<void> pumpHub(
    WidgetTester tester,
    BackupSettingsState state, {
    ThemeData? theme,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: theme ?? ThemeData(extensions: testBullExtensions),
      localizationsDelegates: [
        BackupsFeature.localizationsDelegate,
        ...RecoverBullFeature.localizationsDelegates,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: BlocProvider<BackupSettingsCubit>.value(
        value: _BackupCubit(state),
        child: const EncryptedVaultView(),
      ),
    ),
  );

  for (final state in [
    BackupSettingsState(status: BackupSettingsStatus.loading),
    BackupSettingsState(status: BackupSettingsStatus.error),
    BackupSettingsState(status: BackupSettingsStatus.success),
  ]) {
    testWidgets(
      'hides Test Vault and Show Vault Key without a vault (${state.status})',
      (tester) async {
        await pumpHub(tester, state);

        expect(entryWithTitle('Create Vault'), findsOneWidget);
        expect(entryWithTitle('Key Server'), findsOneWidget);
        expect(entryWithTitle('Test Vault'), findsNothing);
        expect(entryWithTitle('Show Vault Key'), findsNothing);
      },
    );
  }

  testWidgets(
    'shows all four actions in order when an encrypted vault exists',
    (tester) async {
      await pumpHub(
        tester,
        BackupSettingsState(
          status: BackupSettingsStatus.success,
          lastEncryptedBackup: DateTime.utc(2026, 12, 16),
        ),
      );

      final titles = [
        'Create Vault',
        'Test Vault',
        'Show Vault Key',
        'Key Server',
      ];
      for (final title in titles) {
        expect(entryWithTitle(title), findsOneWidget);
      }
      final centers = titles
          .map((title) => tester.getCenter(entryWithTitle(title)).dy)
          .toList();
      expect(centers, orderedEquals([...centers]..sort()));
    },
  );

  Color? statusDotColor(WidgetTester tester) {
    final box = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byType(BullStatusDot),
        matching: find.byType(DecoratedBox),
      ),
    );
    return switch (box.decoration) {
      BoxDecoration(:final color) => color,
      _ => null,
    };
  }

  for (final themeType in AppThemeType.values) {
    testWidgets(
      'colors status dot and label for Tested, Not tested and Unknown in $themeType',
      (tester) async {
        final theme = AppTheme.themeData(themeType);
        await pumpHub(
          tester,
          BackupSettingsState(
            status: BackupSettingsStatus.success,
            isDefaultEncryptedBackupTested: true,
          ),
          theme: theme,
        );
        final colors = tester.element(find.byType(EncryptedVaultView)).bull;
        expect(statusDotColor(tester), colors.success);
        expect(
          tester.widget<Text>(find.text('Tested')).style?.color,
          colors.success,
        );

        await pumpHub(
          tester,
          BackupSettingsState(
            status: BackupSettingsStatus.success,
            isDefaultEncryptedBackupTested: false,
          ),
          theme: theme,
        );
        expect(statusDotColor(tester), colors.error);
        expect(
          tester.widget<Text>(find.text('Not tested')).style?.color,
          colors.error,
        );

        await pumpHub(
          tester,
          BackupSettingsState(
            status: BackupSettingsStatus.success,
            isDefaultEncryptedBackupTested: false,
            isDefaultEncryptedBackupHistorical: true,
          ),
          theme: theme,
        );
        expect(statusDotColor(tester), colors.warning);
        expect(
          tester.widget<Text>(find.text('Unknown')).style?.color,
          colors.warning,
        );
      },
    );
  }
}
