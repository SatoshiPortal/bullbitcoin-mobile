import 'dart:io';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_metadata/src/domain/entities/drive_backup_creation.dart';
import 'package:backup_metadata/src/domain/usecases/back_up_to_drive_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/run_backup_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/rust_bindings.dart';
import 'package:secrets/metadata_backup.dart' show MetadataBackupRestore;
import 'package:secrets/secrets.dart' show Language;

import 'package:labels/testing.dart';

import 'support/flow_harness.dart';
import 'support/memory_backup_storage.dart';
import 'support/open_inventory.dart';
import 'support/round_trip_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await BullSdk.init();
    await loadTestFonts();
  });

  late Directory root;
  late MemoryBackupStorage storage;
  late Engine engine;
  late LabelBackupsFixture labels;
  late String walletId;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('concurrent-runs');
    storage = MemoryBackupStorage();
    final phone = await Phone.open(Directory('${root.path}/a')..createSync());
    final secret = valueOf(
      await phone.secrets.import(
        words: seedWords.split(' '),
        language: Language.english,
      ),
    );
    final derived = valueOf(
      await phone.secrets.preview.bitcoinDescriptors(
        words: seedWords.split(' '),
        language: Language.english,
        network: BitcoinNetwork.testnet,
        scriptTypes: {ScriptType.bip84},
      ),
    );
    final descriptors = derived[ScriptType.bip84];
    if (descriptors == null) fail('Expected BIP84 descriptors');
    valueOf(
      await phone.inventory.registerWallet(
        registeredWallet(
          id: 'wpkh([${secret.id.hex}/84h/1h/0h])',
          network: 'bitcoinTestnet',
          external: descriptors.external,
          internal: descriptors.internal,
          parent: secret.id.hex,
          label: 'Main',
          isDefault: true,
        ),
      ),
    );
    walletId = 'wpkh([${secret.id.hex}/84h/1h/0h])';
    labels = LabelBackupsFixture.open();
    addTearDown(labels.close);
    engine = Engine(phone, storage, real: labels);
    await labels.addTransactionLabel(
      walletId: walletId,
      txId: 'ab' * 32,
      label: 'Rent',
    );
    final ids = {for (final group in await engine.groups()) group.id};
    valueOf(
      await engine.repository.configure(
        destination: storage.destination,
        groups: ids,
        deleteOwnedFiles: false,
      ),
    );
  });

  tearDown(() async => root.delete(recursive: true));

  test('an automatic run and "Back up now" together make one copy', () async {
    final run = RunBackupUsecase(engine.repository, engine.secretsPort);
    final results = await Future.wait([
      run.execute(automatic: true),
      run.execute(),
    ]);
    for (final result in results) {
      for (final group in valueOf(result).groups) {
        expect(group.failure, isNull);
        expect(group.pendingChanges, isFalse);
      }
    }
    expect(storage.created, 1, reason: 'unchanged content is written once');
    expect(storage.objects, hasLength(1));
  });

  test('two engine runs started together make one copy', () async {
    final results = await Future.wait([
      engine.repository.run(automatic: true),
      engine.repository.run(),
    ]);
    for (final result in results) {
      expect(valueOf(result).groups.single.failure, isNull);
    }
    expect(storage.created, 1);
    expect(storage.objects, hasLength(1));
  });

  test('a label changed just before both runs still makes one copy', () async {
    final run = RunBackupUsecase(engine.repository, engine.secretsPort);
    valueOf(await run.execute());
    expect(storage.created, 1);
    await labels.addTransactionLabel(
      walletId: walletId,
      txId: 'cd' * 32,
      label: 'Coffee',
    );
    final results = await Future.wait([
      run.execute(automatic: true),
      run.execute(),
    ]);
    for (final result in results) {
      expect(valueOf(result).groups.single.pendingChanges, isFalse);
    }
    expect(storage.created, 2, reason: 'one copy for the change, not two');
  });

  test('two engines on one journal make one copy', () async {
    final other = Engine(engine.phone, storage, real: labels);
    final results = await Future.wait([
      engine.repository.run(automatic: true),
      other.repository.run(),
    ]);
    for (final result in results) {
      expect(valueOf(result).groups.single.failure, isNull);
    }
    expect(storage.created, 1);
    expect(storage.objects, hasLength(1));
  });

  test('a Drive reactivation and an automatic run make one copy', () async {
    final run = RunBackupUsecase(engine.repository, engine.secretsPort);
    final session = valueOf(await engine.phone.inventory.backupSession());
    final plan = valueOf(
      await engine.repository.inspectDriveBackup(
        storage.accountId,
        provisioningSession: session,
      ),
    );
    final results = await Future.wait([
      run.execute(automatic: true),
      BackUpToDriveUsecase(engine.repository, run).execute(
        plan,
        writtenVaultAccount: storage.accountId,
        afterRun: () async {},
      ),
    ]);
    expect(valueOf(results.last), isA<DriveBackupCopiesVerified>());
    expect(storage.created, 1);
    expect(storage.objects, hasLength(1));
  });

  test('a later run with the same content writes nothing', () async {
    valueOf(await engine.repository.run());
    expect(storage.created, 1);
    final again = valueOf(await engine.repository.run());
    expect(again.groups.single.pendingChanges, isFalse);
    expect(storage.created, 1);
  });
}
