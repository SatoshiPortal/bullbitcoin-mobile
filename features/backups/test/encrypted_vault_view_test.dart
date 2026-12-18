import 'package:backups/backups.dart';
import 'package:backups/src/presentation/cubit/backup_settings_cubit.dart';
import 'package:backups/src/views/encrypted_vault_view.dart';
import 'package:bull_ui/bull_ui.dart' show BullListRow;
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

  Future<void> pumpHub(WidgetTester tester, BackupSettingsState state) =>
      tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: const [
            BackupsFeature.localizationsDelegate,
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
}
