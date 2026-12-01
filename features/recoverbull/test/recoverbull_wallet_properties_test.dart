import 'dart:io';

import 'package:bull_recoverbull/storage.dart';
import 'package:bull_recoverbull/testing.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:legacy_storage/coordination.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/migration.dart';
import 'package:secrets/storage.dart';
import 'package:secrets/testing.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late RecoverBullWalletBackups backups;
  late RecoverBullWalletProperties properties;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('wallet-backups-');
    addTearDown(() => directory.delete(recursive: true));
    File file(String name) => File('${directory.path}/$name.sqlite');

    FakeSecureStoragePlatform().install();
    final owner = recoverBullCutoverForTesting(
      file: file('recoverbull'),
      standalone: file('standalone'),
    );
    final legacy = LegacySourceStore(
      source: LegacySource(file('legacy'), SqliteDatabase.currentSchemaVersion),
      create: SqliteDatabase.new,
    );
    final participants = [
      SecretsImport(file: file('secrets')),
      owner.participant,
    ];
    final admission = _ok(
      await StorageCutover(
        directory: Directory('${directory.path}/coordination'),
        legacy: legacy,
        expectedOwners: participants.map((owner) => owner.ownerId).toSet(),
        participants: participants,
      ).prepare(),
    );
    addTearDown(admission.close);
    backups = _ok(
      await RecoverBullWalletBackups.open(
        cutover: owner,
        admission: admission,
        legacy: legacy.source,
      ),
    );
    properties = RecoverBullWalletProperties(backups: backups);
  });

  test('a recreated wallet starts without any tested backup', () async {
    final draft = WalletPropertyDraft(
      id: 'wpkh([01234567/84h/1h/0h]):regtest',
      network: BitcoinNetwork.regtest,
      secretFingerprint: Fingerprint('01234567'),
      signerDevice: null,
    );
    _ok(
      await writeWalletBackupForTesting(backups, (
        walletId: draft.id,
        secretFingerprint: draft.secretFingerprint?.hex,
        encryptedVaultTested: true,
        physicalBackupTested: true,
        latestEncryptedBackup: 12,
        latestPhysicalBackup: 13,
      )),
    );

    _ok(await properties.prepareWallet(draft));

    final prepared = _ok(await backups.read(draft.id));
    expect(prepared?.encryptedVaultTested, isFalse);
    expect(prepared?.physicalBackupTested, isFalse);
    expect(prepared?.latestEncryptedBackup, isNull);
    expect(prepared?.latestPhysicalBackup, isNull);
  });

  test('direct backup preparation can erase matching evidence', () async {
    const fingerprint = '01234567';
    const usage = (
      walletId: 'wallet',
      secretFingerprint: fingerprint,
      encryptedVaultTested: false,
      physicalBackupTested: true,
      latestEncryptedBackup: null,
      latestPhysicalBackup: 13,
    );
    _ok(await writeWalletBackupForTesting(backups, usage));
    expect(
      _ok(await backups.projection(Fingerprint(fingerprint)))
          .physicalBackupTested,
      isTrue,
    );
    _ok(
      await backups.prepare((
        walletId: usage.walletId,
        secretFingerprint: usage.secretFingerprint,
        encryptedVaultTested: false,
        physicalBackupTested: false,
        latestEncryptedBackup: null,
        latestPhysicalBackup: null,
      ), preserveVerified: false),
    );
    expect(
      _ok(await backups.projection(Fingerprint(fingerprint)))
          .physicalBackupTested,
      isFalse,
    );
  });
}

T _ok<T, F extends Failure>(Result<T, F> result) => result.fold(
  (value) => value,
  (failure) => fail('Unexpected ${failure.runtimeType}'),
);
