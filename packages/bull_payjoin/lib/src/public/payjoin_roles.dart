import 'package:bull_payjoin/src/domain/payjoin_failure.dart';
import 'package:bull_payjoin/src/domain/payjoin_policy.dart';
import 'package:bull_payjoin/src/domain/payjoin_requests.dart';
import 'package:bull_payjoin/src/domain/payjoin_session.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

abstract interface class PayjoinSender {
  /// Retry the same retained proposal; never creates another payment.
  @useResult
  Future<Result<PayjoinSession, PayjoinFailure>> retryProposal(
    String sessionId,
  );

  @useResult
  Future<Result<PayjoinSenderSession, PayjoinFailure>> start(
    StartPayjoinSender request,
  );

  @useResult
  Future<Result<PayjoinSession, PayjoinFailure>> broadcastOriginal(
    String sessionId,
  );

  @useResult
  Future<Result<bool, PayjoinFailure>> canBroadcastOriginal(String sessionId);
}

abstract interface class PayjoinReceiver {
  @useResult
  Future<Result<PayjoinReceiverSession, PayjoinFailure>> start(
    StartPayjoinReceiver request,
  );

  @useResult
  Future<Result<void, PayjoinFailure>> cancel(String sessionId);

  @useResult
  Future<Result<void, PayjoinFailure>> disableAll();
}

abstract interface class PayjoinSessions {
  @useResult
  Future<Result<PayjoinSession?, PayjoinFailure>> byId(String sessionId);

  /// Looks up a sender by its payment request on [network], including aliases of the stored URI.
  /// An invalid request is treated as not found.
  @useResult
  Future<Result<PayjoinSenderSession?, PayjoinFailure>> senderByRequestUri({
    required BitcoinNetwork network,
    required String requestUri,
  });

  @useResult
  Future<Result<List<PayjoinSession>, PayjoinFailure>> byTransactionId(
    String transactionId,
  );

  @useResult
  Future<Result<List<PayjoinSession>, PayjoinFailure>> list(
    PayjoinSessionFilter filter,
  );

  /// Session updates, optionally narrowed to [sessionIds] and to one
  /// [network]. An id is only unique within its network, so a caller holding
  /// an id must also pass its network to avoid hearing another network's
  /// session of the same id.
  Stream<Result<PayjoinSession, PayjoinFailure>> watch({
    Set<String>? sessionIds,
    BitcoinNetwork? network,
  });

  /// The outpoints [network]'s unfinished sessions hold, and only those: a
  /// txid/vout is an identity per chain, so another network's session must
  /// never freeze this network's coin selection.
  @useResult
  Future<Result<Set<Outpoint>, PayjoinFailure>> reservedOutpoints({
    required BitcoinNetwork network,
  });

  /// The session's transaction the network already knows (its original or
  /// its payjoin transaction, after a fresh lookup), or null when neither is
  /// visible. An expired session carries no broadcast outcome; this is how
  /// a caller tells "nothing went out" from "the fallback went out and its
  /// bookkeeping did not" before offering the payment again.
  @useResult
  Future<Result<String?, PayjoinFailure>> visibleTransaction(String sessionId);

  /// Every input an unfinished session holds, with its owning session. A
  /// failed read is an error, never an empty list.
  @useResult
  Future<Result<List<PayjoinInputReservation>, PayjoinFailure>>
  inputReservations();
}

abstract interface class PayjoinPolicyAccess {
  @useResult
  Future<Result<PayjoinPolicy, PayjoinFailure>> load();

  Stream<Result<PayjoinPolicy, PayjoinFailure>> watch();

  @useResult
  Future<Result<PayjoinPolicy, PayjoinFailure>> setActionEnabled(
    PayjoinAction action, {
    required bool enabled,
  });

  @useResult
  Future<Result<PayjoinPolicy, PayjoinFailure>> setMinimumAmount(Sats amount);

  @useResult
  Future<Result<PayjoinPolicy, PayjoinFailure>> setSessionLifetime(
    Duration lifetime,
  );
}

abstract interface class PayjoinDiagnostics {
  @useResult
  Future<Result<PayjoinRelayHealth, PayjoinFailure>> relayHealth({
    required BitcoinNetwork network,
  });
}
