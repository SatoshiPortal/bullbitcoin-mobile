import 'dart:convert';
import 'dart:typed_data';

import 'package:bull_payjoin/src/data/payjoin_database.dart';
import 'package:bull_payjoin/src/domain/payjoin_policy.dart';
import 'package:bull_payjoin/src/domain/payjoin_ports.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:primitives/primitives.dart';

const _legacyImportName = 'root-payjoin-v1';

Future<void> importLegacyPayjoinData(
  PayjoinDatabase database,
  PayjoinLegacyDataPort source, {
  PayjoinLogPort? log,
}) async {
  final completed = await (database.select(
    database.payjoinMigrations,
  )..where((row) => row.name.equals(_legacyImportName))).getSingleOrNull();
  if (completed != null) return;

  final snapshot = _quarantineSnapshot(await source.readSnapshot(), log: log);
  final sourceDigest = legacyPayjoinSnapshotDigest(snapshot);

  await database.transaction(() async {
    final marker = await (database.select(
      database.payjoinMigrations,
    )..where((row) => row.name.equals(_legacyImportName))).getSingleOrNull();
    if (marker != null) return;

    for (final sender in snapshot.senders) {
      await database
          .into(database.payjoinSenders)
          .insert(
            PayjoinSendersCompanion.insert(
              uri: sender.uri,
              network: _networkOfLegacyFlag(sender.isTestnet),
              sender: sender.protocolState,
              walletId: sender.walletId,
              originalPsbt: sender.originalPsbt,
              originalTxId: sender.originalTransactionId,
              amountSat: sender.amountSat,
              createdAt: sender.createdAt,
              expireAfterSec: sender.expireAfterSec,
              proposalPsbt: Value(sender.proposalPsbt),
              txId: Value(sender.transactionId),
              isExpired: sender.isExpired,
              isCompleted: sender.isCompleted,
              // The root schema never shipped is_aborted (added in schema 14,
              // unreleased), so every imported row starts un-aborted.
              isAborted: false,
              // Like the v2 upgrade, a legacy unfinished sender may already
              // have paid without recording an outcome. Importing into a fresh
              // v3 store must not lose that conservative assumption.
              hasNetworkEvidence: Value(
                !sender.isExpired && !sender.isCompleted,
              ),
            ),
          );
    }
    for (final receiver in snapshot.receivers) {
      await database
          .into(database.payjoinReceivers)
          .insert(
            PayjoinReceiversCompanion.insert(
              id: receiver.id,
              address: receiver.address,
              network: _networkOfLegacyFlag(receiver.isTestnet),
              receiver: receiver.protocolState,
              walletId: receiver.walletId,
              pjUri: receiver.payjoinUri,
              maxFeeRateSatPerVb: receiver.maximumFeeRateSatPerVbyte,
              createdAt: receiver.createdAt,
              expireAfterSec: receiver.expireAfterSec,
              originalTxBytes: Value(receiver.originalTransaction),
              originalTxId: Value(receiver.originalTransactionId),
              amountSat: Value(receiver.amountSat),
              proposalPsbt: Value(receiver.proposalPsbt),
              txId: Value(receiver.transactionId),
              isExpired: receiver.isExpired,
              isCompleted: receiver.isCompleted,
              // See the sender insert above: is_aborted has no legacy source.
              isAborted: false,
            ),
          );
    }
    // Seeds the single policy row the store reads with getSingle(). There is
    // nothing to carry over: the root settings payjoin columns only existed in
    // the unreleased schema 14, so every install arrives here without a stored
    // preference and starts from the defaults: exchange orders and sending
    // on, receiving from other users off.
    final defaults = PayjoinPolicy.defaults();
    await database
        .into(database.payjoinPolicies)
        .insert(
          PayjoinPoliciesCompanion.insert(
            id: const Value(1),
            receiveEnabled: defaults.receiveEnabled,
            sendEnabled: Value(defaults.sendEnabled),
            buyEnabled: Value(defaults.buyEnabled),
            sellEnabled: Value(defaults.sellEnabled),
            minimumAmountSat: defaults.minimumAmount.value.toInt(),
            sessionLifetimeSeconds: defaults.sessionLifetime.inSeconds,
          ),
        );

    final imported = await _readSnapshot(
      database,
      sourceSchemaVersion: snapshot.sourceSchemaVersion,
    );
    final importedDigest = legacyPayjoinSnapshotDigest(imported);
    if (importedDigest != sourceDigest ||
        imported.senders.length != snapshot.senders.length ||
        imported.receivers.length != snapshot.receivers.length) {
      throw StateError('Imported Payjoin data did not verify');
    }

    await database
        .into(database.payjoinMigrations)
        .insert(
          PayjoinMigrationsCompanion.insert(
            name: _legacyImportName,
            completedAt: DateTime.now().toUtc(),
            sourceSchemaVersion: snapshot.sourceSchemaVersion,
            senderCount: snapshot.senders.length,
            receiverCount: snapshot.receivers.length,
            verificationDigest: importedDigest,
          ),
        );
  });
}

/// Keeps only the rows that satisfy the import invariants and reports the
/// discarded ones. A single corrupt legacy row must not fail the whole
/// import forever: the caller maps any throw to a permanent
/// PayjoinMigrationFailure, and `reservedOutpoints()` gates coin selection —
/// so one bad row would brick every bitcoin send in the app with no
/// recovery path. Skipped rows are lost for good (the one-shot marker still
/// records the import), which is why every skip is logged.
PayjoinLegacySnapshot _quarantineSnapshot(
  PayjoinLegacySnapshot snapshot, {
  PayjoinLogPort? log,
}) {
  var skippedSenders = 0;
  final senderIds = <String>{};
  final senders = <PayjoinLegacySender>[];
  for (final sender in snapshot.senders) {
    if (isValidLegacyPayjoinSession(
      sender.uri,
      sender.walletId,
      sender.expireAfterSec,
      senderIds,
    )) {
      senders.add(sender);
    } else {
      skippedSenders++;
    }
  }
  var skippedReceivers = 0;
  final receiverIds = <String>{};
  final receivers = <PayjoinLegacyReceiver>[];
  for (final receiver in snapshot.receivers) {
    if (isValidLegacyPayjoinSession(
      receiver.id,
      receiver.walletId,
      receiver.expireAfterSec,
      receiverIds,
    )) {
      receivers.add(receiver);
    } else {
      skippedReceivers++;
    }
  }

  if (skippedSenders > 0 || skippedReceivers > 0) {
    log?.write(
      PayjoinLogEvent(
        level: PayjoinLogLevel.warning,
        code: PayjoinLogCode.migrationFailure,
        error: StateError(
          'Skipped $skippedSenders invalid legacy Payjoin sender(s) and '
          '$skippedReceivers receiver(s) during import',
        ),
      ),
    );
  }

  return PayjoinLegacySnapshot(
    sourceSchemaVersion: snapshot.sourceSchemaVersion,
    senders: senders,
    receivers: receivers,
  );
}

/// The published standalone and root sources only ever carried a mainnet or
/// testnet flag; the unified store persists the network code instead.
String _networkOfLegacyFlag(bool isTestnet) =>
    (isTestnet ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet)
        .persistenceCode;

/// Rebuilds the historical boolean identity for the published digest. The
/// legacy import never creates a third network, so anything else is a
/// corrupt destination, not a value to collapse.
bool _legacyTestnetFlag(String network) {
  if (network == BitcoinNetwork.mainnet.persistenceCode) return false;
  if (network == BitcoinNetwork.testnet.persistenceCode) return true;
  throw StateError('Unexpected network in a legacy Payjoin import');
}

// Keep the published order of checks, including when an ID is seen.
bool isValidLegacyPayjoinSession(
  String id,
  String walletId,
  int expiry,
  Set<String> seen,
) =>
    id.trim().isNotEmpty &&
    seen.add(id) &&
    walletId.trim().isNotEmpty &&
    expiry > 0;

Future<PayjoinLegacySnapshot> _readSnapshot(
  PayjoinDatabase database, {
  required int sourceSchemaVersion,
}) async {
  final senders = await database.select(database.payjoinSenders).get();
  final receivers = await database.select(database.payjoinReceivers).get();
  return PayjoinLegacySnapshot(
    sourceSchemaVersion: sourceSchemaVersion,
    senders: senders
        .map(
          (row) => PayjoinLegacySender(
            uri: row.uri,
            isTestnet: _legacyTestnetFlag(row.network),
            protocolState: row.sender,
            walletId: row.walletId,
            originalPsbt: row.originalPsbt,
            originalTransactionId: row.originalTxId,
            amountSat: row.amountSat,
            createdAt: row.createdAt,
            expireAfterSec: row.expireAfterSec,
            proposalPsbt: row.proposalPsbt,
            transactionId: row.txId,
            isExpired: row.isExpired,
            isCompleted: row.isCompleted,
          ),
        )
        .toList(),
    receivers: receivers
        .map(
          (row) => PayjoinLegacyReceiver(
            id: row.id,
            address: row.address,
            isTestnet: _legacyTestnetFlag(row.network),
            protocolState: row.receiver,
            walletId: row.walletId,
            payjoinUri: row.pjUri,
            maximumFeeRateSatPerVbyte: row.maxFeeRateSatPerVb,
            createdAt: row.createdAt,
            expireAfterSec: row.expireAfterSec,
            originalTransaction: row.originalTxBytes,
            originalTransactionId: row.originalTxId,
            amountSat: row.amountSat,
            proposalPsbt: row.proposalPsbt,
            transactionId: row.txId,
            isExpired: row.isExpired,
            isCompleted: row.isCompleted,
          ),
        )
        .toList(),
  );
}

String legacyPayjoinSnapshotDigest(PayjoinLegacySnapshot snapshot) {
  final sink = BytesBuilder(copy: false);
  final senders = [...snapshot.senders]..sort((a, b) => a.uri.compareTo(b.uri));
  final receivers = [...snapshot.receivers]
    ..sort((a, b) => a.id.compareTo(b.id));
  for (final sender in senders) {
    _writeText(sink, 'sender');
    _writeText(sink, sender.uri);
    _writeBool(sink, sender.isTestnet);
    _writeText(sink, sender.protocolState);
    _writeText(sink, sender.walletId);
    _writeText(sink, sender.originalPsbt);
    _writeText(sink, sender.originalTransactionId);
    _writeInt(sink, sender.amountSat);
    _writeInt(sink, sender.createdAt);
    _writeInt(sink, sender.expireAfterSec);
    _writeText(sink, sender.proposalPsbt);
    _writeText(sink, sender.transactionId);
    _writeBool(sink, sender.isExpired);
    _writeBool(sink, sender.isCompleted);
  }
  for (final receiver in receivers) {
    _writeText(sink, 'receiver');
    _writeText(sink, receiver.id);
    _writeText(sink, receiver.address);
    _writeBool(sink, receiver.isTestnet);
    _writeText(sink, receiver.protocolState);
    _writeText(sink, receiver.walletId);
    _writeText(sink, receiver.payjoinUri);
    _writeInt(sink, receiver.maximumFeeRateSatPerVbyte.toInt());
    _writeInt(sink, receiver.createdAt);
    _writeInt(sink, receiver.expireAfterSec);
    _writeBytes(sink, receiver.originalTransaction);
    _writeText(sink, receiver.originalTransactionId);
    _writeInt(sink, receiver.amountSat);
    _writeText(sink, receiver.proposalPsbt);
    _writeText(sink, receiver.transactionId);
    _writeBool(sink, receiver.isExpired);
    _writeBool(sink, receiver.isCompleted);
  }
  // No policy in the digest: it is seeded from the defaults rather than
  // imported, so there is nothing to round-trip and verify.
  return sha256.convert(sink.takeBytes()).toString();
}

void _writeText(BytesBuilder sink, String? value) {
  _writeValue(sink, 1, value == null ? null : utf8.encode(value));
}

void _writeBytes(BytesBuilder sink, Uint8List? value) {
  _writeValue(sink, 2, value);
}

void _writeInt(BytesBuilder sink, int? value) {
  if (value == null) return _writeValue(sink, 3, null);
  final bytes = ByteData(8)..setInt64(0, value, Endian.big);
  _writeValue(sink, 3, bytes.buffer.asUint8List());
}

void _writeBool(BytesBuilder sink, bool value) {
  _writeValue(sink, 4, Uint8List.fromList([value ? 1 : 0]));
}

void _writeValue(BytesBuilder sink, int type, List<int>? value) {
  sink.addByte(type);
  if (value == null) {
    sink.addByte(0);
    return;
  }
  sink.addByte(1);
  final length = ByteData(4)..setUint32(0, value.length, Endian.big);
  sink.add(length.buffer.asUint8List());
  sink.add(value);
}
