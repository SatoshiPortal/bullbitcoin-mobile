import 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show
        BackupMetadataIntroPage,
        BackupMetadataLocalizations,
        BackupMetadataManagementData,
        BackupMetadataManagementPage,
        BackupMetadataManagementState,
        lookupBackupMetadataLocalizations;
import 'package:bull_ui/bull_ui.dart' show BullDisclosureLink;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final copy = lookupBackupMetadataLocalizations(const Locale('en'));
  Widget app(Widget page) => MaterialApp(
    theme: ThemeData(extensions: testBullExtensions),
    localizationsDelegates: [BackupMetadataLocalizations.delegate],
    home: page,
  );

  testWidgets('the unconfigured backup offers create and restore', (
    tester,
  ) async {
    final actions = <String>[];
    await tester.pumpWidget(
      app(
        BackupMetadataIntroPage(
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
              state: state,
              place: 'Backup folder',
              folder: true,
              accountName: null,
              lastVerified: 'Yesterday',
              wallets: const ['Daily wallet'],
              walletsWaiting: 1,
              sharedKeyWallet: 'Daily wallet',
              excluded: 0,
            ),
            onBack: () {},
            onBackUpNow: () => actions.add('backup'),
            onChooseAgain: () => actions.add('reconnect'),
            onChangeWallets: () => actions.add('wallets'),
            onChangeLocation: () {},
            onRestore: () {},
            onTurnOff: () {},
          ),
        ),
      );
      expect(find.text('Backup folder'), findsOneWidget);
      final notice = switch (state) {
        .upToDate => null,
        .waiting => copy.barWaiting(1, 'Yesterday'),
        .backingUp => copy.barBackingUp,
        .unavailable => copy.barUnavailable('Backup folder', 'Yesterday'),
        .accessRemoved => copy.barAccessRemoved('Backup folder'),
        .sharedKey => copy.barSharedKey('Daily wallet'),
      };
      if (notice != null) {
        expect(find.text(notice), findsOneWidget);
      } else {
        expect(find.text(copy.barBackingUp), findsNothing);
        expect(find.text(copy.barWaiting(1, 'Yesterday')), findsNothing);
        expect(
          find.text(copy.barUnavailable('Backup folder', 'Yesterday')),
          findsNothing,
        );
        expect(find.text(copy.barAccessRemoved('Backup folder')), findsNothing);
        expect(find.text(copy.barSharedKey('Daily wallet')), findsNothing);
      }
      expect(
        find.text(copy.turnOff),
        state == .backingUp ? findsNothing : findsOneWidget,
      );
      expect(
        find.byType(BullDisclosureLink),
        state == .sharedKey ? findsOneWidget : findsNothing,
      );
      final (label, action) = switch (state) {
        .accessRemoved => (copy.chooseFolderAgain, 'reconnect'),
        .sharedKey => (copy.changeWallets, 'wallets'),
        .backingUp => (null, null),
        .upToDate => (copy.backUpNow, 'backup'),
        _ => (copy.retry, 'backup'),
      };
      if (label != null) {
        await tester.tap(find.text(label.toUpperCase()));
        expect(actions, [action]);
      } else {
        expect(find.text(copy.backUpNow.toUpperCase()), findsNothing);
        expect(find.text(copy.retry.toUpperCase()), findsNothing);
      }
    });
  }
}
