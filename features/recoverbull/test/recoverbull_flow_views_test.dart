import 'dart:async';

import 'package:backup_metadata/backup_metadata.dart' as data;
import 'package:backup_storage/backup_storage.dart'
    show FolderBackupStorage, FolderGrantStore, StorageAccount;
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:recoverbull_pages/recoverbull_pages.dart';
import 'package:bull_recoverbull/src/domain/repositories/google_drive_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/backup_metadata_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/attempt_monitoring_repository.dart';
import 'package:file_system/file_system.dart';
import 'package:bull_recoverbull/src/domain/repositories/vault_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_session_repository.dart';
import 'package:bull_recoverbull/src/domain/entities/attempt_observation.dart';
import 'package:bull_recoverbull/src/domain/entities/backup_monitoring.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_key_fetch.dart';
import 'package:bull_recoverbull/src/domain/usecases/complete_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_and_store_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/fetch_vault_key_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_vault_session_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/open_key_server_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/save_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_backup_settings_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/pick_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/list_drive_vaults_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/read_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/delete_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/export_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/restore_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/back_up_drive_vault_data_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/restore_drive_vault_data_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/restore_folder_vault_data_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/test_vault_usecase.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_cubit.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_presentation.dart';
import 'package:bull_recoverbull/src/views/password_input_view.dart';
import 'package:bull_recoverbull/src/views/vault_data_backup_notice.dart';
import 'package:bull_recoverbull/src/views/fetch_vault_key_view.dart';
import 'package:bull_recoverbull/src/views/view_vault_key_view.dart';
import 'package:bull_recoverbull/src/views/vault_completed_pages.dart';
import 'package:bull_recoverbull/src/views/vault_data_restore_notice.dart';
import 'package:bull_recoverbull/src/views/vault_provider_selection_view.dart';
import 'package:bull_recoverbull/src/widgets/recoverbull_widgets.dart'
    show KeyServerStatusWidget;
import 'package:bull_recoverbull/src/recoverbull_flow_navigator.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart' show MatrixUtils, RenderParagraph;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screen_privacy/screen_privacy.dart';

import 'support/live_notice.dart';

const _channel = MethodChannel('com.flutterplaza.no_screenshot_methods');

Widget app(Widget child) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: RecoverBullFeature.localizationsDelegates,
  supportedLocales: RecoverBullLocalizations.supportedLocales,
  home: child,
);

/// Lays pages out on a phone-sized screen (Pixel 5), as on a device.
void usePhoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Future<void> tapRestoreAction(WidgetTester tester, String label) async {
  final action = find.bySemanticsLabel(label);
  expect(action, findsOneWidget);
  await tester.ensureVisible(action);
  await tester.pump();
  final node = tester.getSemantics(action);
  expect(node.flagsCollection.isButton, isTrue);
  var bounds = node.rect;
  for (var current = node; ;) {
    if (current.transform case final transform?) {
      bounds = MatrixUtils.transformRect(transform, bounds);
    }
    final parent = current.parent;
    if (parent == null) break;
    current = parent;
  }
  final ratio = tester.view.devicePixelRatio;
  final logicalBounds = Rect.fromLTRB(
    bounds.left / ratio,
    bounds.top / ratio,
    bounds.right / ratio,
    bounds.bottom / ratio,
  );
  expect(logicalBounds, tester.getRect(action));
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await tester.tapAt(logicalBounds.center);
}

/// The recovery password screen of [presentation]'s flow.
Widget recovery(VaultFlowPresentation presentation) => app(
  RecoverBullFlowHost(
    flow: RecoverBullFlow.recoverVault,
    presentation: presentation,
    page: const PasswordInputView(),
    copiedMessage: 'Copied',
    onTestVault: () {},
    onFinished: () {},
  ),
);

/// The new-backup PIN screen of [presentation]'s flow.
Widget secure(VaultFlowPresentation presentation) => app(
  RecoverBullFlowHost(
    flow: RecoverBullFlow.secureVault,
    presentation: presentation,
    page: const PasswordInputView(),
    copiedMessage: 'Copied',
    onTestVault: () {},
    onFinished: () {},
  ),
);

VaultFlowPresentation flow({
  VaultRepository? vaults,
  RecoverBullWalletPort? wallets,
  BackupMetadataRepository? metadata,
  AttemptMonitoringRepository? monitoring,
  ManageVaultSessionUsecase? session,
  RestoreDriveVaultDataUsecase? driveRestore,
  BackUpDriveVaultDataUsecase? driveBackup,
  bool Function()? dataAvailable,
  RestoreFolderVaultDataUsecase? folderRestore,
}) => VaultFlowPresentation(
  VaultFlowCubit(
    const ManageBackupSettingsUsecase(null, RecoverBullStorageFullFailure()),
    (
      pick: PickVaultUsecase(_Files()),
      list: ListDriveVaultsUsecase(_Drive()),
      select: ReadDriveVaultUsecase(_Drive()),
      delete: DeleteDriveVaultUsecase(_Drive()),
      export: ExportDriveVaultUsecase(_Files(), _Drive()),
    ),
    session,
    CompleteVaultUsecase(
      TestVaultUsecase(vaults ?? _Vaults(), wallets ?? _Wallets()),
      RestoreVaultUsecase(vaults ?? _Vaults(), wallets ?? _Wallets()),
      metadata,
      monitoring,
    ),
    unavailable: const RecoverBullStorageFullFailure(),
    driveDataRestore: driveRestore,
    driveDataBackup: driveBackup,
    dataAvailable: dataAvailable,
    folderDataRestore: folderRestore,
    vault: EncryptedVault(
      id: '11' * 32,
      salt: '22' * 16,
      ciphertext: List.filled(64, 0),
      createdAt: DateTime.utc(2026),
    ),
  ),
  const Ok(BitcoinNetwork.testnet),
  null,
);

void main() {
  setUp(() => ScreenCaptureProtection.instance.enabledByUser = true);
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null),
  );

  const drive = StorageAccount(id: 'reading-session');
  testWidgets('password visibility is accessible without exposing the value', (
    tester,
  ) async {
    usePhoneScreen(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      (_) async => true,
    );
    final presentation = flow();
    addTearDown(presentation.close);
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(recovery(presentation));
      await tester.pumpAndSettle();
      final editor = find.byType(EditableText);
      await tester.enterText(editor, "synthetic-'--password");
      await tester.pumpAndSettle();
      final text = tester.widget<TextField>(find.byType(TextField));
      expect(text.smartQuotesType, SmartQuotesType.disabled);
      expect(text.smartDashesType, SmartDashesType.disabled);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .autovalidateMode,
        AutovalidateMode.onUserInteraction,
      );
      expect(tester.widget<EditableText>(editor).obscureText, isFalse);
      expect(tester.getSemantics(editor).getSemanticsData().value, isEmpty);
      final hide = find.bySemanticsLabel('Hide passphrase');
      expect(hide, findsOneWidget);
      await tester.tap(hide);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(editor).obscureText, isTrue);
      expect(tester.getSemantics(editor).getSemanticsData().value, isEmpty);
      final show = find.bySemanticsLabel('Show passphrase');
      expect(show, findsOneWidget);
      await tester.tap(show);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(editor).obscureText, isFalse);
      expect(tester.getSemantics(editor).getSemanticsData().value, isEmpty);
      expect(find.bySemanticsLabel('Hide passphrase'), findsOneWidget);
      await tester.pumpWidget(app(const SizedBox.shrink()));
      await tester.pumpAndSettle();
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'provider title fits at 360 dp and server status is in the body',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final presentation = flow();
      addTearDown(presentation.close);
      await tester.pumpWidget(
        app(
          RecoverBullFlowHost(
            flow: RecoverBullFlow.secureVault,
            presentation: presentation,
            page: VaultProviderSelectionView(
              password: SealingPassword('example'),
            ),
            copiedMessage: 'Copied',
            onTestVault: () {},
            onFinished: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final title = find.text('Select Vault Provider');
      expect(title, findsOneWidget);
      expect(find.byType(KeyServerStatusWidget), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(KeyServerStatusWidget),
        ),
        findsNothing,
      );
      expect(
        tester.renderObject<RenderParagraph>(title).didExceedMaxLines,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  const network = BitcoinNetwork.testnet;
  const counts = data.DriveRestoreCounts(
    labels: 1,
    walletNames: 2,
    walletBirthdays: 0,
    derivations: 0,
  );
  testWidgets(
    'folder restore link opens the copy list at its semantic center',
    (tester) async {
      usePhoneScreen(tester);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Builder(
              builder: (context) => VaultDataRestoreCallout(
                result: (
                  status: DriveVaultDataRestoreStatus.restored,
                  counts: counts,
                ),
                folderName: 'Bull Backup',
                copyStoredAt: DateTime(2026, 12, 9, 14, 22),
                hasAlternatives: true,
                onChooseCopy: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Backups found')),
                      body: ListView(
                        children: const [ListTile(title: Text('Dec 9 copy'))],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        tester.widget<BullNotice>(find.byType(BullNotice)).body,
        matches(
          r'^1 label and 2 wallet names, from the latest copy in Bull Backup \(Dec 9,? 2:22\sPM\)\.$',
        ),
      );
      await tapRestoreAction(tester, 'Choose another copy');
      await tester.pumpAndSettle();
      expect(find.text('Backups found'), findsOneWidget);
      expect(find.text('Dec 9 copy'), findsOneWidget);
      handle.dispose();
    },
  );

  final backupOutcomes =
      <String, Result<data.DriveBackupRestore, data.BackupMetadataFailure>>{
        'Data restored': const Ok(data.DriveBackupRestored(counts)),
        'No metadata backup for this wallet': const Ok(
          data.DriveBackupNotFound(),
        ),
        'Some data could not be restored': const Ok(
          data.DriveBackupPartiallyRestored(counts, 1),
        ),
        'Data not restored': const Err(
          data.BackupMetadataScanIncompleteFailure(),
        ),
      };

  for (final scenario in ['drive', 'file', 'test']) {
    testWidgets('data restore switch and consent for $scenario', (
      tester,
    ) async {
      usePhoneScreen(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _channel,
        (_) async => true,
      );
      var calls = 0;
      final presentation = flow(
        vaults: _PlainVaults(),
        wallets: _RecoveryWallets(),
        metadata: _Metadata(),
        monitoring: _Monitoring(),
        driveRestore: RestoreDriveVaultDataUsecase(({
          required readVaultAccount,
          required recoveredParent,
          required network,
          required provisioningSession,
        }) async {
          calls++;
          return const Ok(data.DriveBackupNotFound());
        }),
      );
      final cubit = presentation.cubit;
      final vault = cubit.state.vault;
      if (vault == null) fail('Expected fixture vault');
      cubit.adoptSelectedVault(
        vault,
        driveAccount: scenario == 'file' ? null : drive,
      );
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        app(
          RecoverBullFlowHost(
            flow: scenario == 'test'
                ? RecoverBullFlow.testVault
                : RecoverBullFlow.recoverVault,
            presentation: presentation,
            page: const PasswordInputView(),
            copiedMessage: 'Copied',
            onTestVault: () {},
            onFinished: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final toggle = find.descendant(
        of: find.byType(BullSwitch),
        matching: find.bySemanticsLabel('Also restore my data'),
      );
      expect(toggle, scenario == 'drive' ? findsOneWidget : findsNothing);
      if (scenario == 'drive') {
        expect(
          tester.getSemantics(toggle).flagsCollection.isToggled.toBoolOrNull(),
          isTrue,
        );
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(
          tester.getSemantics(toggle).flagsCollection.isToggled.toBoolOrNull(),
          isFalse,
        );
      }
      await cubit.manual(
        VaultKey('ab' * 32),
        scenario == 'test' ? null : network,
      );
      expect(cubit.state.completion, isNotNull);
      expect(cubit.state.driveRestore, isNull);
      expect(calls, 0);
      handle.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await presentation.close();
    });
  }

  testWidgets(
    'changing the folder vault keeps an explicit data restore choice',
    (tester) async {
      usePhoneScreen(tester);
      const folderChannel = MethodChannel(
        'com.bullbitcoin.backup_storage/folder',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(folderChannel, (call) async {
        switch (call.method) {
          case 'pickVaultFolder':
            return {'id': 'directory', 'token': 'tree', 'lease': 'first'};
          case 'closeSelection':
            return null;
          default:
            throw StateError('Unexpected folder operation');
        }
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(folderChannel, null),
      );
      final selected = await FolderBackupStorage(_NoGrantWrites())
          .selectVaultFolder(writable: false);
      final folder = switch (selected) {
        Ok(:final value) => value,
        Err() => fail('Expected a folder selection'),
      };
      addTearDown(folder.close);
      var calls = 0;
      final presentation = flow(
        vaults: _PlainVaults(),
        wallets: _RecoveryWallets(),
        metadata: _Metadata(),
        monitoring: _Monitoring(),
        folderRestore: RestoreFolderVaultDataUsecase(({
          required folder,
          required recoveredParent,
          required network,
          required provisioningSession,
        }) async {
          calls++;
          return const Err(data.BackupMetadataScanIncompleteFailure());
        }),
      );
      final cubit = presentation.cubit;
      final older = EncryptedVault(
        id: '33' * 32,
        salt: '22' * 16,
        ciphertext: List.filled(64, 0),
        createdAt: DateTime.utc(2025),
      );
      final newer = EncryptedVault(
        id: '44' * 32,
        salt: '22' * 16,
        ciphertext: List.filled(64, 0),
        createdAt: DateTime.utc(2026),
      );
      cubit.adoptSelectedVault(
        newer,
        folder: folder,
        folderVaults: [newer, older],
        allowFolderRestore: true,
      );
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(recovery(presentation));
      await tester.pumpAndSettle();
      final toggle = find.descendant(
        of: find.byType(BullSwitch),
        matching: find.bySemanticsLabel('Also restore my data'),
      );
      bool isOn() =>
          tester
              .getSemantics(toggle)
              .flagsCollection
              .isToggled
              .toBoolOrNull() ??
          false;
      expect(isOn(), isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(isOn(), isFalse);

      await tester.tap(find.text('CHANGE'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(older.id));
      await tester.pumpAndSettle();
      expect(identical(cubit.state.vault, older), isTrue);
      expect(isOn(), isFalse, reason: 'the explicit choice survives Change');

      await cubit.manual(
        VaultKey('ab' * 32),
        network,
        capturedSettings: BackupSettings(
          server: Uri.parse('http://backup.onion'),
          permissionGranted: true,
          monitoringEnabled: true,
          generation: 0,
        ),
      );
      expect(cubit.state.completion, isNotNull);
      expect(cubit.state.driveRestore, isNull);
      expect(calls, 0);
      handle.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await presentation.close();
    },
  );

  test(
    'retry keeps Drive consent and calls once only after provisioning',
    () async {
      final wallets = _RecoveryWallets()..failProvisioning = true;
      final calls = <(StorageAccount, Fingerprint, BitcoinNetwork)>[];
      final presentation = flow(
        vaults: _PlainVaults(),
        wallets: wallets,
        metadata: _Metadata(),
        monitoring: _Monitoring(),
        driveRestore: RestoreDriveVaultDataUsecase(({
          required readVaultAccount,
          required recoveredParent,
          required network,
          required provisioningSession,
        }) async {
          calls.add((readVaultAccount, recoveredParent, network));
          return const Ok(data.DriveBackupNotFound());
        }),
      );
      addTearDown(presentation.close);
      final cubit = presentation.cubit;
      final vault = cubit.state.vault;
      if (vault == null) fail('Expected fixture vault');
      cubit.adoptSelectedVault(vault, driveAccount: drive);
      await cubit.manual(VaultKey('ab' * 32), network);
      final awaiting = cubit.state.completion;
      if (awaiting == null) fail('Expected recovery awaiting wallets');
      expect(calls, isEmpty);
      expect(cubit.state.restoreDriveData, isTrue);
      wallets.failProvisioning = false;
      await cubit.retryWallets(awaiting);
      await cubit.retryWallets(awaiting);
      expect(calls, [(drive, Fingerprint('73c5da0a'), network)]);
    },
  );

  for (final entry in backupOutcomes.entries) {
    testWidgets('wallet success displays ${entry.key}', (tester) async {
      usePhoneScreen(tester);
      final answer =
          Completer<
            Result<data.DriveBackupRestore, data.BackupMetadataFailure>
          >();
      var opened = 0;
      final standalone = Completer<bool?>();
      Future<bool?> openStandalone() {
        opened++;
        return standalone.future;
      }

      final presentation = flow(
        vaults: _PlainVaults(),
        wallets: _RecoveryWallets(),
        metadata: _Metadata(),
        monitoring: _Monitoring(),
        driveRestore: RestoreDriveVaultDataUsecase(
          ({
            required readVaultAccount,
            required recoveredParent,
            required network,
            required provisioningSession,
          }) => answer.future,
        ),
      );
      final cubit = presentation.cubit;
      final vault = cubit.state.vault;
      if (vault == null) fail('Expected fixture vault');
      cubit.adoptSelectedVault(vault, driveAccount: drive);
      await cubit.manual(VaultKey('ab' * 32), network);
      final completion = cubit.state.completion;
      if (completion == null) fail('Expected wallet recovery');
      await tester.pumpWidget(
        app(
          RecoverBullFlowHost(
            flow: RecoverBullFlow.recoverVault,
            presentation: presentation,
            page: VaultVerifiedView(completion: completion),
            copiedMessage: 'Copied',
            onTestVault: () {},
            onFinished: () {},
            onOpenDataRestore: openStandalone,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('GOT IT'), findsOneWidget);
      expect(find.text('Restoring data from Google Drive…'), findsOneWidget);
      final pendingNotice = liveNoticeId('Restoring data from Google Drive…');
      answer.complete(entry.value);
      await tester.pumpAndSettle();
      expect(find.text(entry.key), findsOneWidget);
      expect(liveNoticeId(entry.key), pendingNotice);
      expect(find.text('GOT IT'), findsOneWidget);
      if (entry.value case Ok(value: data.DriveBackupNotFound())) {
        expect(
          find.text(
            'No metadata backup for this wallet was found in this Google Drive. Your wallet is restored.',
          ),
          findsOneWidget,
        );
      }
      if (entry.value case Ok(value: data.DriveBackupPartiallyRestored())) {
        expect(
          find.text('You can try again from Metadata backup.'),
          findsOneWidget,
        );
      }
      if (entry.value case Ok(value: data.DriveBackupRestored())) {
        expect(
          find.text(
            '1 label and 2 wallet names, from the latest copy in Google Drive.',
          ),
          findsOneWidget,
        );
      }
      if (entry.value
          case Err() || Ok(value: data.DriveBackupPartiallyRestored())) {
        final handle = tester.ensureSemantics();
        await tapRestoreAction(tester, 'Restore from Metadata backup');
        handle.dispose();
        expect(opened, 1);
        final restored = entry.value is Ok;
        standalone.complete(restored ? true : null);
        await tester.pumpAndSettle();
        expect(find.text(entry.key), restored ? findsNothing : findsOneWidget);
        expect(find.text('GOT IT'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await presentation.close();
    });
  }

  for (final stored in [true, false]) {
    testWidgets(
      'the recovery screen ${stored ? 'offers' : 'hides'} the data switch '
      'when the Data backup flag is ${stored ? 'on' : 'off'}',
      (tester) async {
        usePhoneScreen(tester);
        var flag = stored;
        final presentation = flow(
          driveRestore: RestoreDriveVaultDataUsecase(
            ({
              required readVaultAccount,
              required recoveredParent,
              required network,
              required provisioningSession,
            }) async => fail('Only the offer is looked at here'),
          ),
          dataAvailable: () => flag,
        );
        final cubit = presentation.cubit;
        final vault = cubit.state.vault;
        if (vault == null) fail('Expected fixture vault');
        cubit.adoptSelectedVault(vault, driveAccount: drive);
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(recovery(presentation));
        await tester.pumpAndSettle();
        expect(
          find.bySemanticsLabel('Also restore my data'),
          stored ? findsWidgets : findsNothing,
        );
        if (stored) {
          expect(cubit.offersDriveRestore, isTrue);
          flag = false;
          // Turned off meanwhile: no data operation may start any more.
          expect(cubit.offersDriveRestore, isFalse);
        }
        handle.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await presentation.close();
      },
    );
  }

  group('the data backup notice names where the backup is kept', () {
    Future<void> show(
      WidgetTester tester,
      DriveVaultDataBackup state, {
      required bool folder,
    }) async {
      await tester.pumpWidget(
        app(
          Scaffold(
            body: VaultDataBackupCallout(state: state, folder: folder),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final state in DriveVaultDataBackup.values) {
      testWidgets('${state.name} in a folder never speaks of Drive', (
        tester,
      ) async {
        await show(tester, state, folder: true);
        expect(find.textContaining('Google Drive'), findsNothing);
        expect(find.textContaining('this account'), findsNothing);
      });
    }

    testWidgets('a verified copy is said to be in the folder', (tester) async {
      await show(tester, DriveVaultDataBackup.verified, folder: true);
      expect(find.text('Metadata backup is on'), findsOneWidget);
      expect(
        find.text(
          'Metadata backup goes in the same folder. BULL keeps the 3 latest copies.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a verified copy is said to be in Google Drive', (
      tester,
    ) async {
      await show(tester, DriveVaultDataBackup.verified, folder: false);
      expect(find.textContaining('Google Drive'), findsOneWidget);
    });

    for (final state in [
      DriveVaultDataBackup.notConfigured,
      DriveVaultDataBackup.elsewhere,
    ]) {
      testWidgets('${state.name} says it is not on for this folder', (
        tester,
      ) async {
        await show(tester, state, folder: true);
        expect(
          find.text('Metadata backup is not on for this folder'),
          findsOneWidget,
        );
      });
    }
  });

  test('a folder recovery marks the data backup as the folder\'s', () async {
    const folderChannel = MethodChannel(
      'com.bullbitcoin.backup_storage/folder',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(folderChannel, (call) async {
      switch (call.method) {
        case 'pickVaultFolder':
          return {'id': 'directory', 'token': 'tree', 'lease': 'first'};
        case 'closeSelection':
          return null;
        default:
          throw StateError('Unexpected folder operation');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(folderChannel, null));
    final selected = await FolderBackupStorage(_NoGrantWrites())
        .selectVaultFolder(writable: true);
    final folder = switch (selected) {
      Ok(:final value) => value,
      Err() => fail('Expected a folder selection'),
    };
    addTearDown(folder.close);
    final presentation = flow(
      vaults: _PlainVaults(),
      wallets: _RecoveryWallets(),
      metadata: _Metadata(),
      monitoring: _Monitoring(),
      folderRestore: RestoreFolderVaultDataUsecase(
        ({
          required folder,
          required recoveredParent,
          required network,
          required provisioningSession,
        }) async => const Err(data.BackupMetadataScanIncompleteFailure()),
      ),
    );
    addTearDown(presentation.close);
    final cubit = presentation.cubit;
    final vault = cubit.state.vault;
    if (vault == null) fail('Expected fixture vault');
    cubit.adoptSelectedVault(
      vault,
      folder: folder,
      folderVaults: [vault],
      allowFolderRestore: true,
    );
    expect(cubit.dataBackupInFolder, isFalse);
    await cubit.manual(
      VaultKey('ab' * 32),
      network,
      capturedSettings: BackupSettings(
        server: Uri.parse('http://backup.onion'),
        permissionGranted: true,
        monitoringEnabled: true,
        generation: 0,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(cubit.dataBackupInFolder, isTrue);
  });

  test('unverified recovery never asks for Drive data', () async {
    final presentation = flow(
      vaults: _PlainVaults(),
      wallets: _RecoveryWallets(),
      metadata: _Metadata(),
      monitoring: _Monitoring(),
      driveRestore: RestoreDriveVaultDataUsecase(
        ({
          required readVaultAccount,
          required recoveredParent,
          required network,
          required provisioningSession,
        }) async => fail('Unverified recovery must not auto-restore data'),
      ),
    );
    addTearDown(presentation.close);
    final cubit = presentation.cubit;
    final vault = cubit.state.vault;
    if (vault == null) fail('Expected fixture vault');
    cubit.adoptSelectedVault(vault, driveAccount: drive);
    await cubit.manual(VaultKey('ab' * 32), network, allowUnverified: true);
    expect(
      cubit.state.driveRestore?.status,
      DriveVaultDataRestoreStatus.skipped,
    );
    expect(cubit.state.completion, isNotNull);
  });

  group('data backup after a restore with data', () {
    /// A Data backup usecase whose Drive state and save outcome are scripted.
    ({BackUpDriveVaultDataUsecase usecase, List<StorageAccount> saved})
    reactivation({
      data.DriveBackupState state = data.DriveBackupState.off,
      DriveVaultDataBackup outcome = DriveVaultDataBackup.verified,
      List<String>? inspected,
    }) {
      final saved = <StorageAccount>[];
      return (
        saved: saved,
        usecase: BackUpDriveVaultDataUsecase(
          () async => const Err(RecoverBullStorageFullFailure()),
          (_) async => null,
          readLocalDefault: () async => state,
          reactivate: (account, _) async {
            inspected?.add(account.id);
            if (state == data.DriveBackupState.elsewhere) {
              return DriveVaultDataBackup.elsewhere;
            }
            saved.add(account);
            return outcome;
          },
        ),
      );
    }

    VaultFlowPresentation restoring(
      Result<data.DriveBackupRestore, data.BackupMetadataFailure> answer,
      BackUpDriveVaultDataUsecase backup,
    ) => flow(
      vaults: _PlainVaults(),
      wallets: _RecoveryWallets(),
      metadata: _Metadata(),
      monitoring: _Monitoring(),
      driveRestore: RestoreDriveVaultDataUsecase(
        ({
          required readVaultAccount,
          required recoveredParent,
          required network,
          required provisioningSession,
        }) async => answer,
      ),
      driveBackup: backup,
    );

    Future<VaultFlowCubit> recover(
      VaultFlowPresentation presentation, {
      bool restoreData = true,
    }) async {
      final cubit = presentation.cubit;
      final vault = cubit.state.vault;
      if (vault == null) fail('Expected fixture vault');
      cubit.adoptSelectedVault(vault, driveAccount: drive);
      cubit.setRestoreDriveData(restoreData);
      await cubit.manual(VaultKey('ab' * 32), network);
      // The reactivation follows the restore without blocking the result.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      return cubit;
    }

    final results =
        <String, Result<data.DriveBackupRestore, data.BackupMetadataFailure>>{
          'restored': const Ok(data.DriveBackupRestored(counts)),
          'not found': const Ok(data.DriveBackupNotFound()),
        };
    for (final entry in results.entries) {
      test(
        'turns the data backup on in the reading account when ${entry.key}',
        () async {
          final inspected = <String>[];
          final backup = reactivation(inspected: inspected);
          final presentation = restoring(entry.value, backup.usecase);
          addTearDown(presentation.close);
          final cubit = await recover(presentation);
          expect(inspected, [drive.id]);
          expect(backup.saved, [drive]);
          expect(cubit.state.driveBackup, DriveVaultDataBackup.verified);
          expect(cubit.state.driveRestore, isNotNull);
        },
      );
    }

    test('a partial restore never turns the data backup on', () async {
      final inspected = <String>[];
      final backup = reactivation(inspected: inspected);
      final presentation = restoring(
        const Ok(data.DriveBackupPartiallyRestored(counts, 1)),
        backup.usecase,
      );
      addTearDown(presentation.close);
      final cubit = await recover(presentation);
      expect(inspected, isEmpty);
      expect(backup.saved, isEmpty);
      expect(cubit.state.driveBackup, DriveVaultDataBackup.notConfigured);
      expect(
        cubit.state.driveRestore?.status,
        DriveVaultDataRestoreStatus.partial,
      );
    });

    test(
      'an active data backup elsewhere is reported and left unchanged',
      () async {
        final backup = reactivation(state: data.DriveBackupState.elsewhere);
        final presentation = restoring(
          const Ok(data.DriveBackupRestored(counts)),
          backup.usecase,
        );
        addTearDown(presentation.close);
        final cubit = await recover(presentation);
        expect(backup.saved, isEmpty);
        expect(cubit.state.driveBackup, DriveVaultDataBackup.elsewhere);
      },
    );

    test('a switch left off changes nothing', () async {
      final inspected = <String>[];
      final backup = reactivation(inspected: inspected);
      final presentation = restoring(
        const Ok(data.DriveBackupRestored(counts)),
        backup.usecase,
      );
      addTearDown(presentation.close);
      final cubit = await recover(presentation, restoreData: false);
      expect(inspected, isEmpty);
      expect(backup.saved, isEmpty);
      expect(cubit.state.driveBackup, isNull);
    });

    test('a failed restore never turns the data backup on', () async {
      final backup = reactivation();
      final presentation = restoring(
        const Err(data.BackupMetadataScanIncompleteFailure()),
        backup.usecase,
      );
      addTearDown(presentation.close);
      final cubit = await recover(presentation);
      expect(backup.saved, isEmpty);
      expect(cubit.state.driveBackup, isNull);
    });

    test(
      'closing the flow waits for the restore and its reactivation',
      () async {
        final restoreAnswer =
            Completer<
              Result<data.DriveBackupRestore, data.BackupMetadataFailure>
            >();
        final backup = reactivation();
        final presentation = flow(
          vaults: _PlainVaults(),
          wallets: _RecoveryWallets(),
          metadata: _Metadata(),
          monitoring: _Monitoring(),
          driveRestore: RestoreDriveVaultDataUsecase(
            ({
              required readVaultAccount,
              required recoveredParent,
              required network,
              required provisioningSession,
            }) => restoreAnswer.future,
          ),
          driveBackup: backup.usecase,
        );
        final cubit = presentation.cubit;
        final vault = cubit.state.vault;
        if (vault == null) fail('Expected fixture vault');
        cubit.adoptSelectedVault(vault, driveAccount: drive);
        await cubit.manual(VaultKey('ab' * 32), network);
        expect(cubit.dataOperationPending, isTrue);

        var closed = false;
        final closing = presentation.close().then((_) => closed = true);
        await Future<void>.delayed(Duration.zero);
        expect(closed, isFalse, reason: 'the restore is still running');

        restoreAnswer.complete(const Ok(data.DriveBackupRestored(counts)));
        await closing;
        expect(backup.saved, [
          drive,
        ], reason: 'the reactivation ran to its end');
      },
    );

    test('a failed activation keeps the wallet and data results', () async {
      final presentation = restoring(
        const Ok(data.DriveBackupRestored(counts)),
        BackUpDriveVaultDataUsecase(
          () async => const Err(RecoverBullStorageFullFailure()),
          (_) async => null,
          readLocalDefault: () async => data.DriveBackupState.off,
        ),
      );
      addTearDown(presentation.close);
      final cubit = await recover(presentation);
      expect(cubit.state.completion?.recovery, isA<VaultRecovered>());
      expect(
        cubit.state.driveRestore?.status,
        DriveVaultDataRestoreStatus.restored,
      );
      expect(cubit.state.driveBackup, DriveVaultDataBackup.unknown);
    });

    for (final (outcome, text) in [
      (DriveVaultDataBackup.verified, 'Metadata backup is on'),
      (
        DriveVaultDataBackup.elsewhere,
        'Metadata backup already saves elsewhere',
      ),
    ]) {
      testWidgets('the result shows "$text"', (tester) async {
        usePhoneScreen(tester);
        final backup = reactivation(
          state: outcome == DriveVaultDataBackup.elsewhere
              ? data.DriveBackupState.elsewhere
              : data.DriveBackupState.off,
        );
        final presentation = restoring(
          const Ok(data.DriveBackupRestored(counts)),
          backup.usecase,
        );
        final cubit = presentation.cubit;
        final vault = cubit.state.vault;
        if (vault == null) fail('Expected fixture vault');
        cubit.adoptSelectedVault(vault, driveAccount: drive);
        await cubit.manual(VaultKey('ab' * 32), network);
        final completion = cubit.state.completion;
        if (completion == null) fail('Expected wallet recovery');
        await tester.pumpWidget(
          app(
            RecoverBullFlowHost(
              flow: RecoverBullFlow.recoverVault,
              presentation: presentation,
              page: VaultVerifiedView(completion: completion),
              copiedMessage: 'Copied',
              onTestVault: () {},
              onFinished: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Wallet recovered'), findsOneWidget);
        expect(find.text('Data restored'), findsOneWidget);
        expect(find.text(text), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await presentation.close();
      });
    }

    testWidgets('the result action stays on screen on a small phone', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final backup = reactivation(state: data.DriveBackupState.off);
      final presentation = restoring(
        const Ok(data.DriveBackupRestored(counts)),
        backup.usecase,
      );
      final cubit = presentation.cubit;
      final vault = cubit.state.vault;
      if (vault == null) fail('Expected fixture vault');
      cubit.adoptSelectedVault(vault, driveAccount: drive);
      final anchor = GlobalKey();
      await tester.pumpWidget(
        app(
          RecoverBullFlowHost(
            flow: RecoverBullFlow.recoverVault,
            presentation: presentation,
            page: SizedBox(key: anchor),
            copiedMessage: 'Copied',
            onTestVault: () {},
            onFinished: () {},
          ),
        ),
      );
      final outcome = startVaultKeyFetch(
        anchor.currentContext as BuildContext,
        input: 'ab' * 32,
        inputType: InputType.vaultKey,
      );
      unawaited(
        Navigator.of(anchor.currentContext as BuildContext).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                FetchVaultKeyView(withVaultKey: true, outcome: outcome),
          ),
        ),
      );
      final gotIt = find.widgetWithText(BullButton, 'GOT IT');
      for (var i = 0; i < 120 && gotIt.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.pumpAndSettle();
      expect(find.text('Wallet recovered'), findsOneWidget);
      expect(find.text('Metadata backup is on'), findsOneWidget);
      final rect = tester.getRect(gotIt);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(640));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(360));
      await tester.pumpWidget(const SizedBox.shrink());
      await presentation.close();
    });
  });

  testWidgets('the result cannot be left while the data is being restored', (
    tester,
  ) async {
    usePhoneScreen(tester);
    final answer =
        Completer<
          Result<data.DriveBackupRestore, data.BackupMetadataFailure>
        >();
    var finished = 0;
    final presentation = flow(
      vaults: _PlainVaults(),
      wallets: _RecoveryWallets(),
      metadata: _Metadata(),
      monitoring: _Monitoring(),
      driveRestore: RestoreDriveVaultDataUsecase(
        ({
          required readVaultAccount,
          required recoveredParent,
          required network,
          required provisioningSession,
        }) => answer.future,
      ),
    );
    final cubit = presentation.cubit;
    final vault = cubit.state.vault;
    if (vault == null) fail('Expected fixture vault');
    cubit.adoptSelectedVault(vault, driveAccount: drive);
    await cubit.manual(VaultKey('ab' * 32), network);
    final completion = cubit.state.completion;
    if (completion == null) fail('Expected wallet recovery');
    await tester.pumpWidget(
      app(
        RecoverBullFlowHost(
          flow: RecoverBullFlow.recoverVault,
          presentation: presentation,
          page: VaultVerifiedView(completion: completion),
          copiedMessage: 'Copied',
          onTestVault: () {},
          onFinished: () => finished++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('GOT IT'));
    await tester.pump();
    expect(finished, 0, reason: 'the restore is still running');

    answer.complete(const Ok(data.DriveBackupNotFound()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GOT IT'));
    await tester.pump();
    expect(finished, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await presentation.close();
  });

  testWidgets('replacement route builder works after fetch page disposal', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      (_) async => true,
    );
    final metadata = _Metadata();
    final monitoring = _FetchMonitoring();
    final fetch = FetchVaultKeyUsecase(monitoring);
    final complete = CompleteVaultUsecase(
      TestVaultUsecase(_Vaults(), _Wallets()),
      RestoreVaultUsecase(_Vaults(), _Wallets()),
      null,
      null,
    );
    final session = ManageVaultSessionUsecase(
      metadata,
      OpenKeyServerUsecase(metadata, _KeySessions()),
      fetch,
      CreateAndStoreVaultUsecase(
        CreateVaultUsecase(_Vaults(), _Wallets()),
        SaveVaultUsecase(_Files(), _Drive()),
        metadata,
        monitoring,
        fetch,
      ),
      complete,
    );
    final presentation = flow(session: session);
    final observer = _ReplacementObserver();
    final navigator = GlobalKey<NavigatorState>();
    final anchor = GlobalKey();
    await tester.pumpWidget(
      app(
        BlocProvider.value(
          value: presentation.cubit,
          child: RecoverBullFlowScope(
            flow: RecoverBullFlow.viewVaultKey,
            presentation: presentation,
            copiedMessage: 'placeholder',
            onTestVault: () {},
            onFinished: () {},
            child: Navigator(
              key: navigator,
              observers: [observer],
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => SizedBox(key: anchor),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final initialContext = anchor.currentContext;
    expect(initialContext, isNotNull);
    final outcome = startVaultKeyFetch(
      initialContext as BuildContext,
      input: 'placeholder',
      inputType: InputType.password,
    );
    final pending = Completer<VaultKeyOutcome>();
    navigator.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => FetchVaultKeyView(outcome: pending.future),
      ),
    );
    await tester.pump();
    await tester.pump();
    final oldState = tester.state(find.byType(FetchVaultKeyView));
    pending.complete(await outcome);
    // The vault animation reaches the revealed key before it leads on.
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pumpAndSettle();
    expect(oldState.mounted, isFalse);
    final route = observer.replacement;
    expect(route, isA<MaterialPageRoute<void>>());
    final validContext = tester.element(find.byType(ViewVaultKeyView));
    final rebuilt = (route as MaterialPageRoute<void>).builder(validContext);
    expect(rebuilt, isA<ViewVaultKeyView>());
    expect((rebuilt as ViewVaultKeyView).copiedMessage, 'placeholder');
    await tester.pumpWidget(app(rebuilt));
    await tester.pumpAndSettle();
    expect(find.byType(ViewVaultKeyView), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(app(const SizedBox.shrink()));
    await presentation.close();
  });

  /// Mounts a reveal-key flow whose first page pushes [FetchVaultKeyView].
  Future<VaultFlowPresentation> pumpFetchPage(
    WidgetTester tester, {
    RecoverBullFailure? serverFailure,
    ValueNotifier<bool>? keyReady,
    Future<VaultKeyOutcome>? outcome,
    VoidCallback? onOpenTorSettings,
  }) async {
    usePhoneScreen(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      (_) async => true,
    );
    final metadata = _Metadata();
    final monitoring = _FetchMonitoring();
    final fetch = FetchVaultKeyUsecase(monitoring);
    final complete = CompleteVaultUsecase(
      TestVaultUsecase(_Vaults(), _Wallets()),
      RestoreVaultUsecase(_Vaults(), _Wallets()),
      null,
      null,
    );
    final presentation = flow(
      session: ManageVaultSessionUsecase(
        metadata,
        OpenKeyServerUsecase(metadata, _KeySessions(failure: serverFailure)),
        fetch,
        CreateAndStoreVaultUsecase(
          CreateVaultUsecase(_Vaults(), _Wallets()),
          SaveVaultUsecase(_Files(), _Drive()),
          metadata,
          monitoring,
          fetch,
        ),
        complete,
      ),
    );
    await tester.pumpWidget(
      app(
        BlocProvider.value(
          value: presentation.cubit,
          child: RecoverBullFlowScope(
            flow: RecoverBullFlow.viewVaultKey,
            presentation: presentation,
            copiedMessage: 'Copied',
            onTestVault: () {},
            onFinished: () {},
            onOpenTorSettings: onOpenTorSettings,
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => FetchVaultKeyView(
                            keyReady: keyReady,
                            outcome:
                                outcome ??
                                startVaultKeyFetch(
                                  context,
                                  input: 'placeholder',
                                  inputType: InputType.password,
                                  keyReady: keyReady,
                                ),
                          ),
                        ),
                      ),
                    ),
                    child: const Text('Fetch'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Fetch'));
    await tester.pump();
    await tester.pump();
    return presentation;
  }

  testWidgets(
    'a key server failure is shown only once the animation got there',
    (tester) async {
      var torSettings = 0;
      final presentation = await pumpFetchPage(
        tester,
        serverFailure: const KeyServerFailure(KeyServerFailureKind.credentials),
        onOpenTorSettings: () => torSettings++,
      );
      final retry = find.widgetWithText(BullButton, 'RETRY');
      expect(find.byType(FetchVaultKeyView), findsOneWidget);
      // The failure is known, but the animation has not reached its step.
      expect(find.text('Failed'), findsNothing);
      expect(retry, findsNothing);

      for (var i = 0; i < 80 && retry.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(find.text('Failed'), findsOneWidget);
      expect(retry, findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.byType(FetchVaultKeyView), findsNothing);
      expect(find.text('Fetch'), findsOneWidget);
      expect(torSettings, 0);
      await tester.pumpWidget(app(const SizedBox.shrink()));
      await presentation.close();
    },
  );

  testWidgets('an unreachable own proxy sends Retry to the Tor settings', (
    tester,
  ) async {
    var torSettings = 0;
    final presentation = await pumpFetchPage(
      tester,
      serverFailure: const ExternalTorProxyUnavailableFailure(),
      onOpenTorSettings: () => torSettings++,
    );
    final retry = find.widgetWithText(BullButton, 'RETRY');
    for (var i = 0; i < 80 && retry.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(torSettings, 0);
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.byType(FetchVaultKeyView), findsNothing);
    expect(torSettings, 1);
    await tester.pumpWidget(app(const SizedBox.shrink()));
    await presentation.close();
  });

  testWidgets('the key answering releases the animation but not its end', (
    tester,
  ) async {
    final keyReady = ValueNotifier(false);
    addTearDown(keyReady.dispose);
    final pending = Completer<VaultKeyOutcome>();
    final presentation = await pumpFetchPage(
      tester,
      keyReady: keyReady,
      outcome: pending.future,
    );
    BullVaultProgress progress() => tester
        .widget<BullRecoverBullVault>(find.byType(BullRecoverBullVault))
        .progress;
    expect(progress(), BullVaultProgress.working);

    // The gate holds the animation while the key server is silent.
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(progress(), BullVaultProgress.working);

    keyReady.value = true;
    await tester.pump();
    expect(progress(), BullVaultProgress.keyReady);
    // Released, yet it still waits for the real outcome: no terminal pose.
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.byType(FetchVaultKeyView), findsOneWidget);
    expect(find.byType(ViewVaultKeyView), findsNothing);
    expect(find.text('Failed'), findsNothing);

    pending.complete(
      await startVaultKeyFetch(
        tester.element(find.byType(FetchVaultKeyView)),
        input: 'placeholder',
        inputType: InputType.password,
      ),
    );
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pumpAndSettle();
    expect(find.byType(ViewVaultKeyView), findsOneWidget);
    await tester.pumpWidget(app(const SizedBox.shrink()));
    await presentation.close();
  });

  for (final warning in [true, false]) {
    testWidgets('recovery callback acknowledges accounting warning: $warning', (
      tester,
    ) async {
      usePhoneScreen(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _channel,
        (_) async => true,
      );
      final vaults = _PassphraseVaults();
      final wallets = _RecoveryWallets();
      final presentation = flow(
        vaults: vaults,
        wallets: wallets,
        metadata: warning ? null : _Metadata(),
        monitoring: warning ? null : _Monitoring(),
      );
      var recovered = 0;
      await tester.pumpWidget(
        app(
          RecoverBullFlowHost(
            flow: RecoverBullFlow.recoverVault,
            presentation: presentation,
            page: const PasswordInputView(),
            copiedMessage: 'Copied',
            onTestVault: () {},
            onFinished: () {},
            onRecovered: () => recovered++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(BullButton, 'ENTER A VAULT KEY INSTEAD'),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '33' * 32);
      await tester.ensureVisible(find.text('CONTINUE'));
      await tester.tap(find.text('CONTINUE'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'correct');
      await tester.ensureVisible(find.text('VERIFY'));
      await tester.tap(find.text('VERIFY'));
      await tester.pumpAndSettle();
      expect(vaults.imported, 1);
      expect(wallets.restores, 1);
      expect(
        presentation.cubit.state.completion?.recovery,
        isA<VaultRecovered>(),
      );
      final l10n = await RecoverBullLocalizations.delegate.load(
        const Locale('en'),
      );
      if (warning) {
        expect(recovered, 0);
        expect(find.text(l10n.recoverbullJournalUnavailable), findsOneWidget);
        await tester.ensureVisible(
          find.text(l10n.recoverbullGotIt.toUpperCase()),
        );
        await tester.tap(find.text(l10n.recoverbullGotIt.toUpperCase()));
        await tester.pumpAndSettle();
      } else {
        expect(find.text(l10n.recoverbullGotIt.toUpperCase()), findsNothing);
      }
      expect(recovered, 1);
      await tester.pumpWidget(app(const SizedBox.shrink()));
      await presentation.close();
    });
  }

  testWidgets('going back after the import still finishes the recovery', (
    tester,
  ) async {
    usePhoneScreen(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      (_) async => true,
    );
    final vaults = _PlainVaults();
    final presentation = flow(
      vaults: vaults,
      wallets: _RecoveryWallets(),
      metadata: _Metadata(),
      monitoring: _Monitoring(),
    );
    var recovered = 0;
    await tester.pumpWidget(
      app(
        RecoverBullFlowHost(
          flow: RecoverBullFlow.recoverVault,
          presentation: presentation,
          page: const PasswordInputView(),
          copiedMessage: 'Copied',
          onTestVault: () {},
          onFinished: () {},
          onRecovered: () => recovered++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(BullButton, 'ENTER A VAULT KEY INSTEAD'),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '33' * 32);
    await tester.ensureVisible(find.text('CONTINUE'));
    await tester.tap(find.text('CONTINUE'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(vaults.imported, 1);
    // The wallet is imported while the animation still plays.
    expect(find.byType(FetchVaultKeyView), findsOneWidget);
    expect(recovered, 0);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(recovered, 1);
    await tester.pumpWidget(app(const SizedBox.shrink()));
    await presentation.close();
  });

  for (final mode in ['pending', 'refused', 'throws']) {
    testWidgets(
      'password and manual key input wait for effective protection: $mode',
      (tester) async {
        usePhoneScreen(tester);
        final pending = Completer<bool>();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          _channel,
          (call) async {
            if (call.method != 'screenshotOff') return true;
            if (mode == 'pending') return pending.future;
            if (mode == 'throws') throw PlatformException(code: 'unavailable');
            return false;
          },
        );
        final presentation = flow();
        await tester.pumpWidget(recovery(presentation));
        await tester.pump();
        await tester.pump();
        expect(find.byType(TextField), findsNothing);
        expect(find.text('ENTER A VAULT KEY INSTEAD'), findsOneWidget);
        await tester.pumpWidget(app(const SizedBox.shrink()));
        if (!pending.isCompleted) pending.complete(true);
        await tester.pump();
        await presentation.close();
      },
    );
  }

  testWidgets(
    'privacy retry reveals inputs without hiding nonsecret controls',
    (tester) async {
      usePhoneScreen(tester);
      var protected = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _channel,
        (call) async => call.method != 'screenshotOff' || protected,
      );
      await tester.pumpWidget(recovery(flow()));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('ENTER A VAULT KEY INSTEAD'), findsOneWidget);
      expect(tester.takeException(), isNull);

      protected = true;
      await tester.tap(find.widgetWithText(BullButton, 'RETRY'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('ENTER A VAULT KEY INSTEAD'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(app(const SizedBox.shrink()));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('late initialization after route close disposes the flow', (
    tester,
  ) async {
    usePhoneScreen(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      (_) async => true,
    );
    final pending = Completer<VaultFlowPresentation>();
    final presentation = flow();
    await tester.pumpWidget(
      app(
        RecoverBullFlowNavigator(
          flow: RecoverBullFlow.recoverVault,
          presentation: () => pending.future,
          copiedMessage: 'Copied',
          onTestVault: () {},
          onFinished: () {},
        ),
      ),
    );
    await tester.pumpWidget(app(const SizedBox.shrink()));
    pending.complete(presentation);
    await tester.pump();
    expect(presentation.cubit.isClosed, isTrue);
  });

  testWidgets('invalid manual vault key is reported without an exception', (
    tester,
  ) async {
    usePhoneScreen(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      (_) async => true,
    );
    await tester.pumpWidget(recovery(flow()));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(BullButton, 'ENTER A VAULT KEY INSTEAD'),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'not-a-key');
    await tester.ensureVisible(find.text('CONTINUE'));
    await tester.tap(find.text('CONTINUE'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Wrong password for this backup file'), findsOneWidget);
    // Let the snack bar dismiss itself before the tree is torn down.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  for (final height in [640.0, 800.0]) {
    testWidgets(
      'the PIN action sits above the keypad on a 360x${height.toInt()} '
      'screen',
      (tester) async {
        tester.view.physicalSize = Size(360, height);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          _channel,
          (_) async => true,
        );
        await tester.pumpWidget(secure(flow()));
        await tester.pumpAndSettle();

        void expectActionAboveKeypad(String label) {
          final action = find.widgetWithText(BullButton, label);
          final keypad = find.byType(BullPinPad);
          expect(action, findsOneWidget);
          expect(keypad, findsOneWidget);
          final button = tester.getRect(action);
          final pad = tester.getRect(keypad);
          expect(
            button.bottom,
            lessThanOrEqualTo(pad.top),
            reason: '$label must be above the keypad',
          );
          final screen = Offset.zero & Size(360, height);
          expect(screen.contains(button.topLeft), isTrue);
          expect(screen.contains(button.bottomRight), isTrue);
          expect(screen.contains(pad.topLeft), isTrue);
          expect(screen.contains(pad.bottomRight), isTrue);
          expect(button.height, greaterThanOrEqualTo(48));
          expect(button.width, greaterThanOrEqualTo(48));
          for (final finder in [action, keypad]) {
            expect(
              find.ancestor(of: finder, matching: find.byType(Scrollable)),
              findsNothing,
              reason: 'visible without scrolling',
            );
          }
        }

        expectActionAboveKeypad('CONTINUE');
        for (final digit in '482913'.split('')) {
          await tester.tap(
            find.descendant(
              of: find.byType(BullPinPad),
              matching: find.text(digit),
            ),
          );
        }
        await tester.tap(find.text('CONTINUE'));
        await tester.pumpAndSettle();
        expectActionAboveKeypad('CONFIRM');
      },
    );
  }

  testWidgets('a new backup refuses a short or common PIN', (tester) async {
    usePhoneScreen(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      (_) async => true,
    );
    await tester.pumpWidget(secure(flow()));
    await tester.pumpAndSettle();

    Future<void> submit(String pin) async {
      for (var i = 0; i < 8; i++) {
        await tester.tap(find.byIcon(Icons.backspace_outlined).first);
      }
      for (final digit in pin.split('')) {
        await tester.tap(
          find.descendant(
            of: find.byType(BullPinPad),
            matching: find.text(digit),
          ),
        );
      }
      await tester.ensureVisible(find.text('CONTINUE'));
      await tester.tap(find.text('CONTINUE'));
      await tester.pumpAndSettle();
    }

    await submit('12345');
    expect(
      find.text('Password must be at least 6 characters long'),
      findsOneWidget,
    );
    await submit('123456');
    expect(
      find.text('This password is too common. Please choose a different one'),
      findsOneWidget,
    );
    await submit('482913');
    expect(find.textContaining('too common'), findsNothing);
    expect(find.textContaining('at least 6'), findsNothing);
    expect(find.text('CONFIRM PIN'), findsWidgets);
    await tester.pumpWidget(app(const SizedBox.shrink()));
    await tester.pumpAndSettle();
  });

  for (final proceedWithout in [false, true]) {
    testWidgets(
      'passphrase retry and explicit sibling choice: $proceedWithout',
      (tester) async {
        usePhoneScreen(tester);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          _channel,
          (_) async => true,
        );
        final vaults = _PassphraseVaults();
        final wallets = _RecoveryWallets();
        final presentation = flow(vaults: vaults, wallets: wallets);
        await tester.pumpWidget(recovery(presentation));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(BullButton, 'ENTER A VAULT KEY INSTEAD'),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '33' * 32);
        await tester.ensureVisible(find.text('CONTINUE'));
        await tester.tap(find.text('CONTINUE'));
        await tester.pumpAndSettle();
        expect(find.text('Passphrase required'), findsWidgets);
        expect(vaults.imported, 0);
        await tester.enterText(find.byType(TextField), 'incorrect');
        await tester.ensureVisible(find.text('VERIFY'));
        await tester.tap(find.text('VERIFY'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('does not match your backup'),
          findsOneWidget,
        );
        expect(vaults.imported, 0);
        if (proceedWithout) {
          await tester.ensureVisible(find.text('CONTINUE WITHOUT'));
          await tester.tap(find.text('CONTINUE WITHOUT'));
          await tester.pumpAndSettle();
          expect(find.textContaining('probably empty'), findsOneWidget);
          expect(vaults.imported, 0);
          await tester.ensureVisible(find.text('CONFIRM'));
          await tester.tap(find.text('CONFIRM'));
        } else {
          await tester.enterText(find.byType(TextField), 'correct');
          await tester.ensureVisible(find.text('VERIFY'));
          await tester.tap(find.text('VERIFY'));
        }
        await tester.pumpAndSettle();
        expect(vaults.imported, 1);
        expect(wallets.restores, 1);
        expect(vaults.lastUnverified, proceedWithout);
        expect(
          presentation.cubit.state.completion?.verifiedContext != null,
          !proceedWithout,
        );
      },
    );
  }
}

final class _Files extends Fake implements FileSystem {}

final class _Drive extends Fake implements GoogleDriveRepository {}

final class _Vaults extends Fake implements VaultRepository {}

final class _Wallets extends Fake implements RecoverBullWalletPort {}

final class _PassphraseVaults extends Fake implements VaultRepository {
  int imported = 0;
  bool lastUnverified = false;

  @override
  Future<Result<Fingerprint, RecoverBullFailure>> restore(
    EncryptedVault vault,
    VaultKey key, {
    String passphrase = '',
    bool allowUnverified = false,
  }) async {
    if (passphrase != 'correct' && !allowUnverified) {
      return const Err(VaultPassphraseRequiredFailure());
    }
    imported++;
    lastUnverified = allowUnverified;
    return Ok(Fingerprint('73c5da0a'));
  }
}

final class _PlainVaults extends Fake implements VaultRepository {
  int imported = 0;

  @override
  Future<Result<Fingerprint, RecoverBullFailure>> fingerprint(
    EncryptedVault vault,
    VaultKey key, {
    String passphrase = '',
  }) async => Ok(Fingerprint('73c5da0a'));

  @override
  Future<Result<Fingerprint, RecoverBullFailure>> restore(
    EncryptedVault vault,
    VaultKey key, {
    String passphrase = '',
    bool allowUnverified = false,
  }) async {
    imported++;
    return Ok(Fingerprint('73c5da0a'));
  }
}

final class _RecoveryWallets extends Fake implements RecoverBullWalletPort {
  int restores = 0;
  bool failProvisioning = false;

  @override
  Future<Result<VaultContext?, RecoverBullFailure>> currentDefault() async =>
      Ok(
        VaultContext(
          fingerprint: Fingerprint('73c5da0a'),
          network: BitcoinNetwork.testnet,
        ),
      );
  @override
  Future<Result<VaultContext, RecoverBullFailure>> restoreDefaults(
    VaultContext requested,
  ) async {
    restores++;
    if (failProvisioning) return const Err(VaultStorageFailure());
    return Ok(requested);
  }
}

final class _Metadata extends Fake implements BackupMetadataRepository {
  @override
  Future<Result<BackupSettings, RecoverBullFailure>> settings() async => Ok(
    BackupSettings(
      server: Uri.parse('http://backup.onion'),
      permissionGranted: true,
      monitoringEnabled: true,
      generation: 0,
    ),
  );

  @override
  Future<Result<void, RecoverBullFailure>> markVerified(
    VaultContext context,
    EncryptedVault vault,
  ) async => const Ok(null);
}

final class _Monitoring extends Fake implements AttemptMonitoringRepository {
  @override
  Future<Result<void, RecoverBullFailure>> register(
    BackupSettings settings,
    EncryptedVault vault,
  ) async => const Ok(null);
}

final class _ReplacementObserver extends NavigatorObserver {
  Route<dynamic>? replacement;

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    replacement = newRoute;
  }
}

final class _FetchMonitoring extends Fake
    implements AttemptMonitoringRepository {
  @override
  Future<Result<OwnBackupOperation, RecoverBullFailure>> begin(
    BackupSettings settings,
    EncryptedVault vault,
  ) async => Ok(OwnBackupOperation(1, settings));

  @override
  Future<Result<void, RecoverBullFailure>> complete(
    OwnBackupOperation operation, {
    AttemptObservation? observation,
    bool lockout = false,
    bool trashed = false,
  }) async => const Ok(null);
}

final class _KeySessions extends Fake implements KeyServerSessionRepository {
  final RecoverBullFailure? failure;
  _KeySessions({this.failure});

  @override
  Future<Result<KeyServerRepository, RecoverBullFailure>> open(
    Uri server, {
    BitcoinNetwork? network,
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async => Ok(_KeyServer(failure));
}

final class _KeyServer extends Fake implements KeyServerRepository {
  final RecoverBullFailure? failure;
  _KeyServer([this.failure]);

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> fetch(
    EncryptedVault vault,
    String password,
  ) async => switch (failure) {
    final failure? => Err(failure),
    null => Ok(VaultKeyFetch(VaultKey('ab' * 32), null)),
  };

  @override
  Future<void> close() async {}
}

final class _NoGrantWrites implements FolderGrantStore {
  @override
  Future<T> exclusive<T>(Future<T> Function() operation) =>
      throw StateError('Vault-only access must not enter the grant store');

  @override
  Future<String?> read() => throw StateError('No grant read expected');

  @override
  Future<void> write(String? state) =>
      throw StateError('No grant write expected');
}
