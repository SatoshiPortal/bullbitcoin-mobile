import 'dart:io';

import 'package:bull_payjoin/migration.dart';
import 'package:bull_payjoin/src/data/local_payjoin_datasource.dart';
import 'package:bull_payjoin/src/data/payjoin_database.dart';
import 'package:bull_payjoin/src/data/payjoin_migration.dart';
import 'package:bull_payjoin/src/domain/payjoin_ports.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:legacy_storage/owner_database.dart';
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:test/test.dart';

import 'migrations_test/payjoin_database/generated/schema_v1.dart' as v1;
import 'migrations_test/payjoin_database/generated/schema_v2.dart' as v2;

// Descriptor-origin ids as the published `wallet_metadatas` stored them.
const _admittedWallet = 'wpkh([00000001/84h/0h/0h])';
const _excludedWallet = 'wpkh([00000002/84h/1h/0h])';
const _quarantinedWallet = 'wpkh([00000004/84h/1h/0h])';
const _absentWallet = 'wpkh([0000000f/84h/0h/0h])';

// The shared root wallet table the split-v1 partition is read from.
const _legacyWalletTable =
    'CREATE TABLE wallet_metadatas ('
    'id TEXT NOT NULL PRIMARY KEY, network TEXT NOT NULL, xpub TEXT NOT NULL)';

Future<void> _createLegacyWallets(
  GeneratedDatabase database, [
  Iterable<(String, String, String)> wallets = const [],
]) async {
  await database.customStatement(_legacyWalletTable);
  for (final (id, network, xpub) in wallets) {
    await database.customStatement(
      'INSERT INTO wallet_metadatas (id, network, xpub) VALUES (?, ?, ?)',
      [id, network, xpub],
    );
  }
}

/// Inserts one historical root row with exactly the columns a fixture map
/// names, so a table-driven case can corrupt one stored value at a time.
Future<void> _insertLegacyRow(
  GeneratedDatabase database,
  String table,
  Map<String, Object?> values,
) => database.customStatement(
  'INSERT INTO $table (${values.keys.join(',')}) '
  'VALUES (${List.filled(values.length, '?').join(',')})',
  values.values.toList(),
);

const _rootSender =
    'INSERT INTO payjoin_senders '
    '(uri,is_testnet,sender,wallet_id,original_psbt,original_tx_id,'
    'amount_sat,created_at,expire_after_sec,proposal_psbt,tx_id,is_expired,'
    'is_completed,is_aborted) '
    "VALUES (?,?,'[]',?,'root-psbt',?,10000,1700000000,3600,NULL,NULL,0,0,0)";

const _rootReceiver =
    'INSERT INTO payjoin_receivers '
    '(id,address,is_testnet,receiver,wallet_id,pj_uri,max_fee_rate_sat_per_vb,'
    'created_at,expire_after_sec,original_tx_bytes,original_tx_id,amount_sat,'
    'proposal_psbt,tx_id,is_expired,is_completed,is_aborted,is_trade) '
    "VALUES (?,'address-fixture',?,'[]',?,'receiver-uri',1,"
    '1700000001,3600,NULL,NULL,NULL,NULL,NULL,0,0,0,0)';

void main() {
  test(
    'the v2 standalone file supplies live sessions on a rootless install',
    () async {
      final directory = await Directory.systemTemp.createTemp('payjoin-owner-');
      addTearDown(() => directory.delete(recursive: true));
      final oldFile = File('${directory.path}/payjoin.sqlite');
      final quarantine = File('${oldFile.path}.unreadable-1');
      await quarantine.writeAsBytes([1, 0, 255]);
      final replacement = File('${directory.path}/encrypted.sqlite');
      final old = v2.DatabaseAtV2(NativeDatabase(oldFile));
      try {
        await old.customStatement('PRAGMA user_version = 2');
        await old
            .into(old.payjoinSenders)
            .insert(
              const v2.PayjoinSendersData(
                uri: 'pending-v2',
                isTestnet: 0,
                sender: '[]',
                walletId: 'wallet-1',
                originalPsbt: 'fixture-psbt',
                originalTxId: 'fixture-tx',
                amountSat: 20000,
                createdAt: 1700000000,
                expireAfterSec: 3600,
                isExpired: 0,
                isCompleted: 0,
                isAborted: 0,
              ),
            );
        await old
            .into(old.payjoinReceivers)
            .insert(
              v2.PayjoinReceiversData(
                id: 'active-receiver',
                address: 'fixture-address',
                isTestnet: 0,
                receiver: '[]',
                walletId: 'wallet-1',
                pjUri: 'fixture-uri',
                maxFeeRateSatPerVb: 25,
                createdAt: 1700000001,
                expireAfterSec: 3600,
                originalTxBytes: Uint8List.fromList([0, 255, 1]),
                isExpired: 0,
                isCompleted: 0,
                isAborted: 0,
                isTrade: 1,
              ),
            );
        await old
            .into(old.payjoinPolicies)
            .insert(
              const v2.PayjoinPoliciesData(
                id: 1,
                enabled: 0,
                sendEnabled: 1,
                buyEnabled: 0,
                sellEnabled: 1,
                minimumAmountSat: 12345,
                sessionLifetimeSeconds: 3600,
              ),
            );
      } finally {
        await old.close();
      }
      final sourceBytes = await oldFile.readAsBytes();
      final gate = NativeFileGate(File('${directory.path}/lifecycle.lock'));
      final cutover = PayjoinCutover(
        file: replacement,
        standalone: oldFile,
        executor: (_) => _executor(replacement.path),
      );
      final lease = await gate.acquire(
        exclusive: true,
        timeout: const Duration(seconds: 1),
      ) as ExclusiveAdmission;
      try {
        final opened = await cutover.participant.prepare(
          lease,
          OwnerOrigin.fresh,
        );
        final owner = (opened as Ok<PreparedOwner, LegacyImportFailure>).value;
        expect(await owner.initializeFresh(), isA<Ok>());
        expect(await owner.close(), isA<Ok>());
      } finally {
        await lease.close();
      }
      final shared = await gate.acquire(
        exclusive: false,
        timeout: const Duration(seconds: 1),
      ) as RuntimeAdmission;
      try {
        final opened = await cutover.open(shared);
        await opened.fold((store) async {
          final database = store.database;
          final sender = await database
              .select(database.payjoinSenders)
              .getSingle();
          final receiver = await database
              .select(database.payjoinReceivers)
              .getSingle();
          final policy = await database
              .select(database.payjoinPolicies)
              .getSingle();
          expect(sender.hasNetworkEvidence, isTrue);
          expect(receiver.isTrade, isTrue);
          expect(receiver.originalTxBytes, orderedEquals([0, 255, 1]));
          expect(policy.minimumAmountSat, 12345);
          expect(policy.buyEnabled, isFalse);
          expect(
            await hasLegacyImportReceipt(
              database,
              'standalone-v1/payjoin/quarantine-present',
            ),
            isA<Ok<bool, LegacyImportFailure>>().having(
              (r) => r.value,
              'value',
              true,
            ),
          );
        }, (_) async => fail('Could not reopen Payjoin destination'));
      } finally {
        await shared.close();
      }
      expect(await oldFile.readAsBytes(), sourceBytes);
      expect(await quarantine.readAsBytes(), [1, 0, 255]);
    },
  );

  for (final (marked, invalid, engaged) in [
    (true, false, false),
    (true, false, true),
    (true, true, false),
    (false, true, false),
  ]) {
    test('reconciles root (marked=$marked, invalid=$invalid, engaged=$engaged)', () async {
      final directory = await Directory.systemTemp.createTemp('payjoin-root-');
      addTearDown(() => directory.delete(recursive: true));
      final rootFile = File('${directory.path}/root.sqlite');
      final standalone = File('${directory.path}/payjoin.sqlite');
      final replacement = File('${directory.path}/encrypted.sqlite');
      final root = v2.DatabaseAtV2(NativeDatabase(rootFile));
      const sender = PayjoinLegacySender(
        uri: 'active-sender',
        isTestnet: false,
        protocolState: '[]',
        walletId: 'wallet',
        originalPsbt: 'original',
        originalTransactionId: 'original-tx',
        amountSat: 1000,
        createdAt: 1700000000,
        expireAfterSec: 3600,
        proposalPsbt: 'root-proposal',
        transactionId: null,
        isExpired: false,
        isCompleted: false,
      );
      final receiver = PayjoinLegacyReceiver(
        id: 'missing-receiver',
        address: 'address',
        isTestnet: false,
        protocolState: '[]',
        walletId: 'wallet',
        payjoinUri: 'receiver-uri',
        maximumFeeRateSatPerVbyte: BigInt.one,
        createdAt: 1700000001,
        expireAfterSec: 3600,
        originalTransaction: engaged ? Uint8List.fromList([1]) : null,
        originalTransactionId: null,
        amountSat: null,
        proposalPsbt: null,
        transactionId: null,
        isExpired: false,
        isCompleted: false,
      );
      const insertSender = '''
        INSERT INTO payjoin_senders
        (uri,is_testnet,sender,wallet_id,original_psbt,original_tx_id,
         amount_sat,created_at,expire_after_sec,proposal_psbt,is_expired,
         is_completed,is_aborted)
        VALUES (?,0,'[]','wallet','original','original-tx',
                1000,1700000000,?,?,0,0,0)
      ''';
      try {
        await root.customStatement('PRAGMA user_version = 16');
        // The shared wallet table is empty here: every referenced wallet is
        // absent from the partition and keeps its session.
        await _createLegacyWallets(root);
        await root.customStatement(insertSender, [
          sender.uri,
          3600,
          'root-proposal',
        ]);
        if (invalid) {
          await root.customStatement(insertSender, ['invalid-expiry', 0, null]);
          await root.customStatement(insertSender, ['\t', 3600, null]);
        }
        await root.customStatement(
          '''
          INSERT INTO payjoin_receivers
          (id,address,is_testnet,receiver,wallet_id,pj_uri,max_fee_rate_sat_per_vb,
           created_at,expire_after_sec,original_tx_bytes,is_expired,is_completed,
           is_aborted,is_trade)
          VALUES ('missing-receiver','address',0,'[]','wallet','receiver-uri',1,
                  1700000001,3600,?,0,0,0,0)
        ''',
          [receiver.originalTransaction],
        );
        if (invalid) {
          await root.customStatement('''
            INSERT INTO payjoin_receivers
            SELECT 'invalid-wallet',address,is_testnet,receiver,' ',pj_uri,
              max_fee_rate_sat_per_vb,created_at,expire_after_sec,original_tx_bytes,
              original_tx_id,amount_sat,proposal_psbt,tx_id,is_expired,is_completed,
              is_aborted,is_trade
            FROM payjoin_receivers WHERE id = 'missing-receiver'
          ''');
        }
      } finally {
        await root.close();
      }
      if (marked) {
        final old = v2.DatabaseAtV2(NativeDatabase(standalone));
        try {
          await old.customStatement('PRAGMA user_version = 2');
          await old.customStatement(insertSender, [
            sender.uri,
            3600,
            'live-proposal',
          ]);
          await old.customStatement(
            '''
            INSERT INTO payjoin_migrations
            (name,completed_at,source_schema_version,sender_count,receiver_count,verification_digest)
            VALUES ('root-payjoin-v1',1700000000,16,1,1,?)
          ''',
            [
              legacyPayjoinSnapshotDigest(
                PayjoinLegacySnapshot(
                  sourceSchemaVersion: 16,
                  senders: [sender],
                  receivers: [receiver],
                ),
              ),
            ],
          );
        } finally {
          await old.close();
        }
      }
      final rootBytes = await rootFile.readAsBytes();
      final warnings = <String>[];
      final gate = NativeFileGate(File('${directory.path}/lifecycle.lock'));
      final cutover = PayjoinCutover(
        file: replacement,
        standalone: standalone,
        executor: (_) => _executor(replacement.path),
        warning: warnings.add,
      );
      final lease = await gate.acquire(
        exclusive: true,
        timeout: const Duration(seconds: 2),
      ) as ExclusiveAdmission;
      try {
        final opened = await cutover.participant.prepare(
          lease,
          OwnerOrigin.legacy,
        );
        final owner = (opened as Ok<PreparedOwner, LegacyImportFailure>).value;
        final result = await owner.importLegacy(LegacySource(rootFile, 16));
        expect(
          result,
          engaged
              ? isA<Err<void, LegacyImportFailure>>().having(
                  (r) => r.failure,
                  'failure',
                  isA<LegacyImportVerificationFailed>(),
                )
              : isA<Ok>(),
        );
        expect(await owner.close(), isA<Ok>());
      } finally {
        await lease.close();
      }
      expect(await rootFile.readAsBytes(), rootBytes);
      if (engaged) {
        expect(warnings, [
          'storage.cutover.rejected owner=payjoin reason=root_receiver_missing',
        ]);
        return;
      }
      expect(
        warnings,
        marked
            ? isEmpty
            : ['storage.cutover.root_payjoin_quarantined senders=2 receivers=1'],
      );
      final shared = await gate.acquire(
        exclusive: false,
        timeout: const Duration(seconds: 2),
      ) as RuntimeAdmission;
      try {
        final opened = await cutover.open(shared);
        await opened.fold((store) async {
          final db = store.database;
          final imported = await db.select(db.payjoinSenders).getSingle();
          expect(imported.uri, sender.uri);
          expect(imported.isCompleted, isFalse);
          expect(
            imported.proposalPsbt,
            marked ? 'live-proposal' : 'root-proposal',
          );
          final receivers = await db.select(db.payjoinReceivers).get();
          expect(receivers.map((r) => r.id), marked ? isEmpty : [receiver.id]);
          if (!marked) {
            expect(
              await hasLegacyImportReceipt(db, 'root-payjoin-quarantine/2s/1r'),
              isA<Ok<bool, LegacyImportFailure>>().having(
                (r) => r.value,
                'value',
                true,
              ),
            );
          }
        }, (_) async => fail('Could not reopen Payjoin destination'));
      } finally {
        await shared.close();
      }
    });
  }

  const legacySenderWithFlag =
      'INSERT INTO payjoin_senders '
      '(uri,is_testnet,sender,wallet_id,original_psbt,original_tx_id,'
      'amount_sat,created_at,expire_after_sec,proposal_psbt,is_expired,'
      'is_completed,is_aborted) '
      "VALUES (?,?,'[]','wallet-1','original-psbt',?,10000,1700000000,3600,"
      'NULL,0,0,0)';

  const legacyReceiverWithFlag =
      'INSERT INTO payjoin_receivers '
      '(id,address,is_testnet,receiver,wallet_id,pj_uri,max_fee_rate_sat_per_vb,'
      'created_at,expire_after_sec,is_expired,is_completed,is_aborted,is_trade) '
      "VALUES (?,'address-fixture',?,'[]','wallet-1','receiver-uri',1,"
      '1700000001,3600,0,0,0,0)';

  // Descriptor-origin ids as the published `wallet_metadatas` stored them.

  Future<NativeFileGate> gateFor(Directory directory) async =>
      NativeFileGate(File('${directory.path}/lifecycle.lock'));

  Future<Result<void, LegacyImportFailure>> importRoot({
    required File rootFile,
    required File standalone,
    required File replacement,
    required NativeFileGate gate,
    List<String>? warnings,
  }) async {
    final cutover = PayjoinCutover(
      file: replacement,
      standalone: standalone,
      executor: (_) => _executor(replacement.path),
      warning: warnings?.add,
    );
    final lease = await gate.acquire(
      exclusive: true,
      timeout: const Duration(seconds: 2),
    ) as ExclusiveAdmission;
    try {
      final opened = await cutover.participant.prepare(
        lease,
        OwnerOrigin.legacy,
      );
      final owner = (opened as Ok<PreparedOwner, LegacyImportFailure>).value;
      final result = await owner.importLegacy(LegacySource(rootFile, 16));
      expect(await owner.close(), isA<Ok>());
      return result;
    } finally {
      await lease.close();
    }
  }

  Future<void> readDestination({
    required File replacement,
    required File standalone,
    required NativeFileGate gate,
    required Future<void> Function(OwnerDatabase<PayjoinDatabase> store) read,
  }) async {
    final cutover = PayjoinCutover(
      file: replacement,
      standalone: standalone,
      executor: (_) => _executor(replacement.path),
    );
    final shared = await gate.acquire(
      exclusive: false,
      timeout: const Duration(seconds: 2),
    ) as RuntimeAdmission;
    try {
      final opened = await cutover.open(shared);
      await opened.fold(read, (_) async => fail('Could not reopen Payjoin'));
    } finally {
      await shared.close();
    }
  }

  // A rootless flow has no wallet table: only each row's own flag decides, and
  // a non-mainnet row never activates.
  test(
    'the rootless standalone import keeps only proven mainnet rows',
    () async {
      final directory = await Directory.systemTemp.createTemp('payjoin-owner-');
      addTearDown(() => directory.delete(recursive: true));
      final standalone = File('${directory.path}/payjoin.sqlite');
      final replacement = File('${directory.path}/encrypted.sqlite');
      final old = v2.DatabaseAtV2(NativeDatabase(standalone));
      try {
        await old.customStatement('PRAGMA user_version = 2');
        await old.customStatement(legacySenderWithFlag, [
          'sender-main',
          0,
          'original-tx',
        ]);
        await old.customStatement(legacySenderWithFlag, [
          'sender-test',
          1,
          'original-tx',
        ]);
        await old.customStatement(legacyReceiverWithFlag, ['receiver-main', 0]);
        await old.customStatement(legacyReceiverWithFlag, ['receiver-test', 1]);
      } finally {
        await old.close();
      }

      final gate = await gateFor(directory);
      final cutover = PayjoinCutover(
        file: replacement,
        standalone: standalone,
        executor: (_) => _executor(replacement.path),
      );
      final lease = await gate.acquire(
        exclusive: true,
        timeout: const Duration(seconds: 2),
      ) as ExclusiveAdmission;
      try {
        final opened = await cutover.participant.prepare(
          lease,
          OwnerOrigin.fresh,
        );
        final owner = (opened as Ok<PreparedOwner, LegacyImportFailure>).value;
        expect(await owner.initializeFresh(), isA<Ok>());
        expect(await owner.close(), isA<Ok>());
      } finally {
        await lease.close();
      }
      await readDestination(
        replacement: replacement,
        standalone: standalone,
        gate: gate,
        read: (store) async {
          final db = store.database;
          expect(
            {
              for (final row in await db.select(db.payjoinSenders).get())
                row.uri: row.network,
            },
            {'sender-main': 'bitcoinMainnet'},
          );
          expect(
            {
              for (final row in await db.select(db.payjoinReceivers).get())
                row.id: row.network,
            },
            {'receiver-main': 'bitcoinMainnet'},
          );
        },
      );
    },
  );

  test('root rows import under the network their flag proves', () async {
    final directory = await Directory.systemTemp.createTemp('payjoin-root-');
    addTearDown(() => directory.delete(recursive: true));
    final rootFile = File('${directory.path}/root.sqlite');
    final standalone = File('${directory.path}/payjoin.sqlite');
    final replacement = File('${directory.path}/encrypted.sqlite');
    final root = v2.DatabaseAtV2(NativeDatabase(rootFile));
    try {
      await root.customStatement('PRAGMA user_version = 16');
      // An empty partition keeps both rows: the wallet is absent from it.
      await _createLegacyWallets(root);
      await root.customStatement(legacySenderWithFlag, [
        'sender-main',
        0,
        'original-tx',
      ]);
      await root.customStatement(legacyReceiverWithFlag, ['receiver-main', 0]);
    } finally {
      await root.close();
    }
    final rootBytes = await rootFile.readAsBytes();

    final gate = await gateFor(directory);
    final warnings = <String>[];
    expect(
      await importRoot(
        rootFile: rootFile,
        standalone: standalone,
        replacement: replacement,
        gate: gate,
        warnings: warnings,
      ),
      isA<Ok<void, LegacyImportFailure>>(),
    );
    expect(warnings, isEmpty);
    await readDestination(
      replacement: replacement,
      standalone: standalone,
      gate: gate,
      read: (store) async {
        final db = store.database;
        final sender = await db.select(db.payjoinSenders).getSingle();
        final receiver = await db.select(db.payjoinReceivers).getSingle();
        expect(sender.network, 'bitcoinMainnet');
        expect(receiver.network, 'bitcoinMainnet');
      },
    );
    expect(await rootFile.readAsBytes(), rootBytes);
  });

  test('an altered root row no longer matches its receipt', () async {
    final directory = await Directory.systemTemp.createTemp('payjoin-root-');
    addTearDown(() => directory.delete(recursive: true));
    final rootFile = File('${directory.path}/root.sqlite');
    final standalone = File('${directory.path}/payjoin.sqlite');
    final replacement = File('${directory.path}/encrypted.sqlite');
    const original = PayjoinLegacySender(
      uri: 'active-sender',
      isTestnet: false,
      protocolState: '[]',
      walletId: 'wallet-1',
      originalPsbt: 'original-psbt',
      originalTransactionId: 'original-tx',
      amountSat: 10000,
      createdAt: 1700000000,
      expireAfterSec: 3600,
      proposalPsbt: null,
      transactionId: null,
      isExpired: false,
      isCompleted: false,
    );
    final root = v2.DatabaseAtV2(NativeDatabase(rootFile));
    try {
      await root.customStatement('PRAGMA user_version = 16');
      // An empty partition keeps the row: `wallet-1` is absent from it.
      await _createLegacyWallets(root);
      await root.customStatement(legacySenderWithFlag, [
        original.uri,
        0,
        original.originalTransactionId,
      ]);
    } finally {
      await root.close();
    }
    // The standalone receipt describes the row as it was published, before
    // the root copy was altered.
    final old = v2.DatabaseAtV2(NativeDatabase(standalone));
    try {
      await old.customStatement('PRAGMA user_version = 2');
      await old.customStatement(
        '''
        INSERT INTO payjoin_migrations
        (name,completed_at,source_schema_version,sender_count,receiver_count,
         verification_digest)
        VALUES ('root-payjoin-v1',1700000000,16,1,0,?)
      ''',
        [
          legacyPayjoinSnapshotDigest(
            const PayjoinLegacySnapshot(
              sourceSchemaVersion: 16,
              senders: [original],
              receivers: [],
            ),
          ),
        ],
      );
    } finally {
      await old.close();
    }
    final altered = sqlite3.open(rootFile.path);
    try {
      altered.execute(
        "UPDATE payjoin_senders SET original_tx_id = 'rewritten-tx'",
      );
    } finally {
      altered.close();
    }
    final rootBytes = await rootFile.readAsBytes();

    final gate = await gateFor(directory);
    final warnings = <String>[];
    final result = await importRoot(
      rootFile: rootFile,
      standalone: standalone,
      replacement: replacement,
      gate: gate,
      warnings: warnings,
    );
    expect(
      result,
      isA<Err<void, LegacyImportFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<LegacyImportVerificationFailed>(),
      ),
    );
    expect(warnings, [
      'storage.cutover.rejected owner=payjoin '
          'reason=root_receipt_digest_mismatch',
    ]);
    expect(await rootFile.readAsBytes(), rootBytes);
  });

  test('two sources overlapping with different rows are refused', () async {
    final directory = await Directory.systemTemp.createTemp('payjoin-root-');
    addTearDown(() => directory.delete(recursive: true));
    final rootFile = File('${directory.path}/root.sqlite');
    final standalone = File('${directory.path}/payjoin.sqlite');
    final replacement = File('${directory.path}/encrypted.sqlite');
    final root = v2.DatabaseAtV2(NativeDatabase(rootFile));
    try {
      await root.customStatement('PRAGMA user_version = 16');
      // An empty partition keeps the overlapping key: it is absent from it.
      await _createLegacyWallets(root);
      await root.customStatement(legacySenderWithFlag, [
        'shared-sender',
        0,
        'root-tx',
      ]);
    } finally {
      await root.close();
    }
    // The same key on the same network, described differently: with no
    // receipt there is no authority to prefer either copy.
    final old = v2.DatabaseAtV2(NativeDatabase(standalone));
    try {
      await old.customStatement('PRAGMA user_version = 2');
      await old.customStatement(legacySenderWithFlag, [
        'shared-sender',
        0,
        'standalone-tx',
      ]);
    } finally {
      await old.close();
    }
    final rootBytes = await rootFile.readAsBytes();

    final gate = await gateFor(directory);
    final warnings = <String>[];
    expect(
      await importRoot(
        rootFile: rootFile,
        standalone: standalone,
        replacement: replacement,
        gate: gate,
        warnings: warnings,
      ),
      isA<Err<void, LegacyImportFailure>>(),
    );
    expect(warnings, [
      'storage.cutover.rejected owner=payjoin reason=root_sender_conflict',
    ]);
    expect(await rootFile.readAsBytes(), rootBytes);
  });

  // One root and one standalone source arrive together: the shared partition
  // is read once from the root and decides every row of either source.
  for (final version in [1, 2]) {
    test(
      'mixed root and v$version standalone keep only proven mainnet sessions',
      () async {
        final directory = await Directory.systemTemp.createTemp('payjoin-mix-');
        addTearDown(() => directory.delete(recursive: true));
        final rootFile = File('${directory.path}/root.sqlite');
        final standalone = File('${directory.path}/payjoin.sqlite');
        final replacement = File('${directory.path}/encrypted.sqlite');

        final root = v2.DatabaseAtV2(NativeDatabase(rootFile));
        try {
          await root.customStatement('PRAGMA user_version = 16');
          await _createLegacyWallets(root, [
            (_admittedWallet, 'bitcoinMainnet', 'zpub-legacy'),
            (_excludedWallet, 'bitcoinTestnet', 'tpub-legacy'),
            (_quarantinedWallet, 'bitcoinTestnet', 'xpub-legacy'),
          ]);
          for (final (uri, flag, wallet) in [
            ('root-admitted', 0, _admittedWallet),
            ('root-absent', 0, _absentWallet),
            ('root-excluded-wallet', 0, _excludedWallet),
            ('root-quarantined-wallet', 0, _quarantinedWallet),
            ('root-testnet-flags', 1, _admittedWallet),
            ('root-unknown-flag', 0, _admittedWallet),
          ]) {
            await root.customStatement(_rootSender, [
              uri,
              flag,
              wallet,
              '$uri-tx',
            ]);
          }
          // A non-text dependency proves nothing about its session.
          await root.customStatement(_rootSender, [
            'root-wrong-wallet',
            0,
            Uint8List.fromList([0, 255]),
            'wrong-tx',
          ]);
          for (final (id, flag, wallet) in [
            ('root-receiver-admitted', 0, _absentWallet),
            ('root-receiver-excluded', 0, _excludedWallet),
            ('root-receiver-quarantined', 0, _quarantinedWallet),
            ('root-receiver-testnet', 1, _admittedWallet),
          ]) {
            await root.customStatement(_rootReceiver, [id, flag, wallet]);
          }
        } finally {
          await root.close();
        }
        // The legacy CHECK forbids a third flag value; corrupting it past the
        // constraint is what leaves the row unprovable.
        final corrupt = sqlite3.open(rootFile.path);
        try {
          corrupt.execute('PRAGMA ignore_check_constraints = ON');
          corrupt.execute(
            "UPDATE payjoin_senders SET is_testnet = 2 "
            "WHERE uri = 'root-unknown-flag'",
          );
        } finally {
          corrupt.close();
        }
        final rootBytes = await rootFile.readAsBytes();

        await _seedMixedStandalone(standalone, version: version);
        final sourceBytes = await standalone.readAsBytes();

        final gate = await gateFor(directory);
        final warnings = <String>[];
        expect(
          await importRoot(
            rootFile: rootFile,
            standalone: standalone,
            replacement: replacement,
            gate: gate,
            warnings: warnings,
          ),
          isA<Ok<void, LegacyImportFailure>>(),
        );
        // Only the unadmitted root rows are reported: two admitted senders
        // out of seven, one admitted receiver out of four.
        expect(warnings, [
          'storage.cutover.root_payjoin_quarantined senders=5 receivers=3',
        ]);

        await readDestination(
          replacement: replacement,
          standalone: standalone,
          gate: gate,
          read: (store) async {
            final db = store.database;
            final senders = {
              for (final row in await db.select(db.payjoinSenders).get())
                row.uri: (row.walletId, row.network),
            };
            expect(senders, {
              'root-admitted': (_admittedWallet, 'bitcoinMainnet'),
              'root-absent': (_absentWallet, 'bitcoinMainnet'),
              'standalone-admitted': (_absentWallet, 'bitcoinMainnet'),
            });
            final receivers = {
              for (final row in await db.select(db.payjoinReceivers).get())
                row.id: (row.walletId, row.network),
            };
            expect(receivers, {
              'root-receiver-admitted': (_absentWallet, 'bitcoinMainnet'),
              'standalone-receiver': (_admittedWallet, 'bitcoinMainnet'),
            });

            // Configuration and protocol state are copied verbatim.
            final policy = await db.select(db.payjoinPolicies).getSingle();
            if (version == 1) {
              expect(policy.receiveEnabled, isFalse);
              expect(policy.sendEnabled, isFalse);
              expect(policy.buyEnabled, isTrue);
              expect(policy.sellEnabled, isTrue);
              expect(policy.minimumAmountSat, 111);
              expect(policy.sessionLifetimeSeconds, 222);
            } else {
              expect(policy.receiveEnabled, isFalse);
              expect(policy.sendEnabled, isFalse);
              expect(policy.buyEnabled, isTrue);
              expect(policy.sellEnabled, isFalse);
              expect(policy.minimumAmountSat, 333);
              expect(policy.sessionLifetimeSeconds, 444);
            }
            final marker = await db.select(db.payjoinMigrations).getSingle();
            expect(marker.name, 'standalone-note');
            expect(marker.sourceSchemaVersion, version);
            expect(marker.verificationDigest, 'standalone-digest');

            expect(
              await hasLegacyImportReceipt(db, 'root-payjoin-quarantine/5s/3r'),
              isA<Ok<bool, LegacyImportFailure>>().having(
                (r) => r.value,
                'value',
                true,
              ),
            );

            // The existing resume path sees admitted sessions only.
            final active = await LocalPayjoinDatasource(db: db)
                .fetchAll(onlyUnfinished: true);
            expect(active.map((session) => session.id).toSet(), {
              'root-admitted',
              'root-absent',
              'standalone-admitted',
              'root-receiver-admitted',
              'standalone-receiver',
            });
          },
        );
        expect(await rootFile.readAsBytes(), rootBytes);
        expect(await standalone.readAsBytes(), sourceBytes);

        // A replay claims the existing receipt and changes nothing.
        final replayWarnings = <String>[];
        expect(
          await importRoot(
            rootFile: rootFile,
            standalone: standalone,
            replacement: replacement,
            gate: gate,
            warnings: replayWarnings,
          ),
          isA<Ok<void, LegacyImportFailure>>(),
        );
        expect(replayWarnings, isEmpty);
      },
    );
  }

  test(
    'an altered filtered root row still fails its published digest',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'payjoin-digest-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final rootFile = File('${directory.path}/root.sqlite');
      final standalone = File('${directory.path}/payjoin.sqlite');
      final replacement = File('${directory.path}/encrypted.sqlite');
      const kept = PayjoinLegacySender(
        uri: 'kept-sender',
        isTestnet: false,
        protocolState: '[]',
        walletId: _admittedWallet,
        originalPsbt: 'root-psbt',
        originalTransactionId: 'kept-sender-tx',
        amountSat: 10000,
        createdAt: 1700000000,
        expireAfterSec: 3600,
        proposalPsbt: null,
        transactionId: null,
        isExpired: false,
        isCompleted: false,
      );
      // Excluded by its own testnet flag, yet part of the published digest.
      const filtered = PayjoinLegacySender(
        uri: 'filtered-sender',
        isTestnet: true,
        protocolState: '[]',
        walletId: _admittedWallet,
        originalPsbt: 'root-psbt',
        originalTransactionId: 'filtered-sender-tx',
        amountSat: 10000,
        createdAt: 1700000000,
        expireAfterSec: 3600,
        proposalPsbt: null,
        transactionId: null,
        isExpired: false,
        isCompleted: false,
      );
      final root = v2.DatabaseAtV2(NativeDatabase(rootFile));
      try {
        await root.customStatement('PRAGMA user_version = 16');
        await _createLegacyWallets(root, [
          (_admittedWallet, 'bitcoinMainnet', 'zpub-legacy'),
        ]);
        for (final (uri, flag) in [
          ('kept-sender', 0),
          ('filtered-sender', 1),
        ]) {
          await root.customStatement(_rootSender, [
            uri,
            flag,
            _admittedWallet,
            '$uri-tx',
          ]);
        }
      } finally {
        await root.close();
      }
      final old = v2.DatabaseAtV2(NativeDatabase(standalone));
      try {
        await old.customStatement('PRAGMA user_version = 2');
        await old.customStatement(
          '''
        INSERT INTO payjoin_migrations
        (name,completed_at,source_schema_version,sender_count,receiver_count,
         verification_digest)
        VALUES ('root-payjoin-v1',1700000000,16,2,0,?)
      ''',
          [
            legacyPayjoinSnapshotDigest(
              const PayjoinLegacySnapshot(
                sourceSchemaVersion: 16,
                senders: [kept, filtered],
                receivers: [],
              ),
            ),
          ],
        );
      } finally {
        await old.close();
      }
      // Tamper with the filtered row only: the total is unchanged.
      final altered = sqlite3.open(rootFile.path);
      try {
        altered.execute(
          "UPDATE payjoin_senders SET original_psbt = 'rewritten' "
          "WHERE uri = 'filtered-sender'",
        );
        expect(
          altered
              .select('SELECT COUNT(*) AS total FROM payjoin_senders')
              .single['total'],
          2,
        );
      } finally {
        altered.close();
      }
      final rootBytes = await rootFile.readAsBytes();

      final gate = await gateFor(directory);
      final warnings = <String>[];
      expect(
        await importRoot(
          rootFile: rootFile,
          standalone: standalone,
          replacement: replacement,
          gate: gate,
          warnings: warnings,
        ),
        isA<Err<void, LegacyImportFailure>>().having(
          (r) => r.failure,
          'failure',
          isA<LegacyImportVerificationFailed>(),
        ),
      );
      expect(warnings, [
        'storage.cutover.rejected owner=payjoin '
            'reason=root_receipt_digest_mismatch',
      ]);
      expect(await rootFile.readAsBytes(), rootBytes);
    },
  );

  // A malformed root row must be excluded exactly like the admitted-row
  // filter excludes it: a field whose runtime type cannot satisfy the
  // historical snapshot makes the row invalid, so the published counts no
  // longer describe the source and the import is rejected instead of throwing
  // out of the cutover. Every snapshot cast is covered on its own, beside an
  // intact mainnet row that would otherwise activate.
  const publishedSender = PayjoinLegacySender(
    uri: 'valid-sender',
    isTestnet: false,
    protocolState: '[]',
    walletId: _absentWallet,
    originalPsbt: 'root-psbt',
    originalTransactionId: 'valid-sender-tx',
    amountSat: 10000,
    createdAt: 1700000000,
    expireAfterSec: 3600,
    proposalPsbt: null,
    transactionId: null,
    isExpired: false,
    isCompleted: false,
  );
  const publishedCorruptSender = PayjoinLegacySender(
    uri: 'corrupt-sender',
    isTestnet: false,
    protocolState: '[]',
    walletId: _absentWallet,
    originalPsbt: 'root-psbt',
    originalTransactionId: 'corrupt-sender-tx',
    amountSat: 10000,
    createdAt: 1700000000,
    expireAfterSec: 3600,
    proposalPsbt: null,
    transactionId: null,
    isExpired: false,
    isCompleted: false,
  );
  final publishedReceiver = PayjoinLegacyReceiver(
    id: 'valid-receiver',
    address: 'address-fixture',
    isTestnet: false,
    protocolState: '[]',
    walletId: _absentWallet,
    payjoinUri: 'receiver-uri',
    maximumFeeRateSatPerVbyte: BigInt.one,
    createdAt: 1700000001,
    expireAfterSec: 3600,
    originalTransaction: null,
    originalTransactionId: null,
    amountSat: null,
    proposalPsbt: null,
    transactionId: null,
    isExpired: false,
    isCompleted: false,
  );
  final publishedCorruptReceiver = PayjoinLegacyReceiver(
    id: 'corrupt-receiver',
    address: 'address-fixture',
    isTestnet: false,
    protocolState: '[]',
    walletId: _absentWallet,
    payjoinUri: 'receiver-uri',
    maximumFeeRateSatPerVbyte: BigInt.one,
    createdAt: 1700000001,
    expireAfterSec: 3600,
    originalTransaction: null,
    originalTransactionId: null,
    amountSat: null,
    proposalPsbt: null,
    transactionId: null,
    isExpired: false,
    isCompleted: false,
  );
  const validSenderRow = <String, Object?>{
    'uri': 'valid-sender',
    'is_testnet': 0,
    'sender': '[]',
    'wallet_id': _absentWallet,
    'original_psbt': 'root-psbt',
    'original_tx_id': 'valid-sender-tx',
    'amount_sat': 10000,
    'created_at': 1700000000,
    'expire_after_sec': 3600,
    'proposal_psbt': null,
    'tx_id': null,
    'is_expired': 0,
    'is_completed': 0,
    'is_aborted': 0,
  };
  const validReceiverRow = <String, Object?>{
    'id': 'valid-receiver',
    'address': 'address-fixture',
    'is_testnet': 0,
    'receiver': '[]',
    'wallet_id': _absentWallet,
    'pj_uri': 'receiver-uri',
    'max_fee_rate_sat_per_vb': 1,
    'created_at': 1700000001,
    'expire_after_sec': 3600,
    'original_tx_bytes': null,
    'original_tx_id': null,
    'amount_sat': null,
    'proposal_psbt': null,
    'tx_id': null,
    'is_expired': 0,
    'is_completed': 0,
    'is_aborted': 0,
    'is_trade': 0,
  };

  for (final (table, field) in [
    for (final field in [
      'uri',
      'wallet_id',
      'expire_after_sec',
      'sender',
      'original_psbt',
      'original_tx_id',
      'amount_sat',
      'created_at',
      'proposal_psbt',
      'tx_id',
    ])
      ('payjoin_senders', field),
    for (final field in [
      'id',
      'wallet_id',
      'expire_after_sec',
      'address',
      'receiver',
      'pj_uri',
      'max_fee_rate_sat_per_vb',
      'created_at',
      'original_tx_id',
      'amount_sat',
      'proposal_psbt',
      'tx_id',
      'original_tx_bytes',
    ])
      ('payjoin_receivers', field),
  ]) {
    test(
      'a marked root with a wrong-type $field in $table is rejected',
      () async {
        final senders = table == 'payjoin_senders';
        // SQLite affinity keeps a blob in a TEXT column and a non-numeric
        // text in an INTEGER or BLOB column, which is how one stored value
        // reaches the projection with a runtime type its cast cannot use.
        final wrong = switch (field) {
          'expire_after_sec' ||
          'created_at' ||
          'amount_sat' ||
          'max_fee_rate_sat_per_vb' ||
          'original_tx_bytes' => 'soon',
          _ => Uint8List.fromList([0, 255]),
        };
        final corrupt = <String, Object?>{
          ...senders ? validSenderRow : validReceiverRow,
          if (senders) 'uri': 'corrupt-sender' else 'id': 'corrupt-receiver',
          field: wrong,
        };
        final directory = await Directory.systemTemp.createTemp(
          'payjoin-types-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final rootFile = File('${directory.path}/root.sqlite');
        final standalone = File('${directory.path}/payjoin.sqlite');
        final replacement = File('${directory.path}/encrypted.sqlite');
        final root = v2.DatabaseAtV2(NativeDatabase(rootFile));
        try {
          await root.customStatement('PRAGMA user_version = 16');
          // An empty partition keeps the wallet-absent rows admitted.
          await _createLegacyWallets(root);
          await _insertLegacyRow(root, 'payjoin_senders', validSenderRow);
          await _insertLegacyRow(root, 'payjoin_receivers', validReceiverRow);
          await _insertLegacyRow(root, table, corrupt);
        } finally {
          await root.close();
        }
        final publishedSenders = [
          publishedSender,
          if (senders) publishedCorruptSender,
        ];
        final publishedReceivers = [
          publishedReceiver,
          if (!senders) publishedCorruptReceiver,
        ];
        final old = v2.DatabaseAtV2(NativeDatabase(standalone));
        try {
          await old.customStatement('PRAGMA user_version = 2');
          await old.customStatement(
            '''
            INSERT INTO payjoin_migrations
            (name,completed_at,source_schema_version,sender_count,
             receiver_count,verification_digest)
            VALUES ('root-payjoin-v1',1700000000,16,?,?,?)
          ''',
            [
              publishedSenders.length,
              publishedReceivers.length,
              legacyPayjoinSnapshotDigest(
                PayjoinLegacySnapshot(
                  sourceSchemaVersion: 16,
                  senders: publishedSenders,
                  receivers: publishedReceivers,
                ),
              ),
            ],
          );
        } finally {
          await old.close();
        }
        final rootBytes = await rootFile.readAsBytes();

        final gate = await gateFor(directory);
        final warnings = <String>[];
        final result = await importRoot(
          rootFile: rootFile,
          standalone: standalone,
          replacement: replacement,
          gate: gate,
          warnings: warnings,
        );
        expect(
          result,
          isA<Err<void, LegacyImportFailure>>().having(
            (r) => r.failure,
            'failure',
            isA<LegacyImportVerificationFailed>(),
          ),
        );
        expect(warnings, [
          'storage.cutover.rejected owner=payjoin '
              'reason=root_receipt_count_mismatch',
        ]);
        expect(await rootFile.readAsBytes(), rootBytes);
        // The rejection committed nothing: neither the intact mainnet rows
        // nor the published marker reached the destination.
        final claim = sqlite3.open(replacement.path);
        try {
          expect(
            claim.select(
              "SELECT id FROM legacy_import_receipts "
              "WHERE id = 'split-v1/payjoin'",
            ),
            isEmpty,
          );
          expect(
            claim
                .select('SELECT COUNT(*) AS total FROM payjoin_senders')
                .single['total'],
            0,
          );
          expect(
            claim
                .select('SELECT COUNT(*) AS total FROM payjoin_receivers')
                .single['total'],
            0,
          );
          expect(claim.select('SELECT name FROM payjoin_migrations'), isEmpty);
        } finally {
          claim.close();
        }
      },
    );
  }

  test('a root without readable wallets is never partly imported', () async {
    final directory = await Directory.systemTemp.createTemp('payjoin-parts-');
    addTearDown(() => directory.delete(recursive: true));
    final rootFile = File('${directory.path}/root.sqlite');
    final standalone = File('${directory.path}/payjoin.sqlite');
    final replacement = File('${directory.path}/encrypted.sqlite');
    // A root whose wallet table is missing cannot prove anything about its
    // rows, and a missing table is not a licence to import them anyway.
    final root = v2.DatabaseAtV2(NativeDatabase(rootFile));
    try {
      await root.customStatement('PRAGMA user_version = 16');
      await root.customStatement(legacySenderWithFlag, [
        'sender-main',
        0,
        'original-tx',
      ]);
    } finally {
      await root.close();
    }
    final rootBytes = await rootFile.readAsBytes();

    final gate = await gateFor(directory);
    final warnings = <String>[];
    expect(
      await importRoot(
        rootFile: rootFile,
        standalone: standalone,
        replacement: replacement,
        gate: gate,
        warnings: warnings,
      ),
      isA<Err<void, LegacyImportFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<LegacyImportVerificationFailed>(),
      ),
    );
    expect(warnings, [
      'storage.cutover.rejected owner=payjoin '
          'reason=root_wallet_partition_unreadable',
    ]);
    expect(await rootFile.readAsBytes(), rootBytes);
    // The rejection committed nothing: no root claim and no row survived, so
    // the same import can be retried once the wallet table is readable.
    final claim = sqlite3.open(replacement.path);
    try {
      expect(
        claim.select(
          "SELECT id FROM legacy_import_receipts WHERE id = 'split-v1/payjoin'",
        ),
        isEmpty,
      );
      expect(
        claim
            .select('SELECT COUNT(*) AS total FROM payjoin_senders')
            .single['total'],
        0,
      );
    } finally {
      claim.close();
    }
  });

  for (var added = 0; added <= 4; added++) {
    // Both legacy switch values must be projected, without growing the matrix.
    final legacyEnabled = added.isEven;
    final legacyUpdates = added >= 2 ? [false, true] : [false];
    for (final appliedUpdate in legacyUpdates) {
      test(
        'imports a v1 standalone with $added of 4 v2 columns'
        '${appliedUpdate ? ' after the legacy update' : ' before the legacy update'}',
        () async {
          final directory = await Directory.systemTemp.createTemp(
            'payjoin-v1-',
          );
          addTearDown(() => directory.delete(recursive: true));
          final standalone = await _seedV1Standalone(
            directory,
            addedColumns: added,
            legacyEnabled: legacyEnabled,
            appliedLegacyUpdate: appliedUpdate,
          );
          final replacement = File('${directory.path}/encrypted.sqlite');
          final sourceBytes = await standalone.readAsBytes();
          final gate = await gateFor(directory);

          await _initializeFromStandalone(
            replacement: replacement,
            standalone: standalone,
            gate: gate,
          );
          await readDestination(
            replacement: replacement,
            standalone: standalone,
            gate: gate,
            read: (store) async {
              final db = store.database;
              // The v1 fixture's sender is testnet-flagged: its own evidence
              // excludes it, whatever the partition would say.
              expect(await db.select(db.payjoinSenders).get(), isEmpty);

              final receiver = await db.select(db.payjoinReceivers).getSingle();
              expect(receiver.network, 'bitcoinMainnet');
              expect(receiver.id, _standaloneReceiverId);
              expect(receiver.address, _standaloneReceiverAddress);
              expect(receiver.originalTxBytes, orderedEquals([1, 2, 3]));
              // v1 had no exchange marker, so a receiver is never a trade,
              // even when the column was already added.
              expect(receiver.isTrade, isFalse);

              final policy = await db.select(db.payjoinPolicies).getSingle();
              // The single v1 switch gated both receiving and sending; the
              // exchange switches start on.
              expect(policy.receiveEnabled, legacyEnabled);
              expect(policy.sendEnabled, legacyEnabled);
              expect(policy.buyEnabled, isTrue);
              expect(policy.sellEnabled, isTrue);
              expect(policy.minimumAmountSat, _standaloneMinimumAmount);
              expect(policy.sessionLifetimeSeconds, _standaloneLifetime);
              for (final receipt in [
                'fresh-v1/payjoin',
                'standalone-v1/payjoin/imported',
              ]) {
                expect(
                  await hasLegacyImportReceipt(db, receipt),
                  isA<Ok<bool, LegacyImportFailure>>().having(
                    (r) => r.value,
                    'value',
                    true,
                  ),
                );
              }
              expect(
                await ownerReadiness(db, 'payjoin', standalone: true),
                isA<Ok<OwnerReadiness, LegacyImportFailure>>().having(
                  (r) => r.value,
                  'readiness',
                  OwnerReadiness.initialized,
                ),
              );
            },
          );
          expect(await standalone.readAsBytes(), sourceBytes);
        },
      );
    }
  }

  test('imports a v2 standalone with its stored switches', () async {
    final directory = await Directory.systemTemp.createTemp('payjoin-v2-');
    addTearDown(() => directory.delete(recursive: true));
    final standalone = File('${directory.path}/payjoin.sqlite');
    final replacement = File('${directory.path}/encrypted.sqlite');
    final old = v2.DatabaseAtV2(NativeDatabase(standalone));
    try {
      await old.customStatement('PRAGMA user_version = 2');
      await old
          .into(old.payjoinSenders)
          .insert(
            const v2.PayjoinSendersData(
              uri: _standaloneSenderUri,
              isTestnet: 1,
              sender: 'v1-sender-state',
              walletId: 'v1-wallet',
              originalPsbt: 'v1-original-psbt',
              originalTxId: _standaloneSenderTxId,
              amountSat: 21000,
              createdAt: 1700000100,
              expireAfterSec: 1800,
              proposalPsbt: _standaloneSenderProposal,
              txId: 'v1-proposal-tx-id',
              isExpired: 0,
              isCompleted: 0,
              isAborted: 0,
            ),
          );
      await old
          .into(old.payjoinReceivers)
          .insert(
            v2.PayjoinReceiversData(
              id: _standaloneReceiverId,
              address: _standaloneReceiverAddress,
              isTestnet: 0,
              receiver: '[]',
              walletId: 'v1-wallet',
              pjUri: 'bitcoin:v1-receiver?pj=https://payjo.in/v1',
              maxFeeRateSatPerVb: 17,
              createdAt: 1700000001,
              expireAfterSec: 1800,
              originalTxBytes: Uint8List.fromList([1, 2, 3]),
              isExpired: 0,
              isCompleted: 0,
              isAborted: 0,
              isTrade: 1,
            ),
          );
      // Every switch differs from its v1 projection, so a cutover that read
      // this file as v1 would fail here.
      await old
          .into(old.payjoinPolicies)
          .insert(
            const v2.PayjoinPoliciesData(
              id: 1,
              enabled: 0,
              sendEnabled: 1,
              buyEnabled: 0,
              sellEnabled: 0,
              minimumAmountSat: _standaloneMinimumAmount,
              sessionLifetimeSeconds: _standaloneLifetime,
            ),
          );
    } finally {
      await old.close();
    }
    final sourceBytes = await standalone.readAsBytes();
    final gate = await gateFor(directory);

    await _initializeFromStandalone(
      replacement: replacement,
      standalone: standalone,
      gate: gate,
    );
    await readDestination(
      replacement: replacement,
      standalone: standalone,
      gate: gate,
      read: (store) async {
        final db = store.database;
        // The fixture sender is testnet-flagged, so it never activates.
        expect(await db.select(db.payjoinSenders).get(), isEmpty);
        final receiver = await db.select(db.payjoinReceivers).getSingle();
        expect(receiver.isTrade, isTrue);
        final policy = await db.select(db.payjoinPolicies).getSingle();
        expect(policy.receiveEnabled, isFalse);
        expect(policy.sendEnabled, isTrue);
        expect(policy.buyEnabled, isFalse);
        expect(policy.sellEnabled, isFalse);
        expect(policy.minimumAmountSat, _standaloneMinimumAmount);
        expect(policy.sessionLifetimeSeconds, _standaloneLifetime);
      },
    );
    expect(await standalone.readAsBytes(), sourceBytes);
  });
}

const _standaloneSenderUri = 'v1-sender';
const _standaloneSenderTxId = 'v1-original-tx';
const _standaloneSenderProposal = 'v1-proposal-psbt';
const _standaloneReceiverId = 'v1-receiver';
const _standaloneReceiverAddress = 'v1-address';
const _standaloneMinimumAmount = 12345;
const _standaloneLifetime = 3600;

/// Seeds a published v1 standalone file and adds the first [addedColumns] of
/// the four columns drift's v1-to-v2 step adds, in that order, as a crash can
/// leave them. Contradicting values make the v1 projection observable: a
/// cutover reading the v2 shape would import them instead.
Future<File> _seedV1Standalone(
  Directory directory, {
  required int addedColumns,
  required bool legacyEnabled,
  required bool appliedLegacyUpdate,
}) async {
  final file = File('${directory.path}/payjoin.sqlite');
  final old = v1.DatabaseAtV1(NativeDatabase(file));
  try {
    await old.customStatement('PRAGMA user_version = 1');
    await old
        .into(old.payjoinSenders)
        .insert(
          const v1.PayjoinSendersData(
            uri: _standaloneSenderUri,
            isTestnet: 1,
            sender: 'v1-sender-state',
            walletId: 'v1-wallet',
            originalPsbt: 'v1-original-psbt',
            originalTxId: _standaloneSenderTxId,
            amountSat: 21000,
            createdAt: 1700000100,
            expireAfterSec: 1800,
            proposalPsbt: _standaloneSenderProposal,
            txId: 'v1-proposal-tx-id',
            isExpired: 0,
            isCompleted: 0,
            isAborted: 0,
          ),
        );
    await old
        .into(old.payjoinReceivers)
        .insert(
          v1.PayjoinReceiversData(
            id: _standaloneReceiverId,
            address: _standaloneReceiverAddress,
            isTestnet: 0,
            receiver: '[]',
            walletId: 'v1-wallet',
            pjUri: 'bitcoin:v1-receiver?pj=https://payjo.in/v1',
            maxFeeRateSatPerVb: 17,
            createdAt: 1700000001,
            expireAfterSec: 1800,
            originalTxBytes: Uint8List.fromList([1, 2, 3]),
            isExpired: 0,
            isCompleted: 0,
            isAborted: 0,
          ),
        );
    await old
        .into(old.payjoinPolicies)
        .insert(
          v1.PayjoinPoliciesData(
            id: 1,
            enabled: legacyEnabled ? 1 : 0,
            minimumAmountSat: _standaloneMinimumAmount,
            sessionLifetimeSeconds: _standaloneLifetime,
          ),
        );
  } finally {
    await old.close();
  }

  const addedColumnDdl = [
    'ALTER TABLE payjoin_receivers ADD COLUMN is_trade INTEGER NOT NULL '
        'DEFAULT 0 CHECK (is_trade IN (0, 1))',
    'ALTER TABLE payjoin_policies ADD COLUMN send_enabled INTEGER NOT NULL '
        'DEFAULT 0 CHECK (send_enabled IN (0, 1))',
    'ALTER TABLE payjoin_policies ADD COLUMN buy_enabled INTEGER NOT NULL '
        'DEFAULT 1 CHECK (buy_enabled IN (0, 1))',
    'ALTER TABLE payjoin_policies ADD COLUMN sell_enabled INTEGER NOT NULL '
        'DEFAULT 1 CHECK (sell_enabled IN (0, 1))',
  ];
  if (appliedLegacyUpdate && addedColumns < 2) {
    throw ArgumentError('The legacy update needs send_enabled');
  }
  final raw = sqlite3.open(file.path);
  try {
    for (var i = 0; i < addedColumns; i++) {
      raw.execute(addedColumnDdl[i]);
    }
    // The fixture must be the partial shape the matrix names, not a file that
    // silently carries all or none of the columns.
    expect(
      [
        for (final row in raw.select('PRAGMA table_info(payjoin_policies)'))
          row['name'] as String,
      ].where((name) => name.endsWith('_enabled')),
      [
        'send_enabled',
        'buy_enabled',
        'sell_enabled',
      ].take((addedColumns - 1).clamp(0, 3).toInt()),
    );
    expect(
      [
        for (final row in raw.select('PRAGMA table_info(payjoin_receivers)'))
          row['name'] as String,
      ].contains('is_trade'),
      addedColumns >= 1,
    );
    if (addedColumns >= 1) {
      raw.execute('UPDATE payjoin_receivers SET is_trade = 1');
    }
    if (addedColumns >= 2) {
      // The opposite of what the v1 projection must produce.
      raw.execute(
        'UPDATE payjoin_policies SET send_enabled = ${legacyEnabled ? 0 : 1}',
      );
    }
    if (addedColumns >= 3) {
      raw.execute('UPDATE payjoin_policies SET buy_enabled = 0');
    }
    if (addedColumns >= 4) {
      raw.execute('UPDATE payjoin_policies SET sell_enabled = 0');
    }
    if (appliedLegacyUpdate) {
      raw.execute('UPDATE payjoin_policies SET send_enabled = enabled');
    }
    if (addedColumns >= 2) {
      final policy = raw
          .select(
            'SELECT enabled,send_enabled'
            '${addedColumns >= 3 ? ',buy_enabled' : ''}'
            '${addedColumns >= 4 ? ',sell_enabled' : ''} '
            'FROM payjoin_policies',
          )
          .single;
      expect(policy['enabled'], legacyEnabled ? 1 : 0);
      expect(
        policy['send_enabled'],
        appliedLegacyUpdate ? policy['enabled'] : (legacyEnabled ? 0 : 1),
      );
      if (addedColumns >= 3) expect(policy['buy_enabled'], 0);
      if (addedColumns >= 4) expect(policy['sell_enabled'], 0);
    }
  } finally {
    raw.close();
  }
  return file;
}

/// Seeds a published standalone file at [version] with one session of every
/// disposition: an independently proven mainnet row whose wallet is absent
/// from the root, one attributed to an excluded wallet, one testnet-flagged and
/// one whose flag the source cannot prove.
Future<void> _seedMixedStandalone(File file, {required int version}) async {
  final schema = version == 1
      ? v1.DatabaseAtV1(NativeDatabase(file))
      : v2.DatabaseAtV2(NativeDatabase(file));
  try {
    await schema.customStatement('PRAGMA user_version = $version');
    await schema.customSelect('SELECT 1 FROM payjoin_senders').get();
  } finally {
    await schema.close();
  }
  final raw = sqlite3.open(file.path);
  try {
    // A value outside the legacy CHECK is the only way the source can say its
    // flag is unreadable.
    raw.execute('PRAGMA ignore_check_constraints = ON');
    for (final (uri, flag, wallet) in [
      ('standalone-admitted', 0, _absentWallet),
      ('standalone-excluded-wallet', 0, _excludedWallet),
      ('standalone-testnet', 1, _admittedWallet),
      ('standalone-unknown-flag', 2, _admittedWallet),
    ]) {
      raw.execute(
        'INSERT INTO payjoin_senders '
        '(uri,is_testnet,sender,wallet_id,original_psbt,original_tx_id,'
        'amount_sat,created_at,expire_after_sec,proposal_psbt,tx_id,'
        'is_expired,is_completed,is_aborted) '
        "VALUES (?,?,'[]',?,'standalone-psbt',?,10000,1700000100,3600,"
        'NULL,NULL,0,0,0)',
        [uri, flag, wallet, '$uri-tx'],
      );
    }
    for (final (id, flag, wallet) in [
      ('standalone-receiver', 0, _admittedWallet),
      ('standalone-receiver-excluded', 0, _excludedWallet),
    ]) {
      raw.execute(
        'INSERT INTO payjoin_receivers '
        '(id,address,is_testnet,receiver,wallet_id,pj_uri,'
        'max_fee_rate_sat_per_vb,created_at,expire_after_sec,'
        'original_tx_bytes,original_tx_id,amount_sat,proposal_psbt,tx_id,'
        'is_expired,is_completed,is_aborted${version == 1 ? '' : ',is_trade'}) '
        "VALUES (?,'address-fixture',?,'[]',?,'receiver-uri',1,"
        '1700000001,3600,NULL,NULL,NULL,NULL,NULL,0,0,0'
        '${version == 1 ? '' : ',0'})',
        [id, flag, wallet],
      );
    }
    if (version == 1) {
      raw.execute(
        'INSERT INTO payjoin_policies '
        '(id,enabled,minimum_amount_sat,session_lifetime_seconds) '
        'VALUES (1,0,111,222)',
      );
    } else {
      raw.execute(
        'INSERT INTO payjoin_policies '
        '(id,enabled,send_enabled,buy_enabled,sell_enabled,minimum_amount_sat,'
        'session_lifetime_seconds) VALUES (1,0,0,1,0,333,444)',
      );
    }
    raw.execute(
      'INSERT INTO payjoin_migrations '
      '(name,completed_at,source_schema_version,sender_count,receiver_count,'
      'verification_digest) '
      "VALUES ('standalone-note',1700000002,$version,0,0,'standalone-digest')",
    );
  } finally {
    raw.close();
  }
}

Future<void> _initializeFromStandalone({
  required File replacement,
  required File standalone,
  required NativeFileGate gate,
}) async {
  final cutover = PayjoinCutover(
    file: replacement,
    standalone: standalone,
    executor: (_) => _executor(replacement.path),
  );
  final lease = await gate.acquire(
    exclusive: true,
    timeout: const Duration(seconds: 2),
  ) as ExclusiveAdmission;
  try {
    final opened = await cutover.participant.prepare(lease, OwnerOrigin.fresh);
    final owner = (opened as Ok<PreparedOwner, LegacyImportFailure>).value;
    expect(
      await owner.initializeFresh(),
      isA<Ok<void, LegacyImportFailure>>(),
      reason: 'the import verifies its own projection',
    );
    expect(
      await owner.receipt(),
      isA<Ok<OwnerReadiness, LegacyImportFailure>>().having(
        (r) => r.value,
        'readiness',
        OwnerReadiness.initialized,
      ),
    );
    expect(await owner.close(), isA<Ok<void, LegacyImportFailure>>());
  } finally {
    await lease.close();
  }
}

Future<Result<QueryExecutor, LegacyImportFailure>> Function() _executor(
  String path,
) =>
    () async => Ok(NativeDatabase(File(path)));
