import 'dart:io';
import 'dart:typed_data';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_metadata/setup.dart';
import 'package:backup_metadata/src/data/backup_folder_grant_store.dart';
import 'package:backup_metadata/src/data/backup_metadata_repository_impl.dart';
import 'package:backup_metadata/src/domain/entities/drive_restore_scope.dart';
import 'package:backup_metadata/src/domain/repositories/drive_backup_repository.dart';
import 'package:backup_metadata/src/domain/usecases/back_up_to_drive_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/back_up_to_folder_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/restore_from_drive_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/run_backup_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/restore_from_folder_usecase.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/backup.dart';
import 'package:labels/testing.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/rust_bindings.dart';
import 'package:secrets/metadata_backup.dart'
    show BackupSession, MetadataBackupRestore;
import 'package:secrets/secrets.dart' show Language, SecretExtension;
import 'package:secrets/storage.dart' show multiViewSupported;
import 'package:secrets/testing.dart' show failWalletNamesAfterFirstForTesting;

import 'support/memory_backup_storage.dart';
import 'support/fake_folder_platform.dart';
import 'support/open_inventory.dart';
import 'support/round_trip_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BullSdk.init);
  const network = BitcoinNetwork.testnet;
  const account = StorageAccount(id: 'a');
  const secondTxid =
      'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
  late Directory directory;
  late MemoryBackupStorage storage;
  var phoneCount = 0;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('drive-restore-test');
    storage = MemoryBackupStorage();
    phoneCount = 0;
    addTearDown(() => directory.delete(recursive: true));
  });

  Future<Phone> phone() async {
    final path = Directory('${directory.path}/${phoneCount++}')..createSync();
    final value = await Phone.open(path);
    addTearDown(value.close);
    return value;
  }

  Future<Fingerprint> seed(
    Phone phone, {
    String words = seedWords,
    String? passphrase,
  }) async => valueOf(
    await phone.secrets.import(
      words: words.split(' '),
      language: Language.english,
      passphrase: passphrase,
    ),
  ).id;

  String walletId(String name) => 'wpkh([01234567/84h/1h/0h])-$name';

  Future<void> wallet(
    Phone phone,
    Fingerprint parent,
    String id, {
    String words = seedWords,
    String? passphrase,
    BitcoinNetwork chain = network,
    ScriptType script = ScriptType.bip84,
    String? label,
  }) async {
    final descriptors = valueOf(
      await phone.secrets.preview.bitcoinDescriptors(
        words: words.split(' '),
        language: Language.english,
        passphrase: passphrase,
        network: chain,
        scriptTypes: {script},
      ),
    )[script];
    if (descriptors == null) throw StateError('Missing test descriptors');
    valueOf(
      await phone.inventory.registerWallet(
        registeredWallet(
          id: walletId(id),
          network: chain == BitcoinNetwork.mainnet
              ? 'bitcoinMainnet'
              : 'bitcoinTestnet',
          external: descriptors.external,
          internal: descriptors.internal,
          parent: parent.hex,
          label: label,
        ),
      ),
    );
  }

  RestoreFromDriveUsecase restoreUsecase(
    Engine engine, {
    BackupSecretsPort? secrets,
  }) {
    final port = secrets ?? engine.secretsPort;
    final repository = secrets == null
        ? engine.repository
        : BackupMetadataRepositoryImpl(
            store: engine.store,
            inventory: engine.inventoryPort,
            labels: engine.labelsPort,
            secrets: port,
            codec: const SeedBackupMetadataCodec(),
            storages: [storage],
          );
    return RestoreFromDriveUsecase(repository, engine.labelsPort, port);
  }

  Future<Result<DriveBackupRestore, BackupMetadataFailure>> restore(
    Engine engine,
    Fingerprint parent, {
    BitcoinNetwork chain = network,
    StorageAccount expected = account,
    BackupSecretsPort? secrets,
    BackupSession? provisioningSession,
  }) async => restoreUsecase(engine, secrets: secrets).execute(
    account: expected.id,
    recoveredParent: parent,
    network: chain,
    provisioningSession:
        provisioningSession ??
        valueOf(await engine.phone.inventory.backupSession()),
  );

  Future<({Engine engine, Fingerprint parent})> recovered({
    BitcoinNetwork chain = network,
    LabelBackupsFixture? labels,
  }) async {
    final target = await phone();
    final parent = await seed(target);
    await wallet(target, parent, 'recovered', chain: chain);
    return (engine: Engine(target, storage, real: labels), parent: parent);
  }

  void addLabel(Engine engine, String id, String ref, String label) {
    engine.labels.add(
      BackupLabelRecord(
        chain: BackupLabelChain.bitcoin,
        type: BackupLabelType.tx,
        ref: ref,
        label: label,
        walletId: walletId(id),
      ),
      walletId(id),
    );
  }

  Future<StoredObject> writeCopy({String label = 'From backup'}) async {
    final source = await phone();
    final parent = await seed(source);
    await wallet(source, parent, 'archived', label: 'Archive wallet');
    final sourceEngine = Engine(source, storage);
    addLabel(sourceEngine, 'archived', txid, label);
    await sourceEngine.backUpEverything();
    return storage.objects.keys.last;
  }

  StoredObject put(Uint8List bytes, {required String id, DateTime? date}) {
    final object = StoredObject(
      id: id,
      name: 'bull-data-$id.bullmeta',
      createdAt: date,
      size: bytes.length,
      durability: Durability.durable,
    );
    storage.objects[object] = bytes;
    return object;
  }

  Matcher failure<F extends BackupMetadataFailure>() =>
      isA<Err<DriveBackupRestore, BackupMetadataFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<F>(),
      );

  test(
    'scans only the recovered parent: two seeds and two passphrases',
    () async {
      final source = await phone();
      final first = await seed(source, passphrase: 'first');
      final second = await seed(source, passphrase: 'second');
      final other = await seed(source, words: watchWords);
      expect({first, second, other}, hasLength(3));
      await wallet(source, first, 'first', passphrase: 'first');
      await wallet(source, second, 'second', passphrase: 'second');
      await wallet(source, other, 'other', words: watchWords);
      final sourceEngine = Engine(source, storage);
      addLabel(sourceEngine, 'second', txid, 'second passphrase');
      addLabel(sourceEngine, 'first', secondTxid, 'first passphrase');
      addLabel(sourceEngine, 'other', 'other', 'other seed');
      await sourceEngine.backUpEverything();
      expect(storage.created, 3);

      final target = await phone();
      expect(await seed(target, passphrase: 'first'), first);
      expect(await seed(target, passphrase: 'second'), second);
      expect(await seed(target, words: watchWords), other);
      await wallet(target, first, 'local-first', passphrase: 'first');
      await wallet(target, second, 'local-second', passphrase: 'second');
      await wallet(target, other, 'local-other', words: watchWords);
      final engine = Engine(target, storage);
      final probes = _RestoreSecrets(engine.secretsPort);
      final pickers = storage.interactiveAuthorizations;
      expect(
        valueOf(await restore(engine, first, secrets: probes)),
        isA<DriveBackupRestored>(),
      );
      expect(probes.parents, isNotEmpty);
      expect(probes.parents, everyElement({first.hex}));
      expect(engine.labels.entries.values.single.$1.label, 'first passphrase');
      expect(engine.labels.entries.values.single.$2, walletId('local-first'));
      expect(storage.interactiveAuthorizations, pickers);
      expect(storage.discoveries, 0);
      expect(
        valueOf(await engine.repository.discover(storage.destination)),
        hasLength(3),
      );
      expect(
        storage.discoveries,
        1,
        reason: 'standalone discovery still chooses',
      );
    },
  );

  test(
    'an authenticated archive with a filtered field restores partially',
    () async {
      await writeCopy();
      final target = await recovered();
      final usecase = RestoreFromDriveUsecase(
        _FilteredFieldRepository(target.engine.repository),
        target.engine.labelsPort,
        target.engine.secretsPort,
      );
      final result = valueOf(
        await usecase.execute(
          account: account.id,
          recoveredParent: target.parent,
          network: network,
          provisioningSession: valueOf(
            await target.engine.phone.inventory.backupSession(),
          ),
        ),
      );
      expect(
        result,
        isA<DriveBackupPartiallyRestored>().having(
          (result) => result.cause,
          'cause',
          isA<BackupMetadataIncompatibleFailure>(),
        ),
      );
    },
  );

  test('other network authenticated by the same seed is not a match', () async {
    await writeCopy();
    final target = await recovered(chain: BitcoinNetwork.mainnet);
    expect(
      valueOf(
        await restore(
          target.engine,
          target.parent,
          chain: BitcoinNetwork.mainnet,
        ),
      ),
      isA<DriveBackupNotFound>(),
    );
    expect(target.engine.labels.entries, isEmpty);
  });

  test('a complete empty scan establishes absence', () async {
    final target = await recovered();
    expect(
      valueOf(await restore(target.engine, target.parent)),
      isA<DriveBackupNotFound>(),
    );
    expect(storage.interactiveAuthorizations, 0);
  });

  group('reactivating the data backup after a restore', () {
    Future<({Engine engine, Fingerprint parent, List<String> groups})>
    twoGroups() async {
      final target = await phone();
      final first = await seed(target);
      await wallet(target, first, 'first');
      final second = await seed(target, passphrase: 'second');
      await wallet(target, second, 'second', passphrase: 'second');
      final engine = Engine(target, storage);
      final groups = [for (final group in await engine.groups()) group.id];
      expect(groups, hasLength(2));
      return (engine: engine, parent: first, groups: groups);
    }

    Future<void> configureSameAccount(Engine engine, Set<String> groups) async {
      final view = valueOf(await engine.secretsPort.session()).view;
      await engine.store.locked((state) async {
        state.configure(
          destination: BackupDestination.googleDrive,
          account: account.id,
          groups: groups,
        );
      }, view: view);
    }

    BackUpToDriveUsecase reactivation(Engine engine) => BackUpToDriveUsecase(
      engine.repository,
      RunBackupUsecase(engine.repository, engine.secretsPort),
    );

    test('a session that ended before the commit configures nothing', () async {
      final target = await twoGroups();
      final session = valueOf(
        await target.engine.phone.inventory.backupSession(),
      );
      final plan = valueOf(
        await target.engine.repository.inspectDriveBackup(
          account.id,
          provisioningSession: session,
        ),
      );
      await target.engine.phone.inventory.lock();

      final result = await reactivation(
        target.engine,
      ).execute(plan, writtenVaultAccount: account.id, afterRun: () async {});
      expect(
        result.fold((value) => value, (failure) => failure),
        isNot(isA<DriveBackupCopiesVerified>()),
      );
      expect(storage.accounts[account.id] ?? const {}, isEmpty);
    });

    test('a narrower selection of the same account is kept', () async {
      final target = await twoGroups();
      await configureSameAccount(target.engine, {target.groups.first});
      final session = valueOf(
        await target.engine.phone.inventory.backupSession(),
      );
      final plan = valueOf(
        await target.engine.repository.inspectDriveBackup(
          account.id,
          provisioningSession: session,
        ),
      );
      expect(plan.eligible, {target.groups.first});

      final result = await reactivation(
        target.engine,
      ).execute(plan, writtenVaultAccount: account.id, afterRun: () async {});
      expect(valueOf(result), isA<DriveBackupCopiesVerified>());
      final status = valueOf(await target.engine.repository.status());
      expect(
        status.groups.where((group) => group.included).map((g) => g.group.id),
        [target.groups.first],
      );
    });
  });

  group('reactivating the data backup of a folder after a restore', () {
    const vaultName = '2026-12-13_example_encrypted_vault.json';

    Future<
      ({
        Engine engine,
        Fingerprint parent,
        List<String> groups,
        FolderBackupStorage backend,
        FakeFolderPlatform platform,
      })
    >
    twoGroups() async {
      final target = await phone();
      final first = await seed(target);
      await wallet(target, first, 'first');
      final second = await seed(target, passphrase: 'second');
      await wallet(target, second, 'second', passphrase: 'second');
      final engine = Engine(target, storage);
      final backend = FolderBackupStorage(BackupFolderGrantStore(engine.store));
      engine.folder = backend;
      final groups = [for (final group in await engine.groups()) group.id];
      final platform = FakeFolderPlatform();
      platform.files(platform.tree)[vaultName] = Uint8List.fromList([1, 2]);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('com.bullbitcoin.backup_storage/folder');
      messenger.setMockMethodCallHandler(channel, platform.invoke);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      return (
        engine: engine,
        parent: first,
        groups: groups,
        backend: backend,
        platform: platform,
      );
    }

    Future<FolderSelection> readVault(
      FolderBackupStorage backend, {
      required bool writable,
    }) async {
      final folder = valueOf(
        await backend.selectVaultFolder(writable: writable),
      );
      addTearDown(folder.close);
      final object = valueOf(await folder.listVaults()).objects.single;
      valueOf(await folder.read(object, maxBytes: 16));
      return folder;
    }

    BackUpToFolderUsecase usecase(Engine engine) => BackUpToFolderUsecase(
      engine.repository,
      RunBackupUsecase(engine.repository, engine.secretsPort),
    );

    test(
      'a promoted folder takes every eligible wallet as a first copy',
      () async {
        final target = await twoGroups();
        final folder = await readVault(target.backend, writable: true);
        valueOf(target.backend.promoteAfterVerifiedRead(folder));
        final session = valueOf(
          await target.engine.phone.inventory.backupSession(),
        );
        final plan = valueOf(
          await usecase(target.engine)
              .inspect(folder, provisioningSession: session),
        );
        expect(plan.eligible, target.groups.toSet());

        final result = await usecase(target.engine)
            .execute(plan, folder, afterRun: () async {});
        expect(valueOf(result), isA<DriveBackupCopiesVerified>());
        final status = valueOf(await target.engine.repository.status());
        expect(status.destination, BackupDestination.folder);
        expect(status.groups.where((group) => group.included), hasLength(2));
      },
    );

    test('a narrower selection of the same folder is kept', () async {
      final target = await twoGroups();
      final folder = await readVault(target.backend, writable: true);
      valueOf(target.backend.promoteAfterVerifiedRead(folder));
      final view = valueOf(await target.engine.secretsPort.session()).view;
      await target.engine.store.locked((state) async {
        state.configure(
          destination: BackupDestination.folder,
          account: folder.account.id,
          groups: {target.groups.first},
        );
      }, view: view);
      final session = valueOf(
        await target.engine.phone.inventory.backupSession(),
      );
      final plan = valueOf(
        await usecase(target.engine)
            .inspect(folder, provisioningSession: session),
      );
      expect(plan.eligible, {target.groups.first});
    });

    test('a folder read without write access configures nothing', () async {
      final target = await twoGroups();
      final folder = await readVault(target.backend, writable: false);
      expect(
        target.backend.promoteAfterVerifiedRead(folder),
        isA<Err<void, BackupStorageFailure>>(),
      );
      final session = valueOf(
        await target.engine.phone.inventory.backupSession(),
      );
      final plan = valueOf(
        await usecase(target.engine)
            .inspect(folder, provisioningSession: session),
      );
      final result = await usecase(target.engine)
          .execute(plan, folder, afterRun: () async {});
      expect(
        result.fold((value) => value, (failure) => failure),
        isNot(isA<DriveBackupCopiesVerified>()),
      );
      expect(target.platform.persisted, isEmpty);
    });
  });

  test('folder copies with no provable newest require a choice in the same recovery scope', () async {
    final one = await writeCopy(label: 'First copy');
    final two = await writeCopy(label: 'Second copy');
    final target = await recovered();
    final platform = FakeFolderPlatform();
    final files = platform.files(platform.tree);
    for (final (index, object) in [one, two].indexed) {
      final bytes = storage.objects[object];
      if (bytes == null) fail('Expected a test copy');
      files['bull-data-$index.bullmeta'] = bytes;
    }
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('com.bullbitcoin.backup_storage/folder');
    messenger.setMockMethodCallHandler(channel, platform.invoke);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final backend = FolderBackupStorage(
      BackupFolderGrantStore(target.engine.store),
    );
    final folder = valueOf(await backend.selectVaultFolder(writable: false));
    addTearDown(folder.close);
    final restoreFolder = RestoreFromFolderUsecase(
      target.engine.repository,
      restoreUsecase(target.engine),
    );
    final provisioningSession = valueOf(
      await target.engine.phone.inventory.backupSession(),
    );
    final found = valueOf(
      await restoreFolder.execute(
        folder: folder,
        recoveredParent: target.parent,
        network: network,
        provisioningSession: provisioningSession,
      ),
    );
    expect(found.copies, hasLength(2));
    expect(found.outcome, isNull);
    expect(target.engine.labels.entries, isEmpty);
    await folder.close();
    expect(found.copies.every((copy) => !copy.scope.isCurrent), isTrue);
    expect(platform.persisted, isEmpty);
  });

  for (final newestIsOurs in [true, false]) {
    test(
      'a folder with more than 32 copies of other groups is '
      '${newestIsOurs ? 'restored from the newest copy' : 'reported incomplete when ours may be unread'}',
      () async {
        final copy = await writeCopy(label: 'Ours');
        final target = await recovered();
        final platform = FakeFolderPlatform();
        final files = platform.files(platform.tree);
        final bytes = storage.objects[copy];
        if (bytes == null) fail('Expected a test copy');
        files['bull-data-ours.bullmeta'] = bytes;
        platform.modifiedMs['bull-data-ours.bullmeta'] = newestIsOurs
            ? 1700000100000
            : 1600000000000;
        for (var i = 0; i < 32; i++) {
          files['bull-data-other-$i.bullmeta'] = Uint8List.fromList([i, 1, 2]);
          platform.modifiedMs['bull-data-other-$i.bullmeta'] = 1700000000000;
        }
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const channel = MethodChannel('com.bullbitcoin.backup_storage/folder');
        messenger.setMockMethodCallHandler(channel, platform.invoke);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final backend = FolderBackupStorage(
          BackupFolderGrantStore(target.engine.store),
        );
        final folder = valueOf(
          await backend.selectVaultFolder(writable: false),
        );
        addTearDown(folder.close);
        final restoreFolder = RestoreFromFolderUsecase(
          target.engine.repository,
          restoreUsecase(target.engine),
        );
        final provisioningSession = valueOf(
          await target.engine.phone.inventory.backupSession(),
        );
        final result = await restoreFolder.execute(
          folder: folder,
          recoveredParent: target.parent,
          network: network,
          provisioningSession: provisioningSession,
        );
        if (newestIsOurs) {
          expect(
            result.fold((value) => value.copies.length, (failure) => failure),
            1,
          );
        } else {
          expect(
            result.fold((_) => null, (failure) => failure),
            isA<BackupMetadataScanIncompleteFailure>(),
          );
        }
      },
    );
  }

  for (final belongsToRecoveredParent in [true, false]) {
    test(
      'restores Bitcoin and only attributable Liquid labels ($belongsToRecoveredParent)',
      () async {
        final source = await phone();
        final parent = await seed(source);
        final liquidId = 'elwpkh([${parent.hex}/84h/1h/0h])';
        Future<void> liquid(Phone device, Fingerprint owner) async {
          final secret = valueOf(await device.secrets.fetch(owner));
          final descriptor = valueOf(
            await secret.derive.descriptors.liquid(
              network: LiquidNetwork.testnet,
            ),
          );
          valueOf(
            await device.inventory.registerWallet(
              registeredWallet(
                id: liquidId,
                network: 'liquidTestnet',
                external: descriptor,
                internal: descriptor,
                parent: owner.hex,
                isDefault: true,
              ),
            ),
          );
        }

        await wallet(source, parent, 'bitcoin');
        await liquid(source, parent);
        final engine = Engine(source, storage);
        for (final (chain, id, ref, text) in [
          (
            BackupLabelChain.bitcoin,
            walletId('bitcoin'),
            'bitcoin-receive-address',
            'Bitcoin receive',
          ),
          (
            BackupLabelChain.liquid,
            liquidId,
            'liquid-receive-address',
            'Liquid receive',
          ),
        ]) {
          engine.labels.add(
            BackupLabelRecord(
              chain: chain,
              type: BackupLabelType.addr,
              ref: ref,
              label: text,
              walletId: id,
            ),
            id,
          );
        }
        await engine.backUpEverything();
        expect(storage.created, 1);

        final receiving = LabelBackupsFixture.open();
        addTearDown(receiving.close);
        final target = await recovered(labels: receiving);
        final owner = belongsToRecoveredParent
            ? target.parent
            : await seed(target.engine.phone, words: watchWords);
        await liquid(target.engine.phone, owner);
        final result = valueOf(await restore(target.engine, target.parent));
        expect(
          result,
          belongsToRecoveredParent
              ? isA<DriveBackupRestored>().having(
                  (r) => r.counts.labels,
                  'labels',
                  2,
                )
              : isA<DriveBackupPartiallyRestored>().having(
                  (r) => r.unmatchedCount,
                  'unmatched',
                  1,
                ),
        );
        expect(
          await receiving.labels(),
          unorderedEquals([
            (
              label: 'Bitcoin receive',
              reference: 'bitcoin-receive-address',
              origin: walletId('recovered'),
            ),
            if (belongsToRecoveredParent)
              (
                label: 'Liquid receive',
                reference: 'liquid-receive-address',
                origin: liquidId,
              ),
          ]),
        );
      },
    );
  }

  test('different account refuses even to list', () async {
    final target = await recovered();
    storage.onList = () async => fail('must verify the account before listing');
    expect(
      await restore(
        target.engine,
        target.parent,
        expected: const StorageAccount(id: 'b'),
      ),
      failure<BackupMetadataAccountChangedFailure>(),
    );
  });

  test('account change during read admits neither owner', () async {
    await writeCopy();
    final target = await recovered();
    final probes = _RestoreSecrets(target.engine.secretsPort);
    storage.onRead = () async => storage.accountId = 'b';
    expect(
      await restore(target.engine, target.parent, secrets: probes),
      failure<BackupMetadataAccountChangedFailure>(),
    );
    expect(probes.parents, isEmpty);
    expect(target.engine.labels.appliedRuns, 0);
  });

  test('a switch after provisioning does not restore into a view with the same parent', () async {
    await writeCopy();
    final target = await recovered();
    final inventory = target.engine.phone.inventory;
    final opened =
        inventory.openedViews ??
        valueOf(await inventory.authenticate('')).views;
    if (opened == null) fail('Expected an opened inventory');
    final alternate = valueOf(
      await opened.administration.create(
        name: 'Other',
        secrets: {target.parent},
      ),
    );
    final provisioned = valueOf(await inventory.backupSession());
    valueOf(await opened.activate(alternate.id));
    expect(provisioned.isCurrent, isFalse);
    expect(
      (await target.engine.groups()).single.secretReference,
      target.parent.hex,
    );

    final probes = _RestoreSecrets(target.engine.secretsPort);
    final result = await restore(
      target.engine,
      target.parent,
      secrets: probes,
      provisioningSession: provisioned,
    );
    expect(probes.parents, isEmpty, reason: 'Do not decrypt in the new view');
    expect(probes.restoreCalls, 0);
    expect(target.engine.labels.appliedRuns, 0);
    expect(result, failure<BackupMetadataScopeChangedFailure>());
  }, skip: !multiViewSupported);

  test(
    'account change after Secrets commits returns partial before Labels',
    () async {
      await writeCopy();
      final target = await recovered();
      final port = _RestoreSecrets(
        target.engine.secretsPort,
        afterRestore: () => storage.accountId = 'b',
      );
      final result = valueOf(
        await restore(target.engine, target.parent, secrets: port),
      );
      expect(
        result,
        isA<DriveBackupPartiallyRestored>()
            .having(
              (result) => result.cause,
              'cause',
              isA<BackupMetadataAccountChangedFailure>(),
            )
            .having(
              (result) => result.counts.walletNames,
              'committed wallet names',
              1,
            ),
      );
      expect(target.engine.labels.appliedRuns, 0);
    },
  );

  test('Secrets view change during read admits neither owner', () async {
    await writeCopy();
    final target = await recovered();
    storage.onRead = () async {
      await target.engine.phone.inventory.lock();
    };
    expect(
      await restore(target.engine, target.parent),
      failure<BackupMetadataScopeChangedFailure>(),
    );
    expect(target.engine.labels.appliedRuns, 0);
  });

  test(
    'a late name write failure preserves the first committed name',
    () async {
      final source = await phone();
      final parent = await seed(source);
      await wallet(source, parent, 'a', label: 'Name A');
      await wallet(
        source,
        parent,
        'b',
        script: ScriptType.bip49,
        label: 'Name B',
      );
      await Engine(source, storage).backUpEverything();

      final target = await phone();
      expect(await seed(target), parent);
      await wallet(target, parent, 'a');
      await wallet(target, parent, 'b', script: ScriptType.bip49);
      final session = valueOf(await target.inventory.backupSession());
      await failWalletNamesAfterFirstForTesting(
        File('${target.directory.path}/secrets.sqlite'),
        target.admission,
      );
      final engine = Engine(target, storage);
      final result = await restore(
        engine,
        parent,
        provisioningSession: session,
      );

      expect(session.isCurrent, isTrue);
      expect(storage.accountId, account.id);
      final committedNames = [
        for (final id in ['a', 'b'])
          valueOf(await target.inventory.readWallet(walletId(id))).label,
      ].whereType<String>();
      expect(committedNames, hasLength(1));
      expect(
        result,
        isA<Ok<DriveBackupRestore, BackupMetadataFailure>>().having(
          (result) => result.value,
          'committed effect',
          isA<DriveBackupPartiallyRestored>()
              .having((report) => report.counts.walletNames, 'wallet names', 1)
              .having((report) => report.unmatchedCount, 'unmatched wallets', 0)
              .having(
                (report) => report.cause,
                'interruption',
                isA<BackupMetadataUnexpectedFailure>(),
              ),
        ),
      );
      expect(engine.labels.appliedRuns, 0);
    },
  );

  test('listing truncation with a valid copy is indeterminate', () async {
    await writeCopy();
    final target = await recovered();
    for (var index = 0; index < 128; index++) {
      put(Uint8List(0), id: 'extra-$index');
    }
    expect(
      await restore(target.engine, target.parent),
      failure<BackupMetadataScanIncompleteFailure>(),
    );
    expect(target.engine.labels.appliedRuns, 0);
  });

  test('an unavailable listing does not establish absence', () async {
    final target = await recovered();
    storage.failBoundedList = const BackupStorageUnavailableFailure();
    expect(
      await restore(target.engine, target.parent),
      failure<BackupMetadataScanIncompleteFailure>(),
    );
  });

  test('a newer unreadable candidate prevents falling back', () async {
    await writeCopy();
    final target = await recovered();
    final unreadable = put(
      Uint8List(0),
      id: 'unreadable',
      date: DateTime.utc(2027),
    );
    storage.unavailableReads.add(unreadable.id);
    expect(
      await restore(target.engine, target.parent),
      failure<BackupMetadataScanIncompleteFailure>(),
    );
    expect(target.engine.labels.appliedRuns, 0);
  });

  test('authenticated incompatible newer copy prevents falling back', () async {
    await writeCopy();
    final target = await recovered();
    final group = (await target.engine.groups()).single;
    final secrets = target.engine.secretsPort;
    final scope = valueOf(await secrets.session());
    final reservation = valueOf(
      await secrets.reserveMetadataPath(scope, group),
    );
    final authenticated = valueOf(
      await secrets.seal(scope, group, Uint8List(4), reservation),
    );
    put(authenticated, id: 'incompatible', date: DateTime.utc(2027));
    expect(
      await restore(target.engine, target.parent),
      failure<BackupMetadataIncompatibleFailure>(),
    );
    expect(target.engine.labels.appliedRuns, 0);
  });

  test(
    'untimed valid copy makes priority between two copies indeterminate',
    () async {
      final object = await writeCopy();
      final bytes = storage.objects[object];
      if (bytes == null) throw StateError('Missing test copy');
      put(bytes, id: 'undated');
      final target = await recovered();
      expect(
        await restore(target.engine, target.parent),
        failure<BackupMetadataScanIncompleteFailure>(),
      );
    },
  );

  test('most recent dated matching copy wins', () async {
    await writeCopy(label: 'Older');
    await writeCopy(label: 'Newer');
    final target = await recovered();
    expect(
      valueOf(await restore(target.engine, target.parent)),
      isA<DriveBackupRestored>(),
    );
    expect(target.engine.labels.entries.values.single.$1.label, 'Newer');
  });

  test(
    'restores different labels for two accounts sharing a reference',
    () async {
      final source = await phone();
      final parent = await seed(source);
      final target = await phone();
      expect(await seed(target), parent);
      final archivedLabels = LabelBackupsFixture.open();
      final localLabels = LabelBackupsFixture.open();
      addTearDown(archivedLabels.close);
      addTearDown(localLabels.close);
      for (final (id, script) in [
        ('a', ScriptType.bip84),
        ('b', ScriptType.bip49),
      ]) {
        await wallet(source, parent, id, script: script);
        await wallet(target, parent, id, script: script);
        await archivedLabels.addTransactionLabel(
          walletId: walletId(id),
          txId: txid,
          label: 'Backup $id',
        );
        await localLabels.addTransactionLabel(
          walletId: walletId(id),
          txId: txid,
          label: 'Local $id',
        );
      }
      await Engine(source, storage, real: archivedLabels).backUpEverything();

      final engine = Engine(target, storage, real: localLabels);
      expect(
        valueOf(await restore(engine, parent)),
        isA<DriveBackupRestored>(),
      );
      expect(
        await localLabels.labels(),
        unorderedEquals([
          (label: 'Backup a', reference: txid, origin: walletId('a')),
          (label: 'Backup b', reference: txid, origin: walletId('b')),
        ]),
      );
    },
  );

  test('backup wins conflicts, skips id collisions, then replays after provisioning', () async {
    final source = await phone();
    final parent = await seed(source);
    await wallet(source, parent, 'archived-main');
    await wallet(source, parent, 'id-collision', script: ScriptType.bip49);
    final sourceEngine = Engine(source, storage);
    addLabel(sourceEngine, 'archived-main', txid, 'Backup wins');
    addLabel(sourceEngine, 'id-collision', secondTxid, 'Missing account label');
    await sourceEngine.backUpEverything();

    final target = await phone();
    expect(await seed(target), parent);
    await wallet(target, parent, 'id-collision');
    final labels = LabelBackupsFixture.open();
    addTearDown(labels.close);
    await labels.addTransactionLabel(
      walletId: walletId('id-collision'),
      txId: txid,
      label: 'Local',
    );
    final targetEngine = Engine(target, storage, real: labels);
    final first = valueOf(await restore(targetEngine, parent));
    expect(
      first,
      isA<DriveBackupPartiallyRestored>()
          .having((result) => result.unmatchedCount, 'unmatched accounts', 1)
          .having((result) => result.counts.labels, 'updated labels', 1),
    );
    expect(await labels.labels(), [
      (label: 'Backup wins', reference: txid, origin: walletId('id-collision')),
    ]);

    await wallet(target, parent, 'local-secondary', script: ScriptType.bip49);
    final second = valueOf(await restore(targetEngine, parent));
    expect(
      second,
      isA<DriveBackupRestored>().having(
        (result) => result.counts.labels,
        'new labels',
        1,
      ),
    );
    expect(
      await labels.labels(),
      unorderedEquals([
        (
          label: 'Backup wins',
          reference: txid,
          origin: walletId('id-collision'),
        ),
        (
          label: 'Missing account label',
          reference: secondTxid,
          origin: walletId('local-secondary'),
        ),
      ]),
    );
    expect(
      valueOf(await restore(targetEngine, parent)),
      isA<DriveBackupRestored>().having(
        (result) => result.counts.labels,
        'idempotent label writes',
        0,
      ),
    );
    expect(await labels.labels(), hasLength(2));
  });
}

final class _RestoreSecrets extends Fake implements BackupSecretsPort {
  final BackupSecretsPort _delegate;
  final void Function()? afterRestore;
  final List<Set<String>> parents = [];
  var restoreCalls = 0;

  _RestoreSecrets(this._delegate, {this.afterRestore});

  @override
  Future<Result<BackupSessionRef, BackupMetadataFailure>> session({
    BackupSession? expected,
  }) => _delegate.session(expected: expected);

  @override
  Future<
    Result<
      ({List<OpenedBackup?> entries, bool incomplete}),
      BackupMetadataFailure
    >
  >
  open(
    BackupSessionRef session,
    List<Uint8List> envelopes,
    Set<String> parents,
  ) {
    this.parents.add(Set.of(parents));
    return _delegate.open(session, envelopes, parents);
  }

  @override
  Future<Result<SecretsRestoreReport, BackupMetadataFailure>> restore(
    BackupSessionRef session,
    BackupGroup group,
    BackupContent content,
  ) async {
    restoreCalls++;
    final result = await _delegate.restore(session, group, content);
    afterRestore?.call();
    return result;
  }
}

/// The repository's own match, with one field the restore-side sanitizer
/// filtered out of the authenticated archive.
final class _FilteredFieldRepository implements DriveBackupRepository {
  final DriveBackupRepository _inner;

  _FilteredFieldRepository(this._inner);

  @override
  Future<Result<DriveRestoreMatch?, BackupMetadataFailure>> findDriveRestore({
    required String account,
    required Fingerprint recoveredParent,
    required BitcoinNetwork network,
    required BackupSession provisioningSession,
  }) async => switch (await _inner.findDriveRestore(
    account: account,
    recoveredParent: recoveredParent,
    network: network,
    provisioningSession: provisioningSession,
  )) {
    Ok(value: final match?) => Ok((
      backup: DiscoveredBackup(
        group: match.backup.group,
        destination: match.backup.destination,
        storedAt: match.backup.storedAt,
        content: BackupContent(
          labels: match.backup.content.labels,
          wallets: match.backup.content.wallets,
          derivations: match.backup.content.derivations,
          silentAccount: match.backup.content.silentAccount,
          excluded: 1,
        ),
        scope: match.backup.scope,
      ),
      scope: match.scope,
      unmatchedAccounts: match.unmatchedAccounts,
      close: match.close,
    )),
    final other => other,
  };

  @override
  Future<Result<DriveBackupPlan, BackupMetadataFailure>> inspectDriveBackup(
    String account, {
    BackupSession? provisioningSession,
    BackupDestination destination = BackupDestination.googleDrive,
  }) => _inner.inspectDriveBackup(
    account,
    provisioningSession: provisioningSession,
    destination: destination,
  );

  @override
  Future<Result<DriveBackupConfiguration, BackupMetadataFailure>>
  configureDriveBackup(DriveBackupPlan plan) =>
      _inner.configureDriveBackup(plan);

  @override
  Future<Result<DriveBackupCreation, BackupMetadataFailure>> runForDrive(
    DriveBackupPlan configured,
  ) => _inner.runForDrive(configured);
}
