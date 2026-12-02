import 'dart:io';

import 'package:drift/drift.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:legacy_storage/owner_database.dart';
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart' show Database, ResultSet, Row;

import 'payjoin_database.dart';
import 'payjoin_migration.dart';
import 'payjoin_policy_store.dart';
import '../domain/payjoin_ports.dart';

/// The historical sources only carry the boolean identity of the published
/// standalone file and of the legacy root database. [networkFromLegacy] turns
/// it into the persisted network code of the unified store, with no default:
/// a value that is neither 0 nor 1 projects NULL and the NOT NULL column
/// rejects the copy.
String get _networkFromLegacy {
  final mainnet = BitcoinNetwork.mainnet.persistenceCode;
  final testnet = BitcoinNetwork.testnet.persistenceCode;
  return "CASE is_testnet WHEN 0 THEN '$mainnet' WHEN 1 THEN '$testnet' END";
}

// The published standalone and root columns, in their historical order.
const _legacySendColumns =
    'uri,is_testnet,sender,wallet_id,original_psbt,original_tx_id,'
    'amount_sat,created_at,expire_after_sec,proposal_psbt,tx_id,is_expired,'
    'is_completed';
const _legacyReceiveColumns =
    'id,address,is_testnet,receiver,wallet_id,pj_uri,max_fee_rate_sat_per_vb,'
    'created_at,expire_after_sec,original_tx_bytes,original_tx_id,amount_sat,'
    'proposal_psbt,tx_id,is_expired,is_completed';

// The unified store's columns. The network code replaces the boolean flag and
// is part of each session's primary key.
const _sendColumns =
    'network,uri,sender,wallet_id,original_psbt,original_tx_id,amount_sat,'
    'created_at,expire_after_sec,proposal_psbt,tx_id,is_expired,is_completed,'
    'is_aborted,has_network_evidence';
const _receiveColumns =
    'network,id,address,receiver,wallet_id,pj_uri,max_fee_rate_sat_per_vb,'
    'created_at,expire_after_sec,original_tx_bytes,original_tx_id,amount_sat,'
    'proposal_psbt,tx_id,is_expired,is_completed,is_aborted,is_trade';
const _unfinished = 'is_expired = 0 AND is_completed = 0';
const _policies =
    'id,enabled,send_enabled,buy_enabled,sell_enabled,minimum_amount_sat,'
    'session_lifetime_seconds';

/// The unified payjoin file's owner configuration. One store serves every
/// network; the trusted executor is keyed in the worker by the host without
/// exposing any keys to Payjoin.
final class PayjoinCutover {
  final File file;
  final File standalone;
  final void Function(String message)? warning;
  final Future<Result<QueryExecutor, LegacyImportFailure>> Function() Function(
    bool existing,
  )
  executor;

  const PayjoinCutover({
    required this.file,
    required this.standalone,
    required this.executor,
    this.warning,
  });

  String get ownerId => 'payjoin';

  static int get schema => PayjoinDatabase.schema;

  LegacyImportParticipant get participant => ProjectedOwner(
    ownerId: ownerId,
    file: file,
    tables: const <OwnerTableCopy>[],
    open: _open,
    standalone: true,
    onRejected: _warnRejected,
    complete: (root, destination) => importStandaloneSource(
      standalone,
      destination,
      ownerId,
      (source) => _complete(root, source, destination, this),
      onRejected: _warnRejected,
    ),
  );

  void _warnRejected(String reason) =>
      warning?.call('storage.cutover.rejected owner=$ownerId reason=$reason');

  bool _reject(String reason) {
    _warnRejected(reason);
    return false;
  }

  Future<Result<OwnerDatabase<PayjoinDatabase>, LegacyImportFailure>> open(
    RuntimeAdmission admission,
  ) async {
    final opened = await _open(admission, existing: true);
    if (opened case Ok(:final value)) {
      final readiness = await ownerReadiness(
        value.database,
        ownerId,
        standalone: true,
      );
      if (readiness case Ok(
        value: OwnerReadiness.imported || OwnerReadiness.initialized,
      )) {
        return opened;
      }
      await value.handle.close();
      if (readiness case Err(:final failure)) return Err(failure);
      return const Err(LegacyImportDeferred());
    }
    return opened;
  }

  Future<Result<OwnerDatabase<PayjoinDatabase>, LegacyImportFailure>> _open(
    LifecycleAdmission admission, {
    required bool existing,
  }) => OwnerDatabase.open(
    admission: admission,
    openExecutor: executor(existing),
    create: PayjoinDatabase.fromExecutor,
  );
}

Future<bool> _complete(
  Database? root,
  Database? standalone,
  PayjoinDatabase destination,
  PayjoinCutover cutover,
) async {
  if (standalone != null) {
    // Only the published standalone schemas are import sources. The pending
    // v3 revision is this owner store's own network-qualified shape, so an
    // intermediate development file at v3 is not a compatibility target.
    final version = standalone.userVersion;
    if (version != 1 && version != 2) {
      return cutover._reject('standalone_schema_unsupported');
    }
    // v1 never stored the exchange buy/trade marker and gated sending with
    // the single receive switch.
    final trade = version == 1 ? '0' : 'is_trade';
    final policies = version == 1
        ? 'id,enabled,enabled,1,1,minimum_amount_sat,session_lifetime_seconds'
        : _policies;
    for (final table in [
      OwnerTableCopy(
        'payjoin_senders',
        _sendColumns,
        orderBy: 'network,uri',
        sourceQuery:
            'SELECT $_networkFromLegacy, '
            'uri,sender,wallet_id,original_psbt,original_tx_id,amount_sat,'
            'created_at,expire_after_sec,proposal_psbt,tx_id,is_expired,'
            'is_completed,is_aborted,($_unfinished AND is_aborted = 0) '
            'FROM payjoin_senders '
            'ORDER BY $_networkFromLegacy, uri',
      ),
      OwnerTableCopy(
        'payjoin_receivers',
        _receiveColumns,
        orderBy: 'network,id',
        sourceQuery:
            'SELECT $_networkFromLegacy, '
            'id,address,receiver,wallet_id,pj_uri,max_fee_rate_sat_per_vb,'
            'created_at,expire_after_sec,original_tx_bytes,original_tx_id,'
            'amount_sat,proposal_psbt,tx_id,is_expired,is_completed,'
            'is_aborted,$trade '
            'FROM payjoin_receivers '
            'ORDER BY $_networkFromLegacy, id',
      ),
      OwnerTableCopy(
        'payjoin_policies',
        _policies,
        orderBy: 'id',
        sourceQuery: 'SELECT $policies FROM payjoin_policies ORDER BY id',
      ),
      const OwnerTableCopy(
        'payjoin_migrations',
        'name,completed_at,source_schema_version,sender_count,receiver_count,'
            'verification_digest',
        orderBy: 'name',
      ),
    ]) {
      if (!await table.copyAndVerify(standalone, destination)) {
        return cutover._reject('standalone_projection_mismatch');
      }
    }
  }

  if (root != null && !await _reconcileRoot(root, destination, cutover)) {
    return false;
  }
  final policies = await destination.select(destination.payjoinPolicies).get();
  if (policies.isEmpty) {
    await PayjoinPolicyStore(destination).ensureDefaults();
  }
  final policy = await destination.select(destination.payjoinPolicies).get();
  return (policy.length == 1 && policy.single.id == 1) ||
      cutover._reject('invalid_policy');
}

Future<bool> _reconcileRoot(
  Database root,
  PayjoinDatabase destination,
  PayjoinCutover cutover,
) async {
  final marker = await (destination.select(
    destination.payjoinMigrations,
  )..where((row) => row.name.equals('root-payjoin-v1'))).getSingleOrNull();
  if (marker == null) {
    // With no prior receipt there is no authoritative interpretation of a
    // conflicting row. Merge disjoint keys and accept an existing key only
    // when its complete projected values match.
    final rootSenders = root.select(
      'SELECT $_networkFromLegacy, '
      'uri,sender,wallet_id,original_psbt,original_tx_id,amount_sat,'
      'created_at,expire_after_sec,proposal_psbt,tx_id,is_expired,'
      'is_completed,0,($_unfinished) FROM payjoin_senders '
      'ORDER BY $_networkFromLegacy, uri',
    );
    final senders = _validRootRows(rootSenders, 'uri');
    final skippedSenders = rootSenders.length - senders.length;
    if (!await _mergeRootRows(
      destination,
      'payjoin_senders',
      _sendColumns,
      senders,
    )) {
      return cutover._reject('root_sender_conflict');
    }
    final rootReceivers = root.select(
      'SELECT $_networkFromLegacy, '
      'id,address,receiver,wallet_id,pj_uri,max_fee_rate_sat_per_vb,'
      'created_at,expire_after_sec,original_tx_bytes,original_tx_id,'
      'amount_sat,proposal_psbt,tx_id,is_expired,is_completed,0,0 '
      'FROM payjoin_receivers '
      'ORDER BY $_networkFromLegacy, id',
    );
    final receivers = _validRootRows(rootReceivers, 'id');
    final skippedReceivers = rootReceivers.length - receivers.length;
    if (!await _mergeRootRows(
      destination,
      'payjoin_receivers',
      _receiveColumns,
      receivers,
    )) {
      return cutover._reject('root_receiver_conflict');
    }
    if (skippedSenders != 0 || skippedReceivers != 0) {
      await destination.customStatement(
        'INSERT INTO legacy_import_receipts (id) VALUES (?)',
        ['root-payjoin-quarantine/${skippedSenders}s/${skippedReceivers}r'],
      );
      cutover.warning?.call(
        'storage.cutover.root_payjoin_quarantined '
        'senders=$skippedSenders receivers=$skippedReceivers',
      );
    }
    return true;
  }

  // The published receipt was computed after quarantine, on the historical
  // boolean identity the root database still carries. Verify exactly that
  // subset before trusting the standalone file as the runtime's authority.
  final senders = _validRootRows(
    root.select('SELECT $_legacySendColumns FROM payjoin_senders ORDER BY uri'),
    'uri',
  );
  final receivers = _validRootRows(
    root.select(
      'SELECT $_legacyReceiveColumns FROM payjoin_receivers ORDER BY id',
    ),
    'id',
  );
  if (senders.length != marker.senderCount ||
      receivers.length != marker.receiverCount) {
    return cutover._reject('root_receipt_count_mismatch');
  }
  final snapshot = PayjoinLegacySnapshot(
    sourceSchemaVersion: root.userVersion,
    senders: [
      for (final row in senders)
        PayjoinLegacySender(
          uri: row['uri'] as String,
          isTestnet: row['is_testnet'] == 1,
          protocolState: row['sender'] as String,
          walletId: row['wallet_id'] as String,
          originalPsbt: row['original_psbt'] as String,
          originalTransactionId: row['original_tx_id'] as String,
          amountSat: row['amount_sat'] as int,
          createdAt: row['created_at'] as int,
          expireAfterSec: row['expire_after_sec'] as int,
          proposalPsbt: row['proposal_psbt'] as String?,
          transactionId: row['tx_id'] as String?,
          isExpired: row['is_expired'] == 1,
          isCompleted: row['is_completed'] == 1,
        ),
    ],
    receivers: [
      for (final row in receivers)
        PayjoinLegacyReceiver(
          id: row['id'] as String,
          address: row['address'] as String,
          isTestnet: row['is_testnet'] == 1,
          protocolState: row['receiver'] as String,
          walletId: row['wallet_id'] as String,
          payjoinUri: row['pj_uri'] as String,
          maximumFeeRateSatPerVbyte: BigInt.from(
            row['max_fee_rate_sat_per_vb'] as int,
          ),
          createdAt: row['created_at'] as int,
          expireAfterSec: row['expire_after_sec'] as int,
          originalTransaction: row['original_tx_bytes'] as Uint8List?,
          originalTransactionId: row['original_tx_id'] as String?,
          amountSat: row['amount_sat'] as int?,
          proposalPsbt: row['proposal_psbt'] as String?,
          transactionId: row['tx_id'] as String?,
          isExpired: row['is_expired'] == 1,
          isCompleted: row['is_completed'] == 1,
        ),
    ],
  );
  if (legacyPayjoinSnapshotDigest(snapshot) != marker.verificationDigest) {
    return cutover._reject('root_receipt_digest_mismatch');
  }
  for (final row in senders) {
    final network = _networkOfLegacyFlag(row['is_testnet'] == 1);
    final current =
        await (destination.select(destination.payjoinSenders)..where(
              (table) =>
                  table.uri.equals(row['uri'] as String) &
                  table.network.equals(network),
            ))
            .getSingleOrNull();
    if (current == null) return cutover._reject('root_sender_missing');
    if (current.network != network ||
        current.walletId != row['wallet_id'] ||
        current.originalTxId != row['original_tx_id'] ||
        current.createdAt != row['created_at']) {
      return cutover._reject('root_sender_identity_mismatch');
    }
  }
  for (final row in receivers) {
    final network = _networkOfLegacyFlag(row['is_testnet'] == 1);
    final current =
        await (destination.select(destination.payjoinReceivers)..where(
              (table) =>
                  table.id.equals(row['id'] as String) &
                  table.network.equals(network),
            ))
            .getSingleOrNull();
    if (current == null) {
      // Match deleteIdleReceiver. Historical root rows had no is_aborted
      // column and were imported as un-aborted. Never resurrect this session.
      if (row['original_tx_bytes'] == null &&
          row['proposal_psbt'] == null &&
          row['is_completed'] == 0) {
        continue;
      }
      return cutover._reject('root_receiver_missing');
    }
    if (current.network != network ||
        current.walletId != row['wallet_id'] ||
        current.address != row['address'] ||
        current.createdAt != row['created_at']) {
      return cutover._reject('root_receiver_identity_mismatch');
    }
  }
  return true;
}

/// Inserts root rows under the network-qualified primary key and accepts an
/// existing key only when every projected column already matches. A conflict
/// at a key is left untouched (`ON CONFLICT DO NOTHING`), so the comparison
/// below is what decides whether the merged row agrees.
Future<bool> _mergeRootRows(
  PayjoinDatabase destination,
  String table,
  String columns,
  List<Row> rows,
) async {
  final names = columns.split(',');
  if (rows.any((row) => row.length != names.length)) return false;
  final idColumn = table == 'payjoin_senders' ? 'uri' : 'id';
  final networkPosition = names.indexOf('network');
  final idPosition = names.indexOf(idColumn);
  final placeholders = List.filled(names.length, '?').join(',');
  for (final row in rows) {
    await destination.customStatement(
      'INSERT INTO $table ($columns) VALUES ($placeholders) '
      'ON CONFLICT DO NOTHING',
      row.values.toList(),
    );
  }
  final copied = await destination
      .customSelect('SELECT $columns FROM $table ORDER BY network,$idColumn')
      .get();
  final byKey = {
    for (final row in copied)
      '${row.data['network']}|${row.data[idColumn]}': row.data.values,
  };
  for (final row in rows) {
    final values = row.values.toList();
    final target = byKey['${values[networkPosition]}|${values[idPosition]}'];
    if (target == null || !sameSqliteValues(values, target.toList())) {
      return false;
    }
  }
  return true;
}

String _networkOfLegacyFlag(bool isTestnet) =>
    (isTestnet ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet)
        .persistenceCode;

List<Row> _validRootRows(ResultSet rows, String idColumn) {
  final seen = <String>{};
  return [
    for (final row in rows)
      if (isValidLegacyPayjoinSession(
        row[idColumn] as String,
        row['wallet_id'] as String,
        row['expire_after_sec'] as int,
        seen,
      ))
        row,
  ];
}
