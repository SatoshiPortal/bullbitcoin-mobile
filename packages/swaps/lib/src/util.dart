import 'dart:convert';

import 'package:primitives/primitives.dart' show NetworkEnv;
import 'package:bolt11_decoder/bolt11_decoder.dart';
import 'package:crypto/crypto.dart';

/// Proof-of-payment check for submarine swaps: true only when [preimage]
/// (hex) hashes to the payment hash committed in [invoice]. Anything
/// unparseable fails closed — a preimage we cannot verify is a preimage we
/// must not act on.
bool preimageMatchesInvoice({
  required String preimage,
  required String invoice,
}) {
  try {
    final paymentHash =
        Bolt11PaymentRequest(invoice.trim().toLowerCase()).tags
                .firstWhere((t) => t.type == 'payment_hash')
                .data
            as String;
    final bytes = <int>[
      for (var i = 0; i + 2 <= preimage.length; i += 2)
        int.parse(preimage.substring(i, i + 2), radix: 16),
    ];
    if (preimage.length != 64 || bytes.length != 32) return false;
    final digest = sha256.convert(bytes).toString();
    return digest.toLowerCase() == paymentHash.toLowerCase();
  } catch (_) {
    return false;
  }
}

/// One resolved electrum server for a single attempt. Produced by the
/// electrum runner the app injects into the repository.
class ElectrumConnection {
  final String url;
  final bool validateDomain;
  final int timeout;

  const ElectrumConnection({
    required this.url,
    required this.validateDomain,
    required this.timeout,
  });
}

/// The wallet facts the engine acts on: a transaction's presence, direction,
/// what it pays the wallet and its inputs. `isIncoming` is load-bearing — an on-chain settle is only
/// accepted when the spender PAYS the wallet, never for the wallet's own
/// outgoing/change spend. `spendsTxIds` (the previous txids of the tx's
/// inputs) lets a refund-side settle additionally require that the candidate
/// actually spends OUR lockup transaction, not some other tx a hostile
/// backend pointed at. `receivedSat` is what the transaction pays the wallet
/// net of what it spends from it, in bitcoin or L-BTC only.
class SwapWalletTx {
  final String txId;
  final bool isIncoming;
  final int receivedSat;
  final List<String> spendsTxIds;

  const SwapWalletTx({
    required this.txId,
    required this.isIncoming,
    required this.receivedSat,
    this.spendsTxIds = const [],
  });
}

class SwapWalletInfo {
  final String id;
  final bool isLiquid;
  final bool isDefault;
  final String fingerprint;

  const SwapWalletInfo({
    required this.id,
    required this.isLiquid,
    this.isDefault = false,
    this.fingerprint = '',
  });
}

/// Runs [operation] against the app's active electrum servers in priority
/// order (custom-if-set else defaults, never mixing tiers — the app's
/// privacy rule stays behind the app's implementation).
abstract class ElectrumRunner {
  Future<T> run<T>({
    required bool isLiquid,
    required NetworkEnv environment,
    required Future<T> Function(ElectrumConnection connection) operation,
    bool Function(Object error)? isTransient,
  });

  /// Whether the user configured their own servers for this network. A
  /// lookup that would leave the user's servers (a third-party explorer)
  /// must not run when this is true. Implementations answer true when they
  /// cannot tell.
  Future<bool> usesCustomServers({
    required bool isLiquid,
    required NetworkEnv environment,
  });
}

/// What our own chain backend answered to a lockup broadcast.
sealed class LockupBroadcast {
  const LockupBroadcast();
}

final class LockupAccepted extends LockupBroadcast {
  final String txid;

  const LockupAccepted(this.txid);
}

/// The transaction is already in a block.
final class LockupAlreadyInChain extends LockupBroadcast {
  const LockupAlreadyInChain();
}

/// The node refused the transaction (invalid, conflicting, underpaying).
final class LockupRejected extends LockupBroadcast {
  const LockupRejected();
}

/// No answer we can rely on: it may or may not have been relayed.
final class LockupOutcomeUnknown extends LockupBroadcast {
  const LockupOutcomeUnknown();
}

/// The user's own chain backend (their Electrum servers), used to settle a
/// lockup whose broadcast outcome is unknown. Never a third-party explorer.
abstract class LockupChain {
  /// The txid of our signed lockup before it is broadcast. Null when the
  /// signed transaction cannot be decoded.
  Future<String?> txidOf({required String signedTx, required bool isLiquid});

  /// Whether the servers hold our signed lockup [signedTx] under [txid], in
  /// the mempool or a block: one Electrum lookup, never a wallet sync. False
  /// when the server does not know [txid] or holds a different transaction
  /// under it.
  Future<bool> isKnown({
    required String txid,
    required String signedTx,
    required bool isLiquid,
    required NetworkEnv environment,
  });

  /// Broadcasts our already-signed lockup: a finalized PSBT (base64) on
  /// Bitcoin, a signed PSET on Liquid. Recheck [requireAdmission] after any
  /// authorization reads, immediately before admitting the broadcast. A
  /// refusal throws without submitting or clearing the pending transaction.
  Future<LockupBroadcast> broadcast({
    required String signedTx,
    required bool isLiquid,
    required NetworkEnv environment,
    void Function()? requireAdmission,
  });
}

/// A provider id alone cannot select one row when both chains contain it.
final class SwapAmbiguousIdentityException implements Exception {
  const SwapAmbiguousIdentityException();
}

class SwapsException implements Exception {
  final String message;

  SwapsException(this.message);

  @override
  String toString() => message;
}

/// The amount is outside the provider's current limits.
class SwapsAmountOutOfLimitsException implements Exception {
  final int minSat;
  final int maxSat;

  const SwapsAmountOutOfLimitsException({
    required this.minSat,
    required this.maxSat,
  });
}

/// A swap for the same payment already holds or is confirming a lockup.
class SwapInProgressException implements Exception {
  const SwapInProgressException();
}

/// The provider may hold a swap for this payment: a non-outage creation
/// failure left its outcome unknown, or the swap was created and the steps
/// that follow it failed. Never treated as proof that nothing exists.
class SwapCreationUnconfirmedException implements Exception {
  final String message;

  const SwapCreationUnconfirmedException(this.message);

  @override
  String toString() => message;
}

/// A creation failure that happened before the native creation request left
/// the device. Nothing can exist yet, but the request itself was never tried,
/// so this never earns the exchange fallback — only a failure of the request
/// does.
class SwapCreationPreflightException implements Exception {
  final Object cause;

  const SwapCreationPreflightException(this.cause);

  @override
  String toString() => cause.toString();
}

/// The creation request itself failed: Boltz sent no answer, or answered with
/// a 5xx. Boltz creates the swap while serving the request, so the request may
/// still have been served; the accepted exchange-fallback rule treats this
/// explicit request-outage classification as permission to use the exchange
/// anyway. Nothing else is ever wrapped in it, so a preflight, refusal,
/// redirect, malformed response or post-response failure cannot fall back.
class SwapCreationUnavailableException implements Exception {
  final String message;

  const SwapCreationUnavailableException(this.message);

  @override
  String toString() => message;
}

/// Whether [error] is Boltz refusing a creation request it did receive: only
/// a parsed HTTP 4xx answer proves the server declined the request, so nothing
/// was created. A statusless native validation or protocol error is not a
/// refusal — Boltz may have answered before the native factory rejected what
/// it read — and neither is 418, which the engine treats as no answer. Amount
/// limits are only a refusal when preflight, where [SwapCreationAttempt]
/// wraps them before this predicate is consulted.
bool isSwapCreationRefusal(Object error) =>
    error is BoltzApiException && _isAnsweredRefusal(error.statusCode);

bool _isAnsweredRefusal(int? statusCode) =>
    statusCode != null &&
    statusCode >= 400 &&
    statusCode < 500 &&
    statusCode != 418;

/// Whether [error] is the creation request itself failing: Boltz never
/// answered (a statusless transport/IO/WebSocket error) or answered with a
/// 5xx. 418 is excluded even though the engine treats it as unreachable —
/// Boltz answered it, and the swap it describes may exist. A 4xx refusal is
/// excluded too: it proves Boltz declined the request.
bool isSwapCreationOutage(Object error) =>
    error is BoltzApiException &&
    switch (error.statusCode) {
      null =>
        error.kind == 'HTTP' || error.kind == 'IO' || error.kind == 'WebSocket',
      final code => code >= 500 && code < 600,
    };

/// The one boundary that decides what a creation failure proves: before
/// [send] nothing was sent, a refusal *by* [send] shows Boltz declined, a
/// request outage *by* [send] is the one failure the fallback may act on, and
/// once [send] returned the swap exists whatever fails next.
class SwapCreationAttempt {
  bool _requested = false;
  bool _returned = false;

  /// Sends the native creation request and records that it left the device.
  /// Call it only once every argument is ready, immediately before the native
  /// factory: the awaits that prepare the request still prove nothing exists.
  Future<T> send<T>(Future<T> Function() request) async {
    _requested = true;
    final created = await request();
    _returned = true;
    return created;
  }

  /// The error to raise for [error]. Before the request it is wrapped as
  /// [SwapCreationPreflightException] so its original meaning can be restored;
  /// a refusal of the request itself is raised unchanged; a request outage is
  /// wrapped as [SwapCreationUnavailableException], the only failure the
  /// exchange fallback accepts; everything else is an unconfirmed creation,
  /// because Boltz re-checks the quote and records the swap inside the request
  /// it answered. Programmer errors are not creation failures and the caller
  /// rethrows them instead.
  Object classify(Object error) {
    if (!_requested) return SwapCreationPreflightException(error);
    if (!_returned) {
      if (isSwapCreationRefusal(error)) return error;
      if (isSwapCreationOutage(error)) {
        return SwapCreationUnavailableException(_messageOf(error));
      }
    }
    return SwapCreationUnconfirmedException(error.toString());
  }
}

String _messageOf(Object error) =>
    error is BoltzApiException ? error.message : error.toString();

/// Kind of the error a claim ends with when its cooperative attempt failed
/// after the preimage went to Boltz; [BoltzApiException.causeKind] is what
/// failed.
const preimageSentKind = 'PreimageSent';

/// The lockup timeout was reached: a swap state, not an unreachable server,
/// whatever its message says.
const lockupTimeoutKinds = {'LockupTimeoutReached'};

/// Boltz's lockup holds less than the swap was created for: never claimed.
const lockupUnderfundedKinds = {'LockupUnderfunded'};

/// The server answered a broadcast with an error: its node refused it.
const broadcastRejectedKinds = {'BroadcastRejected'};

/// No unspent output is listed for the lockup and a confirmed transaction
/// spends it.
const lockupSpentKinds = {'LockupSpent'};

/// A call to the Boltz backend failed. [kind] is boltz-client's error
/// variant name and [causeKind] the variant it wraps, for `PreimageSent`;
/// [statusCode] is set only when Boltz answered with a non-2xx status, so a
/// null code with an `HTTP`/`IO` kind means no answer at all.
class BoltzApiException implements Exception {
  final String kind;
  final String message;
  final String? causeKind;
  final int? statusCode;

  BoltzApiException({
    required this.kind,
    required this.message,
    this.causeKind,
    this.statusCode,
  });

  bool get preimageSent => kind == preimageSentKind;

  /// The error, or for `PreimageSent` the error it wraps, is one of [kinds].
  bool failedWith(Set<String> kinds) =>
      kinds.contains(kind) || (preimageSent && kinds.contains(causeKind));

  bool get isUnreachable => switch (statusCode) {
    _ when preimageSent => false,
    null => kind == 'HTTP' || kind == 'IO' || kind == 'WebSocket',
    final code => code >= 500 || code == 418,
  };

  bool get isInvoiceExpiryTooShort {
    if (statusCode != 400) return false;

    // boltz-client appends the JSON response after the HTTP status.
    final separator = message.indexOf(',');
    if (separator == -1) return false;
    try {
      return switch (jsonDecode(message.substring(separator + 1))) {
        {'error': 'invoice expiry too short'} => true,
        _ => false,
      };
    } on FormatException {
      return false;
    }
  }

  @override
  String toString() => message;
}
