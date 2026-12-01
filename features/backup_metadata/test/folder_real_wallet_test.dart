import 'dart:io';

import 'package:backup_metadata/setup.dart' hide MetadataBackupInventory;
import 'package:backup_metadata/src/data/backup_folder_grant_store.dart';
import 'package:backup_metadata/src/data/backup_metadata_repository_impl.dart';
import 'package:backup_metadata/src/data/metadata_backup_inventory.dart' as bm;
import 'package:backup_storage/backup_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/rust_bindings.dart';
import 'package:secrets/metadata_backup.dart';
import 'package:secrets/secrets.dart' show Language;

import 'support/fake_backup_secrets.dart' show testJournalKey;
import 'support/fake_folder_platform.dart';
import 'support/open_inventory.dart';
import 'support/round_trip_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.bullbitcoin.backup_storage/folder');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(() async => BullSdk.init());
  late Directory root;
  late FakeFolderPlatform platform;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('folder-real-wallet');
    platform = FakeFolderPlatform();
    messenger.setMockMethodCallHandler(channel, platform.invoke);
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await root.delete(recursive: true);
  });

  test('a fresh mainnet wallet backs up to a picked folder', () async {
    final phone = await Phone.open(root);
    final secret = valueOf(
      await phone.secrets.import(
        words: seedWords.split(' '),
        language: Language.english,
      ),
    );
    final descriptors = valueOf(
      await phone.secrets.preview.bitcoinDescriptors(
        words: seedWords.split(' '),
        language: Language.english,
        network: BitcoinNetwork.mainnet,
        scriptTypes: {ScriptType.bip84},
      ),
    )[ScriptType.bip84];
    expect(descriptors, isNotNull);
    valueOf(
      await phone.inventory.registerWallet(
        registeredWallet(
          id: 'wpkh([${secret.id.hex}/84h/0h/0h])',
          network: 'bitcoinMainnet',
          external: descriptors?.external ?? '',
          internal: descriptors?.internal ?? '',
          parent: secret.id.hex,
          isDefault: true,
        ),
      ),
    );

    final store = BackupMetadataStore(
      path: phone.journalPath,
      key: testJournalKey,
    );
    final secretsPort = MetadataBackupSecrets(phone.inventory, phone.secrets);
    final inventoryPort = bm.MetadataBackupInventory(
      wallets: () => phone.inventory.metadataBackupWallets(phone.secrets),
      store: store,
      secrets: secretsPort,
      hasSilentPaymentsWallet: () async => false,
      defaultBitcoinWalletLabel: 'Default',
      unnamedWalletLabel: 'Unnamed',
      backupVerified: (_, _) async => true,
    );
    final repository = BackupMetadataRepositoryImpl(
      store: store,
      inventory: inventoryPort,
      labels: MemoryLabels(),
      secrets: secretsPort,
      codec: const SeedBackupMetadataCodec(),
      storages: [FolderBackupStorage(BackupFolderGrantStore(store))],
    );

    await store.locked((_) async {}, view: 'all');
    final groups = valueOf(await inventoryPort.read()).groups;
    expect(groups, hasLength(1));
    final ids = {for (final group in groups) group.id};
    final confirmation = valueOf(
      await repository.stage(BackupDestination.folder, ids, reselect: true),
    );
    valueOf(await repository.include(ids, confirmation));
    final status = valueOf(await repository.run());
    final group = status.groups.single;
    expect(group.failure, isNull, reason: '${group.actionNeeded}');
    expect(platform.files(platform.tree), hasLength(1));
  });
}
