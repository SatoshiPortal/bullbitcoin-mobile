import 'dart:typed_data';

import 'package:primitives/primitives.dart';

import 'payjoin_failure.dart';

/// Holds native spend admission while the protocol commits its local row.
/// The callback must not perform network operations or re-enter the wallet.
/// The host must reject a witness that no longer describes the admitted wallet.
typedef PayjoinInputAdmission = Future<Result<void, PayjoinFailure>> Function({
  required String walletId,
  required BitcoinNetwork network,
  required Set<Outpoint> inputs,
  required String sessionId,
  required Object witness,
  required Future<void> Function() persist,
});

abstract interface class PayjoinWalletPort {
  /// Signs this wallet's inputs of [psbt]. Serves the sender's original PSBT and the receiver's contribution to a proposal alike: the engine computes the PSBT the PDK will ask for, signs it here, and hands the result back — no signing capability outlives the call.
  /// A receiver passes the witness shared by its ownership and candidate reads.
  Future<String> signPsbt({
    required String walletId,
    required BitcoinNetwork network,
    required String psbt,
    Object? witness,
  });

  /// One exact capture of what this wallet owns, at a single committed state:
  /// both answers of a proposal come from the same view.
  Future<PayjoinWalletOwnership> captureOwnership({
    required String walletId,
    required BitcoinNetwork network,
  });

  Future<PayjoinWalletCandidates> spendableUtxos({
    required String walletId,
    required BitcoinNetwork network,
  });
}

/// Candidates and the opaque wallet state that produced them. The host gives
/// captures of the same committed wallet and catalogue equal witnesses.
typedef PayjoinWalletCandidates = ({List<PayjoinUtxo> coins, Object witness});

final class PayjoinWalletOwnership {
  /// Host-owned identity of this capture, compared with the candidates' witness.
  final Object witness;

  /// Whether an output script belongs to this wallet: the receiver's own output.
  final bool Function(Uint8List script) ownsScript;

  /// Whether an outpoint belongs to this wallet.
  ///
  /// Deliberately keyed on the outpoint and never on the previous output's
  /// scriptPubKey: in a payjoin proposal that script comes from the sender's
  /// PSBT, so a sender could misdeclare it and make one of our own coins look
  /// foreign to a script-based check. The outpoint is the consensus identity of
  /// the input — forging it means spending a different coin.
  ///
  /// Must answer for every output the wallet has ever owned, spent included, so
  /// the receiver's guard has no gap to reason about.
  final bool Function(Outpoint outpoint) ownsOutpoint;

  const PayjoinWalletOwnership({
    required this.witness,
    required this.ownsScript,
    required this.ownsOutpoint,
  });
}

/// Decodes Bitcoin data for the protocol, so the package links no wallet library.
/// Synchronous on purpose: sessions are mapped inside synchronous stream transforms.
abstract interface class PayjoinCodecPort {
  /// Throws [FormatException] when [bytes] is not a transaction.
  PayjoinTransaction decodeTransaction(Uint8List bytes);

  /// The transaction a base64 PSBT carries. Throws [FormatException] when [psbt] is not a PSBT.
  PayjoinTransaction decodePsbt(String psbt);

  /// The output script [address] pays to, or null when it is not an address of [network].
  Uint8List? addressScript(String address, BitcoinNetwork network);
}

/// A decoded transaction: its id, the outpoints it spends and its outputs in order.
final class PayjoinTransaction {
  final String txid;
  final List<Outpoint> inputs;
  final List<PayjoinTransactionOutput> outputs;

  PayjoinTransaction({
    required this.txid,
    required List<Outpoint> inputs,
    required List<PayjoinTransactionOutput> outputs,
  }) : inputs = List.unmodifiable(inputs),
       outputs = List.unmodifiable(outputs);

  /// The id alone, for callers that hold no body of this transaction: a local
  /// read answers it, a refreshed pass covers no script of it and so answers
  /// null rather than absence.
  PayjoinTransaction.idOnly(this.txid)
    : inputs = const <Outpoint>[],
      outputs = const <PayjoinTransactionOutput>[];
}

final class PayjoinTransactionOutput {
  final Sats value;
  final Uint8List scriptPubkey;

  PayjoinTransactionOutput({
    required this.value,
    required Uint8List scriptPubkey,
  }) : scriptPubkey = Uint8List.fromList(scriptPubkey).asUnmodifiableView();
}

abstract interface class PayjoinBlockchainPort {
  Future<void> broadcastTransaction({
    required BitcoinNetwork network,
    required Uint8List transaction,
  });

  /// Broadcasts a sender's [psbt] for its session [sessionId], which alone
  /// may spend the inputs it reserved.
  Future<void> broadcastPsbt({
    required String walletId,
    required String sessionId,
    required BitcoinNetwork network,
    required String psbt,
  });
}

/// Live network fee estimation, used only to bound the receiver's exposure.
///
/// Kept apart from [PayjoinBlockchainPort]: broadcasting talks to the chain,
/// estimation talks to a fee source (a user-configurable mempool server), so it
/// is not fully trusted input — every value it returns is clamped before use.
abstract interface class PayjoinFeesPort {
  Future<FeeRate> fastestFeeRate({required BitcoinNetwork network});
}

abstract interface class PayjoinTransactionPort {
  /// Transfer owned-input protection before releasing a terminal session.
  Future<bool> protectObservedSpend({
    required String walletId,
    required String transactionId,
  });

  Stream<void> watchWallet(String walletId);

  /// Presence of every candidate in [transactions], keyed by txid.
  ///
  /// A non-refreshed call reads local state only and settles each id against
  /// what the wallet already holds. A refreshed call covers every candidate
  /// that carries its outputs and inputs, in one bounded pass, and answers
  /// true only where that pass saw the transaction, false where the pass
  /// covered the wallet's own scripts and did not. Any id the call cannot
  /// settle — an unavailable wallet, a failed pass, or a candidate sent as its
  /// id alone — is null, never false: only a pass that covered the scripts may
  /// claim absence, and a stale local copy proves nothing about a replacement
  /// or an eviction.
  Future<Map<String, bool?>> transactionsPresence({
    required String walletId,
    required List<PayjoinTransaction> transactions,
    bool refresh = false,
  });

  Future<void> refreshWallet(String walletId);
}

abstract interface class PayjoinLabelsPort {
  Future<void> labelTransaction({
    required String walletId,
    required String transactionId,
  });
}

abstract interface class PayjoinLegacyDataPort {
  Future<PayjoinLegacySnapshot> readSnapshot();
}

abstract interface class PayjoinLogPort {
  void write(PayjoinLogEvent event);
}

final class PayjoinUtxo {
  final Outpoint outpoint;
  final Sats value;
  final Uint8List scriptPubkey;
  final Uint8List scriptSig;
  final int sequence;
  final List<Uint8List> witness;
  final Uint8List? redeemScript;
  final Uint8List? witnessScript;
  final bool confirmed;

  PayjoinUtxo({
    required this.outpoint,
    required this.value,
    required this.scriptPubkey,
    required this.confirmed,
    Uint8List? scriptSig,
    this.sequence = 0xFFFFFFFF,
    this.witness = const <Uint8List>[],
    this.redeemScript,
    this.witnessScript,
  }) : scriptSig = scriptSig ?? Uint8List(0) {
    if (outpoint.txId.trim().isEmpty) {
      throw ArgumentError.value(
        outpoint.txId,
        'outpoint.txId',
        'must not be blank',
      );
    }
    if (outpoint.vout < 0) {
      throw ArgumentError.value(
        outpoint.vout,
        'outpoint.vout',
        'must not be negative',
      );
    }
    if (value == Sats.zero) {
      throw ArgumentError.value(value, 'value', 'must be greater than zero');
    }
    if (scriptPubkey.isEmpty) {
      throw ArgumentError.value(
        scriptPubkey,
        'scriptPubkey',
        'must not be empty',
      );
    }
    if (sequence < 0 || sequence > 0xFFFFFFFF) {
      throw ArgumentError.value(
        sequence,
        'sequence',
        'must fit an unsigned 32-bit integer',
      );
    }
  }
}

/// The payjoin state readable from the root database, as it actually shipped.
///
/// Carries no policy: the root `settings` payjoin columns only ever existed in
/// schema 14, which was never released (every tag up to v6.12.5 is on 13), so
/// no installation can hold a user-chosen policy to import. A fresh payjoin
/// database is seeded from `PayjoinPolicy.defaults()` instead.
final class PayjoinLegacySnapshot {
  final int sourceSchemaVersion;
  final List<PayjoinLegacySender> senders;
  final List<PayjoinLegacyReceiver> receivers;

  const PayjoinLegacySnapshot({
    required this.sourceSchemaVersion,
    required this.senders,
    required this.receivers,
  });
}

final class PayjoinLegacySender {
  final String uri;
  final bool isTestnet;
  final String protocolState;
  final String walletId;
  final String originalPsbt;
  final String originalTransactionId;
  final int amountSat;
  final int createdAt;
  final int expireAfterSec;
  final String? proposalPsbt;
  final String? transactionId;
  final bool isExpired;
  final bool isCompleted;

  const PayjoinLegacySender({
    required this.uri,
    required this.isTestnet,
    required this.protocolState,
    required this.walletId,
    required this.originalPsbt,
    required this.originalTransactionId,
    required this.amountSat,
    required this.createdAt,
    required this.expireAfterSec,
    required this.proposalPsbt,
    required this.transactionId,
    required this.isExpired,
    required this.isCompleted,
  });
}

final class PayjoinLegacyReceiver {
  final String id;
  final String address;
  final bool isTestnet;
  final String protocolState;
  final String walletId;
  final String payjoinUri;
  final BigInt maximumFeeRateSatPerVbyte;
  final int createdAt;
  final int expireAfterSec;
  final Uint8List? originalTransaction;
  final String? originalTransactionId;
  final int? amountSat;
  final String? proposalPsbt;
  final String? transactionId;
  final bool isExpired;
  final bool isCompleted;

  const PayjoinLegacyReceiver({
    required this.id,
    required this.address,
    required this.isTestnet,
    required this.protocolState,
    required this.walletId,
    required this.payjoinUri,
    required this.maximumFeeRateSatPerVbyte,
    required this.createdAt,
    required this.expireAfterSec,
    required this.originalTransaction,
    required this.originalTransactionId,
    required this.amountSat,
    required this.proposalPsbt,
    required this.transactionId,
    required this.isExpired,
    required this.isCompleted,
  });
}

/// The same level names and intent as the wallet logger; the host owns delivery and reporting.
/// INFO is for routine traces, FINE for persisted milestones, WARNING for recoverable failures, and SEVERE for reportable faults.
/// Hosts must sanitize causes before forwarding them to logs or reporters.
enum PayjoinLogLevel { info, fine, warning, severe }

/// Which side of the protocol an event is about: the wallet paying (sender)
/// or the wallet being paid (receiver).
enum PayjoinLogRole { sender, receiver }

/// What happened, as a fixed vocabulary.
///
/// The code is the whole message a host can show: call sites never compose
/// text that leaves the package, so each code carries a [description] that
/// reads on its own in an exported log.
enum PayjoinLogCode {
  lifecycle('Routine engine activity'),
  sessionStarted('Session created and stored'),
  sessionResumed('Unfinished session resumed on startup'),
  sessionCompleted('Payjoin transaction seen on the network'),
  sessionAborted('Session ended without a payjoin'),
  expiredWithoutProposal('Expired with no usable proposal recorded locally'),
  expiredWithoutOriginal(
    'Expired with no original transaction recorded locally',
  ),
  expiredMidNegotiation('Expired after the negotiation had started'),
  sessionCancelled('Session cancelled before any payment'),
  sessionStartFailed('Session could not be started'),
  senderKeptAfterPostFailure(
    'Sender session kept after the directory post failed; fallback armed',
  ),
  originalPosted('Original transaction sent to the Payjoin directory'),
  requestReceived('Original transaction received from the sender'),
  proposalSent('Payjoin proposal sent to the sender'),
  proposalReceived('Payjoin proposal received from the receiver'),
  proposalSigned('Payjoin proposal signed'),
  proposalSpendPaused('Proposal paused while wallet spending is unavailable'),
  payjoinBroadcast('Payjoin transaction broadcast'),
  fallbackBroadcast('Original transaction broadcast instead of a payjoin'),
  fallbackObserved('Original transaction seen on the network instead'),
  fallbackBroadcastFailed('Original transaction could not be broadcast'),
  relayFailure('Payjoin directory request failed through every OHTTP relay'),
  relayUnreachable('OHTTP relay did not answer, trying another'),
  directoryUnreachable('Payjoin directory did not answer through any relay'),
  serverRecovered('Payjoin server answers again'),
  walletFailure('Wallet operation failed'),
  signingFailure('Signing failed'),
  broadcastFailure('Broadcast failed'),
  storageFailure('Payjoin storage failed'),
  pollReplayFailed('Poll failed stage=replay'),
  pollRequestFailed('Poll failed stage=request'),
  pollParseFailed('Poll failed stage=parse'),
  pollStoppedFatal('Directory polling stopped after a fatal protocol error'),
  pollRecovered('Poll state recovered'),
  migrationFailure('Payjoin storage migration failed'),
  labelFailure('Transaction labelling failed'),
  watchFailure('Transaction watch failed'),
  fallbackRejected('Original transaction broadcast refused'),
  requestAfterDisable('Request arrived after Payjoin was disabled'),
  requestBelowMinimum('Request below the Payjoin minimum amount'),
  proposalSkipped('Proposal ignored: session already resolved'),
  conflictingBroadcast('Payjoin broadcast after the original was seen');

  final String description;

  const PayjoinLogCode(this.description);
}

final class PayjoinLogEvent {
  final PayjoinLogLevel level;
  final PayjoinLogCode code;
  final PayjoinLogRole? role;
  final String? sessionRef;

  /// One of the app's own Payjoin servers, never a directory read from a
  /// payment request.
  final Uri? server;

  /// What actually went wrong, for the host to report.
  /// Without it a failure reaches the app as a bare [code], which collapses every cause into one signature: a locked database, a rejected broadcast and a failed migration become indistinguishable in crash reports.
  /// Foreign exception text can still contain payment or credential data: hosts must reduce the cause to safe type/status metadata, never forward its raw text to their logs or reporter.
  final Object? error;
  final StackTrace? trace;

  PayjoinLogEvent({
    required this.level,
    required this.code,
    this.role,
    this.sessionRef,
    this.server,
    this.error,
    this.trace,
  }) {
    final sessionRef = this.sessionRef;
    if (sessionRef != null &&
        (sessionRef.length != 16 || sessionRef.contains(RegExp('[^0-9a-f]')))) {
      throw ArgumentError.value(
        sessionRef,
        'sessionRef',
        'must be a privacy-safe 16-character lowercase hex value',
      );
    }
  }
}

/// A local spend barrier is not a failed network broadcast and must never
/// trigger the competing original-transaction fallback.
final class PayjoinSpendBlockedException implements Exception {
  /// The wallet is only busy with another operation: retrying shortly works.
  final bool busy;
  const PayjoinSpendBlockedException({this.busy = false});
}

/// A broadcast that failed before anything was handed to the network. Thrown
/// by a [PayjoinBlockchainPort] only when that is certain; any other failure
/// is treated as a payment that may have gone out.
final class PayjoinBroadcastNotAttemptedException implements Exception {
  const PayjoinBroadcastNotAttemptedException();
}
