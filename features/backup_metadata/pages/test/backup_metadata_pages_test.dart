import 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show
        BackupMetadataIntroData,
        BackupMetadataIntroPage,
        BackupMetadataManagementData,
        BackupMetadataManagementPage,
        BackupMetadataManagementState;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app(Widget page) => MaterialApp(
    theme: ThemeData(extensions: testBullExtensions),
    home: page,
  );

  testWidgets('the unconfigured backup offers create and restore', (
    tester,
  ) async {
    final actions = <String>[];
    await tester.pumpWidget(
      app(
        BackupMetadataIntroPage(
          data: const BackupMetadataIntroData(
            title: 'Metadata backup',
            offTitle: 'Off',
            whatIsSaved: 'What is saved',
            labels: 'Labels',
            labelsDescription: 'Notes and frozen coins',
            walletNames: 'Wallet names',
            derivedAccounts: 'Derived accounts',
            neverSaved: 'Never saved',
            recoveryPhrase: 'Recovery phrase',
            keepPhysicalBackup: 'Keep your physical backup',
            whoCanRead: 'Who can read it',
            privacy: 'Encrypted on this phone',
            createLabel: 'Create a backup',
            restoreLabel: 'Restore a backup',
          ),
          onBack: () => actions.add('back'),
          onCreate: () => actions.add('create'),
          onRestore: () => actions.add('restore'),
        ),
      ),
    );
    expect(find.text('Recovery phrase'), findsOneWidget);
    await tester.tap(find.text('CREATE A BACKUP'));
    await tester.tap(find.text('RESTORE A BACKUP'));
    await tester.tap(find.byTooltip('Back'));
    expect(actions, ['create', 'restore', 'back']);
  });

  for (final state in BackupMetadataManagementState.values) {
    testWidgets('management exposes the actions for $state', (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(
        app(
          BackupMetadataManagementPage(
            data: BackupMetadataManagementData(
              title: 'Metadata backup',
              state: state,
              headline: 'Backup status',
              facts: const [(label: 'Location', value: 'Backup folder')],
              notice: state == .upToDate ? null : 'Backup notice',
            ),
            backUpLabel: 'Back up now',
            reconnectLabel: 'Reconnect',
            changeWalletsLabel: 'Change wallets',
            changeLocationLabel: 'Change location',
            restoreLabel: 'Restore',
            turnOffLabel: 'Turn off',
            onBack: () {},
            onBackUpNow: () => actions.add('backup'),
            onChooseAgain: () => actions.add('reconnect'),
            onChangeWallets: () => actions.add('wallets'),
            onChangeLocation: () {},
            onRestore: () {},
            onTurnOff: () {},
            sharedKeyHelp: const Text('Shared key help'),
          ),
        ),
      );
      expect(find.text('Backup folder'), findsOneWidget);
      expect(
        find.text('Backup notice'),
        state == .upToDate ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('Turn off'),
        state == .backingUp ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('Shared key help'),
        state == .sharedKey ? findsOneWidget : findsNothing,
      );
      final (label, action) = switch (state) {
        .accessRemoved => ('Reconnect', 'reconnect'),
        .sharedKey => ('Change wallets', 'wallets'),
        .backingUp => (null, null),
        _ => ('Back up now', 'backup'),
      };
      if (label != null) {
        await tester.tap(find.text(label.toUpperCase()));
        expect(actions, [action]);
      } else {
        expect(find.text('BACK UP NOW'), findsNothing);
      }
    });
  }
}
