import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/migration.dart';
import 'package:secrets/secrets.dart' show DatabaseOpenFailure;
import 'package:secrets/storage.dart';

final class VaultInventoryFixture {
  final SecretsInventory inventory;
  final SessionAuthority authority;
  final RuntimeAdmission admission;
  final Directory directory;

  VaultInventoryFixture._(
    this.inventory,
    this.authority,
    this.admission,
    this.directory,
  );

  static Future<VaultInventoryFixture> open({Directory? parent}) async {
    final root =
        parent ??
        Directory(
          '/tmp/opencode/${Platform.environment['OPENCODE_SESSION_ID'] ?? 'recoverbull-tests'}',
        );
    await root.create(recursive: true);
    final directory = await root.createTemp('inventory-');
    final file = File('${directory.path}/secrets.sqlite');
    final gate = NativeFileGate(File('${directory.path}/gate'));
    final exclusive = await gate.acquire(
      exclusive: true,
      timeout: Duration.zero,
    ) as ExclusiveAdmission;
    try {
      final prepared = await SecretsImport(file: file)
          .prepare(exclusive, OwnerOrigin.fresh);
      final owner = (prepared as Ok<PreparedOwner, LegacyImportFailure>).value;
      expect(await owner.initializeFresh(), isA<Ok>());
      expect(await owner.close(), isA<Ok>());
    } finally {
      await exclusive.close();
    }
    final admission = await gate.acquire(
      exclusive: false,
      timeout: Duration.zero,
    ) as RuntimeAdmission;
    final authority = SessionAuthority();
    final opened = await SecretsInventory.open(
      file: file,
      admission: admission,
      authority: authority,
    );
    final inventory =
        (opened as Ok<SecretsInventory, DatabaseOpenFailure>).value;
    final fixture = VaultInventoryFixture._(
      inventory,
      authority,
      admission,
      directory,
    );
    addTearDown(fixture.close);
    return fixture;
  }

  Future<void> add(Fingerprint id) async {
    final result = await inventory.registerWallet(
      RegisteredWallet(
        id: id.hex,
        secretFingerprint: id.hex,
        masterFingerprint: id.hex,
        signer: 'local',
        network: 'bitcoinMainnet',
        xpub: 'fixture',
        externalDescriptor: 'external',
        internalDescriptor: 'internal',
        label: null,
        birthday: null,
        isDefault: false,
      ),
    );
    expect(result, isA<Ok>());
  }

  Future<void> close() async {
    await inventory.close();
    await admission.close();
    await directory.delete(recursive: true);
  }
}
