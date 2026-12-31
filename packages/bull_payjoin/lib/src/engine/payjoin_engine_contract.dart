import 'dart:async';

import 'package:bull_payjoin/src/domain/payjoin_failure.dart';
import 'package:bull_payjoin/src/domain/payjoin_policy.dart';
import 'package:bull_payjoin/src/domain/payjoin_requests.dart';
import 'package:bull_payjoin/src/domain/payjoin_session.dart'
    show PayjoinInputReservation;
import 'package:bull_payjoin/src/engine/payjoin.dart';
import 'package:bull_payjoin/src/engine/pdk_payjoin_datasource.dart'
    show ReceiverDirectory;
import 'package:primitives/primitives.dart';

abstract class PayjoinRepository {
  Stream<Payjoin> get payjoinStream;
  Future<bool> checkOhttpRelayHealth({required BitcoinNetwork network});
  Future<List<Payjoin>> getPayjoins({
    String? walletId,
    bool onlyOngoing = false,
    BitcoinNetwork? network,
  });
  Future<Payjoin?> getPayjoinById(String payjoinId);
  Future<PayjoinSender?> senderByRequestUri({
    required BitcoinNetwork network,
    required String requestUri,
  });
  Future<List<Payjoin>> getPayjoinsByTxId(String txId);

  /// The outpoints [network]'s unfinished sessions hold.
  ///
  /// An outpoint is only an identity together with its chain: the same
  /// txid/vout can exist on another network, whose session must never freeze
  /// this one's coin selection.
  Future<List<({String txId, int vout})>> getUtxosFrozenByOngoingPayjoins({
    required BitcoinNetwork network,
  });

  /// The inputs of [getUtxosFrozenByOngoingPayjoins], each with its session.
  ///
  /// [network] narrows the read; left null every network's reservations are
  /// returned, because each value carries the network that owns it.
  Future<List<PayjoinInputReservation>> getInputReservations({
    BitcoinNetwork? network,
  });

  /// Discovers a directory and the OHTTP keys it publishes on [network] for a
  /// receiver that [isTrade] describes, refusing before the network when the
  /// policy does not permit that receiver.
  ///
  /// Kept apart from [createPayjoinReceiver] so the caller can run discovery
  /// alongside its own fee estimate. Creation then uses that directory for
  /// the key post of a non-trade receiver.
  Future<ReceiverDirectory?> discoverReceiverDirectory({
    required BitcoinNetwork network,
    required bool isTrade,
    Duration Function()? preparationRemaining,
  });

  /// [amountSat] pins the amount inside the generated BIP21 URI, for callers
  /// that know it upfront and cannot revise the URI later. Left null, the URI
  /// carries no amount and the caller composes one.
  ///
  /// [directory] is the result of [discoverReceiverDirectory].
  Future<PayjoinReceiver> createPayjoinReceiver({
    required String walletId,
    required BitcoinNetwork network,
    required String address,
    required BigInt maxFeeRateSatPerVb,
    required int expireAfterSec,
    required ReceiverDirectory directory,
    int? amountSat,
    bool isTrade = false,
    Duration Function()? preparationRemaining,
  });
  Future<PayjoinSender> createPayjoinSender({
    required String walletId,
    required BitcoinNetwork network,
    required String bip21,
    required String originalPsbt,
    required int amountSat,
    required double networkFeesSatPerVb,
    required int expireAfterSec,
    PayjoinOriginalAdmission? admitOriginal,
  });
  Future<bool> canManuallyBroadcastOriginal(String payjoinId);
  Future<Result<Payjoin, PayjoinFailure>> tryBroadcastOriginalTransaction(
    Payjoin payjoin,
  );

  /// Abandons a single receiver session on the user's behalf, settling it the
  /// same way a global disable would.
  ///
  /// An idle session is simply dropped. One already holding the sender's
  /// original transaction is declined and that transaction is broadcast, so the
  /// payment still lands as a plain send. One that already sent a proposal is
  /// left alone and watched: the sender owns the outcome from that point.
  ///
  /// Does nothing when the session is unknown or already terminal.
  Future<void> cancelReceiver(String payjoinId);

  /// Stops the receivers [policy] does not permit that have not committed a
  /// proposal yet: a buy order payout survives turning off receiving from
  /// users, and the other way round.
  Future<void> settleReceiversNotPermittedBy(PayjoinPolicy policy);

  /// Stops every receiver that has not committed a proposal yet, whatever the
  /// policy. Backs the public disableAll().
  Future<void> settleAllReceivers();

  /// Resumes polling/watching for every unfinished payjoin session left over
  /// from a previous app run. The foreground composition root calls this
  /// explicitly after dependency registration; background locators must not
  /// start protocol work.
  Future<void> resumePayjoinsOnStartup();
}
