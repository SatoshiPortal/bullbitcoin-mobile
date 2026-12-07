import 'package:dio/dio.dart';
import 'package:swaps/setup.dart';

import '../domain/order_swaps.dart';
import 'datasources/exchange_public_api_datasource.dart';
import 'datasources/order_swap_local_datasource.dart';
import 'order_swap_repository_impl.dart';

import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:drift/drift.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:legacy_storage/owner_database.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:sqlite3/sqlite3.dart';

import 'order_swaps_database.dart' show OrderSwapsDatabase;

const _owner = 'order_swaps';

/// The destination projection. It is also the verification query run against
/// the owning database after the copy.
const _orderSwapColumns =
    'local_id,request_id,order_id,purpose,network,in_network,out_network,'
    'is_in_amount_fixed,requested_amount_sat,quoted_amount_sat,'
    'source_wallet_id,destination_wallet_id,destination,fallback,'
    'bitcoin_address,liquid_address,lightning_invoice,payin_amount_sat,'
    'payout_amount_sat,payin_currency,payout_currency,payin_method,'
    'payout_method,order_type,order_status,payin_status,payout_status,'
    'message_code,bitcoin_transaction_id,liquid_transaction_id,'
    'local_payin_transaction_id,signed_payin_transaction,payin_is_psbt,'
    'order_number,created_at,server_created_at,confirmation_deadline,'
    'sent_at,local_status,last_polled_at,note,server_completed_at,'
    'labels_applied_at';

/// The legacy application table stored only `mainnet`/`testnet` in
/// `environment`; the owning schema stores the chain-qualified
/// `Network.persistenceCode`. The chain comes from the route's on-chain leg,
/// and only the two values a published release could have written are
/// translated. Anything else is projected unchanged so the row filter can
/// quarantine it, never guessed.
const _legacyNetworkExpression =
    "CASE WHEN environment IN ('mainnet', 'testnet') THEN "
    "(CASE WHEN (CASE WHEN in_network = 'lightning' THEN out_network "
    "ELSE in_network END) = 'liquid' THEN 'liquid' ELSE 'bitcoin' END) || "
    "(CASE environment WHEN 'mainnet' THEN 'Mainnet' ELSE 'Testnet' END) "
    'ELSE environment END AS network';

String _orderSwapSourceQuery() {
  final columns = _orderSwapColumns.split(',');
  final index = columns.indexOf('network');
  if (index < 0) throw StateError('order_swaps projection has no network');
  columns[index] = _legacyNetworkExpression;
  return 'SELECT ${columns.join(',')} FROM order_swaps ORDER BY local_id';
}

/// Selects the orders that belong to this mainnet installation.
///
/// The projected network and the wallet references are independent evidence.
/// A row is copied only when it proves mainnet and every wallet reference it
/// carries is either admitted or absent from the source partition. A reference
/// to an excluded or quarantined wallet, or an unreadable reference, quarantines
/// the order instead of promoting history this install cannot prove. Null
/// references name no wallet and stay allowed.
///
/// The partition is read exactly once for the whole table, and an unreadable
/// `wallet_metadatas` row fails verification instead of inferring a class.
OwnerRowSelection _selectOrderSwaps(ResultSet projected, Database source) {
  final partition = readLegacyWalletPartition(source);
  final selected = <Row>[];
  var excluded = 0;
  var quarantined = 0;
  for (final row in projected) {
    final mainnet = switch (row['network']) {
      'bitcoinMainnet' || 'liquidMainnet' => true,
      'bitcoinTestnet' || 'liquidTestnet' => false,
      _ => null,
    };
    if (mainnet == null) {
      quarantined++;
    } else if (!mainnet) {
      excluded++;
    } else if (_isOwnedWallet(row['source_wallet_id'], partition) &&
        _isOwnedWallet(row['destination_wallet_id'], partition)) {
      selected.add(row);
    } else {
      quarantined++;
    }
  }
  return OwnerRowSelection(
    selected,
    excluded: excluded,
    quarantined: quarantined,
  );
}

/// Whether [reference] names a wallet this installation owns.
///
/// An id absent from the source partition was deleted by the legacy app or
/// belongs to an external wallet; its order history is preserved. An id that
/// the partition excluded or quarantined, or a non-string value, is not owned.
bool _isOwnedWallet(Object? reference, LegacyWalletPartition partition) {
  if (reference == null) return true;
  if (reference is! String) return false;
  return !partition.excludedIds.contains(reference) &&
      !partition.quarantinedIds.contains(reference);
}

final class OrderSwapsStore {
  static LegacyImportParticipant participant(File file) => ProjectedOwner(
    ownerId: _owner,
    file: file,
    tables: [
      OwnerTableCopy(
        'order_swaps',
        _orderSwapColumns,
        orderBy: 'local_id',
        sourceQuery: _orderSwapSourceQuery(),
        filter: _selectOrderSwaps,
      ),
    ],
    open: (admission, {required existing}) =>
        _open(file, admission, existing: existing),
    onRejected: _warnRejected,
    complete: (_, database) async {
      if (await _verifyIndices(database)) return true;
      _warnRejected('index_verification_failed');
      return false;
    },
  );

  static Future<
    Result<({OrderSwaps orders, LifecycleHandle handle}), LegacyImportFailure>
  >
  open(File file, RuntimeAdmission admission) async {
    switch (await _open(file, admission, existing: true)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        final receipt = await ownerReadiness(value.database, _owner);
        if (receipt case Ok(
          value: OwnerReadiness.imported || OwnerReadiness.initialized,
        )) {
          return Ok((
            orders: createOrderSwaps(value.database),
            handle: value.handle,
          ));
        }
        await value.handle.close();
        return switch (receipt) {
          Ok() => const Err(LegacyImportDeferred()),
          Err(:final failure) => Err(failure),
        };
    }
  }
}

OrderSwaps createOrderSwaps(OrderSwapsDatabase database) {
  ExchangePublicApiDatasource api(String url) => ExchangePublicApiDatasource(
    Dio(
      BaseOptions(
        baseUrl: url,
        connectTimeout: const Duration(seconds: 15),
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
      ),
    ),
  );
  return OrderSwapRepositoryImpl(
    api(SwapServiceDefaults.swapApiStagingUrl),
    api(SwapServiceDefaults.swapApiMainnetUrl),
    OrderSwapLocalDatasource(database),
  );
}

void _warnRejected(String reason) =>
    log.warning('storage.cutover.rejected owner=$_owner reason=$reason');

Future<bool> _verifyIndices(OrderSwapsDatabase database) async {
  const expected = {
    'order_swaps_request_id': (['network', 'request_id'], true),
    'order_swaps_order_id': (['network', 'order_id'], true),
    'order_swaps_local_status': (['local_status'], false),
    'order_swaps_source_wallet': (['source_wallet_id'], false),
    'order_swaps_destination_wallet': (['destination_wallet_id'], false),
    'order_swaps_bitcoin_txid': (['bitcoin_transaction_id'], false),
    'order_swaps_liquid_txid': (['liquid_transaction_id'], false),
    'order_swaps_local_payin_txid': (['local_payin_transaction_id'], false),
  };
  final indices = await database
      .customSelect(
        "SELECT name, \"unique\", partial FROM pragma_index_list('order_swaps') "
        "WHERE origin = 'c'",
      )
      .get();
  if (indices.length != expected.length) return false;
  for (final index in indices) {
    final name = index.read<String>('name');
    final metadata = expected[name];
    if (metadata == null) return false;
    final (columns, unique) = metadata;
    if (index.read<int>('unique') != (unique ? 1 : 0) ||
        index.read<int>('partial') != 0) {
      return false;
    }
    final keys = await database
        .customSelect(
          'SELECT name FROM pragma_index_info(?) ORDER BY seqno',
          variables: [Variable(name)],
        )
        .get();
    if (keys.length != columns.length) return false;
    for (var position = 0; position < columns.length; position++) {
      if (keys[position].read<String>('name') != columns[position]) {
        return false;
      }
    }
  }
  return true;
}

Future<Result<OwnerDatabase<OrderSwapsDatabase>, LegacyImportFailure>> _open(
  File file,
  LifecycleAdmission admission, {
  required bool existing,
}) => OwnerDatabase.open(
  admission: admission,
  openExecutor: Secrets.databaseOpener<LegacyImportFailure>(
    module: _owner,
    name: 'main',
    file: file,
    schema: OrderSwapsDatabase.schema,
    deferred: const LegacyImportDeferred(),
    unavailable: const LegacyImportUnavailable(),
  )(existing),
  create: OrderSwapsDatabase.new,
);
