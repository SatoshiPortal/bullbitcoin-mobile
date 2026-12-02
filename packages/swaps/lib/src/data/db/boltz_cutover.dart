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
/// database file.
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
    if (!await _importSwaps(swaps, columns, destination)) {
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
    return true;
  }
  if (!await copySequence(root, destination, 'auto_swap')) {
    return reject('root_auto_swap_sequence_mismatch');
  }

  final historical = root.select(
    'SELECT ${_legacySwapColumns.join(',')} FROM swaps ORDER BY id',
  );
  if (!await _importSwaps(historical, _legacySwapColumns, destination)) {
    return reject('root_swap_projection_mismatch');
  }
  return true;
}

/// Imports legacy rows, deriving each row's network from its type and the old
/// 0/1 testnet flag. A row whose chain cannot be determined refuses the whole
/// import before anything is written, so the source row is never lost.
Future<bool> _importSwaps(
  ResultSet rows,
  List<String> columns,
  BoltzSwapsDatabase destination,
) async {
  for (final row in rows) {
    final data = <String, Object?>{
      for (var index = 0; index < columns.length; index++)
        columns[index]: row.values[index],
    };
    final network = _legacyNetwork(
      type: data['type'],
      isTestnet: data['is_testnet'],
    );
    if (network == null) return false;
    data.remove('is_testnet');
    data['network'] = network;
    data.putIfAbsent('pending_lockup_tx', () => null);
    data.putIfAbsent('pending_lockup_txid', () => null);
    data.putIfAbsent('provider', () => 'boltz');

    final id = data['id'];
    Future<QueryRow?> current() => destination
        .customSelect(
          'SELECT ${_ownerSwapColumns.join(',')} FROM swaps '
          'WHERE network = ? AND id = ?',
          variables: [Variable(network), Variable(id)],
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
  }
  return true;
}

/// The chain-qualified persistence code a published legacy row belonged to.
///
/// An unknown type or a marker that is not 0/1 has no network and is refused
/// rather than guessed. Regtest-only development sources are not published
/// compatibility targets.
String? _legacyNetwork({required Object? type, required Object? isTestnet}) {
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
  return swapNetworkForType(swapType, environment).persistenceCode;
}
