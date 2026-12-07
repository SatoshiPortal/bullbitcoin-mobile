import 'dart:typed_data';

import 'package:bull_payjoin/src/data/payjoin_database.dart';
import 'package:bull_payjoin/src/engine/payjoin.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:primitives/primitives.dart';

part 'payjoin_model.freezed.dart';

@freezed
sealed class PayjoinModel with _$PayjoinModel {
  const factory PayjoinModel.receiver({
    required String id,
    required BitcoinNetwork network,
    required String address,
    required String receiver,
    required String walletId,
    required String pjUri,
    required BigInt maxFeeRateSatPerVb,
    required int createdAt,
    required int expireAfterSec,
    Uint8List? originalTxBytes,
    String? originalTxId,
    int? amountSat,
    String? proposalPsbt,
    String? txId,
    @Default(false) bool isExpired,
    @Default(false) bool isCompleted,
    @Default(false) bool isAborted,
    @Default(false) bool isTrade,
  }) = PayjoinReceiverModel;
  const factory PayjoinModel.sender({
    required String uri,
    required BitcoinNetwork network,
    required String sender,
    required String walletId,
    required String originalPsbt,
    required String originalTxId,
    required int amountSat,
    required int createdAt,
    required int expireAfterSec,
    String? proposalPsbt,
    String? txId,
    @Default(false) bool isExpired,
    @Default(false) bool isCompleted,
    @Default(false) bool isAborted,
    @Default(false) bool hasNetworkEvidence,
  }) = PayjoinSenderModel;
  const PayjoinModel._();

  // NOTE (fixed pre-existing bug): earlier versions of these factories never
  // mapped isExpired/isCompleted back from the row, so every re-fetch of a
  // session (app restart, transaction-details re-open, getPayjoins) silently
  // reset its displayed status to "never resolved" no matter what was
  // actually persisted. isAborted must be included here too, or the same
  // bug reappears for the new field the moment it's added.
  factory PayjoinModel.fromReceiverTable(PayjoinReceiverRow table) =>
      PayjoinReceiverModel(
        id: table.id,
        network: _networkOf(table.network),
        address: table.address,
        receiver: table.receiver,
        walletId: table.walletId,
        pjUri: table.pjUri,
        maxFeeRateSatPerVb: table.maxFeeRateSatPerVb,
        createdAt: table.createdAt,
        expireAfterSec: table.expireAfterSec,
        originalTxBytes: table.originalTxBytes,
        originalTxId: table.originalTxId,
        amountSat: table.amountSat,
        proposalPsbt: table.proposalPsbt,
        txId: table.txId,
        isExpired: table.isExpired,
        isCompleted: table.isCompleted,
        isAborted: table.isAborted,
        isTrade: table.isTrade,
      );

  factory PayjoinModel.fromSenderTable(PayjoinSenderRow table) =>
      PayjoinSenderModel(
        uri: table.uri,
        network: _networkOf(table.network),
        sender: table.sender,
        walletId: table.walletId,
        originalPsbt: table.originalPsbt,
        originalTxId: table.originalTxId,
        amountSat: table.amountSat,
        createdAt: table.createdAt,
        expireAfterSec: table.expireAfterSec,
        proposalPsbt: table.proposalPsbt,
        txId: table.txId,
        isExpired: table.isExpired,
        isCompleted: table.isCompleted,
        isAborted: table.isAborted,
        hasNetworkEvidence: table.hasNetworkEvidence,
      );

  int get expiresAt => createdAt + expireAfterSec;

  bool get isExpiryTimePassed =>
      DateTime.now().millisecondsSinceEpoch ~/ 1000 > expiresAt;

  String get id => switch (this) {
    PayjoinReceiverModel(:final id) => id,
    PayjoinSenderModel(:final uri) => uri,
  };

  // isCompleted (real payjoin broadcast) and isAborted (we broadcast the
  // original instead) are normally set on mutually exclusive paths, but
  // isCompleted is checked first regardless: the one path that can set both
  // is a genuine on-chain race where our payjoin transaction confirms after
  // the fallback watcher already marked the session aborted — see
  // PayjoinRepositoryImpl._broadcastPsbt, which logs that case. The real
  // payjoin is then the true outcome, so completed wins here.
  //
  // Note the txId is cleared when isAborted is set (see
  // _broadcastOriginalTransaction / _onOriginalTransactionSeen): that is
  // display hygiene (a stale, never-broadcast payjoin txid must not surface),
  // NOT how the status is derived — the status comes purely from these flags.
  PayjoinStatus get status => switch (this) {
    PayjoinReceiverModel(:final originalTxBytes) =>
      isCompleted
          ? PayjoinStatus.completed
          : isAborted
          ? PayjoinStatus.aborted
          : isExpired
          ? PayjoinStatus.expired
          : proposalPsbt != null
          ? PayjoinStatus.proposed
          : originalTxBytes != null
          ? PayjoinStatus.requested
          : PayjoinStatus.started,
    PayjoinSenderModel() =>
      isCompleted
          ? PayjoinStatus.completed
          : isAborted
          ? PayjoinStatus.aborted
          : isExpired
          ? PayjoinStatus.expired
          : proposalPsbt != null
          ? PayjoinStatus.proposed
          : PayjoinStatus.requested,
  };

  Payjoin toEntity() {
    switch (this) {
      case final PayjoinReceiverModel receiver:
        return Payjoin.receiver(
          status: status,
          id: id,
          network: receiver.network,
          pjUri: receiver.pjUri,
          createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt * 1000),
          expiresAt: DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000),
          walletId: walletId,
          originalTxBytes: receiver.originalTxBytes,
          originalTxId: originalTxId,
          amountSat: receiver.amountSat,
          proposalPsbt: proposalPsbt,
          txId: txId,
        );
      case final PayjoinSenderModel sender:
        return Payjoin.sender(
          status: status,
          uri: sender.uri,
          network: sender.network,
          createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt * 1000),
          expiresAt: DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000),
          walletId: walletId,
          originalPsbt: sender.originalPsbt,
          originalTxId: sender.originalTxId,
          amountSat: sender.amountSat,
          proposalPsbt: proposalPsbt,
          txId: txId,
        );
    }
  }
}

/// The row's stored network code, decoded strictly: the database only ever
/// holds a code this build understands (the migration validates them), so an
/// unknown one is corruption rather than an old row to guess at.
BitcoinNetwork _networkOf(String code) {
  final network = tryNetworkFromPersistenceCode(code);
  if (network is! BitcoinNetwork) {
    throw StateError('Unknown persisted Payjoin network code');
  }
  return network;
}

extension PayjoinSenderAdmission on PayjoinSenderModel {
  /// A local marker, not a PDK event log (which is a JSON list). The
  /// reservation is durable before Sync returns, but this row cannot send.
  static const pendingState = '{"admission":"pending"}';

  bool get isAwaitingAdmission => sender == pendingState;
}

extension PayjoinReceiverSqlite on PayjoinReceiverModel {
  PayjoinReceiverRow toSqlite() => PayjoinReceiverRow(
    id: id,
    network: network.persistenceCode,
    address: address,
    receiver: receiver,
    walletId: walletId,
    pjUri: pjUri,
    maxFeeRateSatPerVb: maxFeeRateSatPerVb,
    createdAt: createdAt,
    expireAfterSec: expireAfterSec,
    originalTxBytes: originalTxBytes,
    originalTxId: originalTxId,
    amountSat: amountSat,
    proposalPsbt: proposalPsbt,
    txId: txId,
    isExpired: isExpired,
    isCompleted: isCompleted,
    isAborted: isAborted,
    isTrade: isTrade,
  );
}

extension PayjoinSenderSqlite on PayjoinSenderModel {
  PayjoinSenderRow toSqlite() => PayjoinSenderRow(
    uri: uri,
    network: network.persistenceCode,
    sender: sender,
    walletId: walletId,
    originalPsbt: originalPsbt,
    originalTxId: originalTxId,
    amountSat: amountSat,
    createdAt: createdAt,
    expireAfterSec: expireAfterSec,
    proposalPsbt: proposalPsbt,
    txId: txId,
    isExpired: isExpired,
    isCompleted: isCompleted,
    isAborted: isAborted,
    hasNetworkEvidence: hasNetworkEvidence,
  );
}
