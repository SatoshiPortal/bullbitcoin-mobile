import 'package:swaps/src/log.dart';
import 'package:swaps/src/data/db/boltz_swaps_database.dart';
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/data/swap_storage.dart';
import 'package:swaps/src/util.dart' show SwapAmbiguousIdentityException;
import 'package:drift/drift.dart';
import 'package:primitives/primitives.dart';

/// The package's own persistence over [BoltzSwapsDatabase].
///
/// Every read, watch, update and delete names the swap's network: the same
/// provider id can exist on Bitcoin and Liquid, so the row identity is
/// `(network, id)` and never the id alone.
class DriftSwapRowStore implements SwapRowStore {
  final BoltzSwapsDatabase _db;

  DriftSwapRowStore(this._db);

  String _code(Network network) => _networkCode(network);

  @override
  /// Writes the whole row. A null field clears its column: an upsert of the
  /// row class alone would leave a column untouched where the model holds
  /// null, and a cleared claim, txid or pending lockup would stay stored.
  Future<void> store(SwapModel swapModel) async {
    await _db
        .into(_db.swaps)
        .insertOnConflictUpdate(swapModel.toSqlite().toCompanion(false));
  }

  /// Migration-only write: inserts the row when absent and never overwrites
  /// an existing one, so a re-imported legacy row can't clobber state the
  /// engine has since written.
  Future<void> insertIfAbsent(SwapModel swapModel) async {
    await _db
        .into(_db.swaps)
        .insert(swapModel.toSqlite(), mode: InsertMode.insertOrIgnore);
  }

  @override
  Future<SwapModel?> fetch(Network network, String swapId) async {
    final row = await _db.managers.swaps
        .filter((f) => f.network(_code(network)) & f.id(swapId))
        .getSingleOrNull();
    if (row == null) return null;
    return SwapRowMapper.fromSqlite(row);
  }

  @override
  Future<Set<String>> fetchNetworkCodes(String swapId) async {
    final query = _db.selectOnly(_db.swaps)
      ..addColumns([_db.swaps.network])
      ..where(_db.swaps.id.equals(swapId));
    return {for (final row in await query.get()) ?row.read(_db.swaps.network)};
  }

  @override
  Stream<SwapModel> watch(Network network, String swapId) => _db.managers.swaps
      .filter((f) => f.network(_code(network)) & f.id(swapId))
      .watchSingleOrNull()
      .map((row) => row == null ? null : SwapRowMapper.fromSqlite(row))
      .where((model) => model != null)
      .cast<SwapModel>();

  @override
  Future<List<SwapModel>> fetchAll({
    String? walletId,
    required Set<Network> networks,
  }) async {
    final codes = {for (final network in networks) _code(network)};
    final all = await _db.managers.swaps.filter((f) {
      Expression<bool> expr = f.network.isIn(codes);
      if (walletId != null) {
        expr =
            expr &
            (f.sendWalletId.equals(walletId) |
                f.receiveWalletId.equals(walletId));
      }
      return expr;
    }).get();
    return [for (final row in all) ?SwapRowMapper.fromSqlite(row)];
  }

  @override
  Future<SwapModel?> fetchByTxId({
    required Set<Network> networks,
    required String txId,
  }) async {
    final codes = {for (final network in networks) _code(network)};
    final rows = await _db.managers.swaps
        .filter(
          (f) =>
              f.network.isIn(codes) &
              (f.sendTxid.equals(txId) |
                  f.receiveTxid.equals(txId) |
                  f.refundTxid.equals(txId)),
        )
        .get();
    // Raw rows, including ones that no longer map to a model: a damaged row
    // still names the transaction, so answering with the other match would
    // guess which swap owns it.
    if (rows.length > 1) throw const SwapAmbiguousIdentityException();
    if (rows.isEmpty) return null;
    return SwapRowMapper.fromSqlite(rows.single);
  }

  @override
  Future<void> trash(Network network, String swapId) async {
    await _db.managers.swaps
        .filter((f) => f.network(_code(network)) & f.id(swapId))
        .delete();
  }
}

String _networkCode(Network network) => network.persistenceCode;

/// SwapModel <-> SwapRow. Direction is derived from the model's variant.
class SwapRowMapper {
  /// Rows written before app-schema v13 stored refunded swaps as
  /// 'completed'. The v13 migration backfilled them, but stay defensive for
  /// rows written by an older app version against a migrated database.
  static String _backfillRefundedStatus(SwapRow swap) {
    if (swap.status == 'refunded') return swap.status;
    if (swap.status == 'completed' && swap.refundTxid != null) {
      return 'refunded';
    }
    return swap.status;
  }

  /// Null for a row missing a field its swap type requires; such a row is
  /// skipped (and logged) so one damaged row never stops every other swap.
  static SwapModel? fromSqlite(SwapRow swap) {
    final model = _fromSqlite(swap);
    if (model == null) {
      swapsLog.warning('SWAPS: swap row ${swap.id} is incomplete — skipped');
    }
    return model;
  }

  static SwapModel? _fromSqlite(SwapRow swap) {
    switch (swap.direction) {
      case SwapRowDirection.receive:
        final (receiveWalletId, invoice) = (swap.receiveWalletId, swap.invoice);
        if (receiveWalletId == null || invoice == null) return null;
        return SwapModel.lnReceive(
          id: swap.id,
          type: swap.type,
          status: _backfillRefundedStatus(swap),
          network: swap.network,
          keyIndex: swap.keyIndex,
          creationTime: swap.creationTime,
          receiveWalletId: receiveWalletId,
          receiveAddress: swap.receiveAddress,
          receiveTxid: swap.receiveTxid,
          wasDirectPayment: swap.wasDirectPayment,
          preimageSent: swap.preimageSent,
          pendingClaimTx: swap.pendingClaimTx,
          pendingClaimTxid: swap.pendingClaimTxid,
          pendingClaimFee: swap.pendingClaimFee,
          pendingClaimAddress: swap.pendingClaimAddress,
          pendingClaimFailedBroadcasts: swap.pendingClaimFailedBroadcasts,
          completionTime: swap.completionTime,
          boltzFees: swap.boltzFees,
          lockupFees: swap.lockupFees,
          claimFees: swap.claimFees,
          expectedOnchainAmount: swap.expectedOnchainAmount,
          invoice: invoice,
          recovered: swap.recovered,
          provider: swap.provider,
        );
      case SwapRowDirection.send:
        final (sendWalletId, paymentAddress, paymentAmount, invoice) = (
          swap.sendWalletId,
          swap.paymentAddress,
          swap.paymentAmount,
          swap.invoice,
        );
        if (sendWalletId == null ||
            paymentAddress == null ||
            paymentAmount == null ||
            invoice == null) {
          return null;
        }
        return SwapModel.lnSend(
          id: swap.id,
          type: swap.type,
          status: _backfillRefundedStatus(swap),
          network: swap.network,
          keyIndex: swap.keyIndex,
          creationTime: swap.creationTime,
          sendWalletId: sendWalletId,
          paymentAddress: paymentAddress,
          paymentAmount: paymentAmount,
          completionTime: swap.completionTime,
          invoice: invoice,
          sendTxid: swap.sendTxid,
          pendingLockupTx: swap.pendingLockupTx,
          pendingLockupTxid: swap.pendingLockupTxid,
          preimage: swap.preimage,
          refundAddress: swap.refundAddress,
          refundTxid: swap.refundTxid,
          boltzFees: swap.boltzFees,
          lockupFees: swap.lockupFees,
          claimFees: swap.claimFees,
          refundFees: swap.refundFees,
          recovered: swap.recovered,
          provider: swap.provider,
        );
      case SwapRowDirection.onchain:
        final (sendWalletId, paymentAddress, paymentAmount) = (
          swap.sendWalletId,
          swap.paymentAddress,
          swap.paymentAmount,
        );
        if (sendWalletId == null ||
            paymentAddress == null ||
            paymentAmount == null) {
          return null;
        }
        return SwapModel.chain(
          id: swap.id,
          type: swap.type,
          status: _backfillRefundedStatus(swap),
          network: swap.network,
          keyIndex: swap.keyIndex,
          creationTime: swap.creationTime,
          completionTime: swap.completionTime,
          receiveWalletId: swap.receiveWalletId,
          sendWalletId: sendWalletId,
          paymentAddress: paymentAddress,
          paymentAmount: paymentAmount,
          receiveAddress: swap.receiveAddress,
          receiveTxid: swap.receiveTxid,
          sendTxid: swap.sendTxid,
          pendingLockupTx: swap.pendingLockupTx,
          pendingLockupTxid: swap.pendingLockupTxid,
          refundAddress: swap.refundAddress,
          refundTxid: swap.refundTxid,
          boltzFees: swap.boltzFees,
          lockupFees: swap.lockupFees,
          claimFees: swap.claimFees,
          refundFees: swap.refundFees,
          preimageSent: swap.preimageSent,
          serverLockupSeen: swap.serverLockupSeen,
          pendingClaimTx: swap.pendingClaimTx,
          pendingClaimTxid: swap.pendingClaimTxid,
          pendingClaimFee: swap.pendingClaimFee,
          pendingClaimAddress: swap.pendingClaimAddress,
          pendingClaimFailedBroadcasts: swap.pendingClaimFailedBroadcasts,
          serverNetworkFees: swap.serverNetworkFees,
          expectedOnchainAmount: swap.expectedOnchainAmount,
          recovered: swap.recovered,
          provider: swap.provider,
        );
    }
  }
}

extension SwapModelToSqliteX on SwapModel {
  SwapRow toSqlite() {
    switch (this) {
      case final LnReceiveSwapModel swap:
        return SwapRow(
          id: swap.id,
          type: swap.type,
          direction: SwapRowDirection.receive,
          status: swap.status,
          network: swap.network,
          keyIndex: swap.keyIndex,
          creationTime: swap.creationTime,
          receiveWalletId: swap.receiveWalletId,
          invoice: swap.invoice,
          receiveAddress: swap.receiveAddress,
          receiveTxid: swap.receiveTxid,
          wasDirectPayment: swap.wasDirectPayment,
          preimageSent: swap.preimageSent,
          serverLockupSeen: false,
          pendingClaimTx: swap.pendingClaimTx,
          pendingClaimTxid: swap.pendingClaimTxid,
          pendingClaimFee: swap.pendingClaimFee,
          pendingClaimAddress: swap.pendingClaimAddress,
          pendingClaimFailedBroadcasts: swap.pendingClaimFailedBroadcasts,
          completionTime: swap.completionTime,
          boltzFees: swap.boltzFees,
          lockupFees: swap.lockupFees,
          claimFees: swap.claimFees,
          expectedOnchainAmount: swap.expectedOnchainAmount,
          recovered: swap.recovered,
          provider: swap.provider,
        );
      case final LnSendSwapModel swap:
        return SwapRow(
          id: swap.id,
          type: swap.type,
          direction: SwapRowDirection.send,
          status: swap.status,
          network: swap.network,
          keyIndex: swap.keyIndex,
          creationTime: swap.creationTime,
          completionTime: swap.completionTime,
          sendWalletId: swap.sendWalletId,
          invoice: swap.invoice,
          paymentAddress: swap.paymentAddress,
          paymentAmount: swap.paymentAmount,
          sendTxid: swap.sendTxid,
          pendingLockupTx: swap.pendingLockupTx,
          pendingLockupTxid: swap.pendingLockupTxid,
          preimage: swap.preimage,
          refundAddress: swap.refundAddress,
          refundTxid: swap.refundTxid,
          boltzFees: swap.boltzFees,
          lockupFees: swap.lockupFees,
          claimFees: swap.claimFees,
          refundFees: swap.refundFees,
          wasDirectPayment: false,
          preimageSent: false,
          serverLockupSeen: false,
          pendingClaimFailedBroadcasts: 0,
          recovered: swap.recovered,
          provider: swap.provider,
        );
      case final ChainSwapModel swap:
        return SwapRow(
          id: swap.id,
          type: swap.type,
          direction: SwapRowDirection.onchain,
          status: swap.status,
          network: swap.network,
          keyIndex: swap.keyIndex,
          creationTime: swap.creationTime,
          completionTime: swap.completionTime,
          receiveWalletId: swap.receiveWalletId,
          sendWalletId: swap.sendWalletId,
          paymentAddress: swap.paymentAddress,
          paymentAmount: swap.paymentAmount,
          sendTxid: swap.sendTxid,
          pendingLockupTx: swap.pendingLockupTx,
          pendingLockupTxid: swap.pendingLockupTxid,
          receiveAddress: swap.receiveAddress,
          receiveTxid: swap.receiveTxid,
          refundAddress: swap.refundAddress,
          refundTxid: swap.refundTxid,
          boltzFees: swap.boltzFees,
          lockupFees: swap.lockupFees,
          claimFees: swap.claimFees,
          refundFees: swap.refundFees,
          preimageSent: swap.preimageSent,
          serverLockupSeen: swap.serverLockupSeen,
          pendingClaimTx: swap.pendingClaimTx,
          pendingClaimTxid: swap.pendingClaimTxid,
          pendingClaimFee: swap.pendingClaimFee,
          pendingClaimAddress: swap.pendingClaimAddress,
          pendingClaimFailedBroadcasts: swap.pendingClaimFailedBroadcasts,
          serverNetworkFees: swap.serverNetworkFees,
          expectedOnchainAmount: swap.expectedOnchainAmount,
          wasDirectPayment: false,
          recovered: swap.recovered,
          provider: swap.provider,
        );
    }
  }
}
