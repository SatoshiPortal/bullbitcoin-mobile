import 'dart:async';
import 'dart:io';

import 'package:rust_bindings/onion.dart' as onion;
import 'package:meta/meta.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/entities/tor_connection_state.dart';
import '../domain/entities/tor_proxy_endpoint.dart';
import '../domain/entities/tor_session.dart';
import '../domain/entities/tor_transport.dart';
import '../domain/ports/embedded_tor_port.dart';
import '../domain/tor_connect_budget.dart';
import '../domain/tor_failure.dart';
import 'tor_logger.dart';

/// What Bull lets its embedded Tor listener relay.
///
/// `package:onion` defaults to [onion.SocksPolicy.any] — a Tor proxy that
/// refuses the clearnet is not a Tor proxy, and narrowing it is the embedding
/// application's call, not the library's. This is that call.
///
/// Bull only ever reaches hidden services this way: the RecoverBull key
/// server, and `.onion` Electrum servers. Everything else in the app talks
/// clearnet and does not go through here. The listener is a loopback TCP port
/// with no authentication, so any process on the device that finds it can use
/// it; refusing non-onion destinations bounds what that is worth to a hostile
/// local app. It narrows the exposure — it does not close it. Closing it needs
/// SOCKS credentials, which `bdk_dart` cannot carry on the Electrum path
/// today, or an `AF_UNIX` socket.
const _socksPolicy = onion.SocksPolicy.onionOnly;

/// The transport's connect budget as the SDK takes it, for the client and every session alike.
BigInt _connectTimeoutMs(TorTransport transport) =>
    BigInt.from(transport.connectBudget.inMilliseconds);

/// How long to wait, once `bootstrap()` returns, for Arti to report it can
/// carry traffic.
const _trafficReadyTimeout = Duration(seconds: 60);

/// Each transport keeps its own Arti directories: a client being torn down
/// still holds Arti's state lock for a while, and a Snowflake client started
/// right after a stalled direct one then failed to set up its guard manager.
@visibleForTesting
({String state, String cache}) torDirectoryNames(TorTransport transport) =>
    switch (transport) {
      TorTransport.direct => (state: 'tor_state', cache: 'tor'),
      TorTransport.snowflake => (
        state: 'tor_state_snowflake',
        cache: 'tor_snowflake',
      ),
    };

/// Snowflake reaches Tor through volunteer WebRTC proxies and can take minutes
/// on a filtered network: it gets no deadline, a user leaving stops it.
@visibleForTesting
Duration? trafficReadyTimeoutFor(TorTransport transport) => switch (transport) {
  TorTransport.direct => _trafficReadyTimeout,
  TorTransport.snowflake => null,
};

/// How long readiness is withheld after Arti first reports `readyForTraffic`, applied once per bootstrap.
///
/// Through Snowflake, Arti reports it can carry traffic before a first onion connection succeeds: measured on devices, the first key-server contact took 70 s without a hold (median of 11) and 12 s with 5 s (median of 20). A direct client showed no such gap, so it is announced at once.
@visibleForTesting
Duration readinessHoldFor(TorTransport transport) => switch (transport) {
  TorTransport.direct => Duration.zero,
  TorTransport.snowflake => const Duration(seconds: 5),
};

/// Platform adapter for the embedded Arti client shipped by `package:onion`.
final class OnionTorBackend implements EmbeddedTorPort {
  final TorLogger _log;
  onion.TorService? _service;
  StreamSubscription<onion.TorStatus>? _statusSubscription;
  final StreamController<EmbeddedTorEvent> _events =
      StreamController<EmbeddedTorEvent>.broadcast(sync: true);
  TorProxyEndpoint? _endpoint;
  TorTransport? _transport;
  TorDiagnostic? _lastDiagnostic;

  /// The diagnostic arti reported for the attempt currently unwinding.
  ///
  /// [_cleanup] clears [_lastDiagnostic] as part of that unwind, and [start]
  /// maps the failure only afterwards. Without this snapshot a filtered
  /// bootstrap reaches the repository undiagnosed: automatic mode never falls
  /// back to Snowflake, and the settings card loses the only clue it had.
  TorDiagnostic? _unwoundDiagnostic;

  String? _lastReadinessLog;
  Completer<void> _trafficReady = _pendingTrafficReady();
  Completer<void> _holdRelease = Completer<void>();
  final Duration Function(TorTransport) _readinessHold;
  final Future<void> Function(Duration) _wait;

  /// Snowflake proxy acquisition and release.
  ///
  /// Injectable because the host test platform has no IPtProxy: Linux cannot
  /// execute the real transport, and the proxy lease is Dart-side state that
  /// the lifecycle has to own.
  final Future<int> Function() _startSnowflake;
  final Future<void> Function() _stopSnowflake;

  /// Whether this bootstrap has served its readiness hold; until then Arti's readiness is republished as full progress, not as ready.
  bool _announced = false;
  Future<void> _lifecycleTail = Future<void>.value();
  Future<void> _dormancyTail = Future<void>.value();
  int _generation = 0;
  bool _dormant = false;

  /// Generation of the newest attempt that acquired the engine-wide Snowflake
  /// proxy; null when no lease is held.
  int? _snowflakeOwner;

  /// Generation whose installed client runs on the Snowflake proxy, if any.
  int? _serviceSnowflakeGeneration;

  OnionTorBackend(
    this._log, {
    this._readinessHold = readinessHoldFor,
    Future<void> Function(Duration)? wait,
    Future<int> Function()? startSnowflake,
    Future<void> Function()? stopSnowflake,
  }) : _wait = wait ?? Future<void>.delayed,
       _startSnowflake = startSnowflake ?? onion.SnowflakeTransport.start,
       _stopSnowflake = stopSnowflake ?? onion.SnowflakeTransport.stop;

  static Future<void> initialize() => onion.OnionCore.init();

  @override
  Stream<EmbeddedTorEvent> watch() => _events.stream;

  @override
  Future<TorProxyEndpoint> start(TorTransport transport) async {
    // Bumped synchronously, before any await: a concurrent stop() must see this
    // attempt as cancelled from its first line.
    final generation = ++_generation;

    // Adoption and the teardown of the superseded client are bounded, so they
    // stay on the serialized queue. The native construction that follows does
    // not: its reply can be lost forever, and waiting for it inside the queue
    // is what made stop(), retry and the automatic fallback wait for the very
    // start they cancel. Nothing on the Dart side aborts the Rust task behind
    // that call; the attempt is abandoned by its generation instead.
    final adopted = await _serialize(() => _beginStart(generation, transport));
    if (adopted != null) return adopted;

    final onion.TorService service;
    final DateTime startedAt;
    try {
      if (generation != _generation) throw _cancelled();
      final constructed = await _construct(generation, transport);
      service = constructed.service;
      startedAt = constructed.startedAt;
      if (generation != _generation) {
        await _discard(generation, service);
        throw _cancelled();
      }
      return await _serialize(
        () => _install(generation, transport, service, startedAt),
      );
    } on TorBackendException catch (error) {
      await _endAttempt(generation, transport, error.failure);
      rethrow;
    } on onion.TorFailure catch (error) {
      final failure = _mapFailure(error, _lastDiagnostic ?? _unwoundDiagnostic);
      await _endAttempt(generation, transport, failure);
      throw TorBackendException(failure);
    } catch (error) {
      final failure = TorUnexpectedFailure(error.toString());
      await _endAttempt(generation, transport, failure);
      throw TorBackendException(failure);
    }
  }

  @override
  Future<bool> isAlive() async {
    final service = _service;
    return service != null && await service.proxyIsAlive();
  }

  @override
  Future<void> setDormant(bool dormant) async {
    _dormant = dormant;
    final service = _service;
    if (service != null) await _applyDormancy(service);
  }

  /// Queued half of [start]: adopts a client that still serves traffic, or
  /// tears the superseded one down. Returns the endpoint to hand back when an
  /// adopted client is reused.
  Future<TorProxyEndpoint?> _beginStart(
    int generation,
    TorTransport transport,
  ) async {
    if (generation != _generation) throw _cancelled();
    final existingService = _service;
    final existingEndpoint = _endpoint;
    if (existingService != null &&
        existingEndpoint != null &&
        _transport == transport &&
        await existingService.proxyIsAlive()) {
      if (generation != _generation) throw _cancelled();
      return existingEndpoint;
    }

    await _cleanup();
    if (generation != _generation) throw _cancelled();
    _publish(const EmbeddedTorStopped());
    _publish(EmbeddedTorConnecting(progress: 0, transport: transport));
    _lastDiagnostic = null;
    _unwoundDiagnostic = null;
    return null;
  }

  /// Builds the native client for [transport].
  ///
  /// Deliberately outside the lifecycle queue: this is the call whose reply can
  /// be lost, and the queue is what stop(), retry and the automatic fallback
  /// have to reach while it is pending.
  Future<({onion.TorService service, DateTime startedAt})> _construct(
    int generation,
    TorTransport transport,
  ) async {
    final support = await getApplicationSupportDirectory();
    final cacheRoot = await getApplicationCacheDirectory();
    final (:state, :cache) = torDirectoryNames(transport);
    final stateDir = await Directory('${support.path}/$state').create();
    final cacheDir = await Directory('${cacheRoot.path}/$cache').create();

    _log.config('Starting embedded Tor with ${transport.name} transport...');
    final startedAt = DateTime.now();
    final service = switch (transport) {
      TorTransport.direct => await onion.TorService.startWithConnectTimeout(
        stateDir: stateDir.path,
        cacheDir: cacheDir.path,
        socksPort: 0,
        policy: _socksPolicy,
        connectTimeoutMs: _connectTimeoutMs(transport),
      ),
      TorTransport.snowflake => await _startWithSnowflake(
        generation,
        stateDir.path,
        cacheDir.path,
      ),
    };
    return (service: service, startedAt: startedAt);
  }

  /// Queued half of [start]: publishes the client that won its generation and
  /// walks it to readiness.
  ///
  /// Every wait below is released by [stop]: `service.stop()` interrupts the
  /// bootstrap, and [stop] completes [_trafficReady] and [_holdRelease]. The one
  /// call that cannot be interrupted from here is the native construction, which
  /// is why it is not part of this operation.
  Future<TorProxyEndpoint> _install(
    int generation,
    TorTransport transport,
    onion.TorService service,
    DateTime startedAt,
  ) async {
    try {
      // The queue moved on between the construction and this entry.
      _ensureCurrent(generation);
      // Store the handle before any subsequent await so stop() can abort a
      // bootstrap that is still in flight.
      _service = service;
      _transport = transport;
      _serviceSnowflakeGeneration = transport == TorTransport.snowflake
          ? generation
          : null;
      final endpoint = TorProxyEndpoint(
        host: InternetAddress.loopbackIPv4.address,
        port: await service.socksPort(),
      );
      _endpoint = endpoint;

      _trafficReady = _pendingTrafficReady();
      _statusSubscription = service.watchStatus().listen(
        (status) => handleStatus(status, endpoint),
        onError: (Object error) {
          _log.warning(
            'Embedded Tor status stream failed: ${error.runtimeType}',
          );
          _publish(EmbeddedTorFailed(TorUnexpectedFailure(error.toString())));
        },
      );

      // No SDK deadline: the repository's per-transport budget stops the
      // attempt, and Snowflake bootstraps outlast the SDK's default 120 s
      // while Arti is still progressing.
      await service.bootstrapWithTimeout(timeoutMs: null);
      _ensureCurrent(generation);
      // Bootstrap returns once the directory is usable, before Arti
      // reports `readyForTraffic`; announcing readiness then sent the first
      // request into a client that was not ready yet.
      await waitForTraffic(trafficReadyTimeoutFor(transport));
      _ensureCurrent(generation);
      _log.fine(
        'Embedded Tor reports ready after '
        '${DateTime.now().difference(startedAt).inSeconds}s; holding readiness '
        'for ${_readinessHold(transport).inSeconds}s',
      );
      await holdReadiness(transport);
      _ensureCurrent(generation);
      await _applyDormancy(service);
      _ensureCurrent(generation);
      if (!await service.proxyIsAlive()) {
        throw const TorBackendException(
          TorUnexpectedFailure(
            'Embedded SOCKS listener stopped after bootstrap',
          ),
        );
      }

      _announced = true;
      _publish(EmbeddedTorReady(endpoint, transport));
      _log.fine(
        'Embedded Tor ready in '
        '${DateTime.now().difference(startedAt).inSeconds}s on port '
        '${endpoint.port}',
      );
      return endpoint;
    } catch (_) {
      // The diagnostic arti reported is the only thing that explains this
      // failure to the repository and to the user, and the unwind below is
      // what clears it.
      _unwoundDiagnostic = _lastDiagnostic;
      // Every exit unwinds the client this attempt installed: a lost
      // generation, a failed bootstrap, a dead listener alike. Checking the
      // generation on the way out is not enough — the failure itself can be
      // the first thing that happens after a newer attempt superseded this
      // one, and a stale attempt's `_endAttempt` never cleans up, leaving the
      // client for the next start to adopt.
      await _abandonInstalled(generation, service);
      rethrow;
    }
  }

  /// Ends an attempt: logs why, then tears the shared lifecycle state down only
  /// while this attempt still owns it.
  ///
  /// A handle that arrives after its generation was replaced must not clear the
  /// route a newer attempt installed, so [_cleanup] runs only for the current
  /// generation — and a superseded attempt adds nothing to the queue at all.
  Future<void> _endAttempt(
    int generation,
    TorTransport transport,
    TorFailure failure,
  ) async {
    _logStartFailure(generation, transport, failure);
    if (generation != _generation) return;
    await _serialize(() async {
      // Checked again: the generation can move before this operation runs.
      if (generation != _generation) return;
      await _cleanup();
    });
  }

  /// Throws when a newer generation replaced [generation].
  ///
  /// It only checks. The install's own `catch` owns the teardown, so every exit
  /// — a lost generation, a failed bootstrap, a dead listener — unwinds the
  /// client exactly once.
  void _ensureCurrent(int generation) {
    if (generation != _generation) throw _cancelled();
  }

  /// Stops a client this attempt built but no longer owns.
  ///
  /// While the handle is still [_service], the shared route and the Snowflake
  /// lease are this attempt's own, so the teardown is the same as [stop]'s.
  /// Once a newer install replaced it, only the abandoned client is closed:
  /// clearing the shared state would erase the route that replaced it.
  Future<void> _abandonInstalled(
    int generation,
    onion.TorService service,
  ) async {
    if (identical(_service, service)) {
      await _cleanup();
      return;
    }
    await _discard(generation, service);
  }

  /// Closes a native client whose attempt lost its generation, and releases the
  /// Snowflake proxy that attempt acquired.
  ///
  /// It never becomes the active route and never clears the shared client
  /// state; a failure here is a leaked client, not a start failure, so it is
  /// logged and not propagated.
  Future<void> _discard(int generation, onion.TorService service) async {
    try {
      await service.stop();
    } catch (error) {
      _log.warning(
        'Failed to stop an abandoned embedded Tor service: ${error.runtimeType}',
      );
    }
    await _releaseSnowflake(generation);
  }

  /// Acquires the engine-wide Snowflake proxy for [generation].
  ///
  /// A late answer from an abandoned attempt must not take the proxy away from
  /// a newer attempt that already acquired it.
  Future<int> _acquireSnowflake(int generation) async {
    final port = await _startSnowflake();
    // Without this line an exported support log cannot tell a Snowflake
    // listener that never started from one that started and then never
    // reached the Tor network. The port is loopback-only.
    _log.fine('Embedded Tor Snowflake proxy listening on port $port');
    final owner = _snowflakeOwner;
    if (owner == null || owner < generation) _snowflakeOwner = generation;
    return port;
  }

  /// Releases the engine-wide Snowflake proxy when [generation] still owns it.
  ///
  /// `package:onion` exposes a single proxy per engine: every acquisition
  /// returns the same port, and stopping it tears down every client using it.
  /// Ownership therefore belongs to the newest attempt that acquired it, and
  /// an older attempt unwinding leaves a newer acquisition alone. A failure is
  /// logged, never propagated: it is a leaked proxy, not a start failure.
  Future<void> _releaseSnowflake(int generation) async {
    if (_snowflakeOwner != generation) return;
    _snowflakeOwner = null;
    try {
      await _stopSnowflake();
    } catch (error) {
      _log.warning(
        'Failed to stop the embedded Snowflake transport: ${error.runtimeType}',
      );
    }
  }

  /// Without this line a support log cannot tell why Tor never became ready.
  /// A start ended by [stop], such as the switch to Snowflake, is no failure.
  void _logStartFailure(
    int generation,
    TorTransport transport,
    TorFailure failure,
  ) => generation != _generation
      ? _log.fine('Embedded Tor ${transport.name} start stopped')
      : _log.warning(
          'Embedded Tor ${transport.name} start failed: ${failure.runtimeType}',
        );

  /// Completes once a status reports `readyForTraffic`, fails on [stop] or
  /// after [timeout].
  @visibleForTesting
  Future<void> waitForTraffic(Duration? timeout) => timeout == null
      ? _trafficReady.future
      : _trafficReady.future.timeout(
          timeout,
          onTimeout: () => throw TorBackendException(
            TorBootstrapTimeoutFailure('Not ready for traffic after $timeout'),
          ),
        );

  /// Waits out the [transport]'s readiness hold; [stop] ends the wait early so a restart does not queue behind it.
  @visibleForTesting
  Future<void> holdReadiness(TorTransport transport) {
    final release = _holdRelease = Completer<void>();
    return Future.any([_wait(_readinessHold(transport)), release.future]);
  }

  @visibleForTesting
  void handleStatus(onion.TorStatus status, TorProxyEndpoint endpoint) {
    final blockage = status.blockage;
    final diagnostic = blockage == null ? null : _mapDiagnostic(blockage.kind);
    final transport = _mapTransport(status.transport);
    _lastDiagnostic = diagnostic;
    if (status.readyForTraffic && !_trafficReady.isCompleted) {
      _trafficReady.complete();
    }
    final percent = (status.fraction * 100).round();
    // Arti reports every internal change; only a visible one is worth a line.
    final readinessLog =
        'Embedded Tor readiness ${status.readyForTraffic ? 'ready' : 'waiting'} '
        '($percent%)'
        '${diagnostic == null ? '' : ' (${diagnostic.name})'}';
    if (readinessLog != _lastReadinessLog) {
      _lastReadinessLog = readinessLog;
      _log.fine(readinessLog);
    }

    _publish(
      status.readyForTraffic && _announced
          ? EmbeddedTorReady(endpoint, transport)
          : EmbeddedTorConnecting(
              progress: status.readyForTraffic ? 1 : status.fraction,
              transport: transport,
              diagnostic: diagnostic,
            ),
    );
  }

  /// Arti keeps reporting after [close]; dropping those events is normal, and
  /// the single guard here is what makes every call site safe.
  void _publish(EmbeddedTorEvent event) {
    if (_events.isClosed) return;
    _events.add(event);
  }

  static TorDiagnostic? _mapDiagnostic(onion.BlockageKind kind) =>
      switch (kind) {
        onion.BlockageKind.notStarted => null,
        onion.BlockageKind.offline => TorDiagnostic.offline,
        onion.BlockageKind.filtering => TorDiagnostic.filtering,
        onion.BlockageKind.cantReachTor => TorDiagnostic.cantReachTor,
        onion.BlockageKind.clockSkewed => TorDiagnostic.clockSkewed,
        onion.BlockageKind.cantBootstrap => TorDiagnostic.cantBootstrap,
        onion.BlockageKind.other => TorDiagnostic.unknown,
      };

  static TorTransport _mapTransport(onion.TorTransport transport) =>
      switch (transport) {
        onion.TorTransport.direct => TorTransport.direct,
        onion.TorTransport.snowflake => TorTransport.snowflake,
      };

  static TorFailure _mapFailure(
    onion.TorFailure failure,
    TorDiagnostic? diagnostic,
  ) => switch (failure.kind) {
    onion.TorFailureKind.configuration ||
    onion.TorFailureKind.listenerBind => TorStorageFailure(failure.logMessage),
    onion.TorFailureKind.bootstrap => TorBootstrapFailure(
      failure.logMessage,
      diagnostic,
    ),
    onion.TorFailureKind.timeout => TorBootstrapTimeoutFailure(
      failure.logMessage,
    ),
    onion.TorFailureKind.connect ||
    onion.TorFailureKind.notRunning ||
    onion.TorFailureKind.unexpected => TorUnexpectedFailure(failure.logMessage),
  };

  @override
  Future<TorSession> openSession() async {
    final service = _service;
    final transport = _transport;
    if (service == null || transport == null || !await service.proxyIsAlive()) {
      throw const TorBackendException(
        TorUnexpectedFailure('Embedded Tor is not ready for a session'),
      );
    }

    try {
      final session = await service.openSessionWithConnectTimeout(
        socksPort: 0,
        policy: _socksPolicy,
        connectTimeoutMs: _connectTimeoutMs(transport),
      );
      return TorSession(
        TorProxyEndpoint(
          host: InternetAddress.loopbackIPv4.address,
          port: await session.socksPort(),
        ),
        transport,
        session.stop,
      );
    } on onion.TorFailure catch (error) {
      throw TorBackendException(_mapFailure(error, _lastDiagnostic));
    }
  }

  @override
  Future<void> stop() async {
    _generation++;
    if (!_trafficReady.isCompleted) _trafficReady.completeError(_cancelled());
    if (!_holdRelease.isCompleted) _holdRelease.complete();
    // Interrupt bootstrap before joining the serialized lifecycle tail.
    // Waiting for the attempt first would make Retry wait for the very
    // bootstrap it is supposed to cancel.
    final service = _service;
    if (service != null) {
      try {
        await service.stop();
      } catch (error) {
        _log.warning('Failed to interrupt embedded Tor: ${error.runtimeType}');
      }
    }
    await _serialize(_stop);
  }

  Future<void> _stop() async {
    await _cleanup();
    _publish(const EmbeddedTorStopped());
  }

  @override
  Future<void> close() async {
    await stop();
    await _events.close();
  }

  /// Runs [operation] after every earlier lifecycle operation settled.
  ///
  /// Not reentrant: the next entry waits for this one's own completion, so an
  /// operation that calls [_serialize] deadlocks on itself. Only work that can
  /// finish on its own belongs here — never the native construction in
  /// [_construct], whose reply may never arrive.
  Future<T> _serialize<T>(Future<T> Function() operation) {
    final previous = _lifecycleTail;
    final completed = Completer<void>();
    _lifecycleTail = completed.future;
    return previous
        .catchError((_) {})
        .then((_) => operation())
        .whenComplete(completed.complete);
  }

  Future<void> _applyDormancy(onion.TorService service) {
    final operation = _dormancyTail.catchError((_) {}).then((_) async {
      if (!identical(_service, service)) return;
      await service.setDormant(dormant: _dormant);
    });
    _dormancyTail = operation;
    return operation;
  }

  Future<void> _cleanup() async {
    // Nothing here may throw. `_cleanup` runs while an attempt unwinds, so an
    // escaping error would replace the mapped failure with a raw one — and a
    // `TorBootstrapTimeoutFailure` that arrives as `TorUnexpectedFailure` no
    // longer matches the automatic Snowflake fallback.
    try {
      await _statusSubscription?.cancel();
    } catch (error) {
      _log.warning(
        'Failed to cancel the embedded Tor status stream: ${error.runtimeType}',
      );
    }
    _statusSubscription = null;
    final service = _service;
    final serviceSnowflakeGeneration = _serviceSnowflakeGeneration;
    _service = null;
    _endpoint = null;
    _transport = null;
    _serviceSnowflakeGeneration = null;
    _lastDiagnostic = null;
    _lastReadinessLog = null;
    _announced = false;
    try {
      await service?.stop();
    } catch (error) {
      _log.warning(
        'Failed to stop the embedded Tor service: ${error.runtimeType}',
      );
    } finally {
      if (serviceSnowflakeGeneration != null) {
        await _releaseSnowflake(serviceSnowflakeGeneration);
      }
    }
  }

  Future<onion.TorService> _startWithSnowflake(
    int generation,
    String stateDir,
    String cacheDir,
  ) async {
    final snowflakePort = await _acquireSnowflake(generation);
    try {
      return await onion.TorService.startWithSnowflakeConnectTimeout(
        stateDir: stateDir,
        cacheDir: cacheDir,
        socksPort: 0,
        snowflakePort: snowflakePort,
        policy: _socksPolicy,
        connectTimeoutMs: _connectTimeoutMs(TorTransport.snowflake),
      );
    } catch (error) {
      // No client exists to inherit the lease, so the failed construction has
      // to release the proxy its attempt acquired before it unwinds.
      await _releaseSnowflake(generation);
      rethrow;
    }
  }

  /// Errors are observed by [_install] when it waits; marking the future
  /// handled keeps a cancellation nobody waits for from surfacing as uncaught.
  static Completer<void> _pendingTrafficReady() =>
      Completer<void>()..future.ignore();

  TorBackendException _cancelled() => const TorBackendException(
    TorUnexpectedFailure('Embedded Tor start was cancelled'),
  );
}
