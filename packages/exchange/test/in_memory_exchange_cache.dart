import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/src/data/exchange_order_cache_coordinator.dart';
import 'package:exchange/src/data/storage/exchange_account_fingerprint.dart';
import 'package:exchange/src/data/storage/exchange_database.dart';
import 'package:exchange/src/data/storage/exchange_order_cache_storage.dart';
import 'package:exchange/src/data/storage/exchange_readiness.dart';
import 'package:exchange/src/data/storage/exchange_store.dart';
import 'package:legacy_storage/coordination.dart';

typedef InMemoryExchangeCache = ({
  ExchangeDatabase db,
  ExchangeStore store,
  ExchangeOrderCacheStorage storage,
  ExchangeOrderCacheCoordinator coordinator,
  CacheSessionKey? session,
  Future<void> Function() dispose,
});

String encodedTestApiKeyRecord(String key) => jsonEncode({
  'id': 'id-$key',
  'key': key,
  'name': 'k',
  'userId': 'u-$key',
  'isActive': true,
  'createdAt': '2026-12-28T00:00:00Z',
  'updatedAt': '2026-12-28T00:00:00Z',
});

Future<InMemoryExchangeCache> openInMemoryExchangeCache({
  String? mainnetApiKey,
}) async {
  final dir = await Directory.systemTemp.createTemp('exchange-cache-test-');
  final gate = NativeFileGate(File('${dir.path}/lifecycle.lock'));
  final admission = await gate.acquire(
    exclusive: false,
    timeout: Duration.zero,
  ) as RuntimeAdmission;
  final db = ExchangeDatabase(NativeDatabase.memory());
  await db.customStatement(
    'INSERT INTO exchange_api_credentials (environment, encoded_record) '
    "VALUES ('mainnet', NULL), ('testnet', NULL)",
  );
  await db.customStatement(
    'INSERT INTO exchange_basic_auth (settings_id, username, password) '
    'VALUES (1, NULL, NULL)',
  );
  await db.customStatement(
    "INSERT INTO legacy_import_receipts (id) VALUES ('$exchangeFreshReceipt')",
  );
  CacheSessionKey? session;
  if (mainnetApiKey != null) {
    final fp = fingerprintOfApiKey(mainnetApiKey);
    await db.customStatement(
      'UPDATE exchange_api_credentials SET encoded_record = ? '
      "WHERE environment = 'mainnet'",
      [encodedTestApiKeyRecord(mainnetApiKey)],
    );
    await db.customStatement(
      'UPDATE exchange_cache_owner '
      'SET owner_generation = 1, account_fingerprint = ? '
      "WHERE environment = 'mainnet'",
      [fp],
    );
    session = (
      environment: ExchangeEnvironment.mainnet,
      epoch: 0,
      fingerprint: fp,
    );
  }
  final handle = admission.track(db.close);
  final store = ExchangeStore(db, handle);
  final storage = ExchangeOrderCacheStorage(store);
  final coordinator = ExchangeOrderCacheCoordinator();
  return (
    db: db,
    store: store,
    storage: storage,
    coordinator: coordinator,
    session: session,
    dispose: () async {
      await handle.close();
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      }
    },
  );
}
