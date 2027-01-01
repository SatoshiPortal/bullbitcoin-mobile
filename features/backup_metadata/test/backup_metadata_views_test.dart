import 'dart:io';
import 'dart:typed_data';

import 'package:backup_metadata/backup_metadata_ui.dart';
import 'package:backup_metadata/src/views/backup_metadata_management_view.dart';
import 'package:backup_metadata/src/views/backup_metadata_restore_views.dart';
import 'package:backup_metadata/src/views/backup_metadata_setup_views.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show BackupMetadataManagementState;
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart'
    show
        Brightness,
        MaterialApp,
        MediaQuery,
        Scrollable,
        Size,
        Text,
        TextScaler,
        ThemeData;

void _noop() {}

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
    final font = [
      File('assets/fonts/GolosText.ttf'),
      File('../../assets/fonts/GolosText.ttf'),
    ].firstWhere((file) => file.existsSync());
    await (FontLoader(
      BullTypography.fontFamily,
    )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Locale locale = const Locale('en'),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final type = BullTypography.standard.resolved(testBullTheme.text);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('fr')],
        localizationsDelegates: const [
          backupMetadataLocalizationsDelegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: ThemeData(
          fontFamily: BullTypography.fontFamily,
          textTheme: type.toTextTheme(),
          extensions: bullUiExtensions(
            colors: testBullTheme,
            brightness: Brightness.light,
            typography: type,
          ),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: page,
      ),
    );
    // Pages with a progress bar never settle.
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> accessible(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  }

  Widget management(
    BackupMetadataManagementState state, {
    BackupDestination destination = BackupDestination.folder,
  }) => BackupMetadataManagementView(
    state: state,
    destination: destination,
    lastVerified: '10:41 PM',
    wallets: const ['Default Bitcoin wallet', 'Savings'],
    walletsWaiting: 2,
    sharedKeyWallet: 'Joint account',
    onBack: _noop,
    onBackUpNow: _noop,
    onChooseAgain: _noop,
    onChangeWallets: _noop,
    onChangeLocation: _noop,
    onRestore: _noop,
    onTurnOff: _noop,
  );

  final pages = <String, Widget Function()>{
    'intro': () => const BackupMetadataIntroView(
      onBack: _noop,
      onCreate: _noop,
      onRestore: _noop,
    ),
    'location both': () => const BackupMetadataLocationView(
      restore: false,
      destinations: [BackupDestination.googleDrive, BackupDestination.folder],
      selected: BackupDestination.folder,
      onSelect: _ignore,
      onBack: _noop,
      onContinue: _noop,
    ),
    'authorizing folder': () => const BackupMetadataAuthorizingView(
      destination: BackupDestination.folder,
      choosing: true,
    ),
    'authorizing drive': () => const BackupMetadataAuthorizingView(
      destination: BackupDestination.googleDrive,
      choosing: true,
    ),
    'cancelled': () => const BackupMetadataNotChangedView(
      cancelled: true,
      attempted: BackupDestination.folder,
      kept: null,
      onTryAgain: _noop,
      onBack: _noop,
    ),
    'google account': () => const BackupMetadataAccountView(
      destination: BackupDestination.googleDrive,
      account: 'you@example.com',
      onBack: _noop,
      onUse: _noop,
      onUseAnother: _noop,
    ),
    'access lost': () => const BackupMetadataNotChangedView(
      cancelled: false,
      accessLost: true,
      attempted: BackupDestination.folder,
      kept: BackupDestination.folder,
      keptName: 'Documents',
      onTryAgain: _noop,
      onBack: _noop,
    ),
    'not changed': () => const BackupMetadataNotChangedView(
      cancelled: false,
      attempted: BackupDestination.googleDrive,
      kept: BackupDestination.folder,
      onTryAgain: _noop,
      onBack: _noop,
    ),
    'confirm': () => const BackupMetadataConfirmView(
      destination: BackupDestination.googleDrive,
      accountName: 'you@example.com',
      account: 'you@example.com',
      wallets: ['Default Bitcoin wallet', 'Savings'],
      editing: false,
      onBack: _noop,
      onConfirm: _noop,
    ),
    'confirm folder': () => const BackupMetadataConfirmView(
      destination: BackupDestination.folder,
      accountName: 'Documents',
      account: 'f3a1c0de',
      wallets: ['Default Bitcoin wallet', 'Savings'],
      editing: true,
      onBack: _noop,
      onConfirm: _noop,
    ),
    'first backup running': () => const BackupMetadataFirstBackupView(
      state: BackupMetadataFirstBackupState.running,
      destination: BackupDestination.folder,
      verifiedAt: null,
      onDone: _noop,
      onRetry: _noop,
      onChangeLocation: _noop,
    ),
    'first backup verified': () => const BackupMetadataFirstBackupView(
      state: BackupMetadataFirstBackupState.verified,
      destination: BackupDestination.folder,
      verifiedAt: '10:41 PM',
      onDone: _noop,
      onRetry: _noop,
      onChangeLocation: _noop,
    ),
    'first backup failed': () => const BackupMetadataFirstBackupView(
      state: BackupMetadataFirstBackupState.failed,
      destination: BackupDestination.folder,
      verifiedAt: null,
      onDone: _noop,
      onRetry: _noop,
      onChangeLocation: _noop,
    ),
    for (final state in BackupMetadataManagementState.values)
      'management ${state.name}': () => management(state),
    'restore running': () => const BackupMetadataRestoreRunningView(),
    for (final problem in BackupMetadataRestoreProblem.values)
      'restore problem ${problem.name}': () => BackupMetadataRestoreProblemView(
        problem: problem,
        destination: BackupDestination.folder,
        message: 'Something went wrong. Please try again.',
        onChooseAnother: _noop,
      ),
    'restore list': () => BackupMetadataRestoreListView(
      destination: BackupDestination.folder,
      choices: [
        BackupMetadataRestoreChoice(
          wallet: 'Default Bitcoin wallet',
          stored: 'Nov 28, 2026, 9:15 PM',
          selected: true,
          onSelect: _noop,
        ),
        BackupMetadataRestoreChoice(
          wallet: 'Savings',
          stored: 'Nov 27, 2026, 9:02 AM',
          selected: false,
          onSelect: _noop,
        ),
      ],
      onBack: _noop,
      onContinue: _noop,
    ),
    'restore preview empty': () => const BackupMetadataRestorePreviewView(
      wallet: 'Savings',
      stored: 'Nov 27, 2026, 9:02 AM',
      differences: [],
      labelsToAdd: 0,
      coinsToFreeze: 0,
      alreadySame: 4,
      onBack: _noop,
      onRestore: _noop,
    ),
    'restore result': () => const BackupMetadataRestoreResultView(
      labelsRestored: 3,
      coinsFrozen: 0,
      onDone: _noop,
    ),
    'restore partial': () => const BackupMetadataRestoreResultView(
      labelsRestored: 3,
      coinsFrozen: 0,
      coinsPending: 1,
      labelsKept: 1,
      onDone: _noop,
      onRetry: _noop,
    ),
  };

  for (final MapEntry(key: name, value: build) in pages.entries) {
    for (final (locale, scale) in [
      (const Locale('en'), 1.0),
      (const Locale('en'), 1.3),
      (const Locale('fr'), 1.0),
      (const Locale('fr'), 1.3),
    ]) {
      testWidgets('$name is accessible in ${locale.languageCode} x$scale', (
        tester,
      ) async {
        await pump(tester, build(), locale: locale, textScale: scale);
        expect(tester.takeException(), isNull);
        await accessible(tester);
      });
    }
  }

  group('wallets', () {
    Widget wallets({ValueChanged<bool>? onChanged}) =>
        BackupMetadataWalletsView(
          keptLocation: BackupDestination.folder,
          rows: [
            BackupMetadataWalletRow(
              name: 'Savings',
              kind: 'Recovery phrase',
              selected: true,
              onChanged: onChanged,
            ),
            const BackupMetadataWalletRow(
              name: 'Joint account',
              kind: 'Recovery phrase',
              selected: false,
              unavailableReason: 'Can’t be backed up separately.',
            ),
          ],
          unverified: const ['Savings'],
          onBack: _noop,
          onContinue: _noop,
        );

    testWidgets('a wallet switch exposes its name and state', (tester) async {
      final handle = tester.ensureSemantics();
      var value = true;
      await pump(tester, wallets(onChanged: (on) => value = on));
      expect(find.bySemanticsLabel(RegExp('Back up Savings')), findsOneWidget);
      await tester.tap(find.byType(BullSwitch).first, warnIfMissed: false);
      expect(value, isFalse);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(RegExp('Joint account')))
            .getSemanticsData()
            .flagsCollection
            .isEnabled
            .name,
        'isFalse',
      );
      await accessible(tester);
      handle.dispose();
    });

    testWidgets('titles are headers', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, wallets());
      expect(
        tester
            .getSemantics(find.text('Choose what to back up'))
            .getSemanticsData()
            .flagsCollection
            .isHeader,
        isTrue,
      );
      handle.dispose();
    });
  });

  group('the metadata backup pages in the transaction details style', () {
    Finder inScroll(Finder of) =>
        find.ancestor(of: of, matching: find.byType(Scrollable));

    testWidgets('the top bar is named Metadata backup', (tester) async {
      await pump(tester, management(BackupMetadataManagementState.upToDate));
      expect(find.text('METADATA BACKUP'), findsOneWidget);
      await pump(
        tester,
        const BackupMetadataIntroView(
          onBack: _noop,
          onCreate: _noop,
          onRestore: _noop,
        ),
      );
      expect(find.text('METADATA BACKUP'), findsOneWidget);
    });

    testWidgets('Back up now is the primary action pinned at the bottom', (
      tester,
    ) async {
      await pump(tester, management(BackupMetadataManagementState.upToDate));
      final action = find.widgetWithText(BullButton, 'BACK UP NOW');
      expect(action, findsOneWidget);
      expect(inScroll(action), findsNothing);
      final rect = tester.getRect(action);
      expect(rect.bottom, lessThanOrEqualTo(900));
      expect(rect.bottom, greaterThan(900 - 40));
      expect(find.byType(BullButton), findsOneWidget);
    });

    testWidgets('a backing up page has no button at the bottom', (
      tester,
    ) async {
      await pump(tester, management(BackupMetadataManagementState.backingUp));
      expect(find.byType(BullButton), findsNothing);
    });

    testWidgets('the status title is green, or orange when it needs you', (
      tester,
    ) async {
      Color? colorOf(String title) =>
          tester.widget<Text>(find.text(title)).style?.color;
      await pump(tester, management(BackupMetadataManagementState.upToDate));
      expect(colorOf('ON · UP TO DATE'), testBullTheme.success);
      await pump(tester, management(BackupMetadataManagementState.unavailable));
      expect(colorOf('TEMPORARILY UNAVAILABLE'), testBullTheme.warning);
      await pump(
        tester,
        management(BackupMetadataManagementState.accessRemoved),
      );
      expect(colorOf('ACTION NEEDED'), testBullTheme.warning);
    });

    testWidgets('the off page shows what is saved, never saved, who reads', (
      tester,
    ) async {
      await pump(
        tester,
        const BackupMetadataIntroView(
          onBack: _noop,
          onCreate: _noop,
          onRestore: _noop,
        ),
      );
      expect(find.text('OFF'), findsOneWidget);
      var previous = -1.0;
      for (final title in ['WHAT IS SAVED', 'NEVER SAVED', 'WHO CAN READ IT']) {
        final finder = find.text(title);
        expect(finder, findsOneWidget, reason: title);
        final top = tester.getTopLeft(finder).dy;
        expect(top, greaterThan(previous), reason: title);
        previous = top;
      }
      final create = find.widgetWithText(BullButton, 'CREATE A BACKUP');
      final restore = find.widgetWithText(BullButton, 'RESTORE A BACKUP');
      expect(create, findsOneWidget);
      expect(restore, findsOneWidget);
      expect(inScroll(create), findsNothing);
      expect(inScroll(restore), findsNothing);
      expect(
        tester.getTopLeft(create).dy,
        lessThan(tester.getTopLeft(restore).dy),
      );
    });
  });

  group('management', () {
    testWidgets('a backing up state offers no action', (tester) async {
      await pump(tester, management(BackupMetadataManagementState.backingUp));
      expect(find.text('BACKING UP…'), findsOneWidget);
      expect(find.text('BACK UP NOW'), findsNothing);
      expect(find.text('Turn off'), findsNothing);
    });

    testWidgets('error states keep only their repair action and turn off', (
      tester,
    ) async {
      for (final state in [
        BackupMetadataManagementState.accessRemoved,
        BackupMetadataManagementState.unavailable,
        BackupMetadataManagementState.sharedKey,
      ]) {
        await pump(tester, management(state));
        expect(find.text('Turn off'), findsOneWidget, reason: '$state');
        expect(find.text('Change location'), findsNothing, reason: '$state');
        expect(find.text('Restore'), findsNothing, reason: '$state');
      }
      await pump(tester, management(BackupMetadataManagementState.sharedKey));
      expect(find.text('CHANGE WALLETS'), findsOneWidget);
      expect(find.text('Learn more'), findsOneWidget);
    });

    testWidgets('a healthy backup offers every action', (tester) async {
      await pump(tester, management(BackupMetadataManagementState.upToDate));
      expect(find.text('BACK UP NOW'), findsOneWidget);
      for (final label in [
        'Change wallets',
        'Change location',
        'Restore',
        'Turn off',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
    });

    testWidgets('an unavailable storage shows the last verified copy', (
      tester,
    ) async {
      await pump(tester, management(BackupMetadataManagementState.unavailable));
      expect(find.text('10:41 PM'), findsWidgets);
      expect(find.text('None yet'), findsNothing);
      expect(
        find.textContaining('Last verified copy 10:41 PM'),
        findsOneWidget,
      );
    });

    testWidgets('a lost access names the folder action, not a retry', (
      tester,
    ) async {
      await pump(
        tester,
        management(BackupMetadataManagementState.accessRemoved),
      );
      expect(find.text('CHOOSE FOLDER AGAIN'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('a lost Drive access offers to reconnect', (tester) async {
      await pump(
        tester,
        management(
          BackupMetadataManagementState.accessRemoved,
          destination: BackupDestination.googleDrive,
        ),
      );
      expect(find.text('RECONNECT GOOGLE DRIVE'), findsOneWidget);
    });

    testWidgets('the delete checkbox in the turn-off dialog starts unchecked', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        BackupMetadataTurnOffDialog(
          destination: BackupDestination.folder,
          deleteFiles: false,
          onDeleteFilesChanged: _ignore,
          onCancel: _noop,
          onTurnOff: _noop,
        ),
      );
      expect(
        find.text(
          'BULL stops saving changes. Your backup files stay in Custom location.',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .getSemantics(
              find.text('Also delete the backup files BULL created'),
            )
            .getSemanticsData()
            .flagsCollection
            .isChecked
            .name,
        'isFalse',
      );
      await accessible(tester);
      handle.dispose();
    });

    testWidgets(
      'restore prompt sheet pins actions in footer with edges aligned to body',
      (tester) async {
        tester.view.physicalSize = const Size(360, 320);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await pump(
          tester,
          const BackupMetadataRestorePromptSheet(
            onLookInDrive: _noop,
            onLookInICloud: _noop,
            onChooseFile: _noop,
            onNotNow: _noop,
          ),
        );
        final primaryButton = find.ancestor(
          of: find.text('LOOK IN GOOGLE DRIVE'),
          matching: find.byType(BullButton),
        );
        expect(primaryButton, findsOneWidget);
        expect(
          find.ancestor(
            of: primaryButton,
            matching: find.byType(SingleChildScrollView),
          ),
          findsNothing,
        );
        final sheetRect = tester.getRect(find.byType(BullBottomSheet));
        final buttonRect = tester.getRect(primaryButton);
        expect(buttonRect.left, sheetRect.left + BullSpacing.page);
        expect(buttonRect.right, sheetRect.right - BullSpacing.page);
        expect(buttonRect.bottom, lessThanOrEqualTo(sheetRect.bottom));
      },
    );
  });
}

void _ignore<T>(T value) {}
