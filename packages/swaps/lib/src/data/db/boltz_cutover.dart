import 'dart:io';

import 'package:drift/drift.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:legacy_storage/owner_database.dart';
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart' show Database, ResultSet;

import 'boltz_swaps_database.dart';
import '../models/swap_network.dart';
import '../../domain/entities/swap.dart' show SwapType;

/// The historical swap row, before the network became part of its identity.
/// `is_testnet` is the only chain marker the old tables carry: it could not
/// tell regtest from mainnet, which is why the regtest rows lived in their own
/// database file. A row is promoted only when that marker and its type prove
/// mainnet; anything else keeps its source row untouched.
const _legacySwapColumns = [
  'id',
  'type',
  'direction',
  'status',
  'is_testnet',
  'key_index',
  'creation_time',
  'completion_time',
  'receive_wallet_id',
  'send_wallet_id',
  'invoice',
  'payment_address',
  'payment_amount',
  'receive_address',
  'receive_txid',
  'send_txid',
  'preimage',
  'refund_address',
  'refund_txid',
  'boltz_fees',
  'lockup_fees',
  'claim_fees',
  'refund_fees',
  'server_network_fees',
  'was_direct_payment',
  'recovered',
];

/// The current owner row: `network` replaces `is_testnet`, and the lockup and
/// provider columns are added.
const _ownerSwapColumns = [
  'id',
  'type',
  'direction',
  'status',
  'network',
  'key_index',
  'creation_time',
  'completion_time',
  'receive_wallet_id',
  'send_wallet_id',
  'invoice',
  'payment_address',
  'payment_amount',
  'receive_address',
  'receive_txid',
  'send_txid',
  'preimage',
  'refund_address',
  'refund_txid',
  'boltz_fees',
  'lockup_fees',
  'claim_fees',
  'refund_fees',
  'server_network_fees',
  'was_direct_payment',
  'recovered',
  'pending_lockup_tx',
  'pending_lockup_txid',
  'provider',
];

/// The columns that identify one swap: a later state may replace the others,
/// but only for the same swap on the same network.
const _swapIdentity = [
  'id',
  'type',
  'direction',
  'network',
  'key_index',
  'creation_time',
];

const _autoSwap = OwnerTableCopy(
  'auto_swap',
  'id,network,enabled,balance_threshold_sats,trigger_balance_sats,'
      'fee_threshold_percent,block_till_next_execution,always_block,'
      'recipient_wallet_id,show_warning',
  orderBy: 'id',
  // The published table keyed its two rows by environment: 1 = mainnet,
  // 2 = testnet. An autoswap moves L-BTC, so the key is now the Liquid
  // network; an unknown id projects NULL and is refused by the NOT NULL
  // constraint rather than mislabelled.
  sourceQuery:
      'SELECT id, CASE id WHEN 1 THEN \'liquidMainnet\' '
      'WHEN 2 THEN \'liquidTestnet\' END AS network, enabled, '
      'balance_threshold_sats, trigger_balance_sats, fee_threshold_percent, '
      'block_till_next_execution, always_block, recipient_wallet_id, '
      'show_warning FROM auto_swap ORDER BY id',
);

final class BoltzCutover {
  static int get schema => BoltzSwapsDatabase.schema;

  final File file;
  final File standalone;

  final void Function(String message)? warning;
  final Future<Result<QueryExecutor, LegacyImportFailure>> Function() Function(
    bool existing,
  )
  executor;

  const BoltzCutover({
    required this.file,
    required this.standalone,
    required this.executor,
    this.warning,
  });

  String get ownerId => 'swaps';

  LegacyImportParticipant get participant => ProjectedOwner(
    ownerId: ownerId,
    file: file,
    tables: const [_autoSwap],
    open: _open,
    standalone: true,
    onRejected: _warnRejected,
    complete: (root, destination) => importStandaloneSource(
      standalone,
      destination,
      ownerId,
      (source) => _complete(
        root,
        source,
        destination,
        seedAutoSwap: root == null,
        reject: _reject,
      ),
      onRejected: _warnRejected,
    ),
  );

  void _warnRejected(String reason) =>
      warning?.call('storage.cutover.rejected owner=$ownerId reason=$reason');

  bool _reject(String reason) {
    _warnRejected(reason);
    return false;
  }

  Future<Result<OwnerDatabase<BoltzSwapsDatabase>, LegacyImportFailure>> open(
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

  Future<Result<OwnerDatabase<BoltzSwapsDatabase>, LegacyImportFailure>> _open(
    LifecycleAdmission admission, {
    required bool existing,
  }) => OwnerDatabase.open(
    admission: admission,
    openExecutor: executor(existing),
    create: BoltzSwapsDatabase.new,
  );
}

Future<bool> _complete(
  Database? root,
  Database? standalone,
  BoltzSwapsDatabase destination, {
  required bool seedAutoSwap,
  required bool Function(String) reject,
}) async {
  // One immutable classification of the shared root wallets serves both
  // sources of this complete operation, read inside the root source
  // transaction so the partition and the rows it filters share one snapshot.
  // A rootless flow has no wallet table: only the independent chain evidence
  // of each swap applies, and every reference is preserved as it was.
  final LegacyWalletPartition? partition;
  if (root == null) {
    partition = null;
  } else {
    try {
      partition = readLegacyWalletPartition(root);
    } on FormatException {
      return reject('root_wallet_partition_unreadable');
    }
  }
  final ledger = _SwapLedger();
  if (standalone != null) {
    final version = standalone.userVersion;
    // Standalone *source* versions, independent of the owner schema (now 1):
    // a v1 source predates the lockup/provider columns and is projected with
    // their defaults. Never compare against BoltzSwapsDatabase.schema here.
    if (version != 1 && version != 2) {
      return reject('standalone_schema_unsupported');
    }
    final columns = version == 1
        ? [..._legacySwapColumns]
        : [
            ..._legacySwapColumns,
            'pending_lockup_tx',
            'pending_lockup_txid',
            'provider',
          ];
    final swaps = standalone.select(
      'SELECT ${columns.join(',')} FROM swaps ORDER BY id',
    );
    if (swaps.columnNames.length != columns.length) {
      return reject('standalone_projection_mismatch');
    }
    if (!await _importSwaps(
      swaps,
      columns,
      destination,
      partition: partition,
      ledger: ledger,
    )) {
      return reject('standalone_projection_mismatch');
    }
    const markers = OwnerTableCopy(
      'swap_data_migrations',
      'name,completed_at',
      orderBy: 'name',
    );
    if (!await markers.copyAndVerify(standalone, destination)) {
      return reject('standalone_projection_mismatch');
    }
  }
  if (root == null) {
    if (seedAutoSwap) {
      for (final (id, network) in [
        (1, LiquidNetwork.mainnet),
        (2, LiquidNetwork.testnet),
      ]) {
        await destination
            .into(destination.autoSwap)
            .insert(
              AutoSwapCompanion.insert(
                id: Value(id),
                network: network.persistenceCode,
                balanceThresholdSats: 250000,
                triggerBalanceSats: 500000,
                feeThresholdPercent: 1,
              ),
            );
      }
    }
    return ledger.verify(destination);
  }
  if (!await copySequence(root, destination, 'auto_swap')) {
    return reject('root_auto_swap_sequence_mismatch');
  }

  final historical = root.select(
    'SELECT ${_legacySwapColumns.join(',')} FROM swaps ORDER BY id',
  );
  if (!await _importSwaps(
    historical,
    _legacySwapColumns,
    destination,
    partition: partition,
    ledger: ledger,
  )) {
    return reject('root_swap_projection_mismatch');
  }
  // `root != null` returned above, so the partition was read; a null here
  // means the classification was skipped, which fails closed instead of
  // dropping the recipients this owner cannot hold.
  final walletPartition = partition;
  if (walletPartition == null) {
    return reject('root_wallet_partition_unreadable');
  }
  if (!await _neutralizeAutoSwapRecipients(destination, walletPartition)) {
    return reject('root_auto_swap_recipient_mismatch');
  }
  return ledger.verify(destination);
}

/// The rows one complete operation admitted and rejected across every source.
///
/// Every source row has exactly one disposition, accounted for per result set
/// by the caller; this ledger only remembers the identities so the destination
/// can be proven to hold no rejected row once both sources are projected.
final class _SwapLedger {
  /// `(network, id)` of every admitted destination row.
  final Set<(String, Object?)> _admitted = {};

  /// `(proven network or null, id)` of every row left in its source.
  final List<(String?, Object?)> _rejected = [];

  void admit(String network, Object? id) {
    _admitted.add((network, id));
  }

  void reject(String? network, Object? id) {
    _rejected.add((network, id));
  }

  /// Proves no rejected row was projected by this operation.
  ///
  /// A proven network is checked exactly. A quarantined row has no proven
  /// network, so its id may only be explained by a row this same operation
  /// admitted — its identity consistency was checked when it was imported.
  Future<bool> verify(BoltzSwapsDatabase destination) async {
    for (final (network, id) in _rejected) {
      if (network != null) {
        if (_admitted.contains((network, id))) continue;
        final found = await destination
            .customSelect(
              'SELECT 1 FROM swaps WHERE network = ? AND id = ?',
              variables: [Variable(network), Variable(id)],
            )
            .getSingleOrNull();
        if (found != null) return false;
        continue;
      }
      if (_admitted.any((admitted) => admitted.$2 == id)) continue;
      final found = await destination
          .customSelect(
            'SELECT 1 FROM swaps WHERE id = ?',
            variables: [Variable(id)],
          )
          .getSingleOrNull();
      if (found != null) return false;
    }
    return true;
  }
}

/// Imports one legacy result set, giving every row exactly one disposition.
///
/// A row whose type and marker prove mainnet is imported when every non-null
/// wallet reference is admitted mainnet or absent from the partition — the
/// published behaviour for wallets that were deleted or never lived in this
/// database. A reference the partition excludes or quarantines quarantines the
/// row instead: its funds may have moved on a network this owner does not
/// hold. A row whose type and marker prove a non-mainnet network is excluded
/// whatever it references. A row whose type or marker proves neither is
/// quarantined on its own: its network is never guessed, and a proven mainnet
/// row beside it still imports.
Future<bool> _importSwaps(
  ResultSet rows,
  List<String> columns,
  BoltzSwapsDatabase destination, {
  required LegacyWalletPartition? partition,
  required _SwapLedger ledger,
}) async {
  final total = rows.length;
  var imported = 0;
  var excluded = 0;
  var quarantined = 0;
  for (final row in rows) {
    final data = <String, Object?>{
      for (var index = 0; index < columns.length; index++)
        columns[index]: row.values[index],
    };
    final network = _legacyNetwork(
      type: data['type'],
      isTestnet: data['is_testnet'],
    );
    final id = data['id'];
    if (network == null) {
      quarantined++;
      ledger.reject(null, id);
      continue;
    }
    final code = network.persistenceCode;
    if (!network.isMainnet) {
      excluded++;
      ledger.reject(code, id);
      continue;
    }
    if (partition != null &&
        !_referencesAdmitted(
          partition,
          data['receive_wallet_id'],
          data['send_wallet_id'],
        )) {
      quarantined++;
      ledger.reject(code, id);
      continue;
    }
    data.remove('is_testnet');
    data['network'] = code;
    data.putIfAbsent('pending_lockup_tx', () => null);
    data.putIfAbsent('pending_lockup_txid', () => null);
    data.putIfAbsent('provider', () => 'boltz');

    Future<QueryRow?> current() => destination
        .customSelect(
          'SELECT ${_ownerSwapColumns.join(',')} FROM swaps '
          'WHERE network = ? AND id = ?',
          variables: [Variable(code), Variable(id)],
        )
        .getSingleOrNull();
    final existing = await current();
    if (existing != null) {
      // A later swap state is authoritative, but only for the same swap
      // identity. Never overwrite an existing signed/broadcast lockup.
      if (_swapIdentity.any(
        (column) => data[column] != existing.data[column],
      )) {
        return false;
      }
    } else {
      final values = [for (final column in _ownerSwapColumns) data[column]];
      final placeholders = List.filled(_ownerSwapColumns.length, '?').join(',');
      await destination.customStatement(
        'INSERT INTO swaps (${_ownerSwapColumns.join(',')}) '
        'VALUES ($placeholders)',
        values,
      );
      final copied = await current();
      if (copied == null ||
          !sameSqliteValues(values, copied.data.values.toList())) {
        return false;
      }
    }
    ledger.admit(code, id);
    imported++;
  }
  // Every source row has exactly one disposition: a mismatch means a row was
  // neither counted nor refused, so the result set is not trustworthy.
  return total == imported + excluded + quarantined;
}

/// Whether every non-null wallet reference is either admitted mainnet or
/// absent from the classification. A reference of another type carries no
/// readable id and cannot be proven, so it quarantines the row.
bool _referencesAdmitted(
  LegacyWalletPartition partition,
  Object? receiveWalletId,
  Object? sendWalletId,
) {
  for (final reference in [receiveWalletId, sendWalletId]) {
    if (reference == null) continue;
    if (reference is! String) return false;
    final classification = partition.classes[reference];
    if (classification != null &&
        classification != LegacyWalletClass.admittedMainnet) {
      return false;
    }
  }
  return true;
}

/// Clears the auto-swap recipient this owner cannot hold.
///
/// Auto-swap is configuration, so both network rows are kept. A non-null
/// recipient the partition does not admit — excluded, quarantined or absent —
/// is disabled together with its row: leaving the pair would resume a
/// fallback to a default wallet on the next execution. An admitted or already
/// null recipient keeps every field verbatim.
Future<bool> _neutralizeAutoSwapRecipients(
  BoltzSwapsDatabase destination,
  LegacyWalletPartition partition,
) async {
  final before = await destination
      .customSelect(
        'SELECT id,network,enabled,balance_threshold_sats,'
        'trigger_balance_sats,fee_threshold_percent,block_till_next_execution,'
        'always_block,recipient_wallet_id,show_warning FROM auto_swap '
        'ORDER BY id',
      )
      .get();
  final neutralized = <int>{};
  for (final row in before) {
    final recipient = row.data['recipient_wallet_id'];
    if (recipient == null) continue;
    if (recipient is String && partition.admittedIds.contains(recipient)) {
      continue;
    }
    final id = row.read<int>('id');
    await destination.customStatement(
      'UPDATE auto_swap SET enabled = 0, recipient_wallet_id = NULL '
      'WHERE id = ?',
      [id],
    );
    neutralized.add(id);
  }
  // Re-read what the destination now holds: an affected row must differ from
  // its imported state only in `enabled` and `recipient_wallet_id`, and every
  // other row must be untouched.
  final after = await destination
      .customSelect(
        'SELECT id,network,enabled,balance_threshold_sats,'
        'trigger_balance_sats,fee_threshold_percent,block_till_next_execution,'
        'always_block,recipient_wallet_id,show_warning FROM auto_swap '
        'ORDER BY id',
      )
      .get();
  if (after.length != before.length) return false;
  for (var index = 0; index < before.length; index++) {
    final original = before[index].data;
    final current = after[index].data;
    if (original['id'] != current['id']) return false;
    for (final column in original.keys) {
      if (column == 'enabled' || column == 'recipient_wallet_id') continue;
      if (original[column] != current[column]) return false;
    }
    if (!neutralized.contains(original['id'])) {
      for (final column in const ['enabled', 'recipient_wallet_id']) {
        if (original[column] != current[column]) return false;
      }
    } else if (current['enabled'] != 0 ||
        current['recipient_wallet_id'] != null) {
      return false;
    }
  }
  return true;
}

/// The chain-qualified network a published legacy row belonged to.
///
/// An unknown type or a marker that is not 0/1 has no network: the caller
/// quarantines that row instead of guessing one. Regtest-only development
/// sources are not published compatibility targets.
Network? _legacyNetwork({required Object? type, required Object? isTestnet}) {
  final bool testnet;
  if (isTestnet == 0) {
    testnet = false;
  } else if (isTestnet == 1) {
    testnet = true;
  } else {
    return null;
  }
  if (type is! String) return null;
  final SwapType swapType;
  try {
    swapType = SwapType.values.byName(type);
  } on ArgumentError {
    return null;
  }
  final environment = testnet ? NetworkEnv.testnet : NetworkEnv.mainnet;
  return swapNetworkForType(swapType, environment);
}
