import 'dart:async';
import 'dart:convert';
import 'dart:core';
import 'dart:io' show SocketException, TlsException;
import 'dart:core' as core;
import 'dart:math';
import 'dart:typed_data';

import 'package:bull_payjoin/src/data/payjoin_input_pair_model.dart';
import 'package:bull_payjoin/src/data/payjoin_model.dart';
import 'package:bull_payjoin/src/domain/payjoin_ports.dart'
    show PayjoinCodecPort, PayjoinLogCode, PayjoinLogRole;
import 'package:bull_payjoin/src/domain/payjoin_regtest_profile.dart';
import 'package:bull_payjoin/src/engine/payjoin_admission.dart';
import 'package:bull_payjoin/src/engine/payjoin_ownership.dart';
import 'package:bull_payjoin/src/engine/directory_poller.dart';
import 'package:bull_payjoin/src/engine/payjoin.dart' show Payjoin;
import 'package:bull_payjoin/src/engine/payjoin_constants.dart';
import 'package:bull_payjoin/src/engine/payjoin_engine_exception.dart';
import 'package:bull_payjoin/src/engine/payjoin_logger.dart' as logger;
import 'package:bull_payjoin/src/engine/payjoin_regtest_transport.dart';
import 'package:bull_payjoin/src/engine/payjoin_servers.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:meta/meta.dart';
import 'package:payjoin/payjoin.dart';
import 'package:payjoin/http.dart' show fetchOhttpKeys;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, NetworkEnv, NetworkPersistenceCode, Outpoint;

part 'legacy_sender_request_id.dart';

/// Fetches the OHTTP key config published by [directoryUrl] through
/// [ohttpRelayUrl]. Matches the signature of `payjoin/http.dart`'s top-level
/// `fetchOhttpKeys`, which is the default implementation used in production;
/// tests can inject a fake to exercise the relay fallback logic offline.
/// [timeout] bounds each of the dependency's three HTTP stages.
typedef OhttpKeysFetcher = Future<OhttpKeys> Function({
  required String ohttpRelayUrl,
  required String directoryUrl,
  required Duration timeout,
});

/// A directory and the OHTTP keys it published, discovered in one budgeted
/// pass. Receiver creation takes this prepared result instead of discovering
/// again, so key discovery can run alongside the live fee estimate.
typedef ReceiverDirectory = ({OhttpKeys keys, String directory});

/// Binding seam for tests that cannot construct a native [PqKeys] handle without an OHTTP gateway.
typedef SenderPqKeyResponse =
    ({
      PqKeyFetchStep step,
      SenderBuilder Function(SenderBuilder, PqKeys) withKeys,
    })
    Function(PqKeyFetch fetch, Uint8List body, ClientResponse context);

/// Keeps the key post inside the caller's budget and receiver policy.
typedef ReceiverPqPreparation = ({
  Duration Function() remaining,
  Future<bool> Function() permitted,
  Stream<void> policyRevoked,
});

/// Binding seam for offline tests of an authenticated directory reply.
typedef ReceiverPqKeyResponse = PqKeyPostStep Function(
  PqReceiverBuilder builder,
  Uint8List body,
  ClientResponse context,
);

final class PreparedSenderRequest {
  final String id;
  final PjUri pjUri;

  const PreparedSenderRequest({required this.id, required this.pjUri});
}

class PdkPayjoinDatasource {
  // The production fleet: mainnet and testnet share one set of directories,
  // one client and one key fetcher.
  final List<core.Uri> _servers;
  final Random _random;
  final Dio _dio;
  final logger.PayjoinLogger _log;
  final PayjoinCodecPort _codec;
  final SenderPqKeyResponse _senderPqKeyResponse;
  final Set<CancelToken> _senderPqFetches = {};
  final ReceiverPqKeyResponse _receiverPqKeyResponse;
  final Set<CancelToken> _receiverPqPosts = {};
  final OhttpKeysFetcher _fetchOhttpKeys;
  final OhttpKeysFetcher? _ohttpKeysFetcherOverride;

  // Regtest reaches its own operators, with its own trust, from the same
  // store. A build without that trust leaves this null, and only a regtest
  // operation observes it.
  final PayjoinRegtestProfile? _regtestProfile;
  final ({core.Uri directory, core.Uri relay})? _regtestServers;
  final bool _hasRegtestFixture;
  _NetworkTransport? _regtestTransport;
  final StreamController<PayjoinReceiverModel> _payjoinRequestedController;
  final StreamController<PayjoinSenderModel> _proposalSentController;
  final StreamController<PayjoinModel> _expiredController;
  final DateTime Function() _now;

  // Monotonic clock the pollers measure poll durations with.
  final Stopwatch _clock = Stopwatch()..start();
  late final DirectoryPoller<PayjoinReceiverModel> _receiverPolls =
      DirectoryPoller(now: _now, elapsed: () => _clock.elapsed);
  late final DirectoryPoller<PayjoinSenderModel> _senderPolls = DirectoryPoller(
    now: _now,
    elapsed: () => _clock.elapsed,
  );

  // Servers whose last request failed, per role (keyed by the failure code):
  // one that stays down is warned about once, not on every poll.
  final Set<(PayjoinLogCode, String)> _failingServers = {};

  final Map<(PayjoinLogRole, String), PayjoinLogCode> _pollFailures = {};

  bool isPolling({required BitcoinNetwork network, required String id}) {
    final key = _pollKey(network, id);
    return _receiverPolls.isPolling(key) || _senderPolls.isPolling(key);
  }

  static String _pollKey(BitcoinNetwork network, String id) =>
      '${network.persistenceCode}|$id';

  void _pollFailed(
    PayjoinModel model,
    PayjoinLogRole role,
    PayjoinLogCode code,
  ) {
    final key = (role, _pollKey(model.network, model.id));
    if (_pollFailures[key] == code) return;
    _pollFailures[key] = code;
    _log.warning(code: code, role: role, sessionRef: model.toEntity().logRef);
  }

  void _pollRecovered(PayjoinModel model, PayjoinLogRole role) {
    if (_pollFailures.remove((role, _pollKey(model.network, model.id))) !=
        null) {
      _log.fine(
        code: PayjoinLogCode.pollRecovered,
        role: role,
        sessionRef: model.toEntity().logRef,
      );
    }
  }

  bool _disposed = false;

  PdkPayjoinDatasource({
    this._regtestProfile,
    this._regtestServers,
    this._hasRegtestFixture = false,
    List<core.Uri>? servers,
    Random? random,
    required this._dio,
    required this._log,
    required this._codec,
    SenderPqKeyResponse? senderPqKeyResponse,
    ReceiverPqKeyResponse? receiverPqKeyResponse,
    OhttpKeysFetcher? ohttpKeysFetcher,
    this._now = DateTime.now,
  }) : _servers = servers ?? PayjoinConstants.serverUrls,
       _random = random ?? Random.secure(),
       _senderPqKeyResponse = senderPqKeyResponse ?? _nativeSenderPqKeyResponse,
       _receiverPqKeyResponse =
           receiverPqKeyResponse ?? _nativeReceiverPqKeyResponse,
       _fetchOhttpKeys = ohttpKeysFetcher ?? fetchOhttpKeys,
       _ohttpKeysFetcherOverride = ohttpKeysFetcher,
       _payjoinRequestedController = StreamController.broadcast(),
       _proposalSentController = StreamController.broadcast(),
       _expiredController = StreamController.broadcast();

  /// What one operation needs to reach the directories of [network]: its
  /// servers, HTTP client and OHTTP key fetcher. Mainnet and testnet share the
  /// production client; regtest builds its own family on first use and is the
  /// only network a missing or invalid regtest trust can refuse.
  _NetworkTransport _transportFor(BitcoinNetwork network) {
    if (network != BitcoinNetwork.regtest) {
      return _NetworkTransport(
        servers: _servers,
        dio: _dio,
        fetchOhttpKeys: _fetchOhttpKeys,
      );
    }
    final built = _regtestTransport;
    if (built != null) return built;
    if (_regtestServers case (:final directory, :final relay)) {
      // Public servers with ordinary certificates: the production client.
      return _regtestTransport = _NetworkTransport(
        servers: [directory],
        relay: relay,
        dio: _dio,
        fetchOhttpKeys: _fetchOhttpKeys,
      );
    }
    final profile = _regtestProfile;
    if (profile == null) {
      throw PayjoinNetworkUnavailableException(
        _hasRegtestFixture
            ? 'Regtest Payjoin trust is unavailable'
            : 'Payjoin is unavailable without a local regtest stack',
      );
    }
    try {
      final transport = PayjoinRegtestTransport(
        profile: profile,
        environment: NetworkEnv.regtest,
      );
      return _regtestTransport = _NetworkTransport(
        servers: profile.servers,
        dio: transport.createDio(),
        fetchOhttpKeys: _ohttpKeysFetcherOverride ?? transport.fetchOhttpKeys,
        owned: transport,
      );
    } on TlsException {
      throw const PayjoinNetworkUnavailableException(
        'Regtest Payjoin trust is unavailable',
      );
    }
  }

  /// Refuses [network] when this build holds no usable transport for it.
  /// Nothing is sent: the operation that needs the transport is refused
  /// before its first effect, and the store keeps serving the other networks.
  void requireTransport(BitcoinNetwork network) {
    _transportFor(network);
  }

  Stream<PayjoinReceiverModel> get requestsForReceivers =>
      _payjoinRequestedController.stream;

  Stream<PayjoinSenderModel> get proposalsForSenders =>
      _proposalSentController.stream;

  Stream<PayjoinModel> get expiredPayjoins => _expiredController.stream;

  /// Stops the directory polling of one session — both the receiver
  /// request poll and the sender proposal poll, whichever exists for
  /// [payjoinId]. Called by the repository the moment a session resolves
  /// through a path the poll itself can't see (the plain-broadcast fallback
  /// landing on-chain): the poll only self-cancels on request/proposal
  /// found or expiry, so without this it kept firing until expiry and then
  /// raised a stale expired event for an already-completed session
  /// (observed live: a redundant second broadcast of the original
  /// transaction a minute after the session had already resolved).
  void stopPolling({required BitcoinNetwork network, required String id}) {
    final key = _pollKey(network, id);
    _pollFailures.removeWhere((row, _) => row.$2 == key);
    _receiverPolls.stop(key);
    _senderPolls.stop(key);
  }

  /// Cancels every polling timer and closes the event streams. Individual
  /// poll timers stop re-arming on success/expiry, but a session that never
  /// resolves (a relay permanently down) would otherwise keep re-arming its
  /// poll forever plus leave three unclosed broadcast controllers. The
  /// production singleton lives for the whole app session,
  /// but tests (and any future teardown) need a clean exit; the repository's
  /// own dispose delegates here. Idempotent: a second call is a no-op (closing
  /// an already-closed controller would otherwise throw).
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final fetch in _senderPqFetches) {
      fetch.cancel();
    }
    for (final post in _receiverPqPosts) {
      post.cancel();
    }
    _pollFailures.clear();
    _receiverPolls.dispose();
    _senderPolls.dispose();
    await _regtestTransport?.owned?.close();
    await _payjoinRequestedController.close();
    await _proposalSentController.close();
    await _expiredController.close();
  }

  /// The longest one directory and relay pair may take to return keys, so
  /// several pairs fit in a discovery budget.
  static const _keyAttemptBudget = Duration(seconds: 10);

  /// Fetches the OHTTP keys of a random directory through its relays, moving
  /// to the next directory when none of them reaches it. Null when no
  /// directory can be reached. The total budget also bounds the wait for a plain receive QR.
  Future<ReceiverDirectory?> fetchDirectoryKeys({
    required BitcoinNetwork network,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final transport = _transportFor(network);
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'must be positive');
    }
    final elapsed = Stopwatch()..start();
    var stopped = false;

    void ensureActive() {
      if (stopped || _disposed || elapsed.elapsed >= timeout) {
        throw const _KeyDiscoveryStopped();
      }
    }

    Future<ReceiverDirectory?> discover() async {
      final directories = [...transport.servers]..shuffle(_random);
      for (final directory in directories) {
        try {
          ensureActive();
          final keys = await _throughRelays(
            directory,
            transport.relaysFor(directory),
            (relay) async {
              ensureActive();
              final remaining = timeout - elapsed.elapsed;
              final attemptBudget = remaining < _keyAttemptBudget
                  ? remaining
                  : _keyAttemptBudget;
              if (attemptBudget <= Duration.zero) {
                throw const _KeyDiscoveryStopped();
              }
              final OhttpKeys keys;
              try {
                // fetchOhttpKeys times each of its three HTTP stages and closes
                // its client in finally; the outer deadline bounds the attempt
                // as a whole, so a relay that stalls leaves time for others.
                keys = await transport
                    .fetchOhttpKeys(
                      ohttpRelayUrl: relay,
                      directoryUrl: directory.toString(),
                      timeout: attemptBudget,
                    )
                    .timeout(attemptBudget);
              } on Exception {
                ensureActive();
                rethrow;
              }
              ensureActive();
              return keys;
            },
          );
          return (keys: keys, directory: directory.toString());
        } on _KeyDiscoveryStopped {
          return null;
        } catch (_) {
          continue;
        }
      }
      return null;
    }

    try {
      return await discover().timeout(
        timeout,
        onTimeout: () {
          stopped = true;
          return null;
        },
      );
    } finally {
      stopped = true;
      elapsed.stop();
    }
  }

  /// Sends a session [request] through the relays allowed for [payjoinUri].
  Future<T> _throughSessionRelays<T>(
    BitcoinNetwork network,
    String payjoinUri,
    Future<T> Function(String relay) request, {
    CancelToken? cancelToken,
  }) {
    final transport = _transportFor(network);
    return _throughRelays(
      payjoinDirectoryOf(payjoinUri),
      allowedRelays(
        payjoinUri,
        servers: transport.servers,
        relay: transport.relay,
      ),
      request,
      cancelToken: cancelToken,
    );
  }

  /// Sends [request] to [directory] through each of [relays], a non-empty
  /// list, in a random order, and returns the first success. When every relay
  /// fails, the last failure is thrown and the payjoin step does not go
  /// through; an expired session stops at once.
  ///
  /// A relay is reported down only when another one reached the directory;
  /// when none does, the directory is.
  Future<T> _throughRelays<T>(
    core.Uri? directory,
    List<core.Uri> relays,
    Future<T> Function(String relay) request, {
    CancelToken? cancelToken,
  }) async {
    final failed = <(core.Uri, Object)>[];
    for (final relay in [...relays]..shuffle(_random)) {
      if (cancelToken?.cancelError case final error?) throw error;
      try {
        final result = await request(relay.toString());
        for (final (failedRelay, error) in failed) {
          _reportServerFailed(
            failedRelay,
            PayjoinLogCode.relayUnreachable,
            error,
          );
        }
        _reportServerAnswered(relay, PayjoinLogCode.relayUnreachable);
        if (directory != null) {
          _reportServerAnswered(directory, PayjoinLogCode.directoryUnreachable);
        }
        return result;
      } on PayjoinExpiredException {
        rethrow;
      } on _KeyDiscoveryStopped {
        rethrow;
      } on CreateRequestException {
        // Local request validation says nothing about server availability.
        rethrow;
      } on ReceiverCreateRequestException {
        // Same on the receiver side, an expired session included.
        rethrow;
      } on FatalSenderPersistedException {
        // The directory answered and the native state machine rejected it.
        rethrow;
      } on FatalReceiverPersistedException {
        rethrow;
      } catch (e) {
        if (cancelToken?.isCancelled ?? false) rethrow;
        failed.add((relay, e));
      }
    }
    final (_, lastError) = failed.last;
    if (directory != null) {
      _reportServerFailed(
        directory,
        PayjoinLogCode.directoryUnreachable,
        lastError,
      );
    }
    throw lastError;
  }

  /// Warns the first time [server] fails, then keeps repeats to debug traces.
  void _reportServerFailed(
    core.Uri server,
    PayjoinLogCode failure,
    Object error,
  ) {
    if (_failingServers.add((failure, _hostKey(server)))) {
      _log.warning(code: failure, server: server, error: error);
    } else {
      _log.info(code: failure, server: server);
    }
  }

  /// Logs that [server] answered again in the role whose [failure] it had.
  void _reportServerAnswered(core.Uri server, PayjoinLogCode failure) {
    if (_failingServers.remove((failure, _hostKey(server)))) {
      _log.fine(code: PayjoinLogCode.serverRecovered, server: server);
    }
  }

  static String _hostKey(core.Uri url) => payjoinHostOf(url) ?? url.toString();

  /// [amountSat] pins the amount inside the generated BIP21 URI.
  ///
  /// The receive flow leaves it null: the user types the amount after the
  /// session exists, and the URI is composed again on every keystroke. A caller
  /// that already knows the amount — the exchange buy flow, whose URI is handed
  /// to the backend once and can never be updated afterwards — passes it here
  /// so the PDK writes it into the URI itself, which avoids re-encoding a
  /// canonical URI by hand.
  ///
  /// [directory] is already discovered. Only non-trade receivers post PQ keys
  /// before initializing the session.
  Future<PayjoinReceiverModel> createReceiver({
    required String walletId,
    required BitcoinNetwork network,
    required String address,
    required BigInt maxFeeRateSatPerVb,
    required int expireAfterSec,
    required ReceiverDirectory directory,
    int? amountSat,
    bool isTrade = false,
    ReceiverPqPreparation? pqPreparation,
  }) async {
    try {
      var receiverBuilder = ReceiverBuilder(
        address: address,
        directory: directory.directory,
        ohttpKeys: directory.keys,
      ).withMaxFeeRate(maxEffectiveFeeRateSatPerVb: maxFeeRateSatPerVb.toInt());
      if (amountSat != null) {
        receiverBuilder = receiverBuilder.withAmount(amountSats: amountSat);
      }
      final configuredAt = _now().millisecondsSinceEpoch ~/ 1000;
      receiverBuilder = receiverBuilder.withExpiration(
        expirationSecs: expireAfterSec,
      );

      final persister = InMemoryJsonReceiverSessionPersister();
      final transition = isTrade
          ? receiverBuilder.build()
          : await _postReceiverPqKeys(
              network,
              directory.directory,
              receiverBuilder.withPostQuantum(),
              pqPreparation,
            );
      if (!isTrade && (_disposed || !payjoinAdmitted())) {
        throw const ReceiveCreationException(
          'Payjoin receiver preparation stopped',
        );
      }
      final initialized = transition.save(persister: persister);
      final int createdAt;
      final int lifetime;
      if (isTrade) {
        createdAt = _now().millisecondsSinceEpoch ~/ 1000;
        lifetime = expireAfterSec;
      } else {
        final created = persister.events.singleOrNull;
        // 0.27 exposes the actual second chosen by withExpiration in the Created event, not on Initialized.
        final event = created == null ? null : jsonDecode(created);
        switch (event) {
          case {'Created': {'expiration': final int expiry}}
              when expiry > configuredAt &&
                  expiry > _now().millisecondsSinceEpoch ~/ 1000:
            createdAt = configuredAt;
            lifetime = expiry - configuredAt;
          default:
            throw const ReceiveCreationException(
              'Invalid Payjoin receiver expiry',
            );
        }
      }
      final pjUri = initialized.pjUri().asString();
      // Derive the receiver ID from pjUri
      final id = sha256.convert(utf8.encode(pjUri)).toString().substring(0, 16);

      // Create and store the model to keep track of the payjoin session
      final model = PayjoinModel.receiver(
        id: id,
        network: network,
        address: address,
        receiver: persister.toJson(),
        walletId: walletId,
        pjUri: pjUri,
        maxFeeRateSatPerVb: maxFeeRateSatPerVb,
        createdAt: createdAt,
        expireAfterSec: lifetime,
        isTrade: isTrade,
      ) as PayjoinReceiverModel;

      // The directory poll is not started here: the engine arms it once the
      // session row is persisted and the policy re-check has passed, the way
      // payjoin-cli saves a session before driving it. A request found by a
      // poll must always land on a stored row.
      return model;
    } on PayjoinNetworkUnavailableException {
      // Its own refusal, not a creation failure: the caller reports it as the
      // network being unavailable instead of a rejected protocol exchange.
      rethrow;
    } on ReceiveCreationException {
      rethrow;
    } on Exception {
      throw const ReceiveCreationException(
        'Could not prepare Payjoin receiver',
      );
    }
  }

  static PqKeyPostStep _nativeReceiverPqKeyResponse(
    PqReceiverBuilder builder,
    Uint8List body,
    ClientResponse context,
  ) => builder.processKeyResponse(body: body, ctx: context);

  static const _receiverPqAttempts = 3;
  static const _receiverPqBudget = Duration(seconds: 15);

  Future<InitialReceiveTransition> _postReceiverPqKeys(
    BitcoinNetwork network,
    String directory,
    PqReceiverBuilder builder,
    ReceiverPqPreparation? preparation,
  ) async {
    final remaining = preparation?.remaining() ?? _receiverPqBudget;
    final budget = min(
      remaining.inMicroseconds,
      _receiverPqBudget.inMicroseconds,
    );
    if (budget <= 0 || _disposed || !payjoinAdmitted()) {
      throw const ReceiveCreationException(
        'Payjoin receiver preparation stopped',
      );
    }
    final transport = _transportFor(network);
    final relays = transport.relaysFor(core.Uri.parse(directory))
      ..shuffle(_random);
    final cancellation = CancelToken();
    _receiverPqPosts.add(cancellation);
    final totalBudget = Duration(microseconds: budget);
    final timer = Timer(totalBudget, cancellation.cancel);
    final elapsed = Stopwatch()..start();
    Duration timeLeft() => totalBudget - elapsed.elapsed;
    final revocation = receiverPreparationRevocations?.listen(
      (_) => cancellation.cancel(),
    );
    final policy = preparation?.policyRevoked.listen(
      (_) => cancellation.cancel(),
      onError: (Object _) => cancellation.cancel(),
    );

    void requireActive(bool permitted) {
      if (!permitted || cancellation.isCancelled || !payjoinAdmitted()) {
        throw const ReceiveCreationException(
          'Payjoin receiver preparation stopped',
        );
      }
      _requirePqBudget(cancellation, timeLeft);
    }

    try {
      for (var attempt = 0; attempt < _receiverPqAttempts; attempt++) {
        requireActive(await preparation?.permitted() ?? true);
        // Retry in 0.27 carries only the error, so retain this builder and use a fresh OHTTP context.
        final request = builder.createKeyRequest(
          ohttpRelay: relays[attempt % relays.length].toString(),
        );
        final response = await _postPqAttempt(
          transport.dio,
          request.request,
          cancellation,
          timeLeft,
        );
        requireActive(await preparation?.permitted() ?? true);
        if (response == null) continue;
        switch (_receiverPqKeyResponse(
          builder,
          response,
          request.clientResponse,
        )) {
          case StoredPqKeyPostStep(:final inner):
            return inner;
          case RetryPqKeyPostStep():
            continue;
          default:
            throw const ReceiveCreationException(
              'Unrecognized Payjoin key post response',
            );
        }
      }
      throw const ReceiveCreationException(
        'Could not store Payjoin receiver keys',
      );
    } finally {
      timer.cancel();
      _receiverPqPosts.remove(cancellation);
      await revocation?.cancel();
      await policy?.cancel();
    }
  }

  /// Use the current parser for protocol operations and a frozen 0.26 identity
  /// for the persisted sender primary key and duplicate check.
  PreparedSenderRequest prepareSenderRequest(String bip21) {
    try {
      final parsedUri = Uri.parse(uri: bip21);
      final pjUri = parsedUri.checkPjSupported();
      return PreparedSenderRequest(
        id: _legacySenderRequestId(bip21, pjUri),
        pjUri: pjUri,
      );
    } catch (_) {
      throw const NoValidPayjoinBip21Exception();
    }
  }

  static ({
    PqKeyFetchStep step,
    SenderBuilder Function(SenderBuilder, PqKeys) withKeys,
  })
  _nativeSenderPqKeyResponse(
    PqKeyFetch fetch,
    Uint8List body,
    ClientResponse context,
  ) => (
    step: fetch.processResponse(response: body, ohttpCtx: context),
    withKeys: (builder, keys) => builder.withPqKeys(keys: keys),
  );

  static SenderBuilder _classicSenderBuilder(SenderBuilder builder) => builder;

  static const _senderPqKeyAttempts = 3;
  static const _senderPqKeyBudget = Duration(seconds: 15);

  Future<SenderBuilder Function(SenderBuilder)> _fetchSenderPqKeys(
    BitcoinNetwork network,
    PjUri uri,
    PqKeyFetch fetch,
  ) async {
    final transport = _transportFor(network);
    // Same relay separation as other session requests, using the original protocol endpoint.
    final relays = transport.relaysFor(core.Uri.parse(uri.pjEndpoint()))
      ..shuffle(_random);
    final cancelToken = CancelToken();
    _senderPqFetches.add(cancelToken);
    final timer = Timer(_senderPqKeyBudget, cancelToken.cancel);
    final elapsed = Stopwatch()..start();
    Duration timeLeft() => _senderPqKeyBudget - elapsed.elapsed;
    try {
      for (var attempt = 0; attempt < _senderPqKeyAttempts; attempt++) {
        _requirePqBudget(cancelToken, timeLeft);
        // Each attempt uses a fresh OHTTP context and the next available relay.
        final reqCtx = fetch.createRequest(
          ohttpRelay: relays[attempt % relays.length].toString(),
        );
        final body = await _postPqAttempt(
          transport.dio,
          reqCtx.request,
          cancelToken,
          timeLeft,
        );
        _requirePqBudget(cancelToken, timeLeft);
        if (body == null) continue;
        final (step: step, withKeys: withKeys) = _senderPqKeyResponse(
          fetch,
          body,
          reqCtx.ohttpCtx,
        );
        switch (step) {
          case ReadyPqKeyFetchStep(:final inner):
            return (builder) => withKeys(builder, inner);
          case UnsupportedSuitePqKeyFetchStep():
            // The pinned PDK checks the key record against the URI's RK
            // commitment before reporting an unknown suite. The directory
            // alone cannot select this fallback.
            return _classicSenderBuilder;
          case RetryPqKeyFetchStep():
            continue;
          default:
            throw SendCreationException(
              'Unrecognized Payjoin key response',
              originalMayBeDelivered: false,
            );
        }
      }
      throw SendCreationException(
        'Could not fetch Payjoin keys',
        originalMayBeDelivered: false,
      );
    } finally {
      timer.cancel();
      _senderPqFetches.remove(cancelToken);
    }
  }

  static Duration _requirePqBudget(
    CancelToken parent,
    Duration Function() timeLeft,
  ) {
    final remaining = timeLeft();
    if (remaining <= Duration.zero && !parent.isCancelled) parent.cancel();
    if (parent.cancelError case final error?) throw error;
    return remaining;
  }

  /// One relay attempt. A null response spends an attempt but permits retry.
  static Future<Uint8List?> _postPqAttempt(
    Dio dio,
    Request request,
    CancelToken parent,
    Duration Function() timeLeft,
  ) async {
    final remaining = _requirePqBudget(parent, timeLeft);
    const limit = Duration(seconds: 5);
    final child = CancelToken();
    CancelToken? activeChild = child;
    unawaited(parent.whenCancel.then((_) => activeChild?.cancel()));
    var timedOut = false;
    final timer = Timer(remaining < limit ? remaining : limit, () {
      if (parent.isCancelled || child.isCancelled) return;
      timedOut = true;
      child.cancel();
    });
    try {
      final Uint8List body;
      try {
        body = await postBytes(
          dio,
          request.url,
          request.body,
          request.contentType,
          cancelToken: child,
        );
      } on DioException catch (error) {
        // A revocation or the global deadline always wins over a relay timeout.
        _requirePqBudget(parent, timeLeft);
        if ((timedOut && identical(error, child.cancelError)) ||
            _isRetryablePqTransportError(error)) {
          return null;
        }
        rethrow;
      }
      _requirePqBudget(parent, timeLeft);
      return timedOut ? null : body;
    } finally {
      timer.cancel();
      activeChild = null;
    }
  }

  static bool _isRetryablePqTransportError(DioException error) {
    if (error.error is TlsException) return false;
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => true,
      DioExceptionType.badResponse => switch (error.response?.statusCode) {
        408 || 500 || 502 || 503 || 504 => true,
        _ => false,
      },
      DioExceptionType.unknown => error.error is SocketException,
      DioExceptionType.cancel ||
      DioExceptionType.badCertificate ||
      DioExceptionType.transformTimeout => false,
    };
  }

  Future<PayjoinSenderModel> createSender({
    required String walletId,
    required BitcoinNetwork network,
    required PreparedSenderRequest request,
    required String originalPsbt,
    required int amountSat,
    required double networkFeesSatPerVb,
    required Future<void> Function(PayjoinSenderModel model) persistBeforePost,
    int? expireAfterSec,
  }) async {
    final expirySec = expireAfterSec ?? PayjoinConstants.defaultExpireAfterSec;
    final senderLogRef = Payjoin.logRefForId(request.id);

    final persister = InMemoryJsonSenderSessionPersister();
    final minFeeRateSatPerKwu = (networkFeesSatPerVb * 250).round();
    final WithReplyKey withReplyKey;
    try {
      _requireSenderActive();
      // The engine already rejected duplicates under its session lock.
      // The original URI retains the advertisement stripped from the legacy id.
      final pjUri = request.pjUri;
      final configure = switch (pjUri.pqKeyFetch()) {
        null => _classicSenderBuilder,
        PqKeyFetch fetch => await _fetchSenderPqKeys(network, pjUri, fetch),
      };
      _requireSenderActive();
      final sendBuilder = configure(
        SenderBuilder(psbt: originalPsbt, uri: pjUri),
      );
      // The receiver pays for the input it adds: we offer no contribution from
      // our change, only the fee rate the payjoin must keep.
      withReplyKey = sendBuilder
          .buildNonIncentivizing(minFeeRateSatPerKwu: minFeeRateSatPerKwu)
          .save(persister: persister);
    } on SendCreationException {
      rethrow;
    } on Exception {
      // Binding errors can contain URI or protocol details. Nothing is
      // persisted or published yet, regardless of the negotiation failure.
      throw SendCreationException(
        'Could not prepare Payjoin sender',
        originalMayBeDelivered: false,
      );
    }

    // Create the model with the data needed to keep track of the payjoin
    // session BEFORE publishing anything.
    final model = PayjoinModel.sender(
      uri: request.id,
      network: network,
      sender: persister.toJson(),
      walletId: walletId,
      originalPsbt: originalPsbt,
      originalTxId: _codec.decodePsbt(originalPsbt).txid,
      amountSat: amountSat,
      createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      expireAfterSec: expirySec,
    ) as PayjoinSenderModel;

    // Write-ahead: the caller persists the session row here, before the
    // signed original reaches the directory. A crash after the POST with no
    // durable row would leave a broadcastable payment with no fallback
    // watcher, no input reservation and no duplicate guard — a retry would
    // post a SECOND signed original for the same payment, potentially on
    // different inputs, and both could confirm. If this throws, nothing was
    // published and the creation aborts cleanly.
    await persistBeforePost(model);

    await postOriginalProposal(withReplyKey, persister, model);
    _log.fine(
      code: PayjoinLogCode.originalPosted,
      role: PayjoinLogRole.sender,
      sessionRef: senderLogRef,
    );

    // The POST transitioned the session to PollingForProposal, but `model`
    // above still carries the PRE-POST session JSON (WithReplyKey) — that
    // pre-POST state is what the write-ahead needed, but the proposal poll
    // below replays `sender` and only proceeds on PollingForProposal.
    // Refresh the model to the post-POST state or the poll never advances.
    // The proposal poll is not started here: the engine arms it once the
    // row carries this post-POST state, so a proposal found by the first
    // poll replays against a row that is already in PollingForProposal.
    return model.copyWith(sender: persister.toJson());
  }

  void _requireSenderActive() {
    if (_disposed) {
      throw SendCreationException(
        'Payjoin sender stopped',
        originalMayBeDelivered: false,
      );
    }
  }

  Future<void> postOriginalProposal(
    WithReplyKey withReplyKey,
    InMemoryJsonSenderSessionPersister persister,
    PayjoinSenderModel senderModel,
  ) async {
    final dio = _transportFor(senderModel.network).dio;
    // Set before any relay is contacted: a failure while it is still false
    // provably sent nothing; past that point the outcome is unknown and the
    // original may be in the receiver's hands.
    var reachedRelay = false;
    try {
      await _throughSessionRelays(senderModel.network, senderModel.uri, (
        relay,
      ) async {
        final reqCtx = withReplyKey.createV2PostRequest(ohttpRelay: relay);
        reachedRelay = true;
        final body = await postBytes(
          dio,
          reqCtx.request.url,
          reqCtx.request.body,
          reqCtx.request.contentType,
        );
        withReplyKey
            .processResponse(response: body, postCtx: reqCtx.ohttpCtx)
            .save(persister: persister);
      });
    } on CreateRequestException catch (e) {
      throw SendCreationException(
        e.isExpired()
            ? 'Payjoin session expired'
            : 'Could not create payjoin request',
        originalMayBeDelivered: reachedRelay,
      );
    } catch (e) {
      _log.warning(
        code: PayjoinLogCode.relayFailure,
        role: PayjoinLogRole.sender,
        sessionRef: Payjoin.logRefForId(senderModel.id),
        error: e,
      );
      throw SendCreationException(
        'Failed to post original PSBT to any OHTTP relay: $e',
        originalMayBeDelivered: reachedRelay,
      );
    }
  }

  Future<PayjoinReceiverModel> proposePayjoin({
    required PayjoinReceiverModel receiverModel,
    required bool Function(Outpoint) ownsOutpoint,
    required bool Function(Uint8List) hasReceiverOutput,
    required List<PayjoinInputPairModel> inputPairs,
    required Future<String> Function(String psbt) signPsbt,
    required Future<void> Function(PayjoinReceiverModel model)
    persistBeforePost,
  }) async {
    final persister = InMemoryJsonReceiverSessionPersister.fromJson(
      receiverModel.receiver,
      log: _log,
    );
    final state = replayReceiverEventLog(persister: persister).state();

    final proposal = await _prepareReceiveProposal(
      state: state,
      persister: persister,
      ownsOutpoint: ownsOutpoint,
      hasReceiverOutput: hasReceiverOutput,
      inputPairs: inputPairs,
      receiverModel: receiverModel,
      signPsbt: signPsbt,
    );

    final proposalPsbt = proposal.psbt();
    final pendingModel = receiverModel.copyWith(
      receiver: persister.toJson(),
      proposalPsbt: proposalPsbt,
      txId: _codec.decodePsbt(proposalPsbt).txid,
    );

    // A published signature cannot be revoked. The receiver's contribution
    // must be reserved even if this process dies during the request.
    await persistBeforePost(pendingModel);
    await _sendPayjoinProposal(proposal, persister, pendingModel);

    _log.fine(
      code: PayjoinLogCode.proposalSent,
      role: PayjoinLogRole.receiver,
      sessionRef: receiverModel.id,
    );

    return pendingModel.copyWith(receiver: persister.toJson());
  }

  /// A write-ahead proposal that never recorded a successful POST response.
  /// The sender may still hold it; an original broadcast spends the same
  /// sender inputs, so at most one payment can confirm.
  bool receiverProposalNeedsFallback(PayjoinReceiverModel model) {
    if (model.proposalPsbt == null) return false;
    final persister = InMemoryJsonReceiverSessionPersister.fromJson(
      model.receiver,
      log: _log,
    );
    // PDK replay refuses expired event logs. Inspect the final journal event
    // instead: a successful response advances FinalizedProposal to
    // PostedPayjoinProposal. An unreadable log is not proof of a failed POST.
    final last = persister.events.lastOrNull;
    if (last == null) return false;
    try {
      return switch (jsonDecode(last)) {
        {'FinalizedProposal': Object _} => true,
        _ => false,
      };
    } on FormatException {
      return false;
    }
  }

  /// Formally cancels a receiver session that was declined below the
  /// configured minimum-receive-amount threshold (see
  /// PayjoinRepositoryImpl._processPayjoinRequest), and closes the
  /// underlying PDK session so it persists a terminal event.
  ///
  /// This replaces silently abandoning the session after broadcasting the
  /// original transaction out of band: without this, the PDK's own
  /// typestate machine never learns the session ended, so only our local
  /// DB flag (isAborted) stood between it and being replayed/resumed as if
  /// still pending. `cancel()` is available on every receive typestate that
  /// carries a fallback transaction (verified against the installed
  /// `payjoin` package's Dart bindings — `MaybeInputsOwned.cancel()` is one
  /// of them); calling it here transitions to `ReceiverPendingFallback`,
  /// whose `close()` persists the closing `SessionEvent` via the
  /// persister. The original transaction itself is still broadcast by the
  /// caller from the already-captured, already-validated
  /// [PayjoinReceiverModel.originalTxBytes] — this method only concludes
  /// the PDK-side state machine to match that outcome.
  ///
  /// Always called right after `_pollReceiverOnce` has persisted a session
  /// at exactly the `MaybeInputsOwned` typestate (where
  /// `originalTxBytes`/`amountSat` first become available) — any other
  /// state means the session already progressed past the point a
  /// below-minimum decline is possible, or is already resolved.
  String declineReceiverSession(PayjoinReceiverModel receiverModel) {
    final persister = InMemoryJsonReceiverSessionPersister.fromJson(
      receiverModel.receiver,
      log: _log,
    );
    final state = replayReceiverEventLog(persister: persister).state();
    if (state is! MaybeInputsOwnedReceiveSession) {
      throw StateError(
        'Cannot decline payjoin receiver ${receiverModel.id}: expected a '
        'MaybeInputsOwned session, got $state',
      );
    }

    final pendingFallback = state.inner.cancel().save(persister: persister);
    if (pendingFallback == null) {
      // The session was already terminal (e.g. a race with another decline
      // path) — nothing further to persist, but not an error either.
      return persister.toJson();
    }

    pendingFallback.close().save(persister: persister);
    return persister.toJson();
  }

  Future<PayjoinProposal> _prepareReceiveProposal({
    required ReceiveSession state,
    required InMemoryJsonReceiverSessionPersister persister,
    required bool Function(Outpoint) ownsOutpoint,
    required bool Function(Uint8List) hasReceiverOutput,
    required List<PayjoinInputPairModel> inputPairs,
    required PayjoinReceiverModel receiverModel,
    required Future<String> Function(String psbt) signPsbt,
  }) async {
    switch (state) {
      case InitializedReceiveSession():
        throw StateError(
          'Original PSBT is retrieved in startListeningForRequest',
        );
      case UncheckedOriginalPayloadReceiveSession():
        return _checkProposal(
          state.inner,
          persister,
          ownsOutpoint,
          hasReceiverOutput,
          inputPairs,
          receiverModel,
          signPsbt,
        );
      case MaybeInputsOwnedReceiveSession():
        return _checkInputsNotOwned(
          state.inner,
          persister,
          ownsOutpoint,
          hasReceiverOutput,
          inputPairs,
          receiverModel,
          signPsbt,
        );
      case MaybeInputsSeenReceiveSession():
        return _checkNoInputsSeenBefore(
          state.inner,
          persister,
          hasReceiverOutput,
          inputPairs,
          receiverModel,
          signPsbt,
        );
      case OutputsUnknownReceiveSession():
        return _identifyReceiverOutputs(
          state.inner,
          persister,
          hasReceiverOutput,
          inputPairs,
          receiverModel,
          signPsbt,
        );
      case WantsOutputsReceiveSession():
        return _commitOutputs(
          state.inner,
          persister,
          inputPairs,
          receiverModel,
          signPsbt,
        );
      case WantsInputsReceiveSession():
        return _contributeInputs(
          state.inner,
          persister,
          inputPairs,
          receiverModel,
          signPsbt,
        );
      case WantsFeeRangeReceiveSession():
        return _applyFeeRange(state.inner, persister, receiverModel, signPsbt);
      case ProvisionalProposalReceiveSession():
        return _finalizeProposal(state.inner, persister, signPsbt);
      case PayjoinProposalReceiveSession():
        return state.inner;
      case HasReplyableExceptionReceiveSession():
        throw StateError('Receive session has a replyable exception');
      case MonitorReceiveSession():
        throw StateError(
          'Receive session is monitoring; proposal already sent',
        );
      case ClosedReceiveSession():
        throw StateError('Receive session is closed');
      default:
        throw StateError('Unexpected receive session state: $state');
    }
  }

  Future<PayjoinProposal> _checkProposal(
    UncheckedOriginalPayload inner,
    InMemoryJsonReceiverSessionPersister persister,
    bool Function(Outpoint) ownsOutpoint,
    bool Function(Uint8List) hasReceiverOutput,
    List<PayjoinInputPairModel> inputPairs,
    PayjoinReceiverModel receiverModel,
    Future<String> Function(String psbt) signPsbt,
  ) async {
    final next = inner.assumeInteractiveReceiver().save(persister: persister);
    return _checkInputsNotOwned(
      next,
      persister,
      ownsOutpoint,
      hasReceiverOutput,
      inputPairs,
      receiverModel,
      signPsbt,
    );
  }

  Future<PayjoinProposal> _checkInputsNotOwned(
    MaybeInputsOwned inner,
    InMemoryJsonReceiverSessionPersister persister,
    bool Function(Outpoint) ownsOutpoint,
    bool Function(Uint8List) hasReceiverOutput,
    List<PayjoinInputPairModel> inputPairs,
    PayjoinReceiverModel receiverModel,
    Future<String> Function(String psbt) signPsbt,
  ) async {
    final next = inner
        .checkInputsNotOwned(isOwned: _IsInputOwned(ownsOutpoint))
        .save(persister: persister);
    return _checkNoInputsSeenBefore(
      next,
      persister,
      hasReceiverOutput,
      inputPairs,
      receiverModel,
      signPsbt,
    );
  }

  Future<PayjoinProposal> _checkNoInputsSeenBefore(
    MaybeInputsSeen inner,
    InMemoryJsonReceiverSessionPersister persister,
    bool Function(Uint8List) hasReceiverOutput,
    List<PayjoinInputPairModel> inputPairs,
    PayjoinReceiverModel receiverModel,
    Future<String> Function(String psbt) signPsbt,
  ) async {
    final next = inner
        .checkNoInputsSeenBefore(isKnown: _AssumeUnseen())
        .save(persister: persister);
    return _identifyReceiverOutputs(
      next,
      persister,
      hasReceiverOutput,
      inputPairs,
      receiverModel,
      signPsbt,
    );
  }

  Future<PayjoinProposal> _identifyReceiverOutputs(
    OutputsUnknown inner,
    InMemoryJsonReceiverSessionPersister persister,
    bool Function(Uint8List) hasReceiverOutput,
    List<PayjoinInputPairModel> inputPairs,
    PayjoinReceiverModel receiverModel,
    Future<String> Function(String psbt) signPsbt,
  ) async {
    final next = inner
        .identifyReceiverOutputs(
          isReceiverOutput: _IsScriptOwned(hasReceiverOutput),
        )
        .save(persister: persister);
    return _commitOutputs(next, persister, inputPairs, receiverModel, signPsbt);
  }

  Future<PayjoinProposal> _commitOutputs(
    WantsOutputs inner,
    InMemoryJsonReceiverSessionPersister persister,
    List<PayjoinInputPairModel> inputPairs,
    PayjoinReceiverModel receiverModel,
    Future<String> Function(String psbt) signPsbt,
  ) async {
    final next = inner.commitOutputs().save(persister: persister);
    return _contributeInputs(
      next,
      persister,
      inputPairs,
      receiverModel,
      signPsbt,
    );
  }

  Future<PayjoinProposal> _contributeInputs(
    WantsInputs inner,
    InMemoryJsonReceiverSessionPersister persister,
    List<PayjoinInputPairModel> inputPairs,
    PayjoinReceiverModel receiverModel,
    Future<String> Function(String psbt) signPsbt,
  ) async {
    final candidates = inputPairs.map(_buildInputPair).toList();
    InputPair? chosen;
    try {
      chosen = inner.tryPreservingPrivacy(candidateInputs: candidates);
    } catch (e) {
      // Include the PDK's own rejection reason (e.g. "no candidates
      // available for selection" when none of the wallet's UTXOs make a
      // privacy-preserving decoy for this payment) rather than a fixed
      // generic message, so callers/logs can tell this apart from a genuine
      // bug in candidate construction.
      throw StateError('No inputs available to contribute to payjoin: $e');
    }
    final next = inner
        .contributeInputs(replacementInputs: [chosen])
        .commitInputs()
        .save(persister: persister);
    return _applyFeeRange(next, persister, receiverModel, signPsbt);
  }

  Future<PayjoinProposal> _applyFeeRange(
    WantsFeeRange inner,
    InMemoryJsonReceiverSessionPersister persister,
    PayjoinReceiverModel receiverModel,
    Future<String> Function(String psbt) signPsbt,
  ) async {
    final next = inner
        .applyFeeRange(
          minFeeRateSatPerVb: null,
          maxEffectiveFeeRateSatPerVb: receiverModel.maxFeeRateSatPerVb.toInt(),
        )
        .save(persister: persister);
    return _finalizeProposal(next, persister, signPsbt);
  }

  Future<PayjoinProposal> _finalizeProposal(
    ProvisionalProposal inner,
    InMemoryJsonReceiverSessionPersister persister,
    Future<String> Function(String psbt) signPsbt,
  ) async {
    // Two steps, because the PDK's callback is synchronous and signing is not: the PSBT the PDK will ask for is computed first — deterministically, the proposal with the sender's signatures cleared — and signed; the callback then only hands back that result. Anything else it is asked to sign is refused, so no signature leaves for a PSBT the receiver did not see.
    final unsigned = inner.psbtToSign();
    final signed = await signPsbt(unsigned);
    return inner
        .finalizeProposal(processPsbt: _ProcessPsbt(unsigned, signed))
        .save(persister: persister);
  }

  Future<void> _sendPayjoinProposal(
    PayjoinProposal proposal,
    InMemoryJsonReceiverSessionPersister persister,
    PayjoinReceiverModel receiverModel,
  ) async {
    final dio = _transportFor(receiverModel.network).dio;
    try {
      await _throughSessionRelays(receiverModel.network, receiverModel.pjUri, (
        relay,
      ) async {
        final req = proposal.createPostRequest(ohttpRelay: relay);
        final body = await postBytes(
          dio,
          req.request.url,
          req.request.body,
          req.request.contentType,
        );
        proposal
            .processResponse(body: body, ohttpContext: req.clientResponse)
            .save(persister: persister);
      });
    } on ReceiverCreateRequestException catch (e) {
      if (e.isExpired()) {
        throw PayjoinExpiredException('Payjoin receiver expired');
      }
      throw PayjoinNotFoundException(
        'Could not create payjoin proposal request',
      );
    } catch (e) {
      _log.warning(
        code: PayjoinLogCode.relayFailure,
        role: PayjoinLogRole.receiver,
        error: e,
      );
      throw PayjoinNotFoundException('Failed to post payjoin proposal: $e');
    }
  }

  InputPair _buildInputPair(PayjoinInputPairModel input) {
    // A missing value must never silently become 0: the witness UTXO amount
    // is committed in the segwit sighash, so signing over a wrong (zero)
    // amount produces an invalid signature. The failure would then surface
    // far away, as a generic broadcast rejection that silently cancels the
    // payjoin via the original-transaction fallback. Fail loudly instead.
    final value = input.value;
    if (value == null) {
      throw StateError(
        'Cannot build a payjoin input pair without a value for '
        '${input.txId}:${input.vout}',
      );
    }
    return InputPair(
      txin: TxIn(
        previousOutput: OutPoint(txid: input.txId, vout: input.vout),
        scriptSig: Uint8List.fromList(input.scriptSigRawOutputScript),
        sequence: input.sequence,
        witness: input.witness,
      ),
      psbtin: PsbtInput(
        witnessUtxo: TxOut(
          valueSat: value.toInt(),
          scriptPubkey: input.scriptPubkey,
        ),
        redeemScript: input.redeemScriptRawOutputScript.isEmpty
            ? null
            : Uint8List.fromList(input.redeemScriptRawOutputScript),
        witnessScript: input.witnessScriptRawOutputScript.isEmpty
            ? null
            : Uint8List.fromList(input.witnessScriptRawOutputScript),
      ),
      expectedWeight: null,
    );
  }

  /// Starts polling the directory for the sender's request. A session that
  /// is already polled is left as it is; [stopPolling] it first to replace it.
  void startListeningForRequest(PayjoinReceiverModel payjoin) {
    _receiverPolls.start(
      id: _pollKey(payjoin.network, payjoin.id),
      expiresAt: _expiryOf(payjoin),
      poll: (cancelToken) => _pollReceiverOnce(payjoin, cancelToken),
      onFound: (value) {
        _pollFailures.remove((
          PayjoinLogRole.receiver,
          _pollKey(payjoin.network, payjoin.id),
        ));
        _payjoinRequestedController.add(value);
      },
      onExpired: () {
        _pollFailures.remove((
          PayjoinLogRole.receiver,
          _pollKey(payjoin.network, payjoin.id),
        ));
        _expiredController.add(payjoin.copyWith(isExpired: true));
      },
    );
  }

  /// Starts polling the directory for the receiver's proposal. A session
  /// that is already polled is left as it is; [stopPolling] it first to
  /// replace it.
  void startListeningForProposal(PayjoinSenderModel payjoin) {
    _senderPolls.start(
      id: _pollKey(payjoin.network, payjoin.id),
      expiresAt: _expiryOf(payjoin),
      poll: (cancelToken) => _pollSenderOnce(payjoin, cancelToken),
      onFound: (value) {
        _pollFailures.remove((
          PayjoinLogRole.sender,
          _pollKey(payjoin.network, payjoin.id),
        ));
        _proposalSentController.add(value);
      },
      onExpired: () {
        _pollFailures.remove((
          PayjoinLogRole.sender,
          _pollKey(payjoin.network, payjoin.id),
        ));
        _expiredController.add(payjoin.copyWith(isExpired: true));
      },
    );
  }

  static DateTime _expiryOf(PayjoinModel payjoin) =>
      DateTime.fromMillisecondsSinceEpoch(payjoin.expiresAt * 1000);

  /// One directory poll for [receiverModel]. Finds the sender's request, or
  /// says why it did not; never throws.
  Future<DirectoryPollResult<PayjoinReceiverModel>> _pollReceiverOnce(
    PayjoinReceiverModel receiverModel,
    CancelToken cancelToken,
  ) async {
    var stage = 'replay';
    var invalid = false;
    try {
      final persister = InMemoryJsonReceiverSessionPersister.fromJson(
        receiverModel.receiver,
        log: _log,
        onInvalid: () => invalid = true,
      );
      if (invalid) {
        _pollFailed(
          receiverModel,
          PayjoinLogRole.receiver,
          PayjoinLogCode.storageFailure,
        );
        return const DirectoryPollResult(DirectoryPollOutcome.failed);
      }
      final ReceiveSession state;
      try {
        state = replayReceiverEventLog(persister: persister).state();
      } on ReceiverReplayException catch (e) {
        if (_isExpiredString(e)) {
          throw PayjoinExpiredException('Payjoin receiver expired: $e');
        }
        rethrow;
      }
      if (state is! InitializedReceiveSession) {
        _pollFailures.remove((
          PayjoinLogRole.receiver,
          _pollKey(receiverModel.network, receiverModel.id),
        ));
        return const DirectoryPollResult(DirectoryPollOutcome.stale);
      }

      stage = 'transport';
      final unchecked = await _getUncheckedOriginalPayload(
        state.inner,
        persister,
        receiverModel,
        cancelToken,
      );
      stage = 'parse';
      if (unchecked == null) {
        _pollRecovered(receiverModel, PayjoinLogRole.receiver);
        return const DirectoryPollResult(DirectoryPollOutcome.empty);
      }

      final originalTxBytes = unchecked.extractTxToCheckBroadcastSuitability();
      unchecked.assumeInteractiveReceiver().save(persister: persister);
      final originalTx = _codec.decodeTransaction(originalTxBytes);
      final amountSat = amountReceived(
        originalTx,
        codec: _codec,
        address: receiverModel.address,
        network: receiverModel.network,
      );

      _pollRecovered(receiverModel, PayjoinLogRole.receiver);
      return DirectoryPollResult.found(
        receiverModel.copyWith(
          receiver: persister.toJson(),
          originalTxBytes: originalTxBytes,
          originalTxId: originalTx.txid,
          amountSat: amountSat,
        ),
      );
    } on PayjoinExpiredException {
      return const DirectoryPollResult(DirectoryPollOutcome.expired);
    } on FatalReceiverPersistedException {
      // No further poll can help. Keep the independent session expiry armed.
      _pollFailed(
        receiverModel,
        PayjoinLogRole.receiver,
        PayjoinLogCode.pollStoppedFatal,
      );
      return const DirectoryPollResult(DirectoryPollOutcome.stale);
    } catch (_) {
      if (cancelToken.isCancelled) {
        return const DirectoryPollResult(DirectoryPollOutcome.expired);
      }

      if (stage != 'transport') {
        _pollFailed(
          receiverModel,
          PayjoinLogRole.receiver,
          stage == 'replay'
              ? PayjoinLogCode.pollReplayFailed
              : PayjoinLogCode.pollParseFailed,
        );
      }
      return const DirectoryPollResult(DirectoryPollOutcome.failed);
    }
  }

  /// One directory poll for [senderModel]. Finds the receiver's proposal, or
  /// says why it did not; never throws.
  Future<DirectoryPollResult<PayjoinSenderModel>> _pollSenderOnce(
    PayjoinSenderModel senderModel,
    CancelToken cancelToken,
  ) async {
    // logRef, never the raw id in log lines/exception messages: a sender id
    //  is the full BIP21 URI (address+amount+endpoint).

    var stage = 'replay';
    var invalid = false;
    try {
      final persister = InMemoryJsonSenderSessionPersister.fromJson(
        senderModel.sender,
        log: _log,
        onInvalid: () => invalid = true,
      );
      if (invalid) {
        _pollFailed(
          senderModel,
          PayjoinLogRole.sender,
          PayjoinLogCode.storageFailure,
        );
        return const DirectoryPollResult(DirectoryPollOutcome.failed);
      }
      final SendSession state;
      try {
        state = replaySenderEventLog(persister: persister).state();
      } on SenderReplayException catch (e) {
        if (_isExpiredString(e)) {
          throw PayjoinExpiredException('Payjoin sender expired: $e');
        }
        rethrow;
      }
      if (state is! PollingForProposalSendSession) {
        _pollFailures.remove((
          PayjoinLogRole.sender,
          _pollKey(senderModel.network, senderModel.id),
        ));
        return const DirectoryPollResult(DirectoryPollOutcome.stale);
      }

      stage = 'transport';
      final proposalPsbt = await _getProposalPsbt(
        state.inner,
        persister,
        senderModel,
        cancelToken,
      );
      stage = 'parse';
      if (proposalPsbt == null) {
        _pollRecovered(senderModel, PayjoinLogRole.sender);
        return const DirectoryPollResult(DirectoryPollOutcome.empty);
      }

      final txId = _codec.decodePsbt(proposalPsbt).txid;
      _pollRecovered(senderModel, PayjoinLogRole.sender);
      return DirectoryPollResult.found(
        senderModel.copyWith(
          sender: persister.toJson(),
          proposalPsbt: proposalPsbt,
          txId: txId,
        ),
      );
    } on PayjoinExpiredException {
      return const DirectoryPollResult(DirectoryPollOutcome.expired);
    } on FatalSenderPersistedException {
      _pollFailed(
        senderModel,
        PayjoinLogRole.sender,
        PayjoinLogCode.pollStoppedFatal,
      );
      return const DirectoryPollResult(DirectoryPollOutcome.stale);
    } catch (_) {
      if (cancelToken.isCancelled) {
        return const DirectoryPollResult(DirectoryPollOutcome.expired);
      }

      if (stage != 'transport') {
        _pollFailed(
          senderModel,
          PayjoinLogRole.sender,
          stage == 'replay'
              ? PayjoinLogCode.pollReplayFailed
              : PayjoinLogCode.pollParseFailed,
        );
      }
      return const DirectoryPollResult(DirectoryPollOutcome.failed);
    }
  }

  Future<UncheckedOriginalPayload?> _getUncheckedOriginalPayload(
    Initialized initialized,
    InMemoryJsonReceiverSessionPersister persister,
    PayjoinReceiverModel receiverModel,
    CancelToken cancelToken,
  ) async {
    try {
      return await _throughSessionRelays(
        receiverModel.network,
        receiverModel.pjUri,
        (relay) async {
          try {
            final poll = initialized.createPollRequest(ohttpRelay: relay);
            final body = await postBytes(
              _transportFor(receiverModel.network).dio,
              poll.request.url,
              poll.request.body,
              poll.request.contentType,
              cancelToken: cancelToken,
            );
            final outcome = initialized
                .processResponse(body: body, ctx: poll.clientResponse)
                .save(persister: persister);
            if (outcome is StasisInitializedTransitionOutcome) return null;
            return (outcome as ProgressInitializedTransitionOutcome).inner;
          } on ReceiverException catch (e) {
            if (_isExpiredString(e)) {
              throw PayjoinExpiredException('Payjoin receiver expired: $e');
            }
            rethrow;
          }
        },
        cancelToken: cancelToken,
      );
    } on ReceiverCreateRequestException catch (e) {
      if (e.isExpired()) {
        throw PayjoinExpiredException('Payjoin receiver expired');
      }
      _pollFailed(
        receiverModel,
        PayjoinLogRole.receiver,
        PayjoinLogCode.pollRequestFailed,
      );
      throw PayjoinNotFoundException('Could not create poll request');
    } on PayjoinExpiredException {
      rethrow;
    } on FatalReceiverPersistedException {
      rethrow;
    } catch (e) {
      throw PayjoinNotFoundException('Failed to poll receiver: $e');
    }
  }

  Future<String?> _getProposalPsbt(
    PollingForProposal polling,
    InMemoryJsonSenderSessionPersister persister,
    PayjoinSenderModel senderModel,
    CancelToken cancelToken,
  ) async {
    try {
      return await _throughSessionRelays(senderModel.network, senderModel.uri, (
        relay,
      ) async {
        try {
          final poll = polling.createPollRequest(ohttpRelay: relay);
          final body = await postBytes(
            _transportFor(senderModel.network).dio,
            poll.request.url,
            poll.request.body,
            poll.request.contentType,
            cancelToken: cancelToken,
          );
          final outcome = polling
              .processResponse(response: body, ohttpCtx: poll.ohttpCtx)
              .save(persister: persister);
          if (outcome is StasisPollingForProposalTransitionOutcome) {
            return null;
          }
          return (outcome as ProgressPollingForProposalTransitionOutcome)
              .psbtBase64;
        } on CreateRequestException catch (e) {
          if (_isExpiredString(e)) {
            throw PayjoinExpiredException('Payjoin sender expired: $e');
          }
          rethrow;
        }
      }, cancelToken: cancelToken);
    } on PayjoinExpiredException {
      rethrow;
    } on FatalSenderPersistedException {
      rethrow;
    } on CreateRequestException {
      _pollFailed(
        senderModel,
        PayjoinLogRole.sender,
        PayjoinLogCode.pollRequestFailed,
      );
      throw PayjoinNotFoundException('Could not create poll request');
    } catch (e) {
      throw PayjoinNotFoundException('Failed to poll sender: $e');
    }
  }

  // "Expired" variants aren't exposed publicly as a distinct subtype.
  // Tighten to a typed check if the payjoin bindings start exposing variants.
  static bool _isExpiredString(Object error) =>
      error.toString().toLowerCase().contains('expired');

  /// Posts [body] to [url] via [dio] and returns the raw response bytes. The
  /// single choke point every OHTTP relay call funnels through — exposed for
  /// testing so the relay-loop functions' handling of a network failure
  /// (including a timeout from the Dio instance's configured
  /// connect/receiveTimeout, see PayjoinLocator) can be exercised directly,
  /// without needing a live relay or a signed PSBT/session fixture.
  @visibleForTesting
  static Future<Uint8List> postBytes(
    Dio dio,
    String url,
    Uint8List body,
    String contentType, {
    CancelToken? cancelToken,
  }) async {
    final response = await dio.post<List<int>>(
      url,
      data: body,
      options: Options(
        headers: {'Content-Type': contentType},
        responseType: ResponseType.bytes,
        // A relay must never redirect the client to the directory itself,
        // which would expose the client's IP outside the OHTTP tunnel.
        followRedirects: false,
      ),
      cancelToken: cancelToken,
    );
    return Uint8List.fromList(response.data ?? const []);
  }
}

final class _KeyDiscoveryStopped implements Exception {
  const _KeyDiscoveryStopped();
}

class PayjoinNotFoundException extends PayjoinEngineException {
  PayjoinNotFoundException(super.message);
}

class ReceiveCreationException extends PayjoinEngineException {
  const ReceiveCreationException(super.message);
}

class NoValidPayjoinBip21Exception extends PayjoinEngineException {
  const NoValidPayjoinBip21Exception()
    : super('Invalid Payjoin payment request');
}

class PayjoinExpiredException extends PayjoinEngineException {
  PayjoinExpiredException(super.message);
}

class SendCreationException extends PayjoinEngineException {
  /// False only when the request provably never left the device, so nobody
  /// but this device can hold the original. True whenever the outcome is
  /// unknown.
  final bool originalMayBeDelivered;

  SendCreationException(super.message, {this.originalMayBeDelivered = true});
}

class _IsScriptOwned implements IsScriptOwned {
  final bool Function(Uint8List) _fn;
  _IsScriptOwned(this._fn);

  @override
  bool callback(Uint8List script) => _fn(script);
}

/// Bridges the crate's outpoint-keyed ownership callback to the wallet port.
///
/// The crate hands an OutPoint rather than a script precisely so the answer
/// cannot be steered by the sender's PSBT — see
/// PayjoinWalletOwnership.ownsOutpoint.
class _IsInputOwned implements IsInputOwned {
  final bool Function(Outpoint) _fn;
  _IsInputOwned(this._fn);

  @override
  bool callback(OutPoint outpoint) =>
      _fn((txId: outpoint.txid, vout: outpoint.vout));
}

/// Assume the wallet has not seen the inputs since it is an interactive wallet
class _AssumeUnseen implements IsOutputKnown {
  @override
  bool callback(OutPoint outpoint) => false;
}

/// Answers the PDK's signing callback with a PSBT signed beforehand, and only for the PSBT it was signed from.
class _ProcessPsbt implements ProcessPsbt {
  final String _unsigned;
  final String _signed;
  _ProcessPsbt(this._unsigned, this._signed);

  @override
  String callback(String psbt) {
    if (psbt != _unsigned) {
      throw StateError('Payjoin asked to sign a PSBT other than its proposal');
    }
    return _signed;
  }
}

class InMemoryJsonReceiverSessionPersister
    implements JsonReceiverSessionPersister {
  final List<String> _events;
  bool _closed;

  InMemoryJsonReceiverSessionPersister([List<String>? initial])
    : _events = [...?initial],
      _closed = false;

  factory InMemoryJsonReceiverSessionPersister.fromJson(
    String? raw, {
    logger.PayjoinLogger log = logger.PayjoinLogger.silent,
    void Function()? onInvalid,
  }) {
    return InMemoryJsonReceiverSessionPersister(
      _decodeEvents(raw, log, onInvalid),
    );
  }

  List<String> get events => List.unmodifiable(_events);

  bool get isClosed => _closed;

  String toJson() => jsonEncode(_events);

  @override
  void save(String event) => _events.add(event);

  @override
  List<String> load() => List<String>.from(_events);

  @override
  void close() => _closed = true;
}

class InMemoryJsonSenderSessionPersister implements JsonSenderSessionPersister {
  final List<String> _events;
  bool _closed;

  InMemoryJsonSenderSessionPersister([List<String>? initial])
    : _events = [...?initial],
      _closed = false;

  factory InMemoryJsonSenderSessionPersister.fromJson(
    String? raw, {
    logger.PayjoinLogger log = logger.PayjoinLogger.silent,
    void Function()? onInvalid,
  }) {
    return InMemoryJsonSenderSessionPersister(
      _decodeEvents(raw, log, onInvalid),
    );
  }

  List<String> get events => List.unmodifiable(_events);

  bool get isClosed => _closed;

  String toJson() => jsonEncode(_events);

  @override
  void save(String event) => _events.add(event);

  @override
  List<String> load() => List<String>.from(_events);

  @override
  void close() => _closed = true;
}

List<String> _decodeEvents(
  String? raw,
  logger.PayjoinLogger log, [
  void Function()? onInvalid,
]) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      // Eagerly validate every element here, inside the try/catch: `.cast()`
      // is a lazy view, so a list containing a non-string entry would slip
      // through uncaught and only throw later, deep inside
      // replayReceiverEventLog on every poll tick.
      return List<String>.from(decoded);
    }
  } catch (_) {
    // Saved event contents never reach diagnostics.
  }
  if (onInvalid != null) {
    onInvalid();
  } else {
    log.warning(code: PayjoinLogCode.storageFailure);
  }
  return const [];
}

/// One network's way of reaching its directories.
final class _NetworkTransport {
  final List<core.Uri> servers;

  /// The only relay of a regtest whose one directory and relay have fixed
  /// roles; null when every server may relay for another domain.
  final core.Uri? relay;
  final Dio dio;
  final OhttpKeysFetcher fetchOhttpKeys;

  /// The regtest client family this transport owns, for teardown.
  final PayjoinRegtestTransport? owned;

  const _NetworkTransport({
    required this.servers,
    this.relay,
    required this.dio,
    required this.fetchOhttpKeys,
    this.owned,
  });

  List<core.Uri> relaysFor(core.Uri directory) =>
      relaysOf(directory, servers: servers, relay: relay);
}
