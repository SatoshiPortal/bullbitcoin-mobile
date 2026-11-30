import 'dart:io';

import 'package:bull_recoverbull/src/data/database/recoverbull_database.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// The initial owner schema, table by table, in declaration order. The DDL text
/// itself is drift's business; this pins the structure a fresh install creates.
const _columns = <String, List<String>>{
  'recoverbull_state': [
    'id',
    'server',
    'permission_granted',
    'monitoring_enabled',
    'legacy_import_complete',
    'monitoring_revision',
    'generation',
  ],
  'recoverbull_backup_status': [
    'network',
    'fingerprint',
    'vault_digest',
    'stored_at',
    'verified_at',
  ],
  'recoverbull_monitored_vaults': [
    'server',
    'digest',
    'anchor_requests',
    'observed_requests',
    'window',
    'collection',
    'exact_window',
    'own_requests',
    'unknown',
  ],
  'recoverbull_own_operations': ['id', 'server', 'digest'],
  'recoverbull_alerts': [
    'id',
    'server',
    'digest',
    'window',
    'kind',
    'acknowledged',
  ],
  'recoverbull_wallet_backups': [
    'wallet_id',
    'secret_fingerprint',
    'encrypted_vault_tested',
    'physical_backup_tested',
    'latest_encrypted_backup',
    'latest_physical_backup',
  ],
  'legacy_import_receipts': ['id'],
};

Future<List<String>> _tableNames(RecoverBullDatabase database) async {
  final rows = await database
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' ORDER BY name",
      )
      .get();
  return [for (final row in rows) row.read<String>('name')];
}

Future<List<String>> _columnsOf(
  RecoverBullDatabase database,
  String table,
) async {
  final rows = await database.customSelect("PRAGMA table_info('$table')").get();
  return [for (final row in rows) row.read<String>('name')];
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test(
    'a fresh database starts at schema 1 with the seven owner tables',
    () async {
      final database = RecoverBullDatabase(NativeDatabase.memory());
      addTearDown(database.close);

      final version = await database
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(version.read<int>('user_version'), 1);
      expect(await _tableNames(database), _columns.keys.toList()..sort());
      for (final entry in _columns.entries) {
        expect(
          await _columnsOf(database, entry.key),
          entry.value,
          reason: entry.key,
        );
      }
      expect(
        await database.select(database.legacyImportReceipts).get(),
        isEmpty,
      );
      expect(
        await database.select(database.recoverbullWalletBackups).get(),
        isEmpty,
      );
    },
  );

  test('reopening a written store keeps schema 1 and its rows', () async {
    final directory = await Directory.systemTemp.createTemp(
      'recoverbull-schema-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/recoverbull.sqlite';

    final first = RecoverBullDatabase(NativeDatabase(File(path)));
    try {
      await first.forceOpen();
      await first
          .into(first.recoverbullWalletBackups)
          .insert(
            RecoverbullWalletBackupsCompanion.insert(
              walletId: 'wallet-1',
              encryptedVaultTested: true,
              physicalBackupTested: false,
            ),
          );
      await first
          .into(first.legacyImportReceipts)
          .insert(
            LegacyImportReceiptsCompanion.insert(id: 'fresh-v1/recoverbull'),
          );
    } finally {
      await first.close();
    }

    final second = RecoverBullDatabase(NativeDatabase(File(path)));
    addTearDown(second.close);

    final version = await second
        .customSelect('PRAGMA user_version')
        .getSingle();
    expect(version.read<int>('user_version'), 1);
    expect(
      await second
          .select(second.recoverbullState)
          .getSingle()
          .then((r) => r.id),
      1,
    );
    final receipts = await second.select(second.legacyImportReceipts).get();
    expect(
      [for (final receipt in receipts) receipt.id],
      ['fresh-v1/recoverbull'],
    );
    final usage = await second
        .select(second.recoverbullWalletBackups)
        .getSingle();
    expect(usage.walletId, 'wallet-1');
    expect(usage.encryptedVaultTested, isTrue);
    expect(usage.physicalBackupTested, isFalse);
  });
}
