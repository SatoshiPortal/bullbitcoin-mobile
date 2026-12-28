import 'dart:async';
import 'dart:convert';

import 'package:backup_metadata/backup_metadata.dart'
    show DriveBackupState, FolderBackupState;
import 'package:backup_storage/backup_storage.dart'
    show
        BackupDestination,
        FolderBackupStorage,
        FolderGrantStore,
        BackupStorage,
        BackupStorageFailure,
        BackupStorageUnavailableFailure,
        Durability,
        StorageAccount,
        StorageSession,
        StoredObject;
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/testing.dart';
import 'package:recoverbull_pages/recoverbull_pages.dart';
import 'package:bull_recoverbull/src/data/attempt_monitoring_repository_impl.dart';
import 'package:bull_recoverbull/src/data/backup_metadata_repository_impl.dart';
import 'package:bull_recoverbull/src/data/database/recoverbull_database.dart';
import 'package:bull_recoverbull/src/data/datasources/google_drive_datasource.dart';
import 'package:bull_recoverbull/src/data/google_drive_repository.dart';
import 'package:bull_recoverbull/src/data/secrets_vault_repository.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_key_fetch.dart';
import 'package:bull_recoverbull/src/domain/entities/attempt_observation.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_provider.dart';
import 'package:bull_recoverbull/src/domain/repositories/google_drive_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_session_repository.dart';
import 'package:file_system/file_system.dart';
import 'package:bull_recoverbull/src/data/mappers/encrypted_vault_mapper.dart';
import 'package:bull_recoverbull/src/domain/usecases/complete_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/check_backup_monitoring_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/start_backup_monitoring_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/back_up_drive_vault_data_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/back_up_folder_vault_data_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_and_store_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/delete_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/export_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/fetch_vault_key_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/list_drive_vaults_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_backup_settings_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_vault_session_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/open_key_server_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/pick_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/read_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/read_folder_vaults_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/restore_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/save_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/test_vault_usecase.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_cubit.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_presentation.dart';
import 'package:bull_recoverbull/src/views/vault_provider_selection_view.dart';
import 'package:bull_recoverbull/src/recoverbull_flow_navigator.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:drift/native.dart';
import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show Failure;
import 'package:screen_privacy/screen_privacy.dart';
import 'package:secrets/secrets.dart' as custody;
import 'package:secrets/testing.dart';

import 'support/inventory.dart';
import 'support/live_notice.dart';

void main() {
  final context = VaultContext(
    fingerprint: Fingerprint('73c5da0a'),
    network: BitcoinNetwork.testnet,
  );
  late RecoverBullDatabase database;
  late BackupMetadataRepositoryImpl metadata;
  late AttemptMonitoringRepositoryImpl monitoring;
  late SecretsVaultRepository vaults;
  late _Wallets wallets;
  late _Files files;
  late _Server server;
  late BackupSettings settings;
  late CreateAndStoreVaultUsecase create;
  late CompleteVaultUsecase complete;
  late String fixturePath;

  setUp(() async {
    FakeSecureStoragePlatform().install();
    final fixture = await VaultInventoryFixture.open();
    fixturePath = fixture.directory.path;
    final secrets = custody.Secrets(
      authority: fixture.authority,
      scratchDirectory: () async => '.',
    );
    // Published BIP39 test vector.
    ok(
      await secrets.import(
        words: '${'abandon ' * 11}about'.split(' '),
        language: custody.Language.english,
      ),
    );
    await fixture.add(context.fingerprint);
    vaults = SecretsVaultRepository(secrets, fixture.inventory);
    wallets = _Wallets(context);
    files = _Files();
    server = _Server();
    database = RecoverBullDatabase.forTesting(NativeDatabase.memory());
    await database.forceOpen();
    metadata = BackupMetadataRepositoryImpl(database);
    monitoring = AttemptMonitoringRepositoryImpl(database, durable: true);
    settings = ok(await metadata.settings());
    ok(await metadata.acceptServer(settings.server));
    settings = ok(await metadata.settings());
    create = CreateAndStoreVaultUsecase(
      CreateVaultUsecase(vaults, wallets),
      SaveVaultUsecase(files, _Drive()),
      metadata,
      monitoring,
      FetchVaultKeyUsecase(monitoring),
    );
    complete = CompleteVaultUsecase(
      TestVaultUsecase(vaults, wallets),
      RestoreVaultUsecase(vaults, wallets),
      metadata,
      monitoring,
    );
  });
  tearDown(() => database.close());

  for (final scenario in ['create', 'retry', 'PIN', 'manual key']) {
    test(
      'cold start checks a Drive vault enrolled by $scenario from disk',
      () async {
        final path = '$fixturePath/rb.sqlite';
        final storage = _EnrollmentDrive();
        final drive = GoogleDriveRepositoryImpl(
          datasource: GoogleDriveAppDatasource(storage: storage),
        );
        addTearDown(drive.dispose);
        final enrolled = openRecoverBullDatabaseForTesting(path);
        final EncryptedVault vault;
        try {
          await enrolled.forceOpen();
          final localMetadata = BackupMetadataRepositoryImpl(enrolled);
          final localMonitoring = AttemptMonitoringRepositoryImpl(
            enrolled,
            durable: true,
          );
          final endpoint = ok(await localMetadata.settings()).server;
          ok(await localMetadata.acceptServer(endpoint));
          final accepted = ok(await localMetadata.settings());
          expect(
            await enrolled.select(enrolled.recoverbullMonitoredVaults).get(),
            isEmpty,
          );

          if (scenario == 'create' || scenario == 'retry') {
            final creation = CreateAndStoreVaultUsecase(
              CreateVaultUsecase(vaults, wallets),
              SaveVaultUsecase(files, drive),
              localMetadata,
              localMonitoring,
              FetchVaultKeyUsecase(localMonitoring),
            );
            storage.failWrite = scenario == 'retry';
            final result = await creation.execute(
              settings: accepted,
              server: server,
              provider: VaultProvider.googleDrive,
              password: 'test-password',
            );
            if (scenario == 'retry') {
              expect(result, isA<Err>());
              expect(creation.hasPendingProviderSave, isTrue);
              storage.failWrite = false;
              vault = ok(await creation.retryProviderSave()).vault;
            } else {
              vault = ok(result).vault;
            }
            expect(server.stores, 1);
            expect(storage.writes, scenario == 'retry' ? 2 : 1);
            expect(storage.bytes, isNotNull);
          } else {
            final unknown = ok(await vaults.create(context));
            storage.bytes = utf8.encode(
              EncryptedVaultMapper.fromEntity(unknown.vault).toFile(),
            );
            final selection = ok(
              await drive.fetchAllMetadata(interactive: true),
            ).single;
            vault = ok(await ReadDriveVaultUsecase(drive).execute(selection))
                .vault;
            expect(vault.id, unknown.vault.id);
            expect(storage.reads, 1);
            expect(
              await enrolled.select(enrolled.recoverbullMonitoredVaults).get(),
              isEmpty,
            );
            final usePin = scenario == 'PIN';
            final VaultKey key;
            if (usePin) {
              server.pendingFetch.complete(
                Ok(VaultKeyFetch(unknown.key, null)),
              );
              key = ok(
                await FetchVaultKeyUsecase(localMonitoring).execute(
                  settings: accepted,
                  server: server,
                  vault: vault,
                  password: 'test-password',
                ),
              ).key;
            } else {
              key = unknown.key;
            }
            final result = ok(
              await CompleteVaultUsecase(
                TestVaultUsecase(vaults, wallets),
                RestoreVaultUsecase(vaults, wallets),
                localMetadata,
                localMonitoring,
              ).execute(
                vault: vault,
                key: key,
                recoveryNetwork: null,
                cancelled: () => false,
                capturedSettings: usePin ? accepted : null,
              ),
            );
            expect(result.verifiedContext?.fingerprint, context.fingerprint);
            expect(result.warning, isNull);
            expect(server.fetchStarted.isCompleted, usePin);
          }
        } finally {
          await enrolled.close();
        }

        final reopened = openRecoverBullDatabaseForTesting(path);
        addTearDown(reopened.close);
        final digest = sha256.convert(hex.decode(vault.id)).toString();
        final rows = await reopened
            .select(reopened.recoverbullMonitoredVaults)
            .get();
        expect(rows.map((row) => hex.encode(row.digest)), [digest]);
        final localMetadata = BackupMetadataRepositoryImpl(reopened);
        final localMonitoring = AttemptMonitoringRepositoryImpl(
          reopened,
          durable: true,
        );
        final sessions = _Sessions(server);
        final coldStart = StartBackupMonitoringUsecase(
          CheckBackupMonitoringUsecase(
            localMonitoring,
            OpenKeyServerUsecase(localMetadata, sessions),
          ),
        );
        await coldStart.execute();
        await coldStart.execute();
        expect(sessions.opens, 1);
        expect(server.monitoringChecks, [
          {digest},
        ]);
      },
    );
  }

  test(
    'folder vault scan orders valid vaults and rejects an all-corrupt folder',
    () async {
      const channel = MethodChannel('com.bullbitcoin.backup_storage/folder');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final docs = <String, Uint8List>{};
      for (final (name, digit, day) in [
        ('one', 'c', 10),
        ('two', 'b', 11),
        ('three', 'a', 11),
      ]) {
        final vault = EncryptedVault(
          id: digit * 64,
          salt: 'a' * 32,
          ciphertext: List.filled(64, 0),
          createdAt: DateTime.utc(2026, 12, day),
        );
        docs['${name}_encrypted_vault.json'] = utf8.encode(
          EncryptedVaultMapper.fromEntity(vault).toFile(),
        );
      }
      var truncated = false;
      var reads = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final args = call.arguments as Map<Object?, Object?>;
        switch (call.method) {
          case 'pickVaultFolder':
            return {'id': 'directory', 'token': 'tree', 'lease': 'first'};
          case 'listBounded':
            return {
              'objects': [
                for (final (index, id) in docs.keys.indexed)
                  {'id': id, 'name': id, 'modifiedMs': 1700000000000 - index},
              ],
              'truncated': truncated,
            };
          case 'read':
            reads++;
            return docs[args['id']];
          case 'closeSelection':
            return null;
          default:
            throw StateError('Unexpected folder operation');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final folder = ok(
        await FolderBackupStorage(_NoGrantWrites())
            .selectVaultFolder(writable: false),
      );
      addTearDown(folder.close);
      const usecase = ReadFolderVaultsUsecase();
      final vaults = ok(await usecase.execute(folder));
      expect(vaults.map((vault) => vault.id), ['a' * 64, 'b' * 64, 'c' * 64]);
      truncated = true;
      expect(await usecase.execute(folder), isA<Err>());
      expect(reads, 3);

      truncated = false;
      final valid = docs.values.last;
      docs
        ..clear()
        ..['broken_encrypted_vault.json'] = utf8.encode('{"version":')
        ..['good_encrypted_vault.json'] = valid;
      expect(ok(await usecase.execute(folder)).single.id, 'a' * 64);
      docs.remove('good_encrypted_vault.json');
      expect(
        await usecase.execute(folder),
        isA<Err<List<EncryptedVault>, RecoverBullFailure>>().having(
          (result) => result.failure,
          'localized invalid-vault failure',
          isA<VaultInvalidFailure>(),
        ),
      );
    },
  );

  test('a folder of 33 valid vaults restores the 32 most recent', () async {
    const channel = MethodChannel('com.bullbitcoin.backup_storage/folder');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final docs = <String, Uint8List>{};
    for (var index = 0; index < 33; index++) {
      final vault = EncryptedVault(
        id: index.toRadixString(16).padLeft(2, '0') * 32,
        salt: 'a' * 32,
        ciphertext: List.filled(64, 0),
        createdAt: DateTime.utc(2026, 12, 1).add(Duration(hours: 33 - index)),
      );
      docs['v${index.toString().padLeft(2, '0')}_encrypted_vault.json'] = utf8
          .encode(EncryptedVaultMapper.fromEntity(vault).toFile());
    }
    var reads = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map<Object?, Object?>;
      switch (call.method) {
        case 'pickVaultFolder':
          return {'id': 'directory', 'token': 'tree', 'lease': 'first'};
        case 'listBounded':
          // Listed oldest first: only the modification time orders them.
          return {
            'objects': [
              for (final (index, id) in docs.keys.toList().reversed.indexed)
                {'id': id, 'name': id, 'modifiedMs': 1700000000000 + index},
            ],
            'truncated': false,
          };
        case 'read':
          reads++;
          return docs[args['id']];
        case 'closeSelection':
          return null;
        default:
          throw StateError('Unexpected folder operation');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final folder = ok(
      await FolderBackupStorage(_NoGrantWrites())
          .selectVaultFolder(writable: false),
    );
    addTearDown(folder.close);
    final vaults = ok(await const ReadFolderVaultsUsecase().execute(folder));
    expect(vaults, hasLength(32));
    expect(reads, 32);
    expect(vaults.first.id, '00' * 32);
    expect(vaults.any((vault) => vault.id == '20' * 32), isFalse);
  });

  test(
    'a failed folder readback keeps the sealed vault and file name for retry',
    () async {
      const channel = MethodChannel('com.bullbitcoin.backup_storage/folder');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final documents = <String, Uint8List>{};
      var readbacks = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final args = call.arguments as Map<Object?, Object?>;
        return switch (call.method) {
          'pickVaultFolder' => {
            'id': 'directory',
            'token': 'tree',
            'lease': 'first',
          },
          'listBounded' => {
            'objects': [
              for (final id in documents.keys) {'id': id, 'name': id},
            ],
            'truncated': false,
          },
          'create' => {'id': _putVaultFile(documents, args)},
          'read' when readbacks++ == 0 => throw PlatformException(
            code: 'unavailable',
          ),
          'read' => documents[args['id']],
          'closeSelection' => null,
          _ => throw StateError('Unexpected folder operation'),
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final folder = ok(
        await FolderBackupStorage(_NoGrantWrites())
            .selectVaultFolder(writable: true),
      );
      addTearDown(folder.close);
      final first = await create.execute(
        settings: settings,
        server: server,
        provider: VaultProvider.customLocation,
        password: 'example',
        folder: folder,
      );
      expect(first, isA<Err>());
      expect(create.hasPendingFolderSave, isTrue);
      expect(documents, hasLength(1));
      final completion = ok(await create.retryFolderSave(folder));
      expect(server.stores, 1);
      expect(documents, hasLength(1));
      expect(
        EncryptedVaultMapper.parse(utf8.decode(documents.values.single)).id,
        completion.vault.id,
      );
    },
  );

  VaultFlowCubit setupDrive(
    _Drive drive,
    BackUpDriveVaultDataUsecase? data, {
    bool Function()? dataAvailable,
    BackUpFolderVaultDataUsecase? folderData,
  }) => VaultFlowCubit(
    ManageBackupSettingsUsecase(metadata, const VaultStorageFailure()),
    (
      pick: PickVaultUsecase(files),
      list: ListDriveVaultsUsecase(drive),
      select: ReadDriveVaultUsecase(drive),
      delete: DeleteDriveVaultUsecase(drive),
      export: ExportDriveVaultUsecase(files, drive),
    ),
    ManageVaultSessionUsecase(
      metadata,
      OpenKeyServerUsecase(metadata, _Sessions(server)),
      FetchVaultKeyUsecase(monitoring),
      CreateAndStoreVaultUsecase(
        CreateVaultUsecase(vaults, wallets),
        SaveVaultUsecase(files, drive),
        metadata,
        monitoring,
        FetchVaultKeyUsecase(monitoring),
      ),
      complete,
    ),
    complete,
    unavailable: const VaultStorageFailure(),
    driveDataBackup: data,
    dataAvailable: dataAvailable,
    folderDataBackup: folderData,
  );

  Future<void> pumpProviderRoutes(
    WidgetTester tester,
    VaultFlowCubit cubit,
  ) async {
    tester.view.physicalSize = const Size(360, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final presentation = VaultFlowPresentation(
      cubit,
      const Ok(BitcoinNetwork.testnet),
      null,
    );
    addTearDown(presentation.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: RecoverBullFeature.localizationsDelegates,
        supportedLocales: RecoverBullLocalizations.supportedLocales,
        home: RecoverBullFlowHost(
          flow: RecoverBullFlow.secureVault,
          presentation: presentation,
          page: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => VaultProviderSelectionView(
                    password: SealingPassword('example'),
                  ),
                ),
              ),
              child: const Text('Choose destination'),
            ),
          ),
          copiedMessage: 'Copied',
          onTestVault: () {},
          onFinished: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> Function() continueDrive(WidgetTester tester) {
    final callback = tester
        .widget<BullButton>(
          find.byWidgetPredicate(
            (w) => w is BullButton && w.label == 'Continue',
          ),
        )
        .onPressed;
    if (callback is Future<void> Function()) return callback;
    fail('Expected asynchronous Continue callback');
  }

  testWidgets('Continue preserves displayed OFF for the configured folder', (
    tester,
  ) async {
    const channel = MethodChannel('com.bullbitcoin.backup_storage/folder');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final grants = _MemoryFolderGrants();
    final storage = FolderBackupStorage(grants);
    final documents = <String, Uint8List>{};
    const tree = {'id': 'directory', 'token': 'tree'};
    var persisted = false;
    var dataWrites = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map<Object?, Object?>;
      switch (call.method) {
        case 'pick':
          persisted = true;
          return tree;
        case 'inspect' when persisted:
          return tree;
        case 'pickVaultFolder':
          return {...tree, 'lease': 'vault-choice'};
        case 'listBounded':
          return {
            'objects': [
              for (final id in documents.keys) {'id': id, 'name': id},
            ],
            'truncated': false,
          };
        case 'create':
          return {'id': _putVaultFile(documents, args)};
        case 'read':
          return documents[args['id']];
        case 'closeSelection':
          return null;
        case 'release':
          persisted = false;
          return null;
        default:
          throw StateError('Unexpected folder operation: ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    late String account;
    await tester.runAsync(() async {
      final picked = ok(await storage.authorize(interactive: true));
      picked.dispose();
      account = picked.account.id;
      final pick = picked.account.pendingPick;
      if (pick == null) fail('Expected the pending folder choice');
      ok(await storage.commitAuthorization(pick: pick));
      ok(await storage.reconcileAuthorization(selectedAccount: account));
    });
    final originalGrant = grants.state;
    final cubit = setupDrive(
      _Drive(),
      null,
      folderData: BackUpFolderVaultDataUsecase(
        () async => BackupDestination.folder,
        ({required writable}) async =>
            Ok(ok(await storage.selectVaultFolder(writable: writable))),
        (folder) async {
          expect(folder.account.id, account);
          return (
            folder: folder,
            state: FolderBackupState.sameFolder,
            previousDestination: BackupDestination.folder,
            save: () async {
              dataWrites++;
              documents['bull-data-extra.bullmeta'] = Uint8List.fromList([1]);
              return DriveVaultDataBackup.verified;
            },
          );
        },
      ),
    );
    await pumpProviderRoutes(tester, cubit);
    await tester.tap(find.text('Choose destination'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other location'));
    await tester.pumpAndSettle();
    expect(tester.widget<BullSwitch>(find.byType(BullSwitch)).value, isFalse);
    await tester.runAsync(continueDrive(tester));
    await _pumpUntilFound(tester, find.text('Test Recovery'));
    expect(dataWrites, 0);
    expect(documents.keys.single, endsWith('_encrypted_vault.json'));
    expect(grants.state, originalGrant);
    await tester.runAsync(() async {
      final configured = ok(await storage.authorize(interactive: false));
      expect(configured.account.id, account);
      configured.dispose();
    });
  });

  Future<void> selectDrive(WidgetTester tester) async {
    await tester.tap(find.text('Choose destination'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Google Drive'));
    await tester.pumpAndSettle();
  }

  DriveVaultDataChoice driveChoice({bool differentAccount = false}) => (
    state: differentAccount ? DriveBackupState.elsewhere : DriveBackupState.off,
    differentDriveAccount: differentAccount,
    save: (_) async => DriveVaultDataBackup.verified,
  );

  testWidgets('Test Recovery is the primary action pinned at the bottom', (
    tester,
  ) async {
    final drive = _Drive();
    final cubit = setupDrive(
      drive,
      BackUpDriveVaultDataUsecase(
        drive.connect,
        (_) async => driveChoice(),
        readLocalDefault: () async => DriveBackupState.off,
      ),
    );
    await pumpProviderRoutes(tester, cubit);
    tester.view.physicalSize = const Size(360, 640);
    await tester.pumpAndSettle();
    await selectDrive(tester);
    await tester.runAsync(continueDrive(tester));
    await _pumpUntilFound(tester, find.text('Test Recovery'));
    final action = find.widgetWithText(BullButton, 'Test Recovery');
    expect(action, findsOneWidget);
    final fills = tester
        .widgetList<Container>(
          find.descendant(of: action, matching: find.byType(Container)),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .map((decoration) => decoration.color)
        .whereType<Color>()
        .where((color) => color.a > 0);
    expect(fills, isNotEmpty, reason: 'a primary button is filled');
    expect(
      find.ancestor(of: action, matching: find.byType(Scrollable)),
      findsNothing,
      reason: 'the action stays outside the scrolling notices',
    );
    final rect = tester.getRect(action);
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(screen.height));
    expect(rect.bottom, greaterThan(screen.height - 40));
  });

  testWidgets('popping during Drive inspection never writes a vault', (
    tester,
  ) async {
    final drive = _Drive();
    late Completer<void> inspecting;
    late Completer<DriveVaultDataChoice?> answer;
    final cubit = setupDrive(
      drive,
      BackUpDriveVaultDataUsecase(drive.connect, (_) {
        inspecting.complete();
        return answer.future;
      }, readLocalDefault: () async => DriveBackupState.off),
    );
    await pumpProviderRoutes(tester, cubit);
    await selectDrive(tester);
    final continuation = continueDrive(tester);
    final element = tester.element(find.byType(VaultProviderSelectionView));
    final navigator = Navigator.of(element);
    late Future<void> finished;
    await tester.runAsync(() async {
      inspecting = Completer<void>();
      answer = Completer<DriveVaultDataChoice?>();
      finished = continuation();
      await inspecting.future.timeout(const Duration(seconds: 10));
    });
    navigator.pop();
    await tester.pump();
    expect(element.mounted, isTrue, reason: 'Exit transition is still playing');
    expect(ModalRoute.of(element)?.isCurrent, isFalse);
    await tester.runAsync(() async {
      answer.complete(driveChoice());
      await finished.timeout(const Duration(seconds: 10));
    });
    expect(drive.stores, 0);
    expect(server.stores, 0);
    expect(
      cubit.state.driveOffer,
      isNull,
      reason: 'The exited route cannot publish its offer',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('reopening the provider screen requires another Drive chooser', (
    tester,
  ) async {
    final drive = _Drive();
    final cubit = setupDrive(
      drive,
      BackUpDriveVaultDataUsecase(
        drive.connect,
        (_) async => driveChoice(differentAccount: true),
        readLocalDefault: () async => DriveBackupState.sameAccount,
      ),
    );
    await pumpProviderRoutes(tester, cubit);
    await selectDrive(tester);
    await tester.runAsync(continueDrive(tester));
    await tester.pumpAndSettle();
    expect(
      find.text('Metadata backup already saves elsewhere'),
      findsOneWidget,
    );
    expect(drive.connections, 1);
    expect(drive.stores, 0);
    Navigator.of(tester.element(find.byType(VaultProviderSelectionView))).pop();
    await tester.pumpAndSettle();

    await selectDrive(tester);
    await tester.runAsync(continueDrive(tester));
    expect(
      drive.connections,
      2,
      reason: 'A new route must obtain a new account choice',
    );
    expect(drive.stores, 0);
  });

  testWidgets(
    'double Continue shares one chooser and cannot confirm a conflict',
    (tester) async {
      final drive = _Drive();
      late Completer<DriveVaultDataChoice?> answer;
      var inspections = 0;
      final cubit = setupDrive(
        drive,
        BackUpDriveVaultDataUsecase(drive.connect, (_) {
          inspections++;
          return answer.future;
        }, readLocalDefault: () async => DriveBackupState.sameAccount),
      );
      await pumpProviderRoutes(tester, cubit);
      await selectDrive(tester);
      final continuation = continueDrive(tester);
      await tester.runAsync(() async {
        answer = Completer<DriveVaultDataChoice?>();
        final first = continuation();
        await continuation().timeout(const Duration(seconds: 10));
        answer.complete(driveChoice(differentAccount: true));
        await first.timeout(const Duration(seconds: 10));
      });
      expect(drive.connections, 1);
      expect(inspections, 1);
      expect(drive.stores, 0);
      expect(server.stores, 0);
      await tester.pumpAndSettle();
      expect(
        find.text('Metadata backup already saves elsewhere'),
        findsOneWidget,
      );
    },
  );

  test(
    'no data operation starts once the flag goes off during the flow',
    () async {
      final drive = _Drive();
      var available = true;
      var saves = 0;
      final cubit = setupDrive(
        drive,
        BackUpDriveVaultDataUsecase(
          drive.connect,
          (_) async => (
            state: DriveBackupState.off,
            differentDriveAccount: false,
            save: (account) async {
              saves++;
              return DriveVaultDataBackup.verified;
            },
          ),
          readLocalDefault: () async => DriveBackupState.off,
        ),
        dataAvailable: () => available,
      );
      addTearDown(cubit.close);
      expect(cubit.offersDriveData, isTrue);
      final attempt = Object();
      await cubit.readDriveDataDefault(attempt);
      expect(await cubit.prepareDriveSave(attempt), isTrue);
      expect(cubit.state.driveOffer, isNotNull);

      available = false;
      expect(cubit.offersDriveData, isFalse);
      await cubit.create(VaultProvider.googleDrive, 'example');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(saves, 0);
      expect(cubit.state.driveBackup, isNull);
    },
  );

  test('a flow that opens with the flag off never reaches the drive', () async {
    final drive = _Drive();
    final cubit = setupDrive(
      drive,
      BackUpDriveVaultDataUsecase(drive.connect, (_) async {
        fail('no inspection while the data backup is off');
      }, readLocalDefault: () async => DriveBackupState.off),
      dataAvailable: () => false,
    );
    addTearDown(cubit.close);
    expect(cubit.offersDriveData, isFalse);
    final attempt = Object();
    await cubit.readDriveDataDefault(attempt);
    expect(await cubit.prepareDriveSave(attempt), isTrue);
    expect(drive.connections, 0);
    expect(cubit.state.driveOffer, isNull);
  });

  test(
    'a folder is read with write access only for a live data backup',
    () async {
      final drive = _Drive();
      final data = BackUpDriveVaultDataUsecase(
        drive.connect,
        (_) async => null,
        readLocalDefault: () async => DriveBackupState.off,
      );
      final folder = BackUpFolderVaultDataUsecase(
        () async => null,
        ({required writable}) async => const Err(VaultStorageFailure()),
        (_) async => null,
      );
      var available = true;
      final cubit = setupDrive(
        drive,
        data,
        folderData: folder,
        dataAvailable: () => available,
      );
      addTearDown(cubit.close);
      expect(cubit.readFolderAsDataBackup, isTrue);
      available = false;
      expect(cubit.readFolderAsDataBackup, isFalse);
      final without = setupDrive(drive, data, dataAvailable: () => true);
      addTearDown(without.close);
      expect(without.readFolderAsDataBackup, isFalse);
    },
  );

  test(
    'the folder choice is the one of before data backup while the flag is off',
    () async {
      var selects = 0;
      var inspections = 0;
      var available = false;
      final cubit = setupDrive(
        _Drive(),
        null,
        dataAvailable: () => available,
        folderData: BackUpFolderVaultDataUsecase(
          () async => null,
          ({required writable}) async {
            selects++;
            return const Err(VaultStorageFailure());
          },
          (_) async {
            inspections++;
            return null;
          },
        ),
      );
      addTearDown(cubit.close);
      expect(cubit.offersFolderData, isFalse);
      expect(cubit.offersFolderRestore, isFalse);
      expect(cubit.canChooseFolderCopy, isFalse);
      expect(await cubit.selectVaultFolder(writable: true), isA<Err>());
      expect(selects, 0);

      available = true;
      expect(cubit.offersFolderData, isTrue);
      expect(await cubit.selectVaultFolder(writable: true), isA<Err>());
      expect(selects, 1);

      available = false;
      expect(cubit.offersFolderData, isFalse);
      expect(inspections, 0);
    },
  );

  testWidgets('a declined Drive connection is not cached and can be retried', (
    tester,
  ) async {
    final drive = _Drive()..declineConnection = true;
    var inspections = 0;
    final cubit = setupDrive(
      drive,
      BackUpDriveVaultDataUsecase(drive.connect, (_) async {
        inspections++;
        return driveChoice();
      }, readLocalDefault: () async => DriveBackupState.off),
    );
    await pumpProviderRoutes(tester, cubit);
    await selectDrive(tester);
    await tester.runAsync(continueDrive(tester));
    await tester.pumpAndSettle();
    expect(drive.connections, 1);
    expect(inspections, 0);
    expect(drive.stores, 0);
    expect(cubit.state.driveOffer, isNull);

    drive.declineConnection = false;
    await tester.runAsync(continueDrive(tester));
    await _pumpUntilFound(tester, find.text('Test Recovery'));
    expect(drive.connections, 2);
    expect(inspections, 1);
    expect(drive.stores, 1);
  });

  test(
    'a sealed Drive vault retains data consent for its provider-only retry',
    () async {
      final drive = _Drive()..failStore = true;
      final accounts = <StorageAccount>[];
      final cubit = setupDrive(
        drive,
        BackUpDriveVaultDataUsecase(
          drive.connect,
          (_) async => (
            state: DriveBackupState.off,
            differentDriveAccount: false,
            save: (account) async {
              accounts.add(account);
              return DriveVaultDataBackup.verified;
            },
          ),
          readLocalDefault: () async => DriveBackupState.off,
        ),
      );
      addTearDown(cubit.close);
      final attempt = Object();
      await cubit.readDriveDataDefault(attempt);
      expect(await cubit.prepareDriveSave(attempt), isTrue);
      await cubit.create(VaultProvider.googleDrive, 'example');
      expect(cubit.state.hasPendingProviderSave, isTrue);
      expect(cubit.state.driveOffer, isNull);
      expect(accounts, isEmpty);

      drive.failStore = false;
      final verified = cubit.stream.firstWhere(
        (state) => state.driveBackup == DriveVaultDataBackup.verified,
      );
      await cubit.retryProviderSave();
      await verified.timeout(const Duration(seconds: 10));
      expect(accounts, [drive.written]);
      expect(
        server.stores,
        1,
        reason: 'The retry keeps the original sealed vault',
      );
    },
  );

  for (final optedIn in [true, false]) {
    testWidgets(
      'Drive inspection failure on vault success (opt-in: $optedIn)',
      (tester) async {
        final drive = _Drive();
        final cubit = setupDrive(
          drive,
          BackUpDriveVaultDataUsecase(
            drive.connect,
            (_) async => null,
            readLocalDefault: () async => DriveBackupState.off,
          ),
        );
        await pumpProviderRoutes(tester, cubit);
        await selectDrive(tester);
        expect(
          tester.widget<BullSwitch>(find.byType(BullSwitch)).value,
          isTrue,
        );
        if (!optedIn) {
          await tester.tap(find.byType(BullSwitch));
          await tester.pumpAndSettle();
        }
        final continuation = continueDrive(tester);
        await tester.runAsync(continuation);
        await _pumpUntilFound(tester, find.text('Test Recovery'));
        expect(drive.stores, 1);
        expect(
          find.text('Metadata backup status unknown'),
          optedIn ? findsOneWidget : findsNothing,
        );
      },
    );
  }

  for (final failVault in [true, false]) {
    test(
      'no data backup when ${failVault ? 'vault storage fails' : 'the switch is off'}',
      () async {
        final drive = _Drive()..failStore = failVault;
        var calls = 0;
        final cubit = setupDrive(
          drive,
          BackUpDriveVaultDataUsecase(
            drive.connect,
            (_) async => (
              state: DriveBackupState.off,
              differentDriveAccount: false,
              save: (_) async {
                calls++;
                return DriveVaultDataBackup.verified;
              },
            ),
            readLocalDefault: () async => DriveBackupState.off,
          ),
        );
        addTearDown(cubit.close);
        final attempt = Object();
        await cubit.readDriveDataDefault(attempt);
        expect(cubit.state.backUpDriveData, isTrue);
        expect(drive.connections, 0);
        if (!failVault) cubit.setBackUpDriveData(false);
        expect(await cubit.prepareDriveSave(attempt), isTrue);
        expect(cubit.state.backUpDriveData, failVault);
        await cubit.create(VaultProvider.googleDrive, 'example');
        expect(cubit.state.completion, failVault ? isNull : isNotNull);
        expect(cubit.state.driveBackup, isNull);
        expect(calls, 0);
      },
    );
  }

  const outcomes = {
    DriveVaultDataBackup.verified: 'Metadata backup is on',
    DriveVaultDataBackup.willRetry: 'Metadata backup will retry',
    DriveVaultDataBackup.notConfigured:
        'Metadata backup is not on for this account',
    DriveVaultDataBackup.changeNotApplied: 'Metadata backup change not applied',
    DriveVaultDataBackup.unknown: 'Metadata backup status unknown',
  };

  testWidgets('choosing Drive selects the card before any connection', (
    tester,
  ) async {
    final drive = _Drive();
    final cubit = setupDrive(
      drive,
      BackUpDriveVaultDataUsecase(
        drive.connect,
        (_) async => null,
        readLocalDefault: () async => DriveBackupState.off,
      ),
    );
    final presentation = VaultFlowPresentation(
      cubit,
      const Ok(BitcoinNetwork.testnet),
      null,
    );
    addTearDown(presentation.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: RecoverBullFeature.localizationsDelegates,
        supportedLocales: RecoverBullLocalizations.supportedLocales,
        home: RecoverBullFlowHost(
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
    final next = find.byWidgetPredicate(
      (w) => w is BullButton && w.label == 'Continue',
    );
    expect(tester.widget<BullButton>(next).disabled, isTrue);
    bool? selected(String title) => tester
        .widget<BullBackupOptionCard>(
          find.widgetWithText(BullBackupOptionCard, title),
        )
        .selected;
    expect(selected('Google Drive'), isFalse);
    expect(selected('Custom location'), isFalse);
    await tester.tap(find.text('Google Drive'));
    await tester.pumpAndSettle();
    expect(drive.connections, 0, reason: 'Only Continue opens the chooser');
    expect(selected('Google Drive'), isTrue);
    expect(selected('Custom location'), isFalse);
    expect(
      tester
          .getSemantics(
            find.widgetWithText(BullBackupOptionCard, 'Google Drive'),
          )
          .flagsCollection
          .isSelected
          .toBoolOrNull(),
      isTrue,
    );
    expect(tester.widget<BullButton>(next).disabled, isFalse);
    expect(
      find.ancestor(of: next, matching: find.byType(SingleChildScrollView)),
      findsNothing,
    );
    double y(String text) => tester.getTopLeft(find.text(text).first).dy;
    expect(y('Custom location'), lessThan(y('How to decide?')));
    expect(y('How to decide?'), lessThan(y('Also back up my data')));
    expect(
      y('Also back up my data'),
      lessThan(
        tester
            .getTopLeft(
              find.byWidgetPredicate(
                (w) => w is BullButton && w.label == 'Continue',
              ),
            )
            .dy,
      ),
    );
    await tester.tap(find.text('Custom location'));
    await tester.pumpAndSettle();
    expect(selected('Google Drive'), isFalse);
    expect(selected('Custom location'), isTrue);
    expect(find.byType(BullSwitch), findsNothing);
    expect(files.calls, 0);
  });

  for (final entry in outcomes.entries) {
    testWidgets('shows ${entry.key.name} without holding the vault success', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();
      final drive = _Drive();
      late Completer<DriveVaultDataBackup> answer;
      final accounts = <StorageAccount>[];
      var dataOpened = 0;
      final elsewhere = entry.key == DriveVaultDataBackup.unknown;
      final folder = entry.key == DriveVaultDataBackup.notConfigured;
      final beforeConnection = folder
          ? DriveBackupState.elsewhere
          : entry.key == DriveVaultDataBackup.verified
          ? DriveBackupState.off
          : DriveBackupState.sameAccount;
      final cubit = setupDrive(
        drive,
        BackUpDriveVaultDataUsecase(
          drive.connect,
          (_) async => (
            state: elsewhere || folder
                ? DriveBackupState.elsewhere
                : beforeConnection,
            differentDriveAccount: elsewhere,
            save: (account) {
              accounts.add(account);
              answer = Completer<DriveVaultDataBackup>();
              return answer.future;
            },
          ),
          readLocalDefault: () async => beforeConnection,
        ),
      );
      final presentation = VaultFlowPresentation(
        cubit,
        const Ok(BitcoinNetwork.testnet),
        null,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: RecoverBullFeature.localizationsDelegates,
          supportedLocales: RecoverBullLocalizations.supportedLocales,
          home: RecoverBullFlowHost(
            flow: RecoverBullFlow.secureVault,
            presentation: presentation,
            page: VaultProviderSelectionView(
              password: SealingPassword('example'),
            ),
            copiedMessage: 'Copied',
            onTestVault: () {},
            onFinished: () {},
            onOpenDataBackup: () => dataOpened++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final toggle = find.descendant(
        of: find.byType(BullSwitch),
        matching: find.bySemanticsLabel('Also back up my data'),
      );
      expect(toggle, findsNothing, reason: 'no choice for a local-file save');
      await tester.tap(find.text('Google Drive'));
      await tester.pumpAndSettle();
      expect(toggle, findsOneWidget);
      expect(drive.connections, 0);
      expect(
        tester.getSemantics(toggle).flagsCollection.isToggled.toBoolOrNull(),
        !folder,
      );
      expect(
        find.text('Metadata backup already saves elsewhere'),
        folder ? findsOneWidget : findsNothing,
      );
      if (elsewhere) {
        await tester.tap(
          find.byWidgetPredicate(
            (w) => w is BullButton && w.label == 'Continue',
          ),
        );
        await tester.pumpAndSettle();
        expect(drive.connections, 1);
        expect(drive.stores, 0);
        expect(server.stores, 0);
        expect(cubit.state.completion, isNull);
        expect(accounts, isEmpty);
        expect(
          find.text('Metadata backup already saves elsewhere'),
          findsOneWidget,
        );
        expect(
          tester.getSemantics(toggle).flagsCollection.isToggled.toBoolOrNull(),
          isFalse,
        );
      }
      if (elsewhere || folder) {
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pump();
      }
      drive.written = const StorageAccount(id: 'written');
      await tester.runAsync(() async {
        final completed = cubit.stream.firstWhere(
          (state) => state.driveBackup == DriveVaultDataBackup.pending,
        );
        await tester.tap(
          find.byWidgetPredicate(
            (w) => w is BullButton && w.label == 'Continue',
          ),
        );
        await completed;
      });
      expect(cubit.state.completion, isNotNull);
      expect(drive.connections, 1);
      expect(drive.stores, 1);
      expect(accounts, [
        drive.written,
      ], reason: 'the write receipt, not the offer account');
      await _pumpUntilFound(tester, find.text('Test Recovery'));
      expect(
        find.widgetWithText(BullBackupOptionCard, 'Google Drive'),
        findsNothing,
      );
      expect(find.text('Saving metadata backup…'), findsOneWidget);
      final pendingNotice = liveNoticeId('Saving metadata backup…');
      await tester.runAsync(() async {
        final presented = cubit.stream.firstWhere(
          (state) => state.driveBackup == entry.key,
        );
        answer.complete(entry.key);
        await presented;
      });
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
      expect(liveNoticeId(entry.value), pendingNotice);
      expect(find.text('Test Recovery'), findsOneWidget);
      if (entry.key == DriveVaultDataBackup.verified) {
        expect(
          find.text(
            'Latest copy saved in Google Drive. BULL keeps the 3 latest copies.',
          ),
          findsOneWidget,
        );
      }
      if (entry.key == DriveVaultDataBackup.willRetry) {
        expect(
          find.text(
            'BULL could not verify all copies and will try again. Your vault is safe.',
          ),
          findsOneWidget,
        );
      }
      if (entry.key == DriveVaultDataBackup.notConfigured || elsewhere) {
        await tester.ensureVisible(find.text('Turn on'));
        await tester.tap(find.text('Turn on'));
        expect(dataOpened, 1);
      }
      if (entry.key == DriveVaultDataBackup.changeNotApplied) {
        expect(
          find.text('Metadata backup is not on for this account'),
          findsNothing,
        );
        final manage = find.widgetWithText(BullButton, 'Metadata backup');
        await tester.ensureVisible(manage);
        await tester.tap(manage);
        expect(dataOpened, 1);
      }
      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(presentation.close);
    });
  }

  testWidgets('file save can finish after its selection route is removed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final drive = _Drive();
    final cubit = setupDrive(
      drive,
      BackUpDriveVaultDataUsecase(
        drive.connect,
        (_) async => null,
        readLocalDefault: () async => DriveBackupState.off,
      ),
    );
    final presentation = VaultFlowPresentation(
      cubit,
      const Ok(BitcoinNetwork.testnet),
      null,
    );
    addTearDown(presentation.close);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: RecoverBullFeature.localizationsDelegates,
        supportedLocales: RecoverBullLocalizations.supportedLocales,
        home: const SizedBox.shrink(),
      ),
    );
    final password = SealingPassword('test password');
    var passwordReads = 0;
    final route = MaterialPageRoute<void>(
      builder: (_) => RecoverBullFlowHost(
        flow: RecoverBullFlow.secureVault,
        presentation: presentation,
        page: _ProviderSelectionProbe(
          password: password,
          onRead: () => passwordReads++,
        ),
        copiedMessage: 'Copied',
        onTestVault: () {},
        onFinished: () {},
      ),
    );
    final navigation = navigator.currentState;
    if (navigation == null) fail('Expected a navigator');
    unawaited(navigation.push(route));
    await tester.pumpAndSettle();
    expect(find.byType(_ProviderSelectionProbe), findsOneWidget);
    await tester.tap(find.text('Custom location'));
    await tester.pumpAndSettle();
    final save = tester
        .widget<BullButton>(
          find.byWidgetPredicate(
            (w) => w is BullButton && w.label == 'Continue',
          ),
        )
        .onPressed;
    if (save is! Future<void> Function()) {
      fail('Expected an asynchronous save callback');
    }
    late Future<void> saveFinished;
    await tester.runAsync(() async {
      saveFinished = save();
      await files.started.future;
    });
    navigation.removeRoute(route);
    await tester.pumpAndSettle();
    expect(find.byType(_ProviderSelectionProbe), findsNothing);
    expect(password.value, isNull);
    final readsAtDisposal = passwordReads;

    await tester.runAsync(() async {
      final completed = expectLater(saveFinished, completes);
      files.pending.complete(const Ok(true));
      await completed;
    });
    await tester.pump();
    expect(cubit.state.completion, isNotNull);
    expect(
      passwordReads,
      readsAtDisposal,
      reason: 'Do not read the disposed widget',
    );
    expect(tester.takeException(), isNull);
  });

  Future<Result<VaultCompletion, RecoverBullFailure>> save() => create.execute(
    settings: settings,
    server: server,
    provider: VaultProvider.customLocation,
    password: 'public test password',
  );

  test('pending provider save rejects a replacement password', () async {
    final first = save();
    await files.started.future;
    files.pending.complete(const Ok(false));
    expect(await first, isA<Err<VaultCompletion, RecoverBullFailure>>());
    files.pending = Completer<Result<bool, FileSystemFailure>>()
      ..complete(const Ok(true));
    final retried = await create.execute(
      settings: settings,
      server: server,
      provider: VaultProvider.customLocation,
      password: 'replacement password',
    );
    expect(
      retried,
      isA<Err<VaultCompletion, RecoverBullFailure>>(),
      reason: 'A pending save must not silently accept a new password',
    );
    expect(files.calls, 1);
    expect(create.hasPendingProviderSave, isTrue);
    final saved = ok(
      await create.retryProviderSave(VaultProvider.customLocation),
    );
    expect(create.hasPendingProviderSave, isFalse);
    final content = EncryptedVaultMapper.fromEntity(saved.vault).toFile();
    expect(files.savedContents, [content, content]);
    expect(server.storedPassword, 'public test password');
    expect(server.stores, 1);
    expect(server.trashed, 0);
  });

  test('a retry saves where the user first chose', () async {
    final first = save();
    await files.started.future;
    files.pending.complete(const Ok(false));
    await first;
    files.pending = Completer<Result<bool, FileSystemFailure>>()
      ..complete(const Ok(true));

    ok(await create.retryProviderSave());
    expect(files.calls, 2);
    expect(create.hasPendingProviderSave, isFalse);
  });

  test(
    'a discarded pending save lets a new password seal a new vault',
    () async {
      final first = save();
      await files.started.future;
      files.pending.complete(const Ok(false));
      await first;

      expect(create.abandonPendingProviderSave(), isTrue);
      expect(create.hasPendingProviderSave, isFalse);
      files.pending = Completer<Result<bool, FileSystemFailure>>()
        ..complete(const Ok(true));
      ok(
        await create.execute(
          settings: settings,
          server: server,
          provider: VaultProvider.customLocation,
          password: 'replacement password',
        ),
      );
      expect(server.storedPassword, 'replacement password');
      expect(server.stores, 2);
    },
  );

  for (final result in [
    const Ok<bool, FileSystemFailure>(false),
    const Err<bool, FileSystemFailure>(FileSystemSaveFailure()),
  ]) {
    testWidgets('provider ${result.runtimeType} offers save-only retry', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      const channel = MethodChannel('com.flutterplaza.no_screenshot_methods');
      ScreenCaptureProtection.instance.enabledByUser = true;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (_) async => true,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      var testRuns = 0;
      final sealing = SealingPassword('public test password');
      final sessions = _Sessions(server);
      final session = ManageVaultSessionUsecase(
        metadata,
        OpenKeyServerUsecase(metadata, sessions),
        FetchVaultKeyUsecase(monitoring),
        create,
        complete,
      );
      final cubit = VaultFlowCubit(
        ManageBackupSettingsUsecase(metadata, const VaultStorageFailure()),
        (
          pick: PickVaultUsecase(files),
          list: ListDriveVaultsUsecase(_Drive()),
          select: ReadDriveVaultUsecase(_Drive()),
          delete: DeleteDriveVaultUsecase(_Drive()),
          export: ExportDriveVaultUsecase(files, _Drive()),
        ),
        session,
        complete,
        unavailable: const VaultStorageFailure(),
      );
      final presentation = VaultFlowPresentation(
        cubit,
        const Ok(BitcoinNetwork.testnet),
        null,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: RecoverBullFeature.localizationsDelegates,
          supportedLocales: RecoverBullLocalizations.supportedLocales,
          home: RecoverBullFlowHost(
            flow: RecoverBullFlow.secureVault,
            presentation: presentation,
            page: VaultProviderSelectionView(password: sealing),
            copiedMessage: 'Copied',
            onTestVault: () => testRuns++,
            onFinished: () {},
          ),
        ),
      );
      await tester.runAsync(() async {
        await cubit.settings();
      });
      await tester.pumpAndSettle();
      expect(find.text('Custom location'), findsOneWidget);
      await tester.tap(find.text('Custom location'));
      await tester.pumpAndSettle();
      expect(files.calls, 0);
      await tester.runAsync(() async {
        await tester.tap(
          find.byWidgetPredicate(
            (w) => w is BullButton && w.label == 'Continue',
          ),
        );
        await files.started.future;
        files.pending.complete(result);
        // Wait for the real flow result, not a fabricated cubit state.
        await cubit.stream.firstWhere((state) => !state.busy);
      });
      if (result is Err<bool, FileSystemFailure>) {
        // A real failure is shown on the animation once it reaches that step;
        // "Got it" brings the page back with the pending save.
        await _pumpUntilFound(tester, find.text('Got it'));
        expect(find.text('Failed'), findsOneWidget);
        await tester.tap(find.text('Got it'));
      }
      await tester.pumpAndSettle();
      expect(find.text('Custom location'), findsNothing);
      expect(find.text('Retry saving backup'), findsOneWidget);
      expect(
        find.textContaining('password you already confirmed'),
        findsOneWidget,
      );
      expect(cubit.state.hasPendingProviderSave, isTrue);
      // Sealed: the retry saves the same vault, so the screen forgets the password.
      expect(sealing.value, isNull);
      // A changed consent generation must not cause the save-only retry to
      // acquire another server session. The pending file keeps its old key.
      await tester.runAsync(
        () => metadata.changeServer(Uri.parse('https://other.example')),
      );
      await tester.runAsync(() async {
        final rejected = await session.create(
          provider: VaultProvider.customLocation,
          password: 'replacement password',
        );
        expect(rejected, isA<Err<VaultCompletion, RecoverBullFailure>>());
      });
      expect(sessions.opens, 1);
      expect(files.calls, 1);
      await tester.ensureVisible(find.text('Retry saving backup'));
      await tester.runAsync(() async {
        // Complete the simulated picker in the async zone that awaits it.
        files.pending = Completer<Result<bool, FileSystemFailure>>()
          ..complete(const Ok(true));
        final completed = cubit.stream.firstWhere(
          (state) => state.completion != null,
        );
        await tester.tap(find.text('Retry saving backup'));
        await completed;
      });
      // The animation resumes at the storage write and only its terminal pose
      // offers the test.
      await tester.pump();
      expect(
        tester
            .widget<BullRecoverBullVault>(find.byType(BullRecoverBullVault))
            .resume,
        isTrue,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Test Recovery'), findsNothing);
      await _pumpUntilFound(tester, find.text('Test Recovery'));
      expect(find.text('Encrypted Vault created!'), findsOneWidget);
      expect(testRuns, 0);
      await tester.ensureVisible(find.text('Test Recovery'));
      await tester.tap(find.text('Test Recovery'));
      expect(testRuns, 1);
      await tester.pumpAndSettle();
      expect(cubit.state.hasPendingProviderSave, isFalse);
      expect(cubit.state.completion, isNotNull);
      expect(files.savedContents, [
        files.savedContents.first,
        files.savedContents.first,
      ]);
      expect(server.storedPassword, 'public test password');
      expect(server.stores, 1);
      expect(sessions.opens, 1);
      // Let the snack bars dismiss themselves before the tree is torn down.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(presentation.close);
      expect(server.trashed, 0);
    });
  }

  test('close during store cleans up through the durable journal', () async {
    server.pendingStore = Completer();
    final saving = save();
    await server.started.future;
    create.close();
    server.pendingStore?.complete(const Ok(null));
    expect(await saving, isA<Err<VaultCompletion, RecoverBullFailure>>());
    expect(server.trashed, 1);
    expect(files.calls, 0);
  });

  test('failed cleanup admission retains the server key', () async {
    server.pendingStore = Completer();
    final saving = save();
    await server.started.future;
    await database.customStatement(
      "CREATE TRIGGER reject_journal BEFORE INSERT ON recoverbull_own_operations BEGIN SELECT RAISE(FAIL, 'test write failure'); END",
    );
    create.close();
    server.pendingStore?.complete(const Ok(null));
    await saving;
    expect(server.trashed, 0);
  });

  for (final succeeds in [true, false]) {
    test(
      'close during provider save preserves its real result: $succeeds',
      () async {
        final saving = save();
        await files.started.future;
        create.close();
        files.pending.complete(Ok(succeeds));
        final result = await saving;
        expect(result is Ok, succeeds);
        expect(server.trashed, 0);
        final status = ok(await metadata.status(context));
        expect(status.storedAt != null, succeeds);
        expect(status.isVerified, isFalse);
      },
    );
  }

  test(
    'manual recovery succeeds with an unreadable metadata database',
    () async {
      final backup = ok(await vaults.create(context));
      await database.customStatement('DROP TABLE recoverbull_state');
      final result = ok(
        await complete.execute(
          vault: backup.vault,
          key: backup.key,
          recoveryNetwork: context.network,
          cancelled: () => false,
        ),
      );
      expect(result.recovery, isA<VaultRecovered>());
      expect(result.warning, isNotNull);
      expect(wallets.restores, 1);
      expect(server.trashed, 0);
    },
  );

  test(
    'manual recovery exists even when no metadata connection opened',
    () async {
      final backup = ok(await vaults.create(context));
      final manual = CompleteVaultUsecase(
        TestVaultUsecase(vaults, wallets),
        RestoreVaultUsecase(vaults, wallets),
        null,
        null,
        unavailableFailure: const VaultStorageFailure(),
      );
      final result = ok(
        await manual.execute(
          vault: backup.vault,
          key: backup.key,
          recoveryNetwork: context.network,
          cancelled: () => false,
        ),
      );
      expect(result.recovery, isA<VaultRecovered>());
      expect(result.warning, isA<VaultStorageFailure>());
    },
  );

  test('completed test certifies only its actual context', () async {
    final backup = ok(await vaults.create(context));
    final result = ok(
      await complete.execute(
        vault: backup.vault,
        key: backup.key,
        recoveryNetwork: null,
        cancelled: () => false,
      ),
    );
    expect(result.warning, isNull);
    expect(ok(await metadata.status(context)).isVerified, isTrue);
    expect(
      ok(
        await metadata.status(
          VaultContext(
            fingerprint: context.fingerprint,
            network: BitcoinNetwork.mainnet,
          ),
        ),
      ).isVerified,
      isFalse,
    );
    expect(wallets.restores, 0);
  });

  test(
    'closing a pending fetch prevents import and waits to close its route',
    () async {
      final backup = ok(await vaults.create(context));
      final sessions = _Sessions(server);
      final flow = ManageVaultSessionUsecase(
        metadata,
        OpenKeyServerUsecase(metadata, sessions),
        FetchVaultKeyUsecase(monitoring),
        create,
        complete,
      );
      expect(sessions.opens, 0, reason: 'construction must remain idle');
      final fetching = flow.verify(
        vault: backup.vault,
        password: 'test password',
        recoveryNetwork: context.network,
      );
      await server.fetchStarted.future;
      final closing = flow.close();
      expect(server.closes, 0);
      server.pendingFetch.complete(Ok(VaultKeyFetch(backup.key, null)));
      expect(await fetching, isA<Err<VaultCompletion, RecoverBullFailure>>());
      await closing;
      await flow.close();
      expect(wallets.restores, 0);
      expect(server.closes, 1);
      expect(ok(await metadata.status(context)).isVerified, isFalse);
    },
  );
}

String _putVaultFile(
  Map<String, Uint8List> documents,
  Map<Object?, Object?> args,
) {
  final name = args['name'] as String;
  documents[name] = args['bytes'] as Uint8List;
  return name;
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

final class _MemoryFolderGrants implements FolderGrantStore {
  String? state;

  @override
  Future<T> exclusive<T>(Future<T> Function() operation) => operation();

  @override
  Future<String?> read() async => state;

  @override
  Future<void> write(String? state) async => this.state = state;
}

T ok<T, F extends Failure>(Result<T, F> result) => (result as Ok<T, F>).value;

final class _Wallets implements RecoverBullWalletPort {
  final VaultContext context;
  int restores = 0;
  _Wallets(this.context);
  @override
  Future<Result<VaultContext?, RecoverBullFailure>> currentDefault() async =>
      Ok(context);
  @override
  Future<Result<VaultContext, RecoverBullFailure>> restoreDefaults(
    VaultContext requested,
  ) async {
    restores++;
    return Ok(requested);
  }
}

final class _ProviderSelectionProbe extends VaultProviderSelectionView {
  final VoidCallback onRead;

  const _ProviderSelectionProbe({
    required super.password,
    required this.onRead,
  });

  @override
  SealingPassword? get password {
    onRead();
    return super.password;
  }
}

final class _Files extends Fake implements FileSystem {
  int calls = 0;
  final savedContents = <String>[];
  final started = Completer<void>();
  var pending = Completer<Result<bool, FileSystemFailure>>();
  @override
  Future<Result<bool, FileSystemFailure>> save({
    required String filename,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  }) {
    calls++;
    savedContents.add(utf8.decode(bytes));
    if (!started.isCompleted) started.complete();
    return pending.future;
  }
}

final class _Drive extends Fake implements GoogleDriveRepository {
  static const connected = StorageAccount(id: 'presented');
  StorageAccount written = connected;
  bool failStore = false;
  bool declineConnection = false;
  int connections = 0;
  int stores = 0;

  @override
  Future<Result<StorageAccount, RecoverBullFailure>> connect() async {
    connections++;
    if (declineConnection) return const Err(VaultCancelledFailure());
    return const Ok(connected);
  }

  @override
  Future<Result<StorageAccount, RecoverBullFailure>> store(
    EncryptedVault vault, {
    StorageAccount? expectedAccount,
  }) async {
    stores++;
    expect(expectedAccount?.id, connected.id);
    return failStore ? const Err(RecoverBullUnexpectedFailure()) : Ok(written);
  }
}

final class _EnrollmentDrive extends Fake
    implements BackupStorage, StorageSession {
  bool failWrite = false;
  Uint8List? bytes;
  int writes = 0;
  int reads = 0;

  @override
  final account = const StorageAccount(id: 'fixture');

  @override
  Future<Result<StorageSession, BackupStorageFailure>> authorize({
    required bool interactive,
    String scope = '',
  }) async => Ok(this);

  StoredObject get _object => StoredObject(
    id: 'vault',
    name: 'vault.json',
    createdAt: DateTime.utc(2026),
    durability: Durability.durable,
  );

  @override
  Future<Result<StoredObject, BackupStorageFailure>> create({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    writes++;
    if (failWrite) return const Err(BackupStorageUnavailableFailure());
    this.bytes = bytes;
    return Ok(_object);
  }

  @override
  Future<Result<List<StoredObject>, BackupStorageFailure>> list({
    required String mimeType,
    String? namePrefix,
  }) async => Ok([if (bytes != null) _object]);

  @override
  Future<Result<Uint8List, BackupStorageFailure>> read(
    StoredObject object, {
    required int maxBytes,
  }) async {
    reads++;
    return Ok(bytes ?? (throw StateError('No stored vault')));
  }

  @override
  void dispose() {}
}

final class _Server extends Fake implements KeyServerRepository {
  final started = Completer<void>();
  Completer<Result<void, RecoverBullFailure>>? pendingStore;
  int trashed = 0;
  int stores = 0;
  String? storedPassword;
  int closes = 0;
  final fetchStarted = Completer<void>();
  final pendingFetch = Completer<Result<VaultKeyFetch, RecoverBullFailure>>();
  final monitoringChecks = <Set<String>>[];

  @override
  Future<Result<AttemptSnapshot, RecoverBullFailure>> attempts(
    Set<String> digests,
  ) async {
    monitoringChecks.add(digests);
    return Ok(
      AttemptSnapshot(collectionStartedAt: DateTime.utc(2026), entries: {}),
    );
  }

  @override
  Future<void> close() async {
    closes++;
  }

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> fetch(
    EncryptedVault vault,
    String password,
  ) {
    fetchStarted.complete();
    return pendingFetch.future;
  }

  @override
  Future<Result<void, RecoverBullFailure>> store(
    EncryptedVault vault,
    String password,
    VaultKey key,
  ) {
    stores++;
    storedPassword = password;
    if (!started.isCompleted) started.complete();
    return pendingStore?.future ?? Future.value(const Ok(null));
  }

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> trash(
    EncryptedVault vault,
    String password,
  ) async {
    trashed++;
    return Ok(VaultKeyFetch(VaultKey('11' * 32), null));
  }
}

final class _Sessions implements KeyServerSessionRepository {
  final _Server server;
  int opens = 0;
  _Sessions(this.server);
  @override
  Future<Result<KeyServerRepository, RecoverBullFailure>> open(
    Uri server, {
    BitcoinNetwork? network,
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async {
    opens++;
    return Ok(this.server);
  }
}

/// Plays the vault animation frame by frame until [finder] shows.
Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  expect(finder, findsOneWidget);
}
