import 'package:bull_payjoin/src/data/payjoin_database.dart';
import 'package:bull_payjoin/src/data/payjoin_model.dart';
import 'package:drift/drift.dart';
import 'package:primitives/primitives.dart';

/// The owner's local Payjoin store.
///
/// Every session is identified by its network and its id together: one
/// database holds mainnet, testnet and regtest sessions, and the same id may
/// exist once per network. A row's own network is the scope of every read,
/// write, delete and poll, so nothing here resolves a session from the active
/// screen or from an implicit global network.
class LocalPayjoinDatasource {
  final PayjoinDatabase _db;

  LocalPayjoinDatasource({required this._db});

  Future<void> storeReceiver(
    PayjoinReceiverModel receiver, {
    Future<void> Function()? beforeCommit,
  }) async {
    if (beforeCommit != null) {
      await _db.transaction(() async {
        await _db.into(_db.payjoinReceivers).insert(receiver.toSqlite());
        await beforeCommit();
      });
      return;
    }
    try {
      final row = receiver.toSqlite();
      await _db.into(_db.payjoinReceivers).insert(row);
    } catch (e) {
      throw CreateReceiverException('$e');
    }
  }

  Future<void> storeSender(PayjoinSenderModel sender) async {
    try {
      final row = sender.toSqlite();
      await _db.into(_db.payjoinSenders).insert(row);
    } catch (e) {
      throw CreateSenderException('$e');
    }
  }

  /// Updates only the persisted session state (the `sender` JSON) of an
  /// existing sender row. The write-ahead persist before the directory POST
  /// stores the PRE-POST session state (WithReplyKey); once the POST
  /// transitions the session to PollingForProposal, this brings the row to
  /// the live state so a resume replays PollingForProposal instead of
  /// stalling on the pre-POST state. A no-op when no row matches (tests that
  /// never persisted).
  Future<void> updateSenderSessionState(PayjoinSenderModel sender) async {
    await (_db.update(_db.payjoinSenders)..where(
          (row) =>
              row.network.equals(sender.network.persistenceCode) &
              row.uri.equals(sender.id),
        ))
        .write(PayjoinSendersCompanion(sender: Value(sender.sender)));
  }

  /// Arms the exact reservation Sync admitted. Restore the PDK event log and
  /// set write-ahead publication evidence in the same durable transition.
  Future<bool> admitSenderPublication(PayjoinSenderModel sender) =>
      _writeTransition(() {
        return (_db.update(_db.payjoinSenders)..where(
              (row) =>
                  _senderScope(row, sender) &
                  row.sender.equals(PayjoinSenderAdmission.pendingState) &
                  row.originalTxId.equals(sender.originalTxId) &
                  row.createdAt.equals(sender.createdAt) &
                  row.isExpired.equals(false) &
                  row.isCompleted.equals(false) &
                  row.isAborted.equals(false),
            ))
            .write(
              PayjoinSendersCompanion(
                sender: Value(sender.sender),
                hasNetworkEvidence: const Value(true),
              ),
            );
      });

  /// Replaces only a sender that expired without a known broadcast outcome.
  /// Completed and aborted payments remain immutable so retry cannot create a
  /// second payment for an already-resolved request.
  Future<bool> replaceExpiredSender(PayjoinSenderModel sender) =>
      _writeTransition(() {
        return (_db.update(_db.payjoinSenders)..where(
              (row) =>
                  _senderScope(row, sender) &
                  row.isExpired.equals(true) &
                  row.isCompleted.equals(false) &
                  row.isAborted.equals(false),
            ))
            .write(
              PayjoinSendersCompanion(
                sender: Value(sender.sender),
                walletId: Value(sender.walletId),
                originalPsbt: Value(sender.originalPsbt),
                originalTxId: Value(sender.originalTxId),
                amountSat: Value(sender.amountSat),
                createdAt: Value(sender.createdAt),
                expireAfterSec: Value(sender.expireAfterSec),
                proposalPsbt: Value(sender.proposalPsbt),
                txId: Value(sender.txId),
                isExpired: Value(sender.isExpired),
                isCompleted: Value(sender.isCompleted),
                isAborted: Value(sender.isAborted),
                hasNetworkEvidence: Value(sender.hasNetworkEvidence),
              ),
            );
      });

  Future<PayjoinReceiverModel?> fetchReceiver({
    required BitcoinNetwork network,
    required String id,
  }) async {
    final receiver = await _db.managers.payjoinReceivers
        .filter((f) => f.network(network.persistenceCode) & f.id(id))
        .getSingleOrNull();

    if (receiver == null) return null;

    return PayjoinModel.fromReceiverTable(receiver) as PayjoinReceiverModel;
  }

  Future<PayjoinSenderModel?> fetchSender({
    required BitcoinNetwork network,
    required String uri,
  }) async {
    final sender = await _db.managers.payjoinSenders
        .filter((f) => f.network(network.persistenceCode) & f.uri(uri))
        .getSingleOrNull();

    if (sender == null) return null;

    return PayjoinModel.fromSenderTable(sender) as PayjoinSenderModel;
  }

  /// Every receiver row carrying [id], across networks. An id is only unique
  /// within its network, so a caller that holds no network must prove the id
  /// is unambiguous before acting on the row.
  Future<List<PayjoinReceiverModel>> fetchReceiversAnyNetwork(String id) async {
    final receivers = await _db.managers.payjoinReceivers
        .filter((f) => f.id(id))
        .get();

    return receivers
        .map(
          (receiver) =>
              PayjoinModel.fromReceiverTable(receiver) as PayjoinReceiverModel,
        )
        .toList();
  }

  /// Every sender row carrying [uri], across networks. See
  /// [fetchReceiversAnyNetwork].
  Future<List<PayjoinSenderModel>> fetchSendersAnyNetwork(String uri) async {
    final senders = await _db.managers.payjoinSenders
        .filter((f) => f.uri(uri))
        .get();

    return senders
        .map(
          (sender) =>
              PayjoinModel.fromSenderTable(sender) as PayjoinSenderModel,
        )
        .toList();
  }

  Future<bool> deleteIdleReceiver({
    required BitcoinNetwork network,
    required String id,
  }) => _writeTransition(() {
    return (_db.delete(_db.payjoinReceivers)..where(
          (row) =>
              row.network.equals(network.persistenceCode) &
              row.id.equals(id) &
              row.originalTxBytes.isNull() &
              row.proposalPsbt.isNull() &
              row.isCompleted.equals(false) &
              row.isAborted.equals(false),
        ))
        .go();
  });

  Future<bool> recordReceiverRequest(PayjoinReceiverModel receiver) =>
      _writeTransition(() {
        return (_db.update(_db.payjoinReceivers)..where(
              (row) =>
                  _receiverScope(row, receiver) &
                  row.proposalPsbt.isNull() &
                  row.isCompleted.equals(false) &
                  row.isAborted.equals(false),
            ))
            .write(
              PayjoinReceiversCompanion(
                receiver: Value(receiver.receiver),
                originalTxBytes: Value(receiver.originalTxBytes),
                originalTxId: Value(receiver.originalTxId),
                amountSat: Value(receiver.amountSat),
              ),
            );
      });

  Future<bool> recordReceiverProposal(PayjoinReceiverModel receiver) =>
      _writeTransition(() {
        return (_db.update(_db.payjoinReceivers)..where(
              (row) =>
                  _receiverScope(row, receiver) &
                  row.isCompleted.equals(false) &
                  row.isAborted.equals(false),
            ))
            .write(
              PayjoinReceiversCompanion(
                receiver: Value(receiver.receiver),
                proposalPsbt: Value(receiver.proposalPsbt),
                txId: Value(receiver.txId),
              ),
            );
      });

  Future<bool> recordSenderProposal(PayjoinSenderModel sender) =>
      _writeTransition(() {
        return (_db.update(_db.payjoinSenders)..where(
              (row) =>
                  _senderScope(row, sender) &
                  row.isCompleted.equals(false) &
                  row.isAborted.equals(false),
            ))
            .write(
              PayjoinSendersCompanion(
                sender: Value(sender.sender),
                proposalPsbt: Value(sender.proposalPsbt),
                txId: Value(sender.txId),
              ),
            );
      });

  /// Records, or withdraws, that a payment of this sender may be on the
  /// network without a recorded outcome. Kept in the row so it survives a
  /// restart; a terminal row no longer needs it.
  Future<bool> setSenderNetworkEvidence(
    PayjoinSenderModel sender, {
    required bool present,
  }) => _writeTransition(() {
    return (_db.update(_db.payjoinSenders)..where(
          (row) =>
              _senderScope(row, sender) &
              row.isCompleted.equals(false) &
              row.isAborted.equals(false),
        ))
        .write(PayjoinSendersCompanion(hasNetworkEvidence: Value(present)));
  });

  Future<bool> markCompleted(PayjoinModel payjoin) {
    if (payjoin is PayjoinReceiverModel) {
      return _writeTransition(() {
        return (_db.update(_db.payjoinReceivers)..where(
              (row) =>
                  _receiverScope(row, payjoin) & row.isCompleted.equals(false),
            ))
            .write(
              PayjoinReceiversCompanion(
                txId: payjoin.txId == null
                    ? const Value.absent()
                    : Value(payjoin.txId),
                isExpired: const Value(false),
                isCompleted: const Value(true),
                isAborted: const Value(false),
              ),
            );
      });
    }

    return _writeTransition(() {
      return (_db.update(_db.payjoinSenders)..where(
            (row) =>
                _senderScope(row, payjoin as PayjoinSenderModel) &
                row.isCompleted.equals(false),
          ))
          .write(
            PayjoinSendersCompanion(
              txId: payjoin.txId == null
                  ? const Value.absent()
                  : Value(payjoin.txId),
              isExpired: const Value(false),
              isCompleted: const Value(true),
              isAborted: const Value(false),
            ),
          );
    });
  }

  Future<bool> markAborted(PayjoinModel payjoin) {
    if (payjoin is PayjoinReceiverModel) {
      return _writeTransition(() {
        return (_db.update(_db.payjoinReceivers)..where(
              (row) =>
                  _receiverScope(row, payjoin) &
                  row.isCompleted.equals(false) &
                  row.isAborted.equals(false),
            ))
            .write(
              const PayjoinReceiversCompanion(
                txId: Value(null),
                isExpired: Value(false),
                isAborted: Value(true),
              ),
            );
      });
    }

    return _writeTransition(() {
      return (_db.update(_db.payjoinSenders)..where(
            (row) =>
                _senderScope(row, payjoin as PayjoinSenderModel) &
                row.isCompleted.equals(false) &
                row.isAborted.equals(false),
          ))
          .write(
            const PayjoinSendersCompanion(
              txId: Value(null),
              isExpired: Value(false),
              isAborted: Value(true),
            ),
          );
    });
  }

  Future<bool> markExpired(PayjoinModel payjoin, {bool clearTxId = false}) {
    if (payjoin is PayjoinReceiverModel) {
      return _writeTransition(() {
        return (_db.update(_db.payjoinReceivers)..where(
              (row) =>
                  _receiverScope(row, payjoin) &
                  row.isCompleted.equals(false) &
                  row.isAborted.equals(false) &
                  row.isExpired.equals(false),
            ))
            .write(
              PayjoinReceiversCompanion(
                txId: clearTxId ? const Value(null) : const Value.absent(),
                isExpired: const Value(true),
              ),
            );
      });
    }

    return _writeTransition(() {
      final sender = payjoin as PayjoinSenderModel;
      final pending = sender.isAwaitingAdmission;
      return (_db.update(_db.payjoinSenders)..where(
            (row) =>
                _senderScope(row, sender) &
                row.isCompleted.equals(false) &
                row.isAborted.equals(false) &
                row.isExpired.equals(false) &
                (pending
                    ? row.sender.equals(PayjoinSenderAdmission.pendingState) &
                          row.originalTxId.equals(sender.originalTxId) &
                          row.createdAt.equals(sender.createdAt)
                    : const Constant(true)),
          ))
          .write(
            PayjoinSendersCompanion(
              txId: clearTxId ? const Value(null) : const Value.absent(),
              isExpired: const Value(true),
            ),
          );
    });
  }

  Future<List<PayjoinModel>> fetchAll({
    String? walletId,
    bool onlyUnfinished = false,
    bool includeExpiredReservations = false,
    BitcoinNetwork? network,
  }) async {
    final receiverFilter = _db.managers.payjoinReceivers.filter((row) {
      Expression<bool> expr = const Constant(true); // identity

      if (onlyUnfinished) {
        // isAborted is a terminal outcome too (we already broadcast the
        // original in its place) — excluded here for the same reason
        // isCompleted/isExpired are, otherwise an aborted session would
        // keep being "resumed" on every app start.
        expr =
            expr &
            row.isExpired.equals(false) &
            row.isCompleted.equals(false) &
            row.isAborted.equals(false);
      }

      if (walletId != null) {
        expr = expr & row.walletId.equals(walletId);
      }

      if (network != null) {
        expr = expr & row.network.equals(network.persistenceCode);
      }

      return expr;
    });

    final senderFilter = _db.managers.payjoinSenders.filter((row) {
      Expression<bool> expr = const Constant(true);

      if (onlyUnfinished) {
        expr =
            expr &
            (row.isExpired.equals(false) |
                (row.hasNetworkEvidence.equals(true) &
                    Constant(includeExpiredReservations))) &
            row.isCompleted.equals(false) &
            row.isAborted.equals(false);
      }

      if (walletId != null) {
        expr = expr & row.walletId.equals(walletId);
      }

      if (network != null) {
        expr = expr & row.network.equals(network.persistenceCode);
      }

      return expr;
    });

    final (receivers, senders) = await (
      receiverFilter.get(),
      senderFilter.get(),
    ).wait;

    return [
      ...receivers.map(PayjoinModel.fromReceiverTable),
      ...senders.map(PayjoinModel.fromSenderTable),
    ];
  }

  /// Fetches the payjoin session(s) a transaction id belongs to, matching
  /// BOTH the payjoin transaction id and the original transaction id. The
  /// original matters as much as the payjoin one: an aborted session (we
  /// broadcast the original instead of completing a real payjoin — see
  /// PayjoinStatus.aborted) has no [txId] at all, so the transaction that
  /// actually hit the chain IS the original — matching only [txId] made
  /// that transaction's details lose its payjoin context entirely, hiding
  /// the very "aborted" outcome the status exists to communicate. The
  /// transactions LIST already joins on both ids
  /// (GetTransactionsUsecase); this keeps the details path consistent.
  ///
  /// The transaction id is not network-unique: the same transaction could in
  /// principle be recorded by sessions on several networks, so the rows are
  /// returned with their own network.
  Future<List<PayjoinModel>> fetchByTxId(String txId) async {
    final (receivers, senders) = await (
      _db.managers.payjoinReceivers
          .filter((f) => f.txId(txId) | f.originalTxId(txId))
          .get(),
      _db.managers.payjoinSenders
          .filter((f) => f.txId(txId) | f.originalTxId(txId))
          .get(),
    ).wait;

    return [
      ...receivers.map((receiver) => PayjoinModel.fromReceiverTable(receiver)),
      ...senders.map((sender) => PayjoinModel.fromSenderTable(sender)),
    ];
  }

  /// Every receiver row, terminal ones included: the callers are the disable
  /// sweep and startup recovery, which both decide what to settle from the
  /// freshest row under a session lock. Filtered reads go through [fetchAll].
  Future<List<PayjoinReceiverModel>> fetchReceivers() async {
    final receivers = await _db.managers.payjoinReceivers.get();

    return receivers
        .map(
          (receiver) =>
              PayjoinModel.fromReceiverTable(receiver) as PayjoinReceiverModel,
        )
        .toList();
  }

  /// Every sender row — same rationale as [fetchReceivers].
  Future<List<PayjoinSenderModel>> fetchSenders() async {
    final senders = await _db.managers.payjoinSenders.get();

    return senders
        .map(
          (sender) =>
              PayjoinModel.fromSenderTable(sender) as PayjoinSenderModel,
        )
        .toList();
  }

  Expression<bool> _receiverScope(
    $PayjoinReceiversTable row,
    PayjoinReceiverModel receiver,
  ) =>
      row.network.equals(receiver.network.persistenceCode) &
      row.id.equals(receiver.id);

  Expression<bool> _senderScope(
    $PayjoinSendersTable row,
    PayjoinSenderModel sender,
  ) =>
      row.network.equals(sender.network.persistenceCode) &
      row.uri.equals(sender.id);

  Future<bool> _writeTransition(Future<int> Function() write) async {
    try {
      return await write() == 1;
    } catch (e) {
      throw UpdateException('$e');
    }
  }
}

class CreateReceiverException implements Exception {
  final String message;

  CreateReceiverException(this.message);
}

class CreateSenderException implements Exception {
  final String message;

  CreateSenderException(this.message);
}

class UpdateException implements Exception {
  final String message;

  UpdateException(this.message);
}
