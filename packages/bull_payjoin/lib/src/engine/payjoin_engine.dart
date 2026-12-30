import 'dart:async';

// ignore_for_file: prefer_initializing_formals

import 'package:bull_payjoin/src/data/local_payjoin_datasource.dart';
import 'package:bull_payjoin/src/data/payjoin_input_pair_model.dart';
import 'package:bull_payjoin/src/data/payjoin_model.dart';
import 'package:bull_payjoin/src/data/payjoin_policy_store.dart';
import 'package:bull_payjoin/src/domain/payjoin_policy.dart';
import 'package:bull_payjoin/src/engine/payjoin.dart';
import 'package:bull_payjoin/src/engine/payjoin_admission.dart';
import 'package:bull_payjoin/src/engine/payjoin_engine_contract.dart';
import 'package:bull_payjoin/src/engine/payjoin_engine_exception.dart';
import 'package:bull_payjoin/src/engine/payjoin_logger.dart';
import 'package:bull_payjoin/src/engine/pdk_payjoin_datasource.dart';
import 'package:meta/meta.dart';
import 'package:synchronized/synchronized.dart';
import 'package:bull_payjoin/bull_payjoin.dart' as api;
import 'package:primitives/primitives.dart' as primitives;
import 'package:primitives/primitives.dart' show Err, Ok, Result;

class PayjoinRepositoryImpl implements PayjoinRepository {
  final LocalPayjoinDatasource _localPayjoinDatasource;
  final PdkPayjoinDatasource _pdkPayjoinDatasource;
  final api.PayjoinWalletPort _wallet;
  final api.PayjoinBlockchainPort _blockchain;
  final api.PayjoinTransactionPort _transactions;
  final PayjoinPolicyStore _policy;
  final api.PayjoinLabelsPort _labels;
  final api.PayjoinCodecPort _codec;
  final api.PayjoinInputAdmission? _admitInputs;
  // Shared across receiver sessions so two proposals cannot select the same
  // wallet UTXO before either proposal has been persisted.
  final Lock _utxoSelectionLock;
  final Lock _resumeLock;
  final PayjoinLogger _log;

  // All effects for one protocol session run in order. These locks are kept
  // until repository disposal so a lock is never replaced while callbacks are
  // queued on it. Keyed by network and id: one id may name a session on each
  // network, and their effects never serialize against each other.
  final Map<_SessionRef, Lock> _sessionLocks = {};
  final Map<_SessionRef, Completer<void>> _publishingPqReceivers = {};
  int _receiverPublicationRollbacks = 0;

  /// Shared across screens for the lifetime of this engine. A cold restart
  /// restores the previous immediate-fallback behavior without a schema change.
  final Map<_SessionRef, DateTime> _receiverFallbackAvailableAt = {};
  static const receiverSenderWait = Duration(seconds: 60);

  final StreamController<Payjoin> _payjoinStreamController;

  final Map<_SessionRef, _ProposalRetry> _proposalRetries = {};
  final Set<_SessionRef> _manualProposalRetries = {};
  // Unproposed senders whose original this engine already sent at expiry: one
  // automatic send per session and per run, replays included.
  final Set<_SessionRef> _originalsSentAtExpiry = {};
  bool _disposed = false;

  @visibleForTesting
  Duration proposalRetryWindow = const Duration(seconds: 30);
  static const proposalRetryLimit = 3;

  api.PayjoinSpendBlockedFailure? proposalSpendFailure({
    required primitives.BitcoinNetwork network,
    required String id,
  }) => _proposalRetries.containsKey((network: network, id: id))
      ? const api.PayjoinSpendBlockedFailure()
      : null;

  // Per-session subscriptions watching for a completed payjoin transaction to
  // appear on-chain, keyed by (network, payjoin id, txid). Kept so each can be
  // cancelled once its transaction is seen (the watch stream re-emits on every
  // sync), on expiry, or on teardown. This is the only long-lived
  // subscription state in this otherwise fire-and-forget singleton, so its
  // hygiene lives entirely in _watchForBroadcast / _stopWatching / dispose.
  final Map<String, StreamSubscription<void>> _broadcastWatchers = {};

  // Per-session active-poll timers complementing _broadcastWatchers: each one
  // periodically forces a sync'd wallet-transaction lookup so completion does
  // not depend on some unrelated wallet sync happening to run (see
  // _watchForBroadcast). Keyed like the watchers, cancelled together with the
  // passive watcher in _stopWatching / dispose.
  final Map<String, Timer> _broadcastPollTimers = {};

  // Mirrors _broadcastWatchers/_broadcastPollTimers but for the ORIGINAL
  // transaction instead of the real payjoin one — the safety net for
  // "the counterparty fell back independently and we'd otherwise never find
  // out" (see _watchForFallback). Armed as soon as originalTxId is known
  // (session creation for a sender, request-received for a receiver) and
  // runs alongside any later _watchForBroadcast for the same session:
  // whichever of the two lands on-chain first resolves the session, and
  // _stopWatching tears down both together.
  final Map<String, StreamSubscription<void>> _fallbackWatchers = {};
  final Map<String, Timer> _fallbackPollTimers = {};

  // Datasource stream subscriptions, cancelled on dispose.
  final List<StreamSubscription<void>> _datasourceSubscriptions = [];

  /// Delay between the automatic original-broadcast fallback retries (see
  /// [_broadcastOriginalWithRetry]). Mutable only so tests can zero it out to
  /// avoid real-time waits (and the timer bleed they cause across tests);
  /// production keeps the 1s default.
  @visibleForTesting
  Duration fallbackRetryDelay = const Duration(seconds: 1);

  PayjoinRepositoryImpl({
    required this._localPayjoinDatasource,
    required this._pdkPayjoinDatasource,
    required this._log,
    required api.PayjoinWalletPort wallet,
    required api.PayjoinBlockchainPort blockchain,
    required api.PayjoinTransactionPort transactions,
    required PayjoinPolicyStore policy,
    required api.PayjoinLabelsPort labels,
    required api.PayjoinCodecPort codec,
    api.PayjoinInputAdmission? admitInputs,
  }) : _wallet = wallet,
       _codec = codec,
       _admitInputs = admitInputs,
       _blockchain = blockchain,
       _transactions = transactions,
       _policy = policy,
       _labels = labels,
       _utxoSelectionLock = Lock(),
       _resumeLock = Lock(),
       _payjoinStreamController = StreamController<Payjoin>.broadcast() {
    // Listen to payjoin events from the datasource and process them
    _datasourceSubscriptions.addAll([
      _pdkPayjoinDatasource.requestsForReceivers.listen(_processPayjoinRequest),
      _pdkPayjoinDatasource.proposalsForSenders.listen(_processPayjoinProposal),
      _pdkPayjoinDatasource.expiredPayjoins.listen(_processExpiredPayjoin),
    ]);

    // The foreground composition root explicitly starts session recovery.
    // Registration alone must not start protocol work in background locators.
  }

  DateTime? receiverFallbackAvailableAt({
    required primitives.BitcoinNetwork network,
    required String id,
  }) => _receiverFallbackAvailableAt[(network: network, id: id)];

  /// Refuses [network] when this build holds no usable transport for it — a
  /// regtest trust that is missing or stale, or a stack that serves no
  /// directory. No request is made: an operation is refused before its first
  /// effect, and only that network's operation fails.
  void requireTransport(primitives.BitcoinNetwork network) =>
      _pdkPayjoinDatasource.requireTransport(network);

  bool _isWaitingForSender(Payjoin payjoin) {
    final until = receiverFallbackAvailableAt(
      network: payjoin.network,
      id: payjoin.id,
    );
    return payjoin is PayjoinReceiver &&
        payjoin.isOngoing &&
        until != null &&
        DateTime.now().isBefore(until);
  }

  /// Releases all long-lived subscriptions and closes the payjoin stream.
  /// The production singleton lives for the whole app session and is never
  /// disposed, but tests (and any future teardown) need a clean exit.
  ///
  /// Also tears down the datasource so its per-session polling timers and
  /// event controllers don't outlive this repository — this repository owns
  /// the datasource's lifecycle (it's the sole subscriber to its streams).
  Future<void> dispose() async {
    _disposed = true;
    // Storage must remain available until any unpublished receiver can roll back.
    if (_publishingPqReceivers.isNotEmpty) {
      await Future.wait(
        _publishingPqReceivers.values.map((publication) => publication.future),
      );
    }
    for (final retry in _proposalRetries.values) {
      retry.stop();
      retry.expiryTimer?.cancel();
      await retry.subscription?.cancel();
    }
    _proposalRetries.clear();
    _originalsSentAtExpiry.clear();
    for (final timer in _broadcastPollTimers.values) {
      timer.cancel();
    }
    _broadcastPollTimers.clear();
    for (final sub in _broadcastWatchers.values) {
      await sub.cancel();
    }
    _broadcastWatchers.clear();
    for (final timer in _fallbackPollTimers.values) {
      timer.cancel();
    }
    _fallbackPollTimers.clear();
    for (final sub in _fallbackWatchers.values) {
      await sub.cancel();
    }
    _fallbackWatchers.clear();
    for (final sub in _datasourceSubscriptions) {
      await sub.cancel();
    }
    _datasourceSubscriptions.clear();
    _receiverFallbackAvailableAt.clear();
    await _pdkPayjoinDatasource.dispose();
    await _payjoinStreamController.close();
  }

  Future<T> _io<T>(Future<T> Function() operation) async {
    // An admitted opaque call finishes and records its outcome; no post-effect guard.
    return operation();
  }

  /// One session's identity in this engine's in-memory state: the same id on
  /// two networks names two independent sessions.
  _SessionRef _refOf(PayjoinModel model) =>
      (network: model.network, id: model.id);

  _SessionRef _refOfEntity(Payjoin payjoin) =>
      (network: payjoin.network, id: payjoin.id);

  Future<PayjoinReceiverModel?> _fetchReceiver(_SessionRef ref) =>
      _localPayjoinDatasource.fetchReceiver(network: ref.network, id: ref.id);

  Future<PayjoinSenderModel?> _fetchSender(_SessionRef ref) =>
      _localPayjoinDatasource.fetchSender(network: ref.network, uri: ref.id);

  Future<PayjoinModel?> _fetchModel(_SessionRef ref) async =>
      await _fetchReceiver(ref) ?? await _fetchSender(ref);

  /// In-memory key of one session, and of one watched transaction of it.
  /// Both separate a network, an id and a txid with '|', which none of them
  /// can contain on its own (a network is a persistence code, a receiver id is
  /// a 16-hex-char sha256 prefix, a sender id a percent-encoded BIP21 URI).
  static String _sessionKey(_SessionRef ref) =>
      '${ref.network.persistenceCode}|${ref.id}';

  static String _watchKey(_SessionRef ref, String txId) =>
      '${_sessionKey(ref)}|$txId';

  @override
  Stream<Payjoin> get payjoinStream => _payjoinStreamController.stream;

  Future<T> _withSessionLock<T>(_SessionRef ref, Future<T> Function() action) =>
      _sessionLocks.putIfAbsent(ref, Lock.new).synchronized(action);

  Future<void> _publishInputReservation({
    required String walletId,
    required String sessionId,
    required primitives.BitcoinNetwork network,
    required Set<primitives.Outpoint> Function() readInputs,
    required Future<void> Function() persist,
    Object? witness,
  }) async {
    final admission = _admitInputs;
    if (admission == null) {
      // Only the in-memory engine and storage tests construct an engine
      // without a native wallet writer.
      await persist();
      return;
    }
    if (witness == null) {
      throw const api.PayjoinSpendBlockedException(busy: false);
    }
    switch (await admission(
      walletId: walletId,
      network: network,
      inputs: readInputs(),
      sessionId: sessionId,
      witness: witness,
      persist: persist,
    )) {
      case Ok():
        return;
      case Err(failure: api.PayjoinSpendBlockedFailure(:final busy)):
        throw api.PayjoinSpendBlockedException(busy: busy);
      case Err():
        throw const PayjoinEngineException(
          'Input reservation was not admitted',
        );
    }
  }

  /// Every row carrying [id], across networks. An id is only unique within its
  /// network, so an id that names more than one session is refused rather than
  /// resolved to whichever row happened to come back first.
  Future<PayjoinModel?> _resolveById(String id) async {
    final receivers = await _localPayjoinDatasource.fetchReceiversAnyNetwork(
      id,
    );
    final senders = await _localPayjoinDatasource.fetchSendersAnyNetwork(id);
    final matches = <PayjoinModel>[...receivers, ...senders];
    if (matches.length > 1) {
      throw const PayjoinEngineException(
        'Payjoin session id is ambiguous across networks',
      );
    }
    return matches.firstOrNull;
  }

  @override
  Future<Payjoin?> getPayjoinById(String payjoinId) async {
    while (true) {
      final rollbacks = _receiverPublicationRollbacks;
      final model = await _resolveById(payjoinId);
      if (model == null) return null;
      if (model is PayjoinReceiverModel) {
        if (rollbacks != _receiverPublicationRollbacks) continue;
        if (_publishingPqReceivers.containsKey(_refOf(model))) return null;
      }
      if (model is PayjoinSenderModel && model.isAwaitingAdmission) return null;
      return model.toEntity();
    }
  }

  @override
  Future<PayjoinSender?> senderByRequestUri({
    required primitives.BitcoinNetwork network,
    required String requestUri,
  }) async {
    final PreparedSenderRequest request;
    try {
      request = _pdkPayjoinDatasource.prepareSenderRequest(requestUri);
    } on NoValidPayjoinBip21Exception {
      return null;
    }
    final model = await _fetchSender((network: network, id: request.id));
    if (model == null || model.isAwaitingAdmission) return null;
    return model.toEntity() as PayjoinSender;
  }

  @override
  Future<List<Payjoin>> getPayjoins({
    String? walletId,
    bool onlyOngoing = false,
    primitives.BitcoinNetwork? network,
  }) async {
    while (true) {
      final rollbacks = _receiverPublicationRollbacks;
      final models = await _localPayjoinDatasource.fetchAll(
        walletId: walletId,
        onlyUnfinished: onlyOngoing,
        network: network,
      );
      // A snapshot taken during publication can outlive the row's rollback.
      if (rollbacks != _receiverPublicationRollbacks) continue;
      return [
        for (final model in models)
          if (model is! PayjoinSenderModel || !model.isAwaitingAdmission)
            if (model is! PayjoinReceiverModel ||
                !_publishingPqReceivers.containsKey(_refOf(model)))
              model.toEntity(),
      ];
    }
  }

  @override
  Future<List<Payjoin>> getPayjoinsByTxId(String txId) async {
    final payjoinModels = await _localPayjoinDatasource.fetchByTxId(txId);

    return [
      for (final model in payjoinModels)
        if (model is! PayjoinSenderModel || !model.isAwaitingAdmission)
          model.toEntity(),
    ];
  }

  @override
  Future<bool> checkOhttpRelayHealth() async {
    // Mainnet and testnet share the production fleet, so one membership asks
    // the same question; regtest operators are never probed from here.
    return await _pdkPayjoinDatasource.fetchDirectoryKeys(
          network: primitives.BitcoinNetwork.mainnet,
        ) !=
        null;
  }

  @override
  Future<List<({String txId, int vout})>> getUtxosFrozenByOngoingPayjoins({
    required primitives.BitcoinNetwork network,
  }) async => [
    for (final reservation in await getInputReservations(network: network))
      (txId: reservation.outpoint.txId, vout: reservation.outpoint.vout),
  ];

  @override
  Future<List<api.PayjoinInputReservation>> getInputReservations({
    primitives.BitcoinNetwork? network,
  }) async {
    final payjoins = await _localPayjoinDatasource.fetchAll(
      onlyUnfinished: true,
      includeExpiredReservations: true,
      network: network,
    );
    final reservations = <api.PayjoinInputReservation>[];
    for (final payjoin in payjoins) {
      // A receiver stops polling the directory once the request arrives, so
      // elapsed expiry must release its coin even without a live expiry event.
      if (payjoin is PayjoinReceiverModel && payjoin.isExpiryTimePassed) {
        continue;
      }
      // A receiver holds the inputs of its proposal, a sender those of its
      // original; a receiver with no proposal yet holds nothing.
      final (psbt, role) = switch (payjoin) {
        PayjoinReceiverModel(:final proposalPsbt) => (
          proposalPsbt,
          api.PayjoinParty.recipient,
        ),
        PayjoinSenderModel(:final originalPsbt) => (
          originalPsbt,
          api.PayjoinParty.sender,
        ),
      };
      if (psbt == null) continue;
      // An undecodable row throws: an unreadable reservation is never none.
      final remoteInputs = switch (payjoin) {
        PayjoinReceiverModel(originalTxBytes: final original?) =>
          _codec.decodeTransaction(original).inputs.toSet(),
        _ => const <primitives.Outpoint>{},
      };
      for (final outpoint in _codec.decodePsbt(psbt).inputs) {
        if (remoteInputs.contains(outpoint)) continue;
        reservations.add(
          api.PayjoinInputReservation(
            outpoint: outpoint,
            sessionId: payjoin.id,
            role: role,
            walletId: payjoin.walletId,
            network: payjoin.network,
            status: api.PayjoinStatus.values.byName(payjoin.status.name),
          ),
        );
      }
    }
    return reservations;
  }

  @override
  Future<ReceiverDirectory?> discoverReceiverDirectory({
    required primitives.BitcoinNetwork network,
    required bool isTrade,
    Duration Function()? preparationRemaining,
  }) async {
    // Refused before the network, exactly like the creation that follows: a
    // receiver the policy does not permit must not discover keys either.
    final policy = await _policy.load();
    if (!_isReceiverPermitted(policy, isTrade: isTrade)) {
      throw StateError('Payjoin is disabled for this receiver');
    }
    final remaining = preparationRemaining?.call();
    if (remaining == null) {
      return _pdkPayjoinDatasource.fetchDirectoryKeys(network: network);
    }
    if (remaining <= Duration.zero || !payjoinAdmitted()) return null;
    return _pdkPayjoinDatasource.fetchDirectoryKeys(
      network: network,
      timeout: remaining,
    );
  }

  @override
  Future<PayjoinReceiver> createPayjoinReceiver({
    required String walletId,
    required String address,
    required primitives.BitcoinNetwork network,
    required BigInt maxFeeRateSatPerVb,
    required int expireAfterSec,
    required ReceiverDirectory directory,
    int? amountSat,
    bool isTrade = false,
    Duration Function()? preparationRemaining,
  }) async {
    final initialPolicy = await _policy.load();
    if (!_isReceiverPermitted(initialPolicy, isTrade: isTrade)) {
      throw StateError('Payjoin is disabled for this receiver');
    }

    Future<bool> pqPermitted() async {
      if (_disposed || !payjoinAdmitted()) return false;
      final policy = await _policy.load();
      return !_disposed && payjoinAdmitted() && policy.receiveEnabled;
    }

    final model = await _pdkPayjoinDatasource.createReceiver(
      walletId: walletId,
      network: network,
      address: address,
      maxFeeRateSatPerVb: maxFeeRateSatPerVb,
      expireAfterSec: expireAfterSec,
      directory: directory,
      amountSat: amountSat,
      isTrade: isTrade,
      pqPreparation: isTrade
          ? null
          : (
              remaining:
                  preparationRemaining ?? () => const Duration(seconds: 15),
              permitted: pqPermitted,
              policyRevoked: _policy
                  .watch()
                  .where((policy) => !policy.receiveEnabled)
                  .map<void>((_) {}),
            ),
    );

    Future<void> requirePqPublication() async {
      if (!await pqPermitted() ||
          model.expiresAt <= DateTime.now().millisecondsSinceEpoch ~/ 1000) {
        throw const ReceiveCreationException(
          'Payjoin receiver publication stopped',
        );
      }
    }

    final ref = _refOf(model);
    return _withSessionLock(ref, () async {
      var stored = false;
      var settled = false;
      var releasePublication = true;
      final publication = isTrade ? null : Completer<void>();
      if (publication != null) {
        if (_publishingPqReceivers.containsKey(ref)) {
          throw const ReceiveCreationException(
            'A Payjoin receiver publication is already pending',
          );
        }
        _publishingPqReceivers[ref] = publication;
      }
      try {
        if (isTrade) {
          await _localPayjoinDatasource.storeReceiver(model);
          stored = true;
          final policy = await _policy.load();
          if (!_isReceiverPermitted(policy, isTrade: true)) {
            await _settleReceiverAfterDisable(model);
            settled = true;
            throw StateError(
              'Payjoin was disabled while creating the receiver',
            );
          }
        } else {
          // The mailbox contains only the key message. Keep the URI private until the checked row is durable.
          await requirePqPublication();
          await _localPayjoinDatasource.storeReceiver(
            model,
            beforeCommit: requirePqPublication,
          );
          stored = true;
          await requirePqPublication();
        }

        final receiver = model.toEntity() as PayjoinReceiver;
        _log.fine(
          code: api.PayjoinLogCode.sessionStarted,
          role: api.PayjoinLogRole.receiver,
          sessionRef: receiver.logRef,
        );
        _pdkPayjoinDatasource.startListeningForRequest(model);
        return receiver;
      } catch (_) {
        // A concurrent resume may have started polling after persistence.
        _pdkPayjoinDatasource.stopPolling(network: model.network, id: model.id);
        if (stored && !settled) {
          // The row is still idle while this session lock is held. If another
          // path already settled it, the conditional delete is a no-op.
          // Keep an uncertain rollback concealed in this runtime if storage fails.
          releasePublication = isTrade;
          final deleted = await _localPayjoinDatasource.deleteIdleReceiver(
            network: model.network,
            id: model.id,
          );
          if (!isTrade) {
            if (!deleted && await _fetchReceiver(ref) != null) {
              throw const ReceiveCreationException(
                'Could not withdraw the unpublished Payjoin receiver',
              );
            }
            _receiverPublicationRollbacks++;
          }
          releasePublication = true;
        }
        rethrow;
      } finally {
        if (!isTrade && releasePublication) {
          _publishingPqReceivers.remove(ref);
        }
        publication?.complete();
      }
    });
  }

  @override
  Future<PayjoinSender> createPayjoinSender({
    required String walletId,
    required primitives.BitcoinNetwork network,
    required String bip21,
    required String originalPsbt,
    required int amountSat,
    required double networkFeesSatPerVb,
    int? expireAfterSec,
    api.PayjoinOriginalAdmission? admitOriginal,
  }) async {
    final request = _pdkPayjoinDatasource.prepareSenderRequest(bip21);
    final ref = (network: network, id: request.id);
    return _withSessionLock(ref, () async {
      // A sender id is the canonical payment request.
      // Reject a live or resolved duplicate before posting another original proposal to the directory; only an expired payment with no known broadcast outcome is retryable.
      final existing = await _fetchSender(ref);
      final canRetry =
          existing != null &&
          existing.isExpired &&
          !existing.hasNetworkEvidence &&
          !existing.isCompleted &&
          !existing.isAborted;
      if (existing != null && !canRetry) {
        throw PayjoinSessionConflictException(existing.id);
      }

      final PayjoinSenderModel model;
      PayjoinSenderModel? persistedAttempt;
      var attemptStored = false;
      var publicationAdmitted = false;
      try {
        model = await _pdkPayjoinDatasource.createSender(
          walletId: walletId,
          network: network,
          request: request,
          originalPsbt: originalPsbt,
          networkFeesSatPerVb: networkFeesSatPerVb,
          amountSat: amountSat,
          expireAfterSec: expireAfterSec,
          // Write-ahead: the datasource invokes this AFTER the session is built
          // but BEFORE the signed original is posted to the directory. A crash
          // after the POST with no persisted row would leave a broadcastable
          // payment with no fallback watcher, no input reservation
          // (getUtxosFrozenByOngoingPayjoins reads persisted rows only) and no
          // duplicate guard above — a retry would post a SECOND signed original
          // for the same payment, potentially on different inputs, and both
          // could confirm. A persist failure therefore aborts the creation
          // before any publication; a POST failure after a successful persist
          // deliberately keeps the row (the receiver may still have received
          // the original) and lets the expiry fallback settle the payment.
          // Sync checks ownership again after persist(). Until it accepts, the
          // durable row reserves inputs but must not poll or broadcast, even if
          // a crash or a failed abort leaves it behind. Only after admission do
          // we arm it with network evidence, still before the directory POST:
          // the receiver might get the signed original and broadcast it at any
          // point, including if this process dies before reading the response.
          persistBeforePost: (model) async {
            final pending = model.copyWith(
              sender: PayjoinSenderAdmission.pendingState,
              hasNetworkEvidence: false,
            );
            persistedAttempt = pending;
            Future<void> persist() async {
              if (existing == null) {
                await _localPayjoinDatasource.storeSender(pending);
              } else {
                final replaced = await _localPayjoinDatasource
                    .replaceExpiredSender(pending);
                if (!replaced) {
                  throw const PayjoinEngineException(
                    'The expired Payjoin session could not be replaced',
                  );
                }
              }
              attemptStored = true;
            }

            if (admitOriginal case final admit?) {
              switch (await admit(sessionId: pending.id, persist: persist)) {
                case Ok() when attemptStored:
                  break;
                case primitives.Err(
                  failure: api.PayjoinSpendBlockedFailure(:final busy),
                ):
                  throw api.PayjoinSpendBlockedException(busy: busy);
                case _:
                  throw const PayjoinEngineException(
                    'Prepared original was not admitted',
                  );
              }
            } else {
              await _publishInputReservation(
                walletId: walletId,
                sessionId: pending.id,
                network: network,
                readInputs: () =>
                    _codec.decodePsbt(pending.originalPsbt).inputs.toSet(),
                persist: persist,
              );
            }
            if (!await _localPayjoinDatasource.admitSenderPublication(model)) {
              throw const PayjoinEngineException(
                'Could not arm the admitted Payjoin sender',
              );
            }
            publicationAdmitted = true;
          },
        );
      } catch (error) {
        final attempt = persistedAttempt;
        if (!publicationAdmitted) {
          // A row written while checking admission has not reached the relay.
          // Do not arm any publication or fallback for a refused handoff.
          if (attemptStored && attempt != null) {
            try {
              if (!await _localPayjoinDatasource.markAborted(attempt)) {
                throw const PayjoinEngineException(
                  'Could not abort the unadmitted Payjoin sender',
                );
              }
            } on Exception catch (e, st) {
              _log.warning(
                code: api.PayjoinLogCode.storageFailure,
                role: api.PayjoinLogRole.sender,
                sessionRef: attempt.toEntity().logRef,
                error: e,
                trace: st,
              );
            }
          }
          rethrow;
        }
        // Nothing left the device: nobody but this row holds the original, so
        // the evidence set in the write-ahead persist is withdrawn and expiry
        // may release the inputs as before. Any failure whose request may have
        // reached a relay keeps it. Best effort: evidence that could not be
        // withdrawn only keeps the session reserved.
        if (attempt != null &&
            error is SendCreationException &&
            !error.originalMayBeDelivered) {
          try {
            await _localPayjoinDatasource.setSenderNetworkEvidence(
              attempt,
              present: false,
            );
          } catch (e, st) {
            _log.warning(
              code: api.PayjoinLogCode.storageFailure,
              role: api.PayjoinLogRole.sender,
              sessionRef: attempt.toEntity().logRef,
              error: e,
              trace: st,
            );
          }
        }
        // A POST failure after the write-ahead persist leaves a live row that
        // only a resume would otherwise drive. Arm it now, exactly as a resume
        // does for a sender without a proposal: the expiry timer lives in the
        // poll, and the fallback watcher catches a receiver that broadcasts
        // the original on its own. Both are no-ops when already armed, and a
        // deadline the slow post already passed fires at once. A row that is
        // not this attempt's (a retry whose replacement failed leaves the
        // expired one) is left alone. A kept row is reported under its own
        // exception so the caller can settle it at once; every other failure
        // keeps its type.
        //
        // A row that is gone or unreadable is not provably this attempt's:
        // nothing is armed, and the caller is told the publication is unknown
        // so it fails closed instead of re-arming the payment.
        PayjoinSenderModel? stored;
        try {
          stored = await _fetchSender(ref);
        } catch (e, st) {
          _log.warning(
            code: api.PayjoinLogCode.storageFailure,
            role: api.PayjoinLogRole.sender,
            sessionRef: Payjoin.logRefForId(ref.id),
            error: e,
            trace: st,
          );
          stored = null;
        }
        if (attempt != null &&
            stored == null &&
            (error is! SendCreationException || error.originalMayBeDelivered)) {
          throw PayjoinSenderKeptException(
            attempt.originalTxId,
            error,
            sessionRef: attempt.toEntity().logRef,
            publicationUnknown: true,
          );
        }
        if (attempt != null &&
            stored != null &&
            stored.originalTxId == attempt.originalTxId &&
            stored.walletId == attempt.walletId &&
            !stored.isExpired &&
            !stored.isCompleted &&
            !stored.isAborted &&
            stored.proposalPsbt == null) {
          _watchForFallback(
            ref: _refOf(stored),
            walletId: stored.walletId,
            originalTxId: stored.originalTxId,
          );
          _pdkPayjoinDatasource.startListeningForProposal(stored);
          _log.fine(
            code: api.PayjoinLogCode.senderKeptAfterPostFailure,
            role: api.PayjoinLogRole.sender,
            sessionRef: stored.toEntity().logRef,
          );
          throw PayjoinSenderKeptException(
            stored.originalTxId,
            error,
            sessionRef: stored.toEntity().logRef,
            publicationUnknown:
                error is! SendCreationException || error.originalMayBeDelivered,
          );
        }
        rethrow;
      }

      // The datasource returned the session in its post-POST state
      // (PollingForProposal); the write-ahead persist above stored the
      // pre-POST one. Bring the row to the live state so a resume replays
      // PollingForProposal instead of stalling on the pre-POST state, then
      // start polling the directory for the receiver's proposal. The poll is
      // armed even if the row update fails: the original is already on the
      // directory, the poll replays the in-memory posted model, and the
      // proposal it finds is what brings the row back in line.
      try {
        await _localPayjoinDatasource.updateSenderSessionState(model);
      } catch (error) {
        _watchForFallback(
          ref: _refOf(model),
          walletId: model.walletId,
          originalTxId: model.originalTxId,
        );
        throw PayjoinSenderKeptException(
          model.originalTxId,
          error,
          sessionRef: model.toEntity().logRef,
          publicationUnknown: true,
        );
      } finally {
        // Starting a polled id is a no-op, so replace whatever poll this id may
        // already hold: one the expired attempt of a retry left (a retry reuses
        // the payment's BIP21 URI as id), or one a resume armed during the POST
        // on the stored pre-POST row, which would otherwise stay stale until
        // the expiry. Only the poll is stopped, not the watchers, which keep an
        // expired attempt's original under watch on purpose.
        _pdkPayjoinDatasource.stopPolling(network: model.network, id: model.id);
        _pdkPayjoinDatasource.startListeningForProposal(model);
      }

      // On a retry, a broadcast watcher left on the superseded attempt's payjoin
      // stays armed on purpose: if that payjoin lands, the payment is made, and
      // completing on it stops this session's fallback from paying a second time.
      _watchForFallback(
        ref: _refOf(model),
        walletId: model.walletId,
        originalTxId: model.originalTxId,
      );
      final sender = model.toEntity() as PayjoinSender;
      _log.fine(
        code: api.PayjoinLogCode.sessionStarted,
        role: api.PayjoinLogRole.sender,
        sessionRef: sender.logRef,
      );
      return sender;
    });
  }

  @override
  Future<bool> canManuallyBroadcastOriginal(String payjoinId) async {
    final freshModel = await _resolveById(payjoinId);
    if (freshModel == null ||
        (freshModel is PayjoinSenderModel && freshModel.isAwaitingAdmission)) {
      return false;
    }
    return _canManuallyBroadcastOriginal(freshModel.toEntity());
  }

  Future<bool> _canManuallyBroadcastOriginal(Payjoin payjoin) async =>
      payjoin.canManuallyBroadcastOriginal &&
      !_isWaitingForSender(payjoin) &&
      switch (await _visibleCompetingTransaction(payjoin)) {
        Ok(value: null) => true,
        _ => false,
      };

  /// The session's spend the network already knows (the original or the
  /// payjoin transaction), or null when neither is visible. Lets a caller
  /// that saw the session expire tell "nothing was broadcast" from "the
  /// fallback broadcast reached the network but its outcome was not
  /// recorded" before it offers the payment again.
  Future<Result<String?, api.PayjoinFailure>> visibleCompetingTransaction(
    String payjoinId,
  ) async {
    final freshModel = await _resolveById(payjoinId);
    if (freshModel == null ||
        (freshModel is PayjoinSenderModel && freshModel.isAwaitingAdmission)) {
      return const Ok(null);
    }
    return _visibleCompetingTransaction(freshModel.toEntity());
  }

  /// One presence read covering every stored body of [payjoin], keyed by the
  /// txid the body decodes to: the payjoin transaction first and then the
  /// original, judged together in one pass.
  ///
  /// The pass judges a candidate from the scripts it pays and the outpoints it
  /// spends, so a body that is missing or no longer decodes contributes
  /// nothing: asking about its id alone would have the wallet read a
  /// transaction it may never hold. Such an id is simply absent from the
  /// answers, which every caller treats as unknown rather than absent.
  ///
  /// A body that decodes to a different txid than the one the session stored is
  /// left out too: the pass can only prove visibility of the transaction it
  /// judges, and mapping that answer onto the stored id would settle or
  /// broadcast a transaction nobody proved. A sender's original PSBT is the
  /// ordinary case, since an unsigned legacy PSBT decodes to an id that differs
  /// from the stored one, and it stays unknown rather than being inferred
  /// absent.
  Future<Map<String, bool?>> _competingPresence(Payjoin payjoin) async {
    final candidates = <api.PayjoinTransaction>[];
    void decode(String? txId, api.PayjoinTransaction Function() body) {
      if (txId == null) return;
      try {
        final transaction = body();
        if (transaction.txid != txId) return;
        // An included candidate's decoded id is its stored id, so the pass
        // answers it under the one id every caller looks up.
        candidates.add(transaction);
      } on Exception {
        // A corrupt stored body. The cause is dropped: it may quote the PSBT.
      }
    }

    if (payjoin.proposalPsbt case final psbt?) {
      decode(payjoin.txId, () => _codec.decodePsbt(psbt));
    }
    switch (payjoin) {
      case PayjoinReceiver(:final originalTxBytes, :final originalTxId):
        if (originalTxBytes != null) {
          decode(originalTxId, () => _codec.decodeTransaction(originalTxBytes));
        }
      case PayjoinSender(:final originalPsbt, :final originalTxId):
        decode(originalTxId, () => _codec.decodePsbt(originalPsbt));
    }
    if (candidates.isEmpty) return const {};

    final presence = await _io(
      () => _transactions.transactionsPresence(
        walletId: payjoin.walletId,
        transactions: candidates,
        refresh: true,
      ),
    );
    final answers = <String, bool?>{};
    for (final candidate in candidates) {
      answers[candidate.txid] = presence[candidate.txid];
    }
    return answers;
  }

  /// The first of the session's competing spends the network already knows,
  /// or null when neither is visible.
  ///
  /// A fresh lookup covers both mempool and confirmed transactions, in one
  /// pass over both candidates' scripts. Check both: persisted status can lag
  /// a transaction that has just reached the network, and broadcasting the
  /// original in that gap could race a successfully negotiated payjoin.
  Future<Result<String?, api.PayjoinFailure>> _visibleCompetingTransaction(
    Payjoin payjoin,
  ) async {
    final answers = await _competingPresence(payjoin);
    for (final txId in [payjoin.originalTxId, payjoin.txId]) {
      if (txId == null) continue;
      final visible = answers[txId];
      if (visible == null) {
        return const Err(
          api.PayjoinUnavailableFailure(
            'Could not verify competing transactions',
          ),
        );
      }
      if (visible) return Ok(txId);
    }
    return const Ok(null);
  }

  @override
  Future<Result<Payjoin, api.PayjoinFailure>> tryBroadcastOriginalTransaction(
    Payjoin payjoin,
  ) => _withSessionLock(_refOfEntity(payjoin), () async {
    // Idempotency/safety guard for MANUAL/external callers only (the
    // BroadcastOriginalTransactionUsecase invoked from
    // ReceiveBloc._onPayjoinOriginalTxBroadcasted and
    // TransactionDetailsCubit.broadcastPayjoinOriginalTx) — re-checked
    // against the freshest persisted state rather than trusting the
    // caller's possibly-stale copy, using the SAME canonical
    // Payjoin.canManuallyBroadcastOriginal getter those buttons' visibility
    // is gated on, so this can never disagree with what the UI decided to
    // show. Every one of those UI call sites SHOULD already gate on this
    // themselves, but this is cheap insurance against a stale UI snapshot
    // letting a tap through anyway — observed live: a sender's
    // already-completed-via-fallback session got a second "Send without
    // payjoin" tap ~10s later, re-broadcasting the same original psbt
    // (harmless here only because it was byte-for-byte identical to what
    // already confirmed). Had a REAL payjoin completed instead, this would
    // have re-broadcast a lower-fee transaction competing for the same
    // inputs as the already-broadcast payjoin tx — the exact dangerous RBF
    // race this guard exists to prevent.
    //
    // Deliberately NOT applied to this repository's own INTERNAL fallback
    // calls (_processPayjoinRequest, _processPayjoinProposal,
    // _processExpiredPayjoin all call _broadcastOriginalTransaction
    // directly, bypassing this): those run precisely WHILE the freshly
    // persisted model still has a proposal "in flight" by definition (that
    // proposal having just failed is why they are falling back at all), so
    // this guard would otherwise block its own legitimate fallback attempt.
    final freshModel = payjoin is PayjoinReceiver
        ? await _fetchReceiver(_refOfEntity(payjoin))
        : await _fetchSender(_refOfEntity(payjoin));
    if (freshModel == null ||
        (freshModel is PayjoinSenderModel && freshModel.isAwaitingAdmission)) {
      // No persisted row: nothing to broadcast against. Broadcasting the
      // caller's copy would leave no local record of the outcome (no aborted
      // marker, no fallback watcher) — the same hazard as a stale entity.
      _log.warning(
        code: api.PayjoinLogCode.fallbackRejected,
        sessionRef: payjoin.logRef,
      );
      return const Err(
        api.PayjoinFallbackUnavailableFailure('Session not found locally'),
      );
    }
    final freshEntity = freshModel.toEntity();
    final String? competingTxId;
    try {
      final result = freshEntity.canManuallyBroadcastOriginal
          ? await _visibleCompetingTransaction(freshEntity)
          : const Ok<String?, api.PayjoinFailure>(null);
      switch (result) {
        case Ok(:final value):
          competingTxId = value;
        case Err(:final failure):
          return Err(failure);
      }
    } on Exception catch (error, trace) {
      _log.warning(
        code: api.PayjoinLogCode.watchFailure,
        sessionRef: freshEntity.logRef,
        error: error,
        trace: trace,
      );
      return const Err(
        api.PayjoinUnavailableFailure(
          'Could not verify competing transactions',
        ),
      );
    }
    if (competingTxId != null && competingTxId == freshEntity.txId) {
      // The payjoin already reached the network: the user is paid. Settle the
      // session now instead of leaving them on a spinner until a watcher
      // notices the same transaction.
      final completed = await _completeOnPayjoinTransactionSeen(
        _refOfEntity(freshEntity),
        competingTxId,
      );
      if (completed != null) return Ok(completed);
    }
    if (competingTxId != null && competingTxId == freshEntity.originalTxId) {
      final aborted = await _completeOnOriginalTransactionSeen(
        _refOfEntity(freshEntity),
        competingTxId,
      );
      if (aborted != null) return Ok(aborted);
    }
    if (!freshEntity.canManuallyBroadcastOriginal ||
        competingTxId != null ||
        _isWaitingForSender(freshEntity)) {
      _log.warning(
        code: api.PayjoinLogCode.fallbackRejected,
        sessionRef: payjoin.logRef,
      );
      return const Err(
        api.PayjoinFallbackUnavailableFailure(
          'Fallback is no longer available',
        ),
      );
    }

    // Broadcast the FRESH entity, not the caller's: after an expired-sender
    // retry (replaceExpiredSender swaps in a new original PSBT, possibly on
    // different inputs since expiry released the old ones), a stale UI
    // snapshot passes the guard above on the new row but its originalPsbt is
    // the OLD transaction. Broadcasting the caller's copy would send the old
    // original while the new session gets marked aborted against it — and
    // old and new payments need not conflict, so both can confirm.
    final result = await _broadcastOriginalTransaction(freshEntity);
    // Emit on the stream so OTHER live watchers of this same session (e.g. a
    //  transaction-details screen open alongside the receive screen) learn of
    //  the abort without waiting for a reload. Internal callers keep the
    //  "caller emits" contract and add the result themselves; only this
    //  public, UI-triggered entry point has no caller downstream to do it.
    if (result != null) {
      _payjoinStreamController.add(result);
      return Ok(result);
    }
    return const Err(api.PayjoinBroadcastFailure('Broadcast failed'));
  });

  @override
  Future<void> cancelReceiver(String payjoinId) async {
    // An id names at most one session; refuse to guess when it names several.
    final receivers = await _localPayjoinDatasource.fetchReceiversAnyNetwork(
      payjoinId,
    );
    if (receivers.length > 1) {
      throw const PayjoinEngineException(
        'Payjoin session id is ambiguous across networks',
      );
    }
    final located = receivers.firstOrNull;
    if (located == null) return;
    final ref = _refOf(located);
    return _withSessionLock(ref, () async {
      final fresh = await _fetchReceiver(ref);
      if (fresh == null || fresh.isCompleted || fresh.isAborted) return;

      // Same three outcomes as a global disable — drop an idle session,
      // decline and broadcast the sender's original when we already hold it,
      // leave a committed proposal to the sender — but scoped to one session
      // and driven by the user rather than by the setting.
      final wasIdle =
          fresh.originalTxBytes == null && fresh.proposalPsbt == null;
      final settled = await _settleReceiverAfterDisable(fresh);
      if (wasIdle) {
        _log.fine(
          code: api.PayjoinLogCode.sessionCancelled,
          role: api.PayjoinLogRole.receiver,
          sessionRef: fresh.toEntity().logRef,
        );
      }
      if (settled != null) _payjoinStreamController.add(settled);
    });
  }

  /// Whether [policy] lets a receiver session of this origin exist. Every
  /// receiver gate (creation, request arrival, disable sweep, resume) goes
  /// through here, so one switch never settles another switch's sessions.
  static api.PayjoinLogRole _roleOf(Object session) =>
      session is PayjoinReceiver || session is PayjoinReceiverModel
      ? api.PayjoinLogRole.receiver
      : api.PayjoinLogRole.sender;

  static bool _isReceiverPermitted(
    PayjoinPolicy policy, {
    required bool isTrade,
  }) => policy.allows(isTrade ? PayjoinAction.buy : PayjoinAction.receive);

  @override
  Future<void> settleReceiversNotPermittedBy(PayjoinPolicy policy) =>
      // Turning off receiving from users must leave a live buy order payout
      // alone, and the other way round.
      _settleReceivers(
        (receiver) => !_isReceiverPermitted(policy, isTrade: receiver.isTrade),
      );

  @override
  Future<void> settleAllReceivers() => _settleReceivers((_) => true);

  Future<void> _settleReceivers(
    bool Function(PayjoinReceiverModel receiver) shouldSettle,
  ) async {
    final receivers = await _localPayjoinDatasource.fetchReceivers();
    Object? firstError;
    StackTrace? firstStackTrace;
    for (final receiver in receivers) {
      if (!shouldSettle(receiver)) continue;
      try {
        await _withSessionLock(_refOf(receiver), () async {
          final fresh = await _fetchReceiver(_refOf(receiver));
          if (fresh == null || fresh.isCompleted || fresh.isAborted) return;
          await _settleReceiverAfterDisable(fresh);
        });
      } catch (e, st) {
        firstError ??= e;
        firstStackTrace ??= st;
        _log.severe(
          code: api.PayjoinLogCode.broadcastFailure,
          sessionRef: receiver.toEntity().logRef,
          error: e,
          trace: st,
        );
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStackTrace!);
    }
  }

  Future<PayjoinReceiver?> _settleReceiverAfterDisable(
    PayjoinReceiverModel receiver,
  ) async {
    if (receiver.proposalPsbt != null) {
      _watchCommittedReceiver(receiver);
      if (receiver.originalTxBytes != null &&
          _pdkPayjoinDatasource.receiverProposalNeedsFallback(receiver)) {
        final fallback = await _broadcastOriginalWithRetry(receiver.toEntity());
        if (fallback is PayjoinReceiver) return fallback;
      }
      return receiver.toEntity() as PayjoinReceiver;
    }

    if (receiver.originalTxBytes != null) {
      var declined = receiver;
      try {
        declined = receiver.copyWith(
          receiver: _pdkPayjoinDatasource.declineReceiverSession(receiver),
        );
        final recorded = await _localPayjoinDatasource.recordReceiverRequest(
          declined,
        );
        if (!recorded) return null;
      } on StateError catch (e) {
        // A previous attempt may already have advanced the PDK typestate.
        // Broadcasting the persisted original remains the safe recovery.
        _log.warning(
          code: api.PayjoinLogCode.storageFailure,
          sessionRef: Payjoin.logRefForId(declined.id),
          error: e,
        );
      }

      final result = await _broadcastOriginalWithRetry(declined.toEntity());
      if (result == null) {
        throw StateError('Failed to settle an active Payjoin receiver');
      }
      return result as PayjoinReceiver;
    }

    _stopWatching(_refOf(receiver));
    await _localPayjoinDatasource.deleteIdleReceiver(
      network: receiver.network,
      id: receiver.id,
    );
    return null;
  }

  void _watchCommittedReceiver(PayjoinReceiverModel receiver) {
    if (receiver.txId != null) {
      _watchForBroadcast(
        ref: _refOf(receiver),
        walletId: receiver.walletId,
        txId: receiver.txId!,
      );
    }
    if (receiver.originalTxId != null) {
      _watchForFallback(
        ref: _refOf(receiver),
        walletId: receiver.walletId,
        originalTxId: receiver.originalTxId!,
      );
    }
  }

  /// The actual original-transaction broadcast mechanism, shared by the
  /// public (guarded) [tryBroadcastOriginalTransaction] entry point and this
  /// repository's own internal fallback call sites, which intentionally
  /// bypass that guard (see its doc comment for why).
  Future<Payjoin?> _broadcastOriginalTransaction(Payjoin payjoin) async {
    var broadcasted = false;
    try {
      final network = payjoin.network;

      PayjoinModel? model;
      if (payjoin is PayjoinReceiver) {
        await _io(
          () => _blockchain.broadcastTransaction(
            network: network,
            transaction: payjoin.originalTxBytes!,
          ),
        );
        broadcasted = true;

        model = await _fetchReceiver(_refOfEntity(payjoin));
      } else {
        payjoin as PayjoinSender;
        final sender = payjoin;
        await _sendSenderPayment(
          _refOfEntity(payjoin),
          () => _io(
            () => _blockchain.broadcastPsbt(
              walletId: sender.walletId,
              sessionId: sender.id,
              network: network,
              psbt: sender.originalPsbt,
            ),
          ),
        );
        broadcasted = true;
        model = await _fetchSender(_refOfEntity(payjoin));
      }
      // logRef, never id/raw txid: a sender payjoin id is the full BIP21
      // URI and a raw txid identifies the payment on-chain — both off-limits
      // in logs (user-shareable / pasted into issues).
      _log.fine(
        code: api.PayjoinLogCode.fallbackBroadcast,
        role: _roleOf(payjoin),
        sessionRef: payjoin.logRef,
      );

      if (model == null) {
        throw Exception('Payjoin not found locally');
      }
      // This is a fallback broadcast, not a real payjoin: mark the session
      // aborted (not completed) so the true outcome survives in the
      // transaction history — see PayjoinStatus.aborted.
      //
      // txId is explicitly reset: this session is completed by the ORIGINAL
      // transaction, so any txId persisted earlier refers to a payjoin
      // transaction that never reached the chain. A sender's txId is set the
      // moment a proposal is RECEIVED (before signing/broadcasting), so a
      // proposal that later fails to sign/broadcast would otherwise leave a
      // stale txId behind — and SendCubit prefers txId over originalTxId for
      // the success screen and the final tx label, surfacing (and labelling)
      // a txid that was never broadcast. This clearing is display hygiene,
      // not status derivation: the status comes from the explicit isAborted
      // flag (see PayjoinModel.status).
      final abortedModel = model.copyWith(
        isExpired: false,
        isAborted: true,
        txId: null,
      );
      final applied = await _localPayjoinDatasource.markAborted(abortedModel);
      final resolvedModel = applied
          ? abortedModel
          : payjoin is PayjoinReceiver
          ? await _fetchReceiver(_refOfEntity(payjoin))
          : await _fetchSender(_refOfEntity(payjoin));
      if (resolvedModel == null) {
        throw Exception('Payjoin disappeared while recording fallback');
      }
      if (!resolvedModel.isAborted) return resolvedModel.toEntity();
      // Deliberately NOT labelling this transaction "payjoin": every call
      // site of this method is, by definition, a case where no real payjoin
      // ever happened — declined below the anti-probing minimum, the
      // negotiation failed, or the session expired before a proposal was
      // exchanged. The tx that lands here is byte-for-byte the caller's own
      // plain, single-party transaction; slapping a "payjoin" label on it
      // would be misleading. Only _onPayjoinTransactionSeen and _broadcastPsbt
      // label a transaction — both reachable exclusively once a real proposal
      // was exchanged.
      //
      // Stop watching now that the session is resolved via this path: the
      //  fallback watch armed at request-received (receiver) or session
      //  creation (sender) would otherwise keep doing a wallet-transaction
      //  lookup on every sync for the rest of the app's lifetime. Defensive
      //  and idempotent — a no-op when no watcher is registered. (Re-armed
      //  just below to confirm the tx we broadcast actually lands locally.)
      _stopWatching(_refOfEntity(payjoin));

      // Best-effort, non-blocking: get the wallet's balance/tx list to
      // reflect this broadcast promptly instead of waiting on whatever
      // unrelated sync happens to run next (the same staleness class of gap
      // as the receiver's own payjoin-tx watcher — see _watchForBroadcast).
      _syncWalletAfterBroadcast(resolvedModel.walletId);

      // That single sync is not enough on its own: it can be throttled by
      // the sync coordinator or race the broadcast (observed live: a
      // receiver's below-minimum fallback stayed invisible in its own
      // wallet until several manual resyncs). Re-arm the original-tx watch
      // so its backoff poll keeps forcing DIRECT electrum-backed lookups
      // (getWalletTransaction(sync: true) bypasses the coordinator) until
      // the transaction we just broadcast actually lands in the local
      // wallet database. It tears itself down the moment the tx is seen:
      // _onOriginalTransactionSeen stops all watchers first and its
      // terminal guard makes it a pure teardown for this already-persisted
      // session.
      if (resolvedModel.originalTxId != null) {
        _watchForFallback(
          ref: _refOf(resolvedModel),
          walletId: resolvedModel.walletId,
          originalTxId: resolvedModel.originalTxId!,
        );
      }

      return resolvedModel.toEntity();
    } on api.PayjoinSpendBlockedException {
      // Keep the session's reservation. A local refusal is neither an expiry
      // nor a network rejection and must not release its original inputs.
      rethrow;
    } catch (e) {
      // A failure after the broadcast is a bookkeeping failure: the original
      // is on the network, and reporting it as unsent would invite paying
      // again.
      _log.severe(
        code: broadcasted
            ? api.PayjoinLogCode.storageFailure
            : api.PayjoinLogCode.fallbackBroadcastFailed,
        role: _roleOf(payjoin),
        sessionRef: payjoin.logRef,
        error: e,
        trace: StackTrace.current,
      );
      return null;
    }
  }

  Future<void> _processPayjoinRequest(PayjoinReceiverModel model) =>
      _withSessionLock(_refOf(model), () => _processPayjoinRequestInner(model));

  /// The number of reads of the wallet's spendable outputs allowed for one
  /// proposal while the wallet reports contention.
  static const _spendReadAttempts = 3;

  /// Receiver recovery rules (these paths deliberately do not share a retry):
  ///
  /// - Spendable outputs: up to three reads, only on busy. Disposal or expiry before a read or while it completes stops the request; any other wallet refusal is final for this attempt.
  /// - Ownership capture: a busy refusal reaches the request handler once and leaves the original watch in place. No capture retry in the engine, proposal, signing, POST, or fallback. See `busy ownership capture stops a live request without retry or fallback`.
  /// - Request recovery: a typed refusal from the original fallback exits its retry loop. A committed proposal stays watched while live; disposal never rearms a watch. See `a committed proposal stays watched when the recovery fallback is refused` and `a recovery fallback refused after disposal does not rearm watches`.
  /// - Expiry and startup: a refusal does not settle the receiver. Expiry can arm just the original watch if no proposal exists; a committed proposal can require both watches. Startup restores these according to the stored session, including an already-expired row. See `startup watches a stored expired receiver after original fallback refusal` and `startup watches and reconciles a finalized proposal after expiry fallback refusal`.
  Future<api.PayjoinWalletCandidates?> _spendableUtxosForProposal(
    PayjoinReceiverModel model,
  ) async {
    for (var attempt = 1; ; attempt++) {
      if (_disposed || model.isExpiryTimePassed) return null;
      try {
        final utxos = await _io(
          () => _wallet.spendableUtxos(
            walletId: model.walletId,
            network: model.network,
          ),
        );
        // The read may have completed after the session stopped being able
        // to propose: a late success is not a reason to send one.
        if (_disposed || model.isExpiryTimePassed) return null;
        return utxos;
      } on api.PayjoinSpendBlockedException catch (error) {
        if (!error.busy || attempt >= _spendReadAttempts) rethrow;
      } catch (_) {
        // A late read failure must not start recovery for a revoked request.
        if (_disposed || model.isExpiryTimePassed) return null;
        rethrow;
      }
      await Future<void>.delayed(fallbackRetryDelay);
    }
  }

  Future<void> _processPayjoinRequestInner(PayjoinReceiverModel model) async {
    // The whole handler is inside this try/catch, including the initial DB
    // update and stream emit below: a fallible await left outside a try (as
    // this used to be) can throw straight out of the datasource's
    // stream .listen() callback as an unhandled async error — with the
    // directory poll already cancelled by the time this fires, no expiry
    // event would ever arrive to unstick it either, stranding the session
    // in "requested" until the app restarts.
    PayjoinReceiver? result;
    try {
      _log.fine(
        code: api.PayjoinLogCode.requestReceived,
        role: api.PayjoinLogRole.receiver,
        sessionRef: model.toEntity().logRef,
      );
      final recorded = await _localPayjoinDatasource.recordReceiverRequest(
        model,
      );
      if (!recorded) return;

      final payjoin = model.toEntity() as PayjoinReceiver;

      // Notify higher layers that a new payjoin request was received
      _payjoinStreamController.add(payjoin);

      // Arm the fallback safety net now that originalTxId is known: from
      // here on, EITHER side could end up broadcasting the original
      // transaction (this receiver declining below-minimum in a moment, a
      // failed negotiation, or either session's own expiry), and this is
      // the only way this side finds out if it was the OTHER one that did
      // it (see _watchForFallback's doc comment). Left running until the
      // session actually resolves, including through the negotiation
      // attempted below.
      if (model.originalTxId != null) {
        _watchForFallback(
          ref: _refOf(model),
          walletId: model.walletId,
          originalTxId: model.originalTxId!,
        );
      }

      // Anti-probing minimum-value policy (BIP78): declining below this
      // threshold costs the sender nothing extra (they're still paid
      // normally via the original transaction) while raising the cost of
      // probing our UTXO set to at least a real payment above the
      // threshold, which the loaded policy carries.
      final policy = await _policy.load();
      if (!_isReceiverPermitted(policy, isTrade: model.isTrade)) {
        _log.warning(
          code: api.PayjoinLogCode.requestAfterDisable,
          sessionRef: payjoin.logRef,
        );
        result = await _settleReceiverAfterDisable(model);
      } else if (isBelowPayjoinMinimum(
        amountSat: model.amountSat,
        minAmountSat: policy.minimumAmount.value.toInt(),
      )) {
        _log.warning(
          code: api.PayjoinLogCode.requestBelowMinimum,
          sessionRef: payjoin.logRef,
        );
        result = await _settleReceiverAfterDisable(model);
      } else {
        final unspentUtxos = await _spendableUtxosForProposal(model);
        if (unspentUtxos == null) return;
        result = await _proposePayjoin(model, unspentUtxos);
      }
    } on api.PayjoinSpendBlockedException {
      // A wallet refusal is a settled answer for this request: nothing is
      // proposed, sent or marked terminal, and the session keeps its
      // reservations. A busy refusal may only have been contention, so this
      // says nothing about the inputs being frozen or about a later request.
      return;
    } catch (e) {
      // A late error cannot start recovery for a disposed or expired request.
      if (_disposed || model.isExpiryTimePassed) return;
      _log.severe(
        code: api.PayjoinLogCode.walletFailure,
        sessionRef: model.toEntity().logRef,
        error: e,
        trace: StackTrace.current,
      );
      // An unavailable read is not proof that no signed proposal was stored.
      // Do not fall back using the pre-proposal snapshot in that case.
      final PayjoinReceiverModel? latest;
      try {
        latest = await _fetchReceiver(_refOf(model));
      } catch (_) {
        return;
      }
      if (latest == null || latest.isAborted || latest.isCompleted) return;
      // The proposal POST reports relay or expiry failures explicitly. Even
      // if a relay accepted it before failing, the same sender inputs prevent
      // the original and the payjoin from both confirming.
      final postFailed =
          e is PayjoinNotFoundException || e is PayjoinExpiredException;
      if (latest.proposalPsbt != null && !postFailed) {
        result = latest.toEntity() as PayjoinReceiver;
      } else if (latest.originalTxBytes != null) {
        try {
          result = (await _broadcastOriginalWithRetry(
            latest.toEntity(),
          )) as PayjoinReceiver?;
        } on api.PayjoinSpendBlockedException {
          // The fallback itself met a local refusal. That is a settled answer
          // for this path too, and it is raised inside this recovery handler,
          // so it would otherwise escape the receiver listener as an
          // unhandled async error. Keep the session unfinished, and keep
          // watching a proposal that may already be committed.
          if (!_disposed && latest.proposalPsbt != null) {
            _watchCommittedReceiver(latest);
          }
          return;
        }
        if (result == null && latest.proposalPsbt != null) {
          _watchCommittedReceiver(latest);
        }
      }
    }

    if (result != null) {
      _payjoinStreamController.add(result);
      // A proposal was sent: from here the sender finalizes and broadcasts
      // the payjoin transaction. Watch for that txid to land on-chain so we
      // can mark the receiver session completed and label the transaction.
      if (result.proposalPsbt != null && result.txId != null) {
        _watchForBroadcast(
          ref: _refOfEntity(result),
          walletId: result.walletId,
          txId: result.txId!,
        );
      }
    }
  }

  /// [_broadcastOriginalTransaction] with a small bounded retry, for the
  /// automatic fallback paths (below-minimum decline and request-processing
  /// failure). Those paths run exactly once per request event: the
  /// directory poll was already cancelled when the request was emitted, so
  /// no expiry event will fire either — a single transient Electrum blip
  /// would otherwise leave the session with no further automatic attempt
  /// this run. If every attempt fails, this logs SEVERE and returns null
  /// ON PURPOSE without marking the session terminal: it stays unfinished
  /// in the DB, so the next app start replays it through
  /// _processPayjoinRequest and retries (the decline path then throws
  /// StateError on the already-cancelled PDK session, which lands in the
  /// same catch → broadcast fallback). In the meantime the receive screen's
  /// manual "receive payment normally" button remains available and
  /// surfaces its own errors.
  ///
  /// Uses [_broadcastOriginalTransaction] directly (not the guarded public
  /// entry point): this is an internal fallback that runs precisely while
  /// the persisted model still has a proposal "in flight", which the guard
  /// would otherwise refuse.
  Future<Payjoin?> _broadcastOriginalWithRetry(
    Payjoin payjoin, {
    int maxAttempts = 3,
    Duration? delayBetweenAttempts,
  }) async {
    final delay = delayBetweenAttempts ?? fallbackRetryDelay;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      final result = await _broadcastOriginalTransaction(payjoin);
      if (result != null) return result;
      if (attempt < maxAttempts) {
        await Future<void>.delayed(delay);
      }
    }
    // Each failed attempt already logged SEVERE (with the underlying error)
    // inside _broadcastOriginalTransaction — this is the summary line.
    // logRef, never id: this accepts any Payjoin and a sender id is the full
    //  BIP21 URI.
    _log.warning(
      code: api.PayjoinLogCode.broadcastFailure,
      sessionRef: payjoin.logRef,
    );
    return null;
  }

  /// Whether an incoming payjoin request should be declined for being below
  /// the configured minimum-receive-amount threshold (anti-probing,
  /// BIP78). `null` (no amount known yet) never counts as below minimum —
  /// this only gates once the original transaction has actually been
  /// retrieved and its amount computed (see PdkPayjoinDatasource's receiver
  /// poll), never blocking on an incomplete read.
  @visibleForTesting
  static bool isBelowPayjoinMinimum({
    required int? amountSat,
    required int minAmountSat,
  }) => amountSat != null && amountSat < minAmountSat;

  // The stored proposal and original remain reserved. A pause is not a
  // terminal database transition and never authorizes a competing fallback.
  void _pauseProposal(PayjoinSenderModel model, {bool allowRetry = true}) {
    if (_disposed) return;
    final ref = _refOf(model);
    final retry = _proposalRetries.putIfAbsent(ref, () {
      final expiresAt = model.toEntity().expiresAt;
      final retryUntil = DateTime.now().add(proposalRetryWindow);
      final state = _ProposalRetry(
        model,
        expiresAt.isBefore(retryUntil) ? expiresAt : retryUntil,
      );
      final remaining = model.toEntity().expiresAt.difference(DateTime.now());
      if (remaining > Duration.zero) {
        state.expiryTimer = Timer(remaining, () {
          state.stop();
          if (!_disposed && identical(_proposalRetries[ref], state)) {
            unawaited(_processExpiredPayjoin(model));
          }
        });
      }
      _log.warning(
        code: api.PayjoinLogCode.proposalSpendPaused,
        sessionRef: model.toEntity().logRef,
      );
      return state;
    });
    final proposalId = model.txId;
    if (proposalId != null) {
      _watchForBroadcast(ref: ref, walletId: model.walletId, txId: proposalId);
    }
    _watchForFallback(
      ref: ref,
      walletId: model.walletId,
      originalTxId: model.originalTxId,
    );
    if (!allowRetry || model.isExpiryTimePassed) {
      retry.stop();
    } else if (!retry.started) {
      retry.started = true;
      final remaining = model.toEntity().expiresAt.difference(DateTime.now());
      final window = remaining < proposalRetryWindow
          ? remaining
          : proposalRetryWindow;
      retry.timer = Timer(window, () {
        retry.stop();
        if (!_disposed && identical(_proposalRetries[ref], retry)) {
          _payjoinStreamController.add(model.toEntity());
        }
      });
      try {
        retry.subscription = _transactions.watchWallet(model.walletId).listen((
          _,
        ) {
          if (retry.inFlight || retry.stopped) return;
          retry.inFlight = true;
          unawaited(
            _retryProposal(
              ref,
              expected: retry,
            ).whenComplete(() => retry.inFlight = false),
          );
        }, onError: (Object _, StackTrace _) => retry.stop());
      } catch (_) {
        retry.stop();
      }
    }
    _payjoinStreamController.add(model.toEntity());
  }

  Future<Result<Payjoin, api.PayjoinFailure>> retryProposal(String id) async {
    // This entry point only names a session: resolve it to the one network it
    // lives on before taking any per-session lock or retry state.
    final located = await _resolveById(id);
    if (located == null) {
      return const Err(api.PayjoinSessionNotFoundFailure('Session not found'));
    }
    if (located is! PayjoinSenderModel) {
      return const Err(
        api.PayjoinInvalidSessionTransitionFailure('No retained live proposal'),
      );
    }
    final ref = _refOf(located);
    if (!_manualProposalRetries.add(ref)) {
      return const Err(api.PayjoinSpendBlockedFailure());
    }
    try {
      await _retryProposal(ref, manual: true);
    } finally {
      _manualProposalRetries.remove(ref);
    }
    final current = await getPayjoinById(id);
    if (current == null) {
      return const Err(api.PayjoinSessionNotFoundFailure('Session not found'));
    }
    if (current is! PayjoinSender ||
        current.isExpired ||
        current.proposalPsbt == null) {
      return const Err(
        api.PayjoinInvalidSessionTransitionFailure('No retained live proposal'),
      );
    }
    if (proposalSpendFailure(network: ref.network, id: ref.id) != null) {
      return const Err(api.PayjoinSpendBlockedFailure());
    }
    return Ok(current);
  }

  Future<void> _retryProposal(
    _SessionRef ref, {
    bool manual = false,
    _ProposalRetry? expected,
  }) => _withSessionLock(ref, () async {
    if (_disposed ||
        (expected != null && !identical(_proposalRetries[ref], expected))) {
      return;
    }
    try {
      final model = await _fetchSender(ref);
      if (model == null ||
          model.isCompleted ||
          model.isAborted ||
          model.isExpired) {
        return;
      }
      if (model.proposalPsbt == null) return;
      var retry = _proposalRetries[ref];
      if (retry != null &&
          (retry.model.proposalPsbt != model.proposalPsbt ||
              retry.model.originalPsbt != model.originalPsbt)) {
        return;
      }
      if (manual) {
        retry?.stop();
        retry?.expiryTimer?.cancel();
        _proposalRetries.remove(ref);
        _pauseProposal(model);
        retry = _proposalRetries[ref];
      }
      if (retry == null || retry.stopped) return;
      if (!DateTime.now().isBefore(retry.deadline) ||
          retry.attempts >= proposalRetryLimit) {
        retry.stop();
        return;
      }
      if (model.isExpiryTimePassed) {
        _pauseProposal(model, allowRetry: false);
        return;
      }
      retry.attempts++;
      // Ask the remote visibility boundary once for both competing spends;
      // unknown is never absence.
      final answers = await _competingPresence(model.toEntity());
      final proposalId = model.txId;
      if (proposalId != null) {
        final visible = answers[proposalId];
        if (visible == null) {
          _stopProposalAfterFailedRead(ref);
          return;
        }
        if (visible) {
          await _completeOnPayjoinTransactionSeen(ref, proposalId);
          return;
        }
      }
      final originalVisible = answers[model.originalTxId];
      if (originalVisible == null) {
        _stopProposalAfterFailedRead(ref);
        return;
      }
      if (originalVisible) {
        await _completeOnOriginalTransactionSeen(ref, model.originalTxId);
        return;
      }
      // The deadline stops new attempts, never detaches an in-flight wire call.
      if (retry.stopped ||
          _disposed ||
          model.isExpiryTimePassed ||
          !DateTime.now().isBefore(retry.deadline)) {
        return;
      }
      await _processPayjoinProposalInner(model, allowOriginalFallback: false);
      if (retry.attempts >= proposalRetryLimit) retry.stop();
    } catch (_) {
      _stopProposalAfterFailedRead(ref);
    }
  });

  void _stopProposalAfterFailedRead(_SessionRef ref) {
    final retry = _proposalRetries[ref];
    retry?.stop();
    if (!_disposed && retry != null) {
      _payjoinStreamController.add(retry.model.toEntity());
    }
  }

  Future<void> _processPayjoinProposal(
    PayjoinSenderModel payjoinModel, {
    bool allowOriginalFallback = true,
  }) => _withSessionLock(_refOf(payjoinModel), () async {
    if (_proposalRetries.containsKey(_refOf(payjoinModel))) return;
    // Same hardening as _processPayjoinRequest: this runs as a bare stream
    // .listen() callback, so any await throwing outside a try (the re-fetch
    // and update below, or the terminal-persist tail) would surface as an
    // unhandled zone error — and with the sender poll already cancelled by
    // the time this fires, nothing else would ever emit a terminal event,
    // stranding the session until the app restarts.
    try {
      await _processPayjoinProposalInner(
        payjoinModel,
        allowOriginalFallback: allowOriginalFallback,
      );
    } catch (e) {
      _log.severe(
        code: api.PayjoinLogCode.storageFailure,
        sessionRef: payjoinModel.toEntity().logRef,
        error: e,
        trace: StackTrace.current,
      );
    }
  });

  Future<void> _processPayjoinProposalInner(
    PayjoinSenderModel payjoinModel, {
    bool allowOriginalFallback = true,
  }) async {
    if (_disposed) return;
    // The proposal event carries the datasource's own in-memory copy, which
    // may have resolved since (e.g. the fallback watcher aborted the session
    // when the counterparty broadcast the original while this proposal was in
    // flight). Re-fetch and bail on an already-terminal session — mirroring
    // _processExpiredPayjoin — so we neither act on an aborted row nor
    // sign/broadcast against a session that already resolved another way.
    final persisted = await _fetchSender(_refOf(payjoinModel));
    if (persisted == null ||
        persisted.isAwaitingAdmission ||
        persisted.isCompleted ||
        persisted.isAborted ||
        persisted.isExpired) {
      return;
    }

    if (persisted.proposalPsbt != null &&
        persisted.proposalPsbt != payjoinModel.proposalPsbt) {
      return;
    }
    // Update the local database with the new payjoin proposal
    final recorded = await _localPayjoinDatasource.recordSenderProposal(
      payjoinModel,
    );
    if (!recorded) return;
    if (persisted.isExpiryTimePassed) {
      _pauseProposal(payjoinModel, allowRetry: false);
      return;
    }

    final payjoin = payjoinModel.toEntity() as PayjoinSender;
    _log.fine(
      code: api.PayjoinLogCode.proposalReceived,
      role: api.PayjoinLogRole.sender,
      sessionRef: payjoin.logRef,
    );

    _payjoinStreamController.add(payjoin);

    final proposalPsbt = payjoin.proposalPsbt;
    if (proposalPsbt == null) return;
    PayjoinSender? result;
    String? finalizedPsbt;
    try {
      finalizedPsbt = await _io<String>(
        () => _wallet.signPsbt(
          walletId: payjoin.walletId,
          network: payjoin.network,
          psbt: proposalPsbt,
        ),
      );
      _log.fine(
        code: api.PayjoinLogCode.proposalSigned,
        role: api.PayjoinLogRole.sender,
        sessionRef: payjoin.logRef,
      );
      if (_disposed || payjoinModel.isExpiryTimePassed) {
        _pauseProposal(payjoinModel, allowRetry: false);
        return;
      }
      result = await _broadcastPsbt(
        payjoinModel: payjoinModel,
        finalizedPsbt: finalizedPsbt,
      );
      // logRef, never id/raw txid: a sender payjoin id is the full BIP21 URI
      //  and a raw txid identifies the payment on-chain — both off-limits in
      //  logs.
      _log.fine(
        code: api.PayjoinLogCode.payjoinBroadcast,
        role: api.PayjoinLogRole.sender,
        sessionRef: payjoin.logRef,
      );
    } on api.PayjoinSpendBlockedException {
      _pauseProposal(payjoinModel);
      return;
    } catch (e) {
      if (!allowOriginalFallback ||
          _proposalRetries.containsKey(_refOf(payjoinModel))) {
        _pauseProposal(payjoinModel, allowRetry: false);
        return;
      }
      _log.severe(
        code: api.PayjoinLogCode.broadcastFailure,
        sessionRef: payjoin.logRef,
        error: e,
        trace: StackTrace.current,
      );
      // Signing or broadcasting the finalized payjoin transaction failed. By
      //  this point the sender's poll timer that would otherwise raise an
      //  expiry is already cancelled (it stopped the moment this proposal
      //  arrived), so nothing else will ever emit a terminal event for this
      //  session — fall back to broadcasting the original transaction
      //  ourselves, mirroring the sender-expiry fallback, so the payment
      //  still goes through and the send flow doesn't hang forever (#2246).
      //
      // Unless the payjoin is already on the network: only we can sign our
      //  inputs, so that is our own broadcast reaching it before the client
      //  saw an error (a dropped circuit, a timeout). The original would only
      //  be a losing conflict, and expiring would invite a second payment.
      final visibleTxId = await _visiblePayjoinTxId(payjoin);
      if (visibleTxId != null) {
        final completed = await _completeOnPayjoinTransactionSeen(
          _refOfEntity(payjoin),
          visibleTxId,
        );
        // Not applied: the watcher retries the same completion.
        if (completed == null) {
          _watchForBroadcast(
            ref: _refOfEntity(payjoin),
            walletId: payjoin.walletId,
            txId: visibleTxId,
          );
        }
        return;
      }
      result = await _broadcastOriginalTransaction(payjoin) as PayjoinSender?;
    }

    if (result != null) {
      _payjoinStreamController.add(result);
      if (result.isCompleted && finalizedPsbt != null) {
        // The payment is already on the network. Txid derivation and labeling
        // are local best-effort work and must never route into the competing
        // original-transaction fallback if either fails.
        try {
          final broadcastTxId = _codec.decodePsbt(finalizedPsbt).txid;
          await labelCompletedPayjoinSend(
            broadcastTxId,
            walletId: payjoin.walletId,
          );
        } catch (e, st) {
          _log.warning(
            code: api.PayjoinLogCode.labelFailure,
            sessionRef: payjoin.logRef,
            error: e,
            trace: st,
          );
        }
      }
    } else {
      // Both the payjoin and the original-transaction fallback failed: mark
      //  the session terminally failed (modelled as expired, which
      //  SendCubit._watchPayjoin already surfaces as a broadcast failure)
      //  instead of leaving the send flow hanging on "coordinating" with no
      //  event ever arriving again. Clear txId: the pre-existing value is a
      //  proposal-derived payjoin txid that never reached the chain, and a
      //  stale txid on a terminal session pollutes fetchByTxId / the details
      //  screen (same display-hygiene reason _broadcastOriginalTransaction
      //  clears it on the abort path).
      //
      // Re-fetch and bail on terminal first: the sign/broadcast attempt
      //  above took a real network round-trip, during which the fallback
      //  watcher could have marked this same session aborted (the original
      //  landing on-chain is exactly what makes the payjoin broadcast fail
      //  on already-spent inputs, and the original re-broadcast fail as
      //  already-known). Persisting from the stale `payjoinModel` here would
      //  overwrite that correct `aborted` outcome with `expired`.
      // Either broadcast may actually have reached the network before its
      // client observed an error. Keep both known txids under observation so
      // the persisted row can still converge instead of repeating failed
      // broadcasts on every startup.
      final senderRef = _refOf(payjoinModel);
      if (payjoinModel.txId != null) {
        _watchForBroadcast(
          ref: senderRef,
          walletId: payjoinModel.walletId,
          txId: payjoinModel.txId!,
        );
      }
      _watchForFallback(
        ref: senderRef,
        walletId: payjoinModel.walletId,
        originalTxId: payjoinModel.originalTxId,
      );

      final freshModel = await _fetchSender(senderRef);
      if (freshModel != null &&
          (freshModel.isCompleted || freshModel.isAborted)) {
        return;
      }
      // An attempt whose outcome is unknown may still pay: keep the inputs
      // reserved and the proposal retained instead of declaring a failure.
      if (freshModel != null && freshModel.hasNetworkEvidence) {
        _pauseProposal(freshModel, allowRetry: false);
        return;
      }
      final failedModel = (freshModel ?? payjoinModel).copyWith(
        isExpired: true,
        txId: null,
      );
      final recorded = await _localPayjoinDatasource.markExpired(
        failedModel,
        clearTxId: true,
      );
      if (recorded) _payjoinStreamController.add(failedModel.toEntity());
    }
  }

  /// The sender's payjoin txid when the network already knows it, else null.
  /// A failed lookup counts as not visible, so the caller keeps its fallback.
  Future<String?> _visiblePayjoinTxId(PayjoinSender payjoin) async {
    final txId = payjoin.txId;
    if (txId == null) return null;
    try {
      final answers = await _competingPresence(payjoin);
      return answers[txId] == true ? txId : null;
    } catch (e, st) {
      _log.warning(
        code: api.PayjoinLogCode.watchFailure,
        role: api.PayjoinLogRole.sender,
        sessionRef: payjoin.logRef,
        error: e,
        trace: st,
      );
      return null;
    }
  }

  /// Whether an expired sender holding a proposal may release its inputs:
  /// neither its payjoin nor its original is on the network, and the row holds
  /// no evidence that one ever went out or was seen. A transaction that is
  /// visible settles the session here. A lookup that fails is unknown, never
  /// absence, and two negative lookups never outweigh recorded evidence: both
  /// keep the reservation until a later resume or observer reconciles it.
  ///
  /// ⚠️ Known limit: while the device is offline, or the evidence is never
  /// confirmed nor refuted, the session stays reserved, its inputs stay frozen
  /// and every resume repeats this pair of lookups. Broadcasting the original
  /// by hand from the transaction is the remaining way out.
  Future<bool> _isUnobservedAtExpiry(PayjoinSenderModel sender) async {
    try {
      final payjoinTxId = sender.txId ?? await _deriveSenderPayjoinTxId(sender);
      // Both competing spends travel in one pass, so the pair of answers
      // describes a single wallet state instead of two.
      final answers = await _competingPresence(sender.toEntity());
      if (payjoinTxId != null) {
        final visible = answers[payjoinTxId];
        if (visible == null) return false;
        if (visible) {
          await _completeOnPayjoinTransactionSeen(_refOf(sender), payjoinTxId);
          return false;
        }
      }
      final originalVisible = answers[sender.originalTxId];
      if (originalVisible == null) return false;
      if (originalVisible) {
        await _completeOnOriginalTransactionSeen(
          _refOf(sender),
          sender.originalTxId,
        );
        return false;
      }
      return !sender.hasNetworkEvidence;
    } catch (e, st) {
      _log.warning(
        code: api.PayjoinLogCode.watchFailure,
        role: api.PayjoinLogRole.sender,
        sessionRef: sender.toEntity().logRef,
        error: e,
        trace: st,
      );
      return false;
    }
  }

  /// Holds an expired sender without a proposal whose original may be on the
  /// network: settles it if the original is visible, else keeps it unfinished,
  /// so its inputs stay reserved, under the read-only fallback observer.
  ///
  /// With [replay], an original that a clean lookup does not see is sent once
  /// more, at most once per run. It is the very transaction the row recorded,
  /// same bytes and txid, spending inputs that are still reserved: it can
  /// only make that same payment happen, never a second one. This is what
  /// lets a sender that was unfinished before schema 3, or whose first send
  /// had an unknown outcome, still progress. Nothing else is ever sent here.
  ///
  /// ⚠️ Known limit: while the original is neither seen nor accepted the
  /// inputs stay frozen and every resume repeats the lookup.
  Future<void> _holdUnresolvedOriginal(
    PayjoinSenderModel sender, {
    required bool replay,
  }) async {
    var absent = false;
    try {
      final answers = await _competingPresence(sender.toEntity());
      final visible = answers[sender.originalTxId];
      if (visible == true) {
        await _completeOnOriginalTransactionSeen(
          _refOf(sender),
          sender.originalTxId,
        );
      } else if (visible == false) {
        absent = true;
      }
    } catch (e, st) {
      _log.warning(
        code: api.PayjoinLogCode.watchFailure,
        role: api.PayjoinLogRole.sender,
        sessionRef: sender.toEntity().logRef,
        error: e,
        trace: st,
      );
    }
    var current = await _fetchSender(_refOf(sender));
    if (current == null || current.isCompleted || current.isAborted) return;
    // Never for a row already expired: its inputs were released.
    if (replay &&
        absent &&
        !current.isExpired &&
        current.proposalPsbt == null &&
        _originalsSentAtExpiry.add(_refOf(current))) {
      try {
        // Built from the persisted row: the recorded original, unchanged.
        final result = await _broadcastOriginalTransaction(current.toEntity());
        if (result != null) {
          _payjoinStreamController.add(result);
          return;
        }
      } on api.PayjoinSpendBlockedException {
        // Refused locally: the earlier evidence and the reservation stay.
      }
      current = await _fetchSender(_refOf(sender));
      if (current == null || current.isCompleted || current.isAborted) return;
    }
    // Publishes the typed reserved state and arms the fallback observer.
    _pauseProposal(current, allowRetry: false);
  }

  Future<void> _processExpiredPayjoin(PayjoinModel payjoinModel) =>
      _withSessionLock(_refOf(payjoinModel), () async {
        // Same hardening as _processPayjoinRequest/_processPayjoinProposal: a
        // bare stream .listen() callback — a DB throw here must be logged, not
        // escape as an unhandled zone error that strands the session.
        try {
          await _processExpiredPayjoinInner(payjoinModel);
        } catch (e) {
          _log.severe(
            code: api.PayjoinLogCode.storageFailure,
            sessionRef: payjoinModel.toEntity().logRef,
            error: e,
            trace: StackTrace.current,
          );
        }
      });

  Future<void> _processExpiredPayjoinInner(PayjoinModel payjoinModel) async {
    // The expiry event carries the emitter's own in-memory copy of the
    // session (the PDK poll's model from when polling started, or a resume's
    // fetch) — not the persisted row, which may have resolved in the
    // meantime through a path the emitter can't see (the fallback watcher
    // marking it aborted/completed when a transaction landed on-chain).
    // Re-fetch and bail on an already-terminal session: without this, an
    // expiry firing after a fallback completion re-broadcast the original
    // transaction and re-emitted terminal events for a resolved session
    // (observed live: a sender's poll expired a minute after
    // _onOriginalTransactionSeen had already completed the session).
    final freshModel = payjoinModel is PayjoinReceiverModel
        ? await _fetchReceiver(_refOf(payjoinModel))
        : await _fetchSender(_refOf(payjoinModel));
    if (freshModel == null || freshModel.isCompleted || freshModel.isAborted) {
      return;
    }
    if (freshModel is PayjoinSenderModel && freshModel.isAwaitingAdmission) {
      // Never replay an original that did not pass Sync. An expired pending
      // row releases its reservation and can be replaced on a later attempt.
      if (freshModel.isExpiryTimePassed) {
        await _localPayjoinDatasource.markExpired(freshModel);
      }
      return;
    }
    if (freshModel is PayjoinSenderModel &&
        freshModel.proposalPsbt != null &&
        !freshModel.isExpired) {
      // Inside the session window the retained proposal stays reserved. Past
      // it no retry can run any more (the retry deadline never outlives the
      // session), so the session turns terminal below and releases its inputs,
      // unless one of its transactions is on the network or that could not be
      // established.
      if (DateTime.now().isBefore(freshModel.toEntity().expiresAt)) {
        _pauseProposal(freshModel, allowRetry: false);
        return;
      }
      if (!await _isUnobservedAtExpiry(freshModel)) {
        final current = await _fetchSender(_refOf(freshModel));
        if (current != null && !current.isCompleted && !current.isAborted) {
          _pauseProposal(current, allowRetry: false);
        }
        return;
      }
      final retry = _proposalRetries.remove(_refOf(freshModel));
      retry?.stop();
      retry?.expiryTimer?.cancel();
      // Read-only: the row still converges if a transaction lands later.
      final payjoinTxId =
          freshModel.txId ?? await _deriveSenderPayjoinTxId(freshModel);
      if (payjoinTxId != null) {
        _watchForBroadcast(
          ref: _refOf(freshModel),
          walletId: freshModel.walletId,
          txId: payjoinTxId,
        );
      }
      _watchForFallback(
        ref: _refOf(freshModel),
        walletId: freshModel.walletId,
        originalTxId: freshModel.originalTxId,
      );
    }
    // Classified from what this device recorded, never from what the
    // counterparty did: a poll failing on every relay leaves the same empty
    // fields as a counterparty that never answered.
    final expiryCode = switch (freshModel) {
      PayjoinSenderModel(proposalPsbt: null) =>
        api.PayjoinLogCode.expiredWithoutProposal,
      PayjoinReceiverModel(originalTxBytes: null) =>
        api.PayjoinLogCode.expiredWithoutOriginal,
      _ => api.PayjoinLogCode.expiredMidNegotiation,
    };
    _log.fine(
      code: expiryCode,
      role: _roleOf(freshModel),
      sessionRef: freshModel.toEntity().logRef,
    );

    // Continue with the fresh row (expired-marked, like every caller marks
    // its own copy), not the event's copy: the branches below decide on
    // proposalPsbt/originalTxBytes. Persistence below is a conditional partial
    // update, so it cannot clobber fields changed by another transition.
    final expiredModel = freshModel.copyWith(isExpired: true);
    final payjoin = expiredModel.toEntity();

    if (expiredModel is PayjoinReceiverModel &&
        expiredModel.originalTxBytes == null) {
      // No sender ever contacted this endpoint. It is not a transaction and
      // must not leave a terminal 0-sat row in history. Notify the live
      // receive flow so it can rotate to a fresh endpoint, then remove it.
      _stopWatching(_refOf(expiredModel));
      final deleted = await _localPayjoinDatasource.deleteIdleReceiver(
        network: expiredModel.network,
        id: expiredModel.id,
      );
      if (deleted) _payjoinStreamController.add(payjoin);
      return;
    }

    if (payjoin is PayjoinReceiver &&
        payjoin.originalTxBytes != null &&
        (payjoin.proposalPsbt == null ||
            (freshModel is PayjoinReceiverModel &&
                _pdkPayjoinDatasource.receiverProposalNeedsFallback(
                  freshModel,
                )))) {
      // We received the sender's original but never acknowledged a proposal
      // before expiry. Broadcast the original so the receiver still gets
      // paid and (per BIP78) UTXO probing still costs a mining fee.
      // A successfully acknowledged proposal instead leaves finalization to
      // the sender. A write-ahead proposal with no acknowledgement keeps the
      // original fallback even if we died during the POST.
      //
      //  Emit only the terminal outcome — mirroring the sender-expiry
      //  fallback below — so a receive screen watching this session doesn't
      //  see an interim "expired" state that suggests the original still
      //  needs manual broadcasting when it's actually already in flight.
      //
      //  Deliberately do NOT call _stopWatching before attempting the
      //  broadcast: the fallback watch armed in _processPayjoinRequest must
      //  survive a failed attempt here so it keeps watching for the original
      //  transaction to land through ANY path — a later resume's retry, or
      //  the sender broadcasting it independently in the meantime.
      //  _broadcastOriginalTransaction already stops it on success; leaving
      //  it running on failure is what fixes a session getting permanently
      //  stuck otherwise (observed live).
      //
      //  Deliberately do NOT persist the raw expired model first:
      //  _broadcastOriginalTransaction persists isAborted itself on success.
      //  If the broadcast fails, leaving the row unfinished means the next
      //  app start's resumePayjoinsOnStartup sees isExpiryTimePassed still
      //  true and retries the fallback — persisting isExpired here would
      //  instead permanently exclude it from onlyUnfinished and drop the
      //  retry.
      final Payjoin? result;
      try {
        result = await _broadcastOriginalTransaction(payjoin);
      } on api.PayjoinSpendBlockedException {
        if (_disposed) return;
        // A refusal does not settle the session. On cold startup even the
        // original is not yet watched, and a committed proposal can land too.
        if (freshModel is PayjoinReceiverModel &&
            freshModel.proposalPsbt != null) {
          _watchCommittedReceiver(freshModel);
        } else if (payjoin.originalTxId case final originalTxId?) {
          _watchForFallback(
            ref: _refOf(freshModel),
            walletId: freshModel.walletId,
            originalTxId: originalTxId,
          );
        }
        return;
      }
      _payjoinStreamController.add(result ?? payjoin);
    } else if (payjoin is PayjoinSender && payjoin.proposalPsbt == null) {
      // The sender never received a proposal before expiry (the receiver
      //  didn't respond), so fall back to broadcasting the original
      //  transaction — the payment must still go through. Guard on
      //  proposalPsbt == null: once a proposal arrived, _processPayjoinProposal
      //  owns finalizing/broadcasting the payjoin transaction (same inputs).
      //
      //  Three outcomes, and only the terminal ones are emitted as such: the
      //  aborted result when the original went out (the send flow resolves to
      //  success); the expired entity when the send is proven not to have
      //  reached the network and the row holds no earlier evidence (listeners
      //  see a terminal state and don't hang on "coordinating"); otherwise the
      //  session stays unfinished and is published as paused, see
      //  _holdUnresolvedOriginal. We deliberately do NOT emit an interim
      //  expired entity before the fallback, which would race the aborted one
      //  on the stream.
      //
      //  Same reasoning as the receiver branch above for not persisting the
      //  expired flag up front, and for NOT calling _stopWatching before
      //  attempting: the fallback watch armed at session creation must
      //  survive a failed attempt here.
      if (freshModel is! PayjoinSenderModel) return;
      // A session already holding evidence may have paid through an earlier
      // attempt whose outcome was never recorded: look first, and at most
      // replay that same original while its inputs are still reserved.
      if (freshModel.hasNetworkEvidence) {
        // An expired row released its inputs: observed only, never sent.
        if (freshModel.isExpired) return;
        await _holdUnresolvedOriginal(freshModel, replay: true);
        return;
      }
      _originalsSentAtExpiry.add(_refOfEntity(payjoin));
      final result = await _broadcastOriginalTransaction(payjoin);
      if (result != null) {
        _payjoinStreamController.add(result);
        return;
      }
      // The automatic fallback returned nothing. Unlike the receiver branch
      //  this original is OUR payment, so what happens next depends on what
      //  the attempt left in the row.
      //
      //  Evidence recorded: the send may still pay (unknown outcome, or sent
      //  but not recorded). The session stays unfinished and reserved, and is
      //  not sent again in this run.
      //
      //  No evidence: the port proved nothing reached the network, and the
      //  original is not recorded as delivered (createPayjoinSender records
      //  it before the POST and withdraws it only when the request never
      //  left the device). Persist the expiry so the session becomes
      //  terminal on our side. Two things
      //  follow, and they are inseparable. It releases this session's inputs —
      //  the freeze reads `onlyUnfinished`, so an unfinished row locks those
      //  coins out of every send in the app, not just this order, for a
      //  payment nobody can put on the network. And because they are
      //  released the user can rebuild the payment on other coins, which is
      //  exactly why this original is never sent again once expired (see the
      //  sender sweep in _resumePayjoinsOnStartupUnguarded): the two would not
      //  conflict, so both could confirm and pay the order twice.
      //
      //  The fallback observer armed at session creation stays live and is
      //  re-armed by that sweep: it is read-only, so if the counterparty
      //  broadcasts this original anyway — BIP78 invites them to — the row
      //  still converges to aborted and the history tells the truth.
      final attempted = await _fetchSender(_refOfEntity(payjoin));
      if (attempted == null || attempted.isCompleted || attempted.isAborted) {
        return;
      }
      if (attempted.hasNetworkEvidence) {
        await _holdUnresolvedOriginal(attempted, replay: false);
        return;
      }
      final recorded = await _localPayjoinDatasource.markExpired(expiredModel);
      if (recorded) _payjoinStreamController.add(payjoin);
    } else {
      // A receiver whose proposal was already sent (proposalPsbt != null)
      //  lands here. From here the sender owns finalizing/broadcasting the
      //  payjoin transaction, which can still land on-chain after this
      //  session's own expiry — deliberately do NOT stop the broadcast
      //  watcher armed for it (_watchForBroadcast): once the tx is seen,
      //  _onPayjoinTransactionSeen completes and labels the session even
      //  though it's presently marked expired. Stopping the watcher here
      //  would strand the session as permanently expired despite the payment
      //  actually completing.
      //
      //  Beyond hardening: re-arm the broadcast watcher idempotently. For a
      //  live expiry this is a no-op (the containsKey guard — the watcher
      //  armed at proposal time is still registered); for a resume-time
      //  expiry (app was closed) it re-arms the watcher the session lost
      //  when the app closed, which is exactly the behavior the retention
      //  above intends.
      if (expiredModel is PayjoinReceiverModel && expiredModel.txId != null) {
        _watchForBroadcast(
          ref: _refOf(expiredModel),
          walletId: expiredModel.walletId,
          txId: expiredModel.txId!,
        );
        // Same reasoning as _resumeOne's equivalent receiver branch: the
        //  sender could independently fall back to the original transaction
        //  instead of finalizing the real payjoin, and this receiver would
        //  otherwise have no way to find out — it only watches the payjoin
        //  txid above. Without this, a receiver resumed here stays marked
        //  expired forever despite having actually been paid via the
        //  sender's fallback.
        if (expiredModel.originalTxId != null) {
          _watchForFallback(
            ref: _refOf(expiredModel),
            walletId: expiredModel.walletId,
            originalTxId: expiredModel.originalTxId!,
          );
        }
      }

      // Nothing left for us to retry from this side, so persist the expired
      //  marker now (unlike the two fallback branches above).
      final recorded = await _localPayjoinDatasource.markExpired(expiredModel);
      if (recorded) _payjoinStreamController.add(payjoin);
    }
  }

  @override
  Future<void> resumePayjoinsOnStartup() => _resumeLock.synchronized(() async {
    // Cold-start recovery and an immediate foreground lifecycle callback can
    // overlap. Serialize complete sweeps so the second one reads fresh rows
    // rather than processing snapshots captured before the first converged.
    try {
      await _resumePayjoinsOnStartupUnguarded();
    } catch (e, st) {
      _log.severe(code: api.PayjoinLogCode.storageFailure, error: e, trace: st);
    }
  });

  Future<void> _resumePayjoinsOnStartupUnguarded() async {
    final policy = await _policy.load();
    // Sweep receivers whose expiry-time fallback broadcast FAILED on a
    // previous run and were persisted as expired (e.g. by pre-port code that
    // persisted isExpired before broadcasting): the onlyUnfinished resume
    // below can never see them again while they still hold the sender's
    // broadcastable original transaction. Without this sweep the sender's
    // payment would be stranded forever. One attempt per app start per
    // session: success marks it aborted (ending the retries); a transient
    // failure — or the tx already being on-chain, which the broadcast
    // surfaces as an error — retries on the next start. Uses the internal
    // broadcast (bypassing the manual-call guard): this is an automatic
    // recovery retry, not a manual action.
    final receivers = await _localPayjoinDatasource.fetchReceivers();
    for (final receiver in receivers) {
      if (_publishingPqReceivers.containsKey(_refOf(receiver))) continue;
      if (receiver.isCompleted || receiver.isAborted) continue;
      try {
        await _withSessionLock(_refOf(receiver), () async {
          final fresh = await _fetchReceiver(_refOf(receiver));
          if (fresh == null || fresh.isCompleted || fresh.isAborted) return;
          if (!_isReceiverPermitted(policy, isTrade: fresh.isTrade)) {
            await _settleReceiverAfterDisable(fresh);
            return;
          }
          if (!fresh.isExpired) return;
          if (fresh.proposalPsbt != null) {
            _watchCommittedReceiver(fresh);
            if (!_pdkPayjoinDatasource.receiverProposalNeedsFallback(fresh)) {
              return;
            }
          }
          if (fresh.originalTxBytes == null) {
            _stopWatching(_refOf(fresh));
            await _localPayjoinDatasource.deleteIdleReceiver(
              network: fresh.network,
              id: fresh.id,
            );
            return;
          }

          try {
            await _broadcastOriginalTransaction(fresh.toEntity());
          } on api.PayjoinSpendBlockedException {
            final originalTxId = fresh.originalTxId;
            if (!_disposed && originalTxId != null) {
              _watchForFallback(
                ref: _refOf(fresh),
                walletId: fresh.walletId,
                originalTxId: originalTxId,
              );
            }
            return;
          }
          // A broadcast error can mean the other side already put this same
          // transaction on-chain. Keep watching so the row converges instead
          // of logging the same failed retry on every startup.
          if (fresh.originalTxId != null) {
            _watchForFallback(
              ref: _refOf(fresh),
              walletId: fresh.walletId,
              originalTxId: fresh.originalTxId!,
            );
          }
        });
      } catch (e, st) {
        _log.severe(
          code: api.PayjoinLogCode.storageFailure,
          sessionRef: receiver.toEntity().logRef,
          error: e,
          trace: st,
        );
      }
    }

    // Senders are swept differently from receivers on purpose. An expired
    // sender is terminal on our side (see _processExpiredPayjoinInner): its
    // inputs have been released, so the user may already have rebuilt the
    // payment on other coins. Putting another of this session's transactions
    // on the wire — the original, or a proposal that was persisted but never
    // broadcast — would not conflict with that rebuild, so both could confirm
    // and pay the order twice. We therefore re-arm only the READ-ONLY
    // observers: if the counterparty broadcasts one of them anyway (BIP78
    // invites the receiver to broadcast the original), the row still converges
    // to aborted/completed and the history stays truthful.
    //
    // A receiver's fallback is the opposite case and keeps its retry above:
    // the original it holds is the SENDER's payment, and broadcasting it is
    // the receiver's anti-probing duty — abandoning it would strand the
    // counterparty's funds rather than free our own.
    final senders = await _localPayjoinDatasource.fetchSenders();
    for (final sender in senders) {
      if (!sender.isExpired ||
          sender.isAborted ||
          sender.isCompleted ||
          sender.isAwaitingAdmission) {
        continue;
      }
      try {
        // An expired sender has its txId cleared for display hygiene (see
        //  _broadcastOriginalTransaction and the both-broadcasts-failed branch
        //  of _processPayjoinProposalInner). The real payjoin transaction can
        //  still reach the chain after that: only we can sign our inputs, so
        //  it is our own broadcast getting through before the client saw an
        //  error, with the wallet not synced yet, and the original fallback
        //  failing as a lower-fee conflict. The in-memory broadcast watcher
        //  armed then is lost when the app closes, so re-derive the payjoin txid
        //  from the retained proposal PSBT and re-arm it. Without this the
        //  session stays expired forever while the UI shows the original txid
        //  that was never broadcast, even though the payment confirmed as a
        //  payjoin — _completeOnPayjoinTransactionSeen reconciles the expired
        //  session the moment that transaction is seen.
        final payjoinTxId =
            sender.txId ?? await _deriveSenderPayjoinTxId(sender);
        if (payjoinTxId != null) {
          _watchForBroadcast(
            ref: _refOf(sender),
            walletId: sender.walletId,
            txId: payjoinTxId,
          );
        }
        _watchForFallback(
          ref: _refOf(sender),
          walletId: sender.walletId,
          originalTxId: sender.originalTxId,
        );
      } catch (e, st) {
        _log.severe(
          code: api.PayjoinLogCode.storageFailure,
          sessionRef: sender.toEntity().logRef,
          error: e,
          trace: st,
        );
      }
    }

    final models = await _localPayjoinDatasource.fetchAll(onlyUnfinished: true);
    for (final model in models) {
      if (model is PayjoinReceiverModel &&
          !_isReceiverPermitted(policy, isTrade: model.isTrade)) {
        continue;
      }
      // Each session is independent: a bug or a transient failure resuming
      //  one (e.g. a missing wallet, a bad persisted event log) must not
      //  abort the loop and silently leave every other unfinished session
      //  un-resumed.
      try {
        await _resumeOne(model);
      } catch (e, st) {
        // logRef, never id: this SEVERE reaches Sentry, and a sender id is
        // the full BIP21 URI.
        _log.severe(
          code: api.PayjoinLogCode.storageFailure,
          sessionRef: model.toEntity().logRef,
          error: e,
          trace: st,
        );
      }
    }
  }

  /// The payjoin txid of a sender session, re-derived from its retained
  /// proposal PSBT. Used on resume for an expired sender whose [txId] was
  /// cleared for display hygiene (see the sender sweep in
  /// [_resumePayjoinsOnStartupUnguarded]): the stored proposal still pins the
  /// payjoin transaction, and the engine's own invariant is that
  /// `codec.decodePsbt(proposalPsbt).txid == txId` (see
  /// payjoin_runtime reconstructSender). Returns null when no proposal was ever
  /// exchanged — no payjoin transaction can exist — or the PSBT cannot be
  /// parsed, in which case no broadcast watcher is armed and the fallback
  /// observer alone covers the session.
  Future<String?> _deriveSenderPayjoinTxId(PayjoinSenderModel sender) async {
    final proposalPsbt = sender.proposalPsbt;
    if (proposalPsbt == null) return null;
    try {
      return _codec.decodePsbt(proposalPsbt).txid;
    } catch (_) {
      // A corrupt row. The cause is dropped: it may quote the PSBT.
      _log.warning(
        code: api.PayjoinLogCode.watchFailure,
        role: api.PayjoinLogRole.sender,
        sessionRef: sender.toEntity().logRef,
      );
      return null;
    }
  }

  Future<void> _resumeOne(PayjoinModel model) async {
    if (model is PayjoinReceiverModel && !model.isTrade) {
      final ref = _refOf(model);
      while (true) {
        final rollbacks = _receiverPublicationRollbacks;
        final fresh = await _fetchReceiver(ref);
        // A rollback can invalidate this snapshot without affecting this receiver.
        if (rollbacks != _receiverPublicationRollbacks) continue;
        if (fresh == null ||
            fresh.isCompleted ||
            fresh.isAborted ||
            fresh.isExpired ||
            _publishingPqReceivers.containsKey(ref)) {
          return;
        }
        model = fresh;
        break;
      }
    }
    if (model is PayjoinSenderModel && model.isAwaitingAdmission) {
      if (model.isExpiryTimePassed) await _processExpiredPayjoin(model);
      return;
    }
    final sessionKey = _sessionKey(_refOf(model));
    bool ofSession(String key) => key.startsWith('$sessionKey|');
    // Proposal delivery ends directory polling, but its watchers stay active.
    final alreadyActive =
        _pdkPayjoinDatasource.isPolling(network: model.network, id: model.id) ||
        _broadcastWatchers.keys.any(ofSession) ||
        _fallbackWatchers.keys.any(ofSession);
    final record = alreadyActive ? _log.info : _log.fine;
    record(
      code: api.PayjoinLogCode.sessionResumed,
      role: _roleOf(model),
      sessionRef: model.toEntity().logRef,
    );
    if (model.isExpiryTimePassed) {
      // A session whose expiry elapsed while the app was closed. Route it
      //  through the same handler as a live expiry so the receiver's
      //  original-transaction fallback still fires — otherwise an
      //  expired-while-closed receiver that already had the sender's
      //  original tx would silently drop it, leaving the sender's payment
      //  in limbo (neither payjoin nor fallback ever hits the chain).
      await _processExpiredPayjoin(model.copyWith(isExpired: true));
    } else if (model is PayjoinReceiverModel) {
      if (model.originalTxBytes == null) {
        // If the original tx bytes are not present, it means the receiver
        //  needs to listen for a payjoin request from the sender.
        _pdkPayjoinDatasource.startListeningForRequest(model);
      } else if (model.proposalPsbt == null) {
        // If the original tx bytes are present but the proposal psbt is not,
        //  it means the receiver has already received a payjoin request and
        //  it should be processed.
        await _processPayjoinRequest(model);
      } else if (model.txId != null) {
        if (_pdkPayjoinDatasource.receiverProposalNeedsFallback(model)) {
          // Serialize recovery with manual fallback and chain observers.
          // Re-read on entry so a concurrent settlement cannot be undone.
          await _withSessionLock(_refOf(model), () async {
            final fresh = await _fetchReceiver(_refOf(model));
            if (fresh == null ||
                fresh.isCompleted ||
                fresh.isAborted ||
                !_pdkPayjoinDatasource.receiverProposalNeedsFallback(fresh)) {
              return;
            }
            final Payjoin? result;
            try {
              result = await _broadcastOriginalWithRetry(fresh.toEntity());
            } on api.PayjoinSpendBlockedException {
              if (!_disposed) _watchCommittedReceiver(fresh);
              return;
            }
            if (result != null) {
              _payjoinStreamController.add(result);
            } else {
              _watchCommittedReceiver(fresh);
            }
          });
          return;
        }
        // A proposal was already sent before the app closed. Resume watching
        //  for the payjoin transaction to appear on-chain so the session can
        //  be completed and its transaction labelled.
        _watchForBroadcast(
          ref: _refOf(model),
          walletId: model.walletId,
          txId: model.txId!,
        );
        // The sender still owns finalizing/broadcasting the real proposal
        //  from here, but could instead fall back to the original
        //  transaction on ITS side without this receiver ever being told —
        //  resume the same safety net armed when the request first arrived
        //  (see _watchForFallback's doc comment).
        if (model.originalTxId != null) {
          _watchForFallback(
            ref: _refOf(model),
            walletId: model.walletId,
            originalTxId: model.originalTxId!,
          );
        }
      }
    } else if (model is PayjoinSenderModel) {
      // Resume the fallback safety net regardless of which branch below is
      //  taken: originalTxId is always known for a sender (set at creation),
      //  and the receiver could have broadcast it independently at any point
      //  while the app was closed (see _watchForFallback's doc comment).
      _watchForFallback(
        ref: _refOf(model),
        walletId: model.walletId,
        originalTxId: model.originalTxId,
      );
      if (model.proposalPsbt == null) {
        // If the proposal psbt is not present, it means the sender needs to
        //  listen for a payjoin proposal from the receiver.
        _pdkPayjoinDatasource.startListeningForProposal(model);
      } else {
        // If the proposal psbt is present, it means a payjoin proposal was
        //  already received  and it should be processed.
        if (!_proposalRetries.containsKey(_refOf(model))) {
          _pauseProposal(model);
          await _retryProposal(_refOf(model));
        }
      }
    }
  }

  Future<PayjoinReceiver?> _proposePayjoin(
    PayjoinReceiverModel payjoin,
    api.PayjoinWalletCandidates captured,
  ) {
    return _utxoSelectionLock.synchronized(() async {
      final lockedUtxos = await getUtxosFrozenByOngoingPayjoins(
        network: payjoin.network,
      );
      final inputPairs = _filterAvailableUtxos(
        captured.coins,
        lockedUtxos,
        requestedAmountSat: payjoin.amountSat,
      );

      if (inputPairs.isEmpty) {
        throw NoInputsToPayjoinException(
          'No inputs available to create a new payjoin proposal',
        );
      }

      final freshModel = await _fetchReceiver(_refOf(payjoin));
      if (freshModel == null) throw Exception('Payjoin receiver not found');
      // Re-check terminal state under the lock: a manual "receive payment
      //  normally" tap (allowed by canManuallyBroadcastOriginal while
      //  proposalPsbt == null) or the fallback watcher could have resolved
      //  this session while we were awaiting getUtxosFrozenByOngoingPayjoins
      //  above. Without this, an already-aborted/completed/expired row would
      //  be resurrected to `proposed` by the update below.
      if (freshModel.isCompleted ||
          freshModel.isAborted ||
          freshModel.isExpired) {
        _log.warning(
          code: api.PayjoinLogCode.proposalSkipped,
          sessionRef: freshModel.toEntity().logRef,
        );
        return null;
      }

      final network = payjoin.network;
      // One capture answers both questions from the same committed state.
      // The input guard asks about outpoints, not scripts: the sender supplies
      // the previous outputs in its PSBT, so a script-keyed answer could be
      // steered. The output check is a different question — it is our own
      // address, so a script check is the right one there.
      final ownership = await _io(
        () => _wallet.captureOwnership(
          walletId: payjoin.walletId,
          network: network,
        ),
      );
      // PDK has not started the proposal yet; do not admit it after teardown
      // or after the session's deadline elapsed during the wallet reads.
      if (_disposed || freshModel.isExpiryTimePassed) return null;
      if (ownership.witness != captured.witness) {
        throw const api.PayjoinSpendBlockedException(busy: false);
      }
      final updatedModel = await _pdkPayjoinDatasource.proposePayjoin(
        receiverModel: freshModel,
        ownsOutpoint: ownership.ownsOutpoint,
        hasReceiverOutput: ownership.ownsScript,
        inputPairs: inputPairs,
        signPsbt: (psbt) => _io(
          () => _wallet.signPsbt(
            walletId: payjoin.walletId,
            network: network,
            psbt: psbt,
            witness: ownership.witness,
          ),
        ),
        persistBeforePost: (proposal) async {
          final psbt = proposal.proposalPsbt;
          if (psbt == null) {
            throw const PayjoinEngineException('Proposal has no PSBT');
          }
          final decoded = _codec.decodePsbt(psbt);
          final inputs = decoded.inputs.where(ownership.ownsOutpoint).toSet();
          final candidates = {
            for (final candidate in inputPairs)
              (txId: candidate.txId, vout: candidate.vout),
          };
          if (inputs.isEmpty || !candidates.containsAll(inputs)) {
            throw const PayjoinEngineException('Unexpected proposal inputs');
          }
          await _publishInputReservation(
            walletId: payjoin.walletId,
            sessionId: proposal.id,
            network: network,
            readInputs: () => inputs,
            witness: ownership.witness,
            persist: () async {
              if (!await _localPayjoinDatasource.recordReceiverProposal(
                proposal,
              )) {
                throw const PayjoinEngineException(
                  'Could not store receiver proposal',
                );
              }
            },
          );
        },
      );

      _receiverFallbackAvailableAt.putIfAbsent(
        _refOf(payjoin),
        () => DateTime.now().add(receiverSenderWait),
      );
      try {
        final recorded = await _localPayjoinDatasource.recordReceiverProposal(
          updatedModel,
        );
        if (!recorded) {
          final resolved = await _fetchReceiver(_refOf(payjoin));
          if (resolved != null &&
              (resolved.isCompleted || resolved.isAborted)) {
            return null;
          }
          _log.severe(
            code: api.PayjoinLogCode.storageFailure,
            sessionRef: payjoin.toEntity().logRef,
            error: StateError('Receiver proposal transition was rejected'),
            trace: StackTrace.current,
          );
        }
      } catch (e, st) {
        // The write-ahead row remains authoritative. Keep observing it even
        // if saving the later PDK state failed.
        _log.severe(
          code: api.PayjoinLogCode.storageFailure,
          sessionRef: payjoin.toEntity().logRef,
          error: e,
          trace: st,
        );
      }
      return updatedModel.toEntity() as PayjoinReceiver;
    });
  }

  /// The candidate set handed to PDK's `tryPreservingPrivacy`, minus the UTXOs
  /// already committed to another live payjoin.
  ///
  /// Confirmed candidates are preferred, because a payjoin spending our
  /// unconfirmed input can be invalidated by an RBF of that input's parent
  /// after both sides consider the payment done. PDK selects on privacy
  /// heuristics alone, so the narrowing must happen here.
  ///
  /// The preference is bounded by [requestedAmountSat]: narrowing only happens
  /// when a confirmed candidate is at least as large as the payment, i.e. the
  /// order of magnitude `avoid_uih` needs to produce a proposal that does not
  /// scream "unnecessary input". Without that floor, a confirmed dust UTXO
  /// would outrank a well-sized unconfirmed one, `avoid_uih` would find no
  /// acceptable selection and `select_first_candidate` would contribute the
  /// dust — payjoin "active" but UIH-revealing, which is the privacy gain it
  /// exists for. When no confirmed candidate clears the floor, the whole set
  /// is handed over and PDK picks: a fresh wallet whose balance is still
  /// unconfirmed keeps payjoining immediately (see
  /// ReceiveBloc._isPayjoinEligible for the accepted residual risk).
  ///
  /// A null [requestedAmountSat] (the amount is read from the original
  /// transaction when the request arrives, so this only happens if a session
  /// somehow reaches here before that) disables the floor and keeps the plain
  /// confirmed-first preference: without an amount there is no mismatch to
  /// detect, while the RBF argument still holds.
  List<PayjoinInputPairModel> _filterAvailableUtxos(
    List<api.PayjoinUtxo> unspent,
    List<({String txId, int vout})> locked, {
    required int? requestedAmountSat,
  }) {
    final candidates = unspent
        .where(
          (u) => !locked.any(
            (l) => l.txId == u.outpoint.txId && l.vout == u.outpoint.vout,
          ),
        )
        .toList();
    final confirmed = candidates.where((u) => u.confirmed).toList();
    final preferConfirmed = requestedAmountSat == null
        ? confirmed.isNotEmpty
        : confirmed.any(
            (u) => u.value.value >= BigInt.from(requestedAmountSat),
          );
    return (preferConfirmed ? confirmed : candidates)
        .map(
          (u) => PayjoinInputPairModel(
            txId: u.outpoint.txId,
            vout: u.outpoint.vout,
            scriptSigRawOutputScript: u.scriptSig,
            sequence: u.sequence,
            witness: u.witness,
            value: u.value.value,
            scriptPubkey: u.scriptPubkey,
            redeemScriptRawOutputScript: u.redeemScript ?? const [],
            witnessScriptRawOutputScript: u.witnessScript ?? const [],
          ),
        )
        .toList();
  }

  /// Records in the sender's row that one of its payments may be on the
  /// network. Returns whether this call is the one that recorded it.
  Future<bool> _recordSenderNetworkEvidence(_SessionRef ref) async {
    final sender = await _fetchSender(ref);
    if (sender == null || sender.hasNetworkEvidence) return false;
    if (sender.isAwaitingAdmission) {
      throw const api.PayjoinSpendBlockedException();
    }
    return _localPayjoinDatasource.setSenderNetworkEvidence(
      sender,
      present: true,
    );
  }

  /// The one boundary every sender payment crosses, payjoin or original. The
  /// evidence is written before [wire] runs, so a crash or an error with an
  /// unknown outcome still finds it on the next start; a failed write throws
  /// before anything was sent. It is withdrawn only when the port states that
  /// nothing reached the network, and only if this attempt recorded it.
  Future<void> _sendSenderPayment(
    _SessionRef ref,
    Future<void> Function() wire,
  ) async {
    final recorded = await _recordSenderNetworkEvidence(ref);
    try {
      await wire();
    } on api.PayjoinSpendBlockedException {
      await _withdrawSenderNetworkEvidence(ref, recorded: recorded);
      rethrow;
    } on api.PayjoinBroadcastNotAttemptedException {
      await _withdrawSenderNetworkEvidence(ref, recorded: recorded);
      rethrow;
    }
  }

  /// Best effort: evidence that could not be withdrawn stays, which only
  /// keeps the session reserved.
  Future<void> _withdrawSenderNetworkEvidence(
    _SessionRef ref, {
    required bool recorded,
  }) async {
    if (!recorded) return;
    try {
      final sender = await _fetchSender(ref);
      if (sender == null) return;
      await _localPayjoinDatasource.setSenderNetworkEvidence(
        sender,
        present: false,
      );
    } catch (e, st) {
      _log.warning(
        code: api.PayjoinLogCode.storageFailure,
        role: api.PayjoinLogRole.sender,
        sessionRef: Payjoin.logRefForId(ref.id),
        error: e,
        trace: st,
      );
    }
  }

  Future<PayjoinSender> _broadcastPsbt({
    required PayjoinSenderModel payjoinModel,
    required String finalizedPsbt,
  }) async {
    final ref = _refOf(payjoinModel);
    await _sendSenderPayment(
      ref,
      () => _io(
        () => _blockchain.broadcastPsbt(
          walletId: payjoinModel.walletId,
          sessionId: payjoinModel.id,
          network: payjoinModel.network,
          psbt: finalizedPsbt,
        ),
      ),
    );

    // From this point the real payjoin is on the network. Local persistence,
    // syncing and watcher setup must never throw back to the caller's fallback
    // catch, which would broadcast the competing original transaction.
    var completedModel = payjoinModel.copyWith(
      isExpired: false,
      isCompleted: true,
      isAborted: false,
    );
    try {
      final persisted = await _fetchSender(ref);
      if (persisted?.isAborted == true) {
        _log.warning(
          code: api.PayjoinLogCode.conflictingBroadcast,
          sessionRef: Payjoin.logRefForId(payjoinModel.id),
        );
      }
      completedModel = (persisted ?? payjoinModel).copyWith(
        isExpired: false,
        isCompleted: true,
        isAborted: false,
      );
      final applied = await _localPayjoinDatasource.markCompleted(
        completedModel,
      );
      if (!applied) {
        final resolved = await _fetchSender(ref);
        if (resolved?.isCompleted == true) completedModel = resolved!;
      }
    } catch (e, st) {
      _log.severe(
        code: api.PayjoinLogCode.storageFailure,
        sessionRef: payjoinModel.toEntity().logRef,
        error: e,
        trace: st,
      );
    }

    // Best-effort, non-blocking: see _broadcastOriginalTransaction's call
    // for why this can't wait on some unrelated sync to run.
    _syncWalletAfterBroadcast(completedModel.walletId);

    // The session is resolved by the payjoin transaction we just broadcast:
    // stop the original-tx fallback watch armed at session creation (it
    // would otherwise keep looking up a transaction that can never land on
    // every sync for the rest of the app's lifetime) and watch the payjoin
    // txid instead until it is visible in the local wallet — the single
    // unawaited sync above can be throttled or race the broadcast (see
    // _broadcastOriginalTransaction). Self-tearing-down like the fallback
    // watch: _onPayjoinTransactionSeen stops all watchers first, and its
    // fetchReceiver returns null for this SENDER session, making it a pure
    // teardown.
    _stopWatching(ref);
    if (completedModel.txId != null) {
      _watchForBroadcast(
        ref: ref,
        walletId: completedModel.walletId,
        txId: completedModel.txId!,
      );
    }

    return completedModel.toEntity() as PayjoinSender;
  }

  /// Delay before the first active broadcast poll of [_watchForBroadcast].
  /// The sender typically finalizes and broadcasts within seconds of
  /// receiving the proposal, so the first forced lookup comes quickly.
  @visibleForTesting
  static const broadcastPollInitialDelay = Duration(seconds: 2);

  /// Cap for the exponential backoff between active broadcast polls.
  @visibleForTesting
  static const broadcastPollMaxDelay = Duration(minutes: 5);

  /// Number of active broadcast polls before giving up on forcing syncs
  /// ourselves (≈30 minutes with the initial delay doubling up to the cap).
  /// The passive sync-driven watcher stays armed afterwards, so a very late
  /// broadcast is still caught by the next organic wallet sync — this bound
  /// only stops a stranded session from forcing network syncs forever.
  @visibleForTesting
  static const broadcastPollMaxAttempts = 12;

  /// Watches for the receiver's payjoin transaction [txId] to appear in
  /// [walletId], then marks the session completed, labels the transaction,
  /// and stops watching. Two complementary triggers:
  ///
  /// - Passive: a cheap local lookup whenever a sync of this wallet finishes
  ///   (the stream re-emits on every sync, so the first successful hit
  ///   cancels the watcher to keep the completion side effect one-shot).
  /// - Active: a bounded backoff of forced `sync: true` lookups. Without it,
  ///   completion depended entirely on some unrelated sync happening to run
  ///   while the session was live — observed live as a receiver stuck on
  ///   "payjoin in progress" for ~9 minutes after the sender had already
  ///   broadcast the payjoin transaction, because nothing else synced the
  ///   wallet in the meantime.
  ///
  /// Idempotent per (session, txid), like [_watchForFallback]: a retried
  /// sender watches its own payjoin alongside the superseded attempt's.
  void _watchForBroadcast({
    required _SessionRef ref,
    required String walletId,
    required String txId,
  }) => _watchForTransaction(
    ref: ref,
    walletId: walletId,
    txId: txId,
    watchers: _broadcastWatchers,
    pollTimers: _broadcastPollTimers,
    onSeen: (seen) => _onPayjoinTransactionSeen(seen, txId),
    kind: 'broadcast',
  );

  /// Watches for the ORIGINAL transaction [originalTxId] to appear in
  /// [walletId] — the safety net for the plain-broadcast fallback landing
  /// through a path this device didn't itself observe succeed.
  ///
  /// Both a sender and a receiver hold their own copy of the original
  /// transaction and can each independently decide to broadcast it (a
  /// receiver declining below the anti-probing minimum, either side's
  /// session expiring with no proposal exchanged, or a sender's own
  /// negotiation failing). Whichever side attempts the broadcast persists
  /// the terminal state itself on success, but there was previously no way
  /// for the OTHER side to find out — it just kept waiting on its own
  /// session with no signal that the payment had already landed via the
  /// other side's fallback. Observed live: a receiver declining
  /// below-minimum broadcasts the original immediately, while the sender's
  /// own session sat on "requested" for up to a minute until ITS expiry
  /// timer independently fired — and if that second, redundant broadcast
  /// attempt then errored (the tx was already known to the network), the
  /// sender's session never completed at all.
  ///
  /// Armed as soon as `originalTxId` is known — session creation for a
  /// sender, request-received for a receiver — and left running alongside
  /// any later [_watchForBroadcast] for the same session: whichever of the
  /// real payjoin txid or this original txid lands on-chain first resolves
  /// the session, and [_stopWatching] tears down both together. Mirrors
  /// [_watchForBroadcast]'s passive+active polling exactly.
  ///
  /// Idempotent per (network, session, txid): re-arming the same original
  /// txid is a no-op, but a retried sender (see [createPayjoinSender]'s
  /// `replaceExpiredSender` path) arms the NEW original txid ALONGSIDE the
  /// superseded one. Both stay watched on purpose: the receiver still holds
  /// the old original from the first directory POST and can broadcast it
  /// (BIP78 invites this) — seeing it land must still resolve the retried
  /// session to aborted, or its own expiry fallback would broadcast the new
  /// original on top of an already-settled payment (the two need not share
  /// inputs, so both could confirm). [_stopWatching] tears down every txid
  /// of the session.
  void _watchForFallback({
    required _SessionRef ref,
    required String walletId,
    required String originalTxId,
  }) => _watchForTransaction(
    ref: ref,
    walletId: walletId,
    txId: originalTxId,
    watchers: _fallbackWatchers,
    pollTimers: _fallbackPollTimers,
    onSeen: (seen) => _onOriginalTransactionSeen(seen, originalTxId),
    kind: 'fallback',
  );

  /// Shared engine behind [_watchForBroadcast] and [_watchForFallback]. See
  /// those wrappers for the per-kind rationale; the two registries stay
  /// separate because both watches can be live for one session at once and
  /// [_stopWatching] tears them down together.
  ///
  /// The registry/dedup key is the [ref] and the [txId] together, so one
  /// session can watch several original txids at once (sender retry) while
  /// the same id on another network stays a separate session. [onSeen]
  /// always receives the session ref, never the composite key.
  void _watchForTransaction({
    required _SessionRef ref,
    required String walletId,
    required String txId,
    required Map<String, StreamSubscription<void>> watchers,
    required Map<String, Timer> pollTimers,
    required Future<void> Function(_SessionRef ref) onSeen,
    required String kind,
  }) {
    final key = _watchKey(ref, txId);
    final payjoinId = ref.id;
    if (watchers.containsKey(key)) return;

    // Best-effort: failing to arm the watch (e.g. a wallet lookup throwing
    // synchronously) must never take down the proposal/broadcast/resume
    // handling it was called from — a successful broadcast misreported as
    // failed would trigger a redundant fallback.
    try {
      final subscription = _transactions
          .watchWallet(walletId)
          .asyncMap((_) async {
            try {
              // Local and bounded: a finished sync of this wallet is the
              // trigger, so this read only has to see what it left behind.
              final answers = await _transactions.transactionsPresence(
                walletId: walletId,
                transactions: [api.PayjoinTransaction.idOnly(txId)],
              );
              return answers[txId];
            } catch (e) {
              _log.warning(
                code: api.PayjoinLogCode.watchFailure,
                sessionRef: Payjoin.logRefForId(payjoinId),
                error: e,
              );
              return false;
            }
          })
          .where((visible) => visible == true)
          .listen((_) {
            // onSeen (fetch + update + emit) can throw; the future is not
            //  awaited by the stream, so guard it explicitly or it becomes an
            //  unhandled zone error.
            unawaited(
              onSeen(ref).catchError((Object e) {
                _log.warning(
                  code: api.PayjoinLogCode.watchFailure,
                  sessionRef: Payjoin.logRefForId(payjoinId),
                  error: e,
                );
              }),
            );
          });

      watchers[key] = subscription;

      _scheduleTransactionPoll(
        ref: ref,
        walletId: walletId,
        txId: txId,
        watchers: watchers,
        pollTimers: pollTimers,
        onSeen: onSeen,
        kind: kind,
        attempt: 0,
      );
    } catch (e) {
      // logRefForId: payjoinId is the raw session id, which for a sender IS
      //  the full BIP21 URI (address+amount) — never log it raw.
      _log.warning(
        code: api.PayjoinLogCode.watchFailure,
        sessionRef: Payjoin.logRefForId(payjoinId),
        error: e,
      );
    }
  }

  /// Arms the next active poll for [_watchForTransaction]: after an
  /// exponentially backed-off delay, forces a sync'd wallet-transaction
  /// lookup and either resolves the session or reschedules itself. The
  /// `watchers` map is the single source of truth for "still watched": once
  /// [_stopWatching] removed the session, a pending poll callback becomes a
  /// no-op.
  ///
  /// The registry key comes from the [ref] and [txId] (see
  /// [_watchForTransaction]); [onSeen] receives the session ref.
  void _scheduleTransactionPoll({
    required _SessionRef ref,
    required String walletId,
    required String txId,
    required Map<String, StreamSubscription<void>> watchers,
    required Map<String, Timer> pollTimers,
    required Future<void> Function(_SessionRef ref) onSeen,
    required String kind,
    required int attempt,
  }) {
    final key = _watchKey(ref, txId);
    final payjoinId = ref.id;
    if (attempt >= broadcastPollMaxAttempts) {
      // The passive sync-driven watcher stays armed; only stop forcing syncs.
      //  Drop the fired timer from the map so it doesn't falsely advertise an
      //  active poll (its cancel() is already a no-op).
      pollTimers.remove(key);
      return;
    }

    var delay = broadcastPollInitialDelay * (1 << attempt.clamp(0, 30));
    if (delay > broadcastPollMaxDelay) delay = broadcastPollMaxDelay;

    pollTimers[key] = Timer(delay, () async {
      if (!watchers.containsKey(key)) return;

      var visible = false;
      try {
        // The session is reloaded here: a targeted pass judges the candidates
        // the persisted row still describes, never a stale copy taken when the
        // watch was armed.
        final model = await _fetchModel(ref);
        if (model != null) {
          final answers = await _competingPresence(model.toEntity());
          visible = answers[txId] == true;
        }
      } catch (e) {
        _log.warning(
          code: api.PayjoinLogCode.watchFailure,
          sessionRef: Payjoin.logRefForId(payjoinId),
          error: e,
        );
      }

      // Re-check: the session may have resolved through the passive watcher
      // (or been torn down) while the sync'd lookup was in flight.
      if (!watchers.containsKey(key)) return;

      if (visible) {
        // Guarded: this runs inside a Timer callback, so a throw would be an
        //  unhandled zone error (same reasoning as the passive watcher).
        try {
          await onSeen(ref);
        } catch (e) {
          _log.warning(
            code: api.PayjoinLogCode.watchFailure,
            sessionRef: Payjoin.logRefForId(payjoinId),
            error: e,
          );
        }
        if (watchers.containsKey(key)) {
          _scheduleTransactionPoll(
            ref: ref,
            walletId: walletId,
            txId: txId,
            watchers: watchers,
            pollTimers: pollTimers,
            onSeen: onSeen,
            kind: kind,
            attempt: attempt + 1,
          );
        }
      } else {
        _scheduleTransactionPoll(
          ref: ref,
          walletId: walletId,
          txId: txId,
          watchers: watchers,
          pollTimers: pollTimers,
          onSeen: onSeen,
          kind: kind,
          attempt: attempt + 1,
        );
      }
    });
  }

  Future<void> _onPayjoinTransactionSeen(
    _SessionRef ref,
    String observedTxId,
  ) => _withSessionLock(
    ref,
    () => _completeOnPayjoinTransactionSeen(ref, observedTxId),
  );

  /// Body of [_onPayjoinTransactionSeen], for callers already holding the
  /// session lock. Returns the completed session, or null when nothing
  /// changed.
  Future<Payjoin?> _completeOnPayjoinTransactionSeen(
    _SessionRef ref,
    String observedTxId,
  ) async {
    final receiver = await _fetchReceiver(ref);
    final PayjoinModel? model = receiver ?? await _fetchSender(ref);
    if (model == null || model.isCompleted) {
      _stopWatching(ref);
      return null;
    }

    // Seen on the network: kept even if the settlement below is refused.
    if (model is PayjoinSenderModel) {
      await _recordSenderNetworkEvidence(ref);
    }
    if (!await _transactions.protectObservedSpend(
      walletId: model.walletId,
      transactionId: observedTxId,
    )) {
      return null;
    }

    final PayjoinModel completedModel = model is PayjoinReceiverModel
        ? model.copyWith(
            txId: model.txId ?? observedTxId,
            isExpired: false,
            isCompleted: true,
            isAborted: false,
          )
        // A retried sender may already hold its new proposal's txid while
        // the superseded payjoin is the one that landed.
        : (model as PayjoinSenderModel).copyWith(
            txId: observedTxId,
            isExpired: false,
            isCompleted: true,
            isAborted: false,
          );
    final applied = await _localPayjoinDatasource.markCompleted(completedModel);
    if (!applied) {
      final refreshed = model is PayjoinReceiverModel
          ? await _fetchReceiver(ref)
          : await _fetchSender(ref);
      if (refreshed?.isCompleted == true) _stopWatching(ref);
      return null;
    }

    // Persistence won. Any already-delivered duplicate callback now observes
    // the terminal row under the same session lock and becomes a no-op.
    _stopWatching(ref);
    // Senders too: one reconciled here (e.g. a stranded expired sender on
    // resume) never went through the live broadcast path that labels it.
    final completedTxId = completedModel.txId;
    if (completedTxId != null) {
      await _labelPayjoinTransaction(
        txId: completedTxId,
        walletId: completedModel.walletId,
      );
    }
    final completed = completedModel.toEntity();
    _payjoinStreamController.add(completed);
    _log.fine(
      code: api.PayjoinLogCode.sessionCompleted,
      role: _roleOf(completed),
      sessionRef: completed.logRef,
    );
    return completed;
  }

  /// The original transaction landed on-chain — regardless of which side
  /// actually broadcast it (this repository's own attempt, possibly already
  /// failed, or the counterparty's independent fallback) — so this session
  /// is resolved via the plain-broadcast fallback (status `aborted`), never
  /// a real payjoin. `txId` is cleared for the same reason
  /// [_broadcastOriginalTransaction] clears it. Never labels the transaction
  /// "payjoin" — this is by definition not a real one.
  Future<void> _onOriginalTransactionSeen(
    _SessionRef ref,
    String observedTxId,
  ) => _withSessionLock(
    ref,
    () => _completeOnOriginalTransactionSeen(ref, observedTxId),
  );

  /// Body of [_onOriginalTransactionSeen] for callers holding the session lock.
  Future<Payjoin?> _completeOnOriginalTransactionSeen(
    _SessionRef ref,
    String observedTxId,
  ) async {
    final receiverModel = await _fetchReceiver(ref);
    final PayjoinModel? model = receiverModel ?? await _fetchSender(ref);
    if (model == null || model.isCompleted || model.isAborted) {
      _stopWatching(ref);
      return null;
    }

    // Seen on the network: kept even if the settlement below is refused.
    if (model is PayjoinSenderModel) {
      await _recordSenderNetworkEvidence(ref);
    }
    if (model is PayjoinSenderModel &&
        !await _transactions.protectObservedSpend(
          walletId: model.walletId,
          transactionId: observedTxId,
        )) {
      return null;
    }

    final PayjoinModel abortedModel = model is PayjoinReceiverModel
        ? model.copyWith(isExpired: false, isAborted: true, txId: null)
        : (model as PayjoinSenderModel).copyWith(
            isExpired: false,
            isAborted: true,
            txId: null,
          );
    final applied = await _localPayjoinDatasource.markAborted(abortedModel);
    if (!applied) {
      final refreshed = model is PayjoinReceiverModel
          ? await _fetchReceiver(ref)
          : await _fetchSender(ref);
      if (refreshed?.isCompleted == true || refreshed?.isAborted == true) {
        _stopWatching(ref);
      }
      return null;
    }
    _stopWatching(ref);
    _syncWalletAfterBroadcast(abortedModel.walletId);
    final abortedEntity = abortedModel.toEntity();
    _payjoinStreamController.add(abortedEntity);
    _log.fine(
      code: api.PayjoinLogCode.fallbackObserved,
      role: _roleOf(abortedEntity),
      sessionRef: abortedEntity.logRef,
    );
    return abortedEntity;
  }

  /// Stops every watcher of a session — the real-payjoin broadcast watch
  /// ([_watchForBroadcast]), the original-transaction fallback watch
  /// ([_watchForFallback]) AND the PDK directory poll — since the session
  /// resolving through any one of them means there is nothing left to watch
  /// for on the others. Stopping the directory poll matters as much as the
  /// two watchers: a session resolved via the fallback otherwise keeps its
  /// request/proposal poll firing until expiry, which then raises a stale
  /// expired event for an already-completed session (see
  /// [_processExpiredPayjoin]'s guard). Synchronous on purpose:
  /// `StreamSubscription.cancel()` already guarantees no further events are
  /// delivered from the moment it is CALLED, so nothing here needs to block
  /// on its returned future (which only signals resource cleanup) — and
  /// awaiting it would make completion latency depend on the upstream
  /// stream's teardown.
  void _stopWatching(_SessionRef ref) {
    final retry = _proposalRetries.remove(ref);
    retry?.stop();
    retry?.expiryTimer?.cancel();
    _originalsSentAtExpiry.remove(ref);

    _receiverFallbackAvailableAt.remove(ref);
    // Both watcher kinds are keyed per (network, session, txid) — see
    // _watchKey — because a retried sender watches its superseded
    // transactions alongside the new ones (see _watchForFallback). Tear down
    // every txid of the session, and only of this network's session.
    final sessionKey = _sessionKey(ref);
    bool ofSession(String k) => k.startsWith('$sessionKey|');
    for (final timers in [_broadcastPollTimers, _fallbackPollTimers]) {
      for (final k in timers.keys.where(ofSession).toList()) {
        timers.remove(k)?.cancel();
      }
    }
    for (final watchers in [_broadcastWatchers, _fallbackWatchers]) {
      for (final k in watchers.keys.where(ofSession).toList()) {
        final sub = watchers.remove(k);
        if (sub != null) unawaited(sub.cancel());
      }
    }
    _pdkPayjoinDatasource.stopPolling(network: ref.network, id: ref.id);
  }

  /// Fire-and-forget wallet sync after WE broadcast a transaction (either a
  /// real payjoin proposal or a plain fallback) — the only two places this
  /// repository itself puts a new transaction on the network. Not awaited by
  /// callers: it must never delay resolving the payjoin session (this can
  /// take a real network round-trip), and a transient failure here (no
  /// network at that exact moment) shouldn't be treated as the broadcast —
  /// which already succeeded — having failed. The next organic sync (or the
  /// receiver's own _watchForBroadcast poll) still catches up eventually.
  ///
  /// The call is wrapped in `Future(() => ...)` rather than invoked directly:
  /// this repository's callers (_broadcastOriginalTransaction, _broadcastPsbt)
  /// already wrap their whole body in a try/catch for the broadcast itself,
  /// so a SYNCHRONOUS throw from `_walletRepository()` or `getWallet(...)` (as
  /// opposed to the future it returns rejecting) would otherwise be caught by
  /// that outer try/catch and misreported as the broadcast having failed,
  /// even though it already succeeded.
  void _syncWalletAfterBroadcast(String walletId) {
    unawaited(
      Future(() => _io(() => _transactions.refreshWallet(walletId)))
          .catchError((Object e) {
            _log.warning(code: api.PayjoinLogCode.walletFailure, error: e);
          }),
    );
  }

  /// Tags a completed payjoin transaction with the payjoin system label so it
  /// is recognisable as a payjoin in the transaction list. Best-effort: a
  /// labelling failure must never fail the (already broadcast) payjoin, so it
  /// is logged and swallowed. Idempotent — the labels store dedupes on
  /// (label, reference).
  Future<void> _labelPayjoinTransaction({
    required String txId,
    required String walletId,
  }) async {
    try {
      await _labels.labelTransaction(walletId: walletId, transactionId: txId);
    } catch (e) {
      _log.warning(code: api.PayjoinLogCode.labelFailure, error: e);
    }
  }

  /// Best-effort and idempotent, matching the labelling elsewhere in the
  /// codebase that touches this same facade from core (see
  /// LabelExchangeOrdersUsecase, AutoSwapExecutionUsecase): a labelling
  /// failure is logged and swallowed so it never fails the already-broadcast
  /// payjoin, and the labels store dedupes on (label, reference) so a
  /// repeated call for the same txid is harmless.
  ///
  /// Not private (and marked [visibleForTesting]) so it can be exercised
  /// directly: driving it through the full reactive sender pipeline needs a
  /// real, valid PSBT for the codec to decode (the existing payjoin
  /// datasource tests document the same offline-fixture constraint), which
  /// isn't practical to construct in a unit test.
  @visibleForTesting
  Future<void> labelCompletedPayjoinSend(
    String txId, {
    required String walletId,
  }) async {
    try {
      await _labels.labelTransaction(walletId: walletId, transactionId: txId);
    } catch (e) {
      _log.warning(code: api.PayjoinLogCode.labelFailure, error: e);
    }
  }
}

/// One payjoin session's identity in this engine's in-memory state. An id is
/// only unique within its network, so the network is part of the key.
typedef _SessionRef = ({primitives.BitcoinNetwork network, String id});

class NoInputsToPayjoinException extends PayjoinEngineException {
  NoInputsToPayjoinException(super.message);
}

final class _ProposalRetry {
  final PayjoinSenderModel model;
  final DateTime deadline;
  int attempts = 0;
  bool started = false;
  bool stopped = false;
  bool inFlight = false;
  Timer? timer;
  Timer? expiryTimer;
  StreamSubscription<void>? subscription;

  _ProposalRetry(this.model, this.deadline);

  void stop() {
    stopped = true;
    timer?.cancel();
    unawaited(subscription?.cancel());
  }
}
