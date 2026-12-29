import 'dart:convert';

import 'package:bbx_api/bbx_api.dart' as bbx;
import 'package:exchange/exchange.dart';
import 'package:exchange/src/data/order_cache_codec.dart';
import 'package:exchange/src/data/storage/exchange_account_fingerprint.dart';
import 'package:exchange/src/data/storage/exchange_database.dart';
import 'package:exchange/src/data/storage/exchange_readiness.dart';
import 'package:exchange/src/data/storage/exchange_store.dart';
import 'package:exchange/src/data/storage/exchange_order_cache_storage.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import 'in_memory_exchange_cache.dart';

String _encodedKey(String key) => encodedTestApiKeyRecord(key);

Future<
  ({
    ExchangeDatabase db,
    ExchangeStore store,
    ExchangeOrderCacheStorage cache,
    Future<void> Function() dispose,
  })
>
_openInMemory() async {
  final ctx = await openInMemoryExchangeCache();
  return (
    db: ctx.db,
    store: ctx.store,
    cache: ctx.storage,
    dispose: ctx.dispose,
  );
}

void main() {
  group('ExchangeDatabase schema & indexes', () {
    test('onCreate creates cache tables, owner rows, and display indexes idempotently', () async {
      final opened = await _openInMemory();
      addTearDown(opened.dispose);

      // Verify all 5 cache tables exist.
      final tables = await opened.db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
          .get();
      final tableNames = {for (final r in tables) r.read<String>('name')};
      for (final name in ExchangeDatabase.cacheTableNames) {
        expect(tableNames, contains(name));
      }

      // Keep the display indexes, but no indexes for live-only txid lookups.
      final indexes = await opened.db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND tbl_name IN ('exchange_order_cache', 'exchange_limit_order_cache') "
            "AND sql IS NOT NULL",
          )
          .get();
      final indexNames = {for (final r in indexes) r.read<String>('name')};
      expect(
        indexNames,
        unorderedEquals([
          'idx_exchange_order_cache_env_created',
          'idx_exchange_order_cache_env_open',
          'idx_exchange_limit_order_cache_env_created',
          'idx_exchange_limit_order_cache_env_open',
        ]),
      );
      final columns = await opened.db
          .customSelect('PRAGMA table_info(exchange_order_cache)')
          .get();
      expect(
        columns.map((row) => row.read<String>('name')),
        containsAll(['bitcoin_tx_id', 'liquid_tx_id', 'payjoin_tx_id']),
      );

      // Verify both fixed owner rows are seeded.
      final owners = await opened.db
          .customSelect(
            'SELECT environment, owner_generation, account_fingerprint '
            'FROM exchange_cache_owner ORDER BY environment',
          )
          .get();
      expect(owners.length, 2);
      expect(owners[0].read<String>('environment'), 'mainnet');
      expect(owners[1].read<String>('environment'), 'testnet');

      // Re-running onCreate is idempotent and preserves credentials.
      final seedRecord = _encodedKey('11111111111111111111111111111111');
      await opened.db.customStatement(
        'UPDATE exchange_api_credentials SET encoded_record = ? '
        "WHERE environment = 'mainnet'",
        [seedRecord],
      );
      final migrator = opened.db.createMigrator();
      await opened.db.migration.onCreate(migrator);
      final preserved = await opened.db
          .customSelect(
            "SELECT encoded_record FROM exchange_api_credentials WHERE environment = 'mainnet'",
          )
          .getSingle();
      expect(preserved.readNullable<String>('encoded_record'), seedRecord);
      expect(
        await readExchangeReadiness(opened.db),
        const Ok<OwnerReadiness, LegacyImportFailure>(
          OwnerReadiness.initialized,
        ),
      );
    });
  });

  group('ExchangeOrderCacheStorage owner isolation & guards', () {
    test('owner guard rejects late commit from Account A after Account B takes over', () async {
      final opened = await _openInMemory();
      addTearDown(opened.dispose);

      // Sign in as Account A on mainnet.
      const keyA = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
      const keyB = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
      await opened.db.customStatement(
        "UPDATE exchange_api_credentials SET encoded_record = ? WHERE environment = 'mainnet'",
        [_encodedKey(keyA)],
      );
      final ownerA = await opened.cache.readAuthoritativeOwner(
        ExchangeEnvironment.mainnet,
      );
      expect(ownerA, isNotNull);
      expect(ownerA!.fingerprint, fingerprintOfApiKey(keyA));

      // Account B signs in: generation bumps and fingerprint changes.
      await opened.db.customStatement(
        "UPDATE exchange_api_credentials SET encoded_record = ? WHERE environment = 'mainnet'",
        [_encodedKey(keyB)],
      );
      await opened.db.customStatement(
        "UPDATE exchange_cache_owner SET owner_generation = owner_generation + 1, "
        "account_fingerprint = ? WHERE environment = 'mainnet'",
        [fingerprintOfApiKey(keyB)],
      );
      final ownerB = await opened.cache.readAuthoritativeOwner(
        ExchangeEnvironment.mainnet,
      );
      expect(ownerB!.fingerprint, fingerprintOfApiKey(keyB));
      expect(ownerB.generation, greaterThan(ownerA.generation));

      // Late commit from Account A must abort with ownerMismatch and leave B untouched.
      const summaryA = bbx.OrderSummary(
        orderId: 'ord-from-A',
        orderType: 'Buy Bitcoin',
        orderNumber: 1,
        createdAt: '2026-12-28T18:00:00Z',
        orderStatus: 'Completed',
      );
      final rowA = cachedOrderRowOf(
        summaryA,
        fromListSync: true,
        updatedAtMs: 1000,
      )!;
      final outcome = await opened.cache.commitIncrementalHead(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: ownerA,
        rows: [rowA],
        anyRejected: false,
        syncedAtMs: 1000,
        skipIds: const {},
      );
      expect(outcome, CacheWriteOutcome.ownerMismatch);

      final snapshotB = await opened.cache.readOrdersSnapshot(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: ownerB,
      );
      expect(snapshotB!.rows, isEmpty);
    });

    test('durable guards enforce permanent tombstones, monotonic expired deadlines, and pending_create', () async {
      final opened = await _openInMemory();
      addTearDown(opened.dispose);

      const key = 'cccccccccccccccccccccccccccccccc';
      await opened.db.customStatement(
        "UPDATE exchange_api_credentials SET encoded_record = ? WHERE environment = 'mainnet'",
        [_encodedKey(key)],
      );
      final owner = (await opened.cache.readAuthoritativeOwner(
        ExchangeEnvironment.mainnet,
      ))!;

      // 1. Permanent Completed tombstone cannot be downgraded to renewable expired.
      await opened.cache.upsertGuard(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.ordersScope,
        guard: (
          itemId: 'ord-completed',
          kind: OrderGuardKind.terminal,
          statusValue: OrderStatus.completed.value,
          referenceDeadlineMs: null,
        ),
      );
      await opened.cache.upsertGuard(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.ordersScope,
        guard: (
          itemId: 'ord-completed',
          kind: OrderGuardKind.terminal,
          statusValue: OrderStatus.expired.value,
          referenceDeadlineMs: 2000,
        ),
      );
      var guards = (await opened.cache.readGuards(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.ordersScope,
      ))!;
      expect(guards['ord-completed']!.statusValue, OrderStatus.completed.value);

      // 2. Renewable expired without deadline is NOT persisted.
      await opened.cache.upsertGuard(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.ordersScope,
        guard: (
          itemId: 'ord-expired-null',
          kind: OrderGuardKind.terminal,
          statusValue: OrderStatus.expired.value,
          referenceDeadlineMs: null,
        ),
      );
      guards = (await opened.cache.readGuards(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.ordersScope,
      ))!;
      expect(guards.containsKey('ord-expired-null'), isFalse);

      // 3. Monotonic reference_deadline_ms on expired -> expired (D2 never regresses to D1).
      await opened.cache.upsertGuard(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.ordersScope,
        guard: (
          itemId: 'ord-exp',
          kind: OrderGuardKind.terminal,
          statusValue: OrderStatus.expired.value,
          referenceDeadlineMs: 5000,
        ),
      );
      await opened.cache.upsertGuard(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.ordersScope,
        guard: (
          itemId: 'ord-exp',
          kind: OrderGuardKind.terminal,
          statusValue: OrderStatus.expired.value,
          referenceDeadlineMs: 3000,
        ),
      );
      guards = (await opened.cache.readGuards(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.ordersScope,
      ))!;
      expect(guards['ord-exp']!.referenceDeadlineMs, 5000);

      // Lift fails for <= 5000, succeeds for > 5000.
      final denied = await opened.cache.liftExpiredOrderGuard(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        orderId: 'ord-exp',
        newDeadlineMs: 5000,
      );
      expect(denied.lifted, isFalse);
      final lifted = await opened.cache.liftExpiredOrderGuard(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        orderId: 'ord-exp',
        newDeadlineMs: 6000,
      );
      expect(lifted.lifted, isTrue);

      // 4. pending_create converts atomically to terminal, and deletePendingCreateGuard
      // never deletes a terminal tombstone.
      await opened.cache.upsertGuard(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.limitOrdersScope,
        guard: pendingCreateLimitOrderGuardOf('lo-1'),
      );
      await opened.cache.upsertGuard(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.limitOrdersScope,
        guard: (
          itemId: 'lo-1',
          kind: OrderGuardKind.terminal,
          statusValue: LimitOrderStatus.cancelled.value,
          referenceDeadlineMs: null,
        ),
      );
      await opened.cache.deletePendingCreateGuard(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        limitOrderId: 'lo-1',
      );
      final limitGuards = (await opened.cache.readGuards(
        environment: ExchangeEnvironment.mainnet,
        expectedOwner: owner,
        scope: ExchangeOrderCacheStorage.limitOrdersScope,
      ))!;
      expect(limitGuards['lo-1']!.kind, OrderGuardKind.terminal);
    });
  });

  group('Allowlist payload minimization', () {
    test('scrubs all PII and bearer secrets from OrderSummary while keeping message.code', () {
      const full = bbx.OrderSummary(
        orderId: 'ord-pii',
        orderType: 'Buy Bitcoin',
        orderNumber: 9,
        createdAt: '2026-12-28T18:00:00Z',
        orderStatus: 'In progress',
        payinStatus: 'Completed',
        payoutStatus: 'Scheduled',
        message: bbx.OrderMessage(
          code: 'PAYOUT_PROCESSING_DELAYED',
          message: 'Sensitive free text',
        ),
        bitcoinAddress: 'bc1qallowed',
        liquidAddress: 'lq1qallowed',
        lightningAddress: 'alice@secret.example',
        lnUrl: 'lnurl1bearer',
        lightningInvoice: 'lnbc1secret',
        bip21URI: 'bitcoin:bc1qallowed?pj=secret',
        securityQuestion: 'Secret Q',
        securityAnswer: 'Secret A',
        beneficiaryName: 'Alice Secret',
        beneficiaryLabel: 'Personal Bank',
        beneficiaryAccountNumber: 'IBAN-SECRET',
        beneficiaryETransferAddress: 'alice@bank.example',
        originName: 'Origin Secret',
        originCedula: 'CED-SECRET',
        paymentDescription: 'Private memo',
        referenceNumber: 'REF-SECRET',
      );

      final row = cachedOrderRowOf(full, fromListSync: true, updatedAtMs: 100)!;
      final json = jsonDecode(row.payloadJson) as Map<String, dynamic>;
      expect(
        (json['message'] as Map<String, dynamic>)['code'],
        'PAYOUT_PROCESSING_DELAYED',
      );
      expect(
        (json['message'] as Map<String, dynamic>).containsKey('message'),
        isFalse,
      );
      for (final forbidden in [
        'securityQuestion',
        'securityAnswer',
        'lnUrl',
        'lightningInvoice',
        'lightningVoucherExpiresAt',
        'bip21URI',
        'lightningAddress',
        'beneficiaryName',
        'beneficiaryLabel',
        'beneficiaryAccountNumber',
        'beneficiaryETransferAddress',
        'originName',
        'originCedula',
        'paymentDescription',
        'referenceNumber',
      ]) {
        expect(
          json.containsKey(forbidden),
          isFalse,
          reason: '$forbidden must be excluded',
        );
      }
      expect(json['bitcoinAddress'], 'bc1qallowed');
      expect(json['liquidAddress'], 'lq1qallowed');
    });

    test(
      'scrubs address and executedOrderId from LimitOrder cache payload',
      () {
        const full = bbx.LimitOrder(
          limitOrderId: 'lo-pii',
          limitOrderNumber: 'LO-1',
          fiatAmount: '100',
          currencyCode: 'CAD',
          limitPrice: '100000',
          estimatedBtcAmount: '0.001',
          status: 'ACTIVE',
          createdAt: '2026-12-28T18:00:00Z',
          expiresAt: '2027-01-28T18:00:00Z',
          executedOrderId: 'ord-exec',
          address: 'bc1qsecret',
        );
        final row = cachedLimitOrderRowOf(full, updatedAtMs: 100)!;
        final json = jsonDecode(row.payloadJson) as Map<String, dynamic>;
        expect(json.containsKey('address'), isFalse);
        expect(json.containsKey('executedOrderId'), isFalse);
        expect(json['limitOrderId'], 'lo-pii');
      },
    );
  });
}
