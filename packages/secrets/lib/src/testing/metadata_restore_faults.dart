import 'dart:io';

import 'package:legacy_storage/coordination.dart';
import 'package:primitives/primitives.dart';

import '../data/inventory_store.dart';

/// Refuses subsequent name updates after the first one has committed in a
/// disposable inventory whose wallets start without names.
Future<void> failWalletNamesAfterFirstForTesting(
  File file,
  RuntimeAdmission admission,
) async {
  final opened = await InventoryStore.open(file, admission, existing: true);
  final store = switch (opened) {
    Ok(:final value) => value,
    Err() => throw StateError(
      'Could not open the disposable Secrets inventory',
    ),
  };
  try {
    await store.database.customStatement('''
      CREATE TRIGGER test_refuse_wallet_name
      BEFORE UPDATE OF label ON wallets
      WHEN EXISTS (SELECT 1 FROM wallets WHERE label IS NOT NULL)
      BEGIN
        SELECT RAISE(ABORT, 'test wallet name write failed');
      END
    ''');
  } finally {
    await store.close();
  }
}
