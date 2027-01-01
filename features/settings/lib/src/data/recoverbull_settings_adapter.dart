import 'dart:async';
import 'dart:io';

import 'package:preferences/preferences.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_tor/tor.dart';
import 'package:primitives/primitives.dart';

import '../domain/regtest_recoverbull_profile.dart';

/// Settings owns environment selection, proxy preference and live consent.
///
/// One adapter serves every network: the server and its transport are resolved
/// from the active network on each call, never captured at construction, so a
/// network switch needs no relaunch and no second store family.
final class RecoverBullSettingsAdapter
    implements
        WarmableRecoverBullRoutePort,
        RecoverBullEnvironmentPort,
        RecoverBullPermissionPort {
  final Preferences _settings;
  final RecoverBullPreferences _preferences;
  final EmbeddedTor _embedded;
  final Tor _tor;

  /// Test seam for a regtest profile; production reads the build defines.
  final RegtestProfile? Function()? _regtestProfileResolver;

  /// The regtest login's `Authorization` header, or null when none is saved.
  final Future<Result<String?, RecoverBullFailure>> Function() _regtestLogin;

  Future<void>? _warming;
  StreamController<TorConnectionState>? _localStates;
  TorConnectionState _localState = const TorUninitialized();

  /// The external proxy endpoint [_localState] was observed on, if any.
  TorProxyEndpoint? _localEndpoint;
  bool _embeddedSelected = false;
  bool _closed = false;

  /// One entry per live `watch()` subscription, closed with the adapter.
  final Set<_RouteWatch> _watchers = {};

  RecoverBullSettingsAdapter(
    this._settings,
    this._preferences,
    this._embedded,
    this._tor, {
    required this._regtestLogin,
    this._regtestProfileResolver,
  });

  static final _defaultServer = Uri.parse(recoverBullDefaultServerUrl);

  /// The one server mainnet and testnet share today.
  Uri get configuredServer => _defaultServer;

  @override
  Future<Result<RecoverBullEndpointConsent, RecoverBullFailure>>
  readPermission() async {
    final resolved = await _endpoint();
    if (resolved case Err(:final failure)) return Err(failure);
    final endpoint = (resolved as Ok<_Endpoint, RecoverBullFailure>).value;
    final state = await _preferences.readState(
      server: endpoint.server,
      inheritsHistoricalConsent: endpoint.inheritsHistoricalConsent,
    );
    if (!await _stillEndpoint(endpoint)) {
      return const Err(VaultContextChangedFailure());
    }
    return switch (state) {
      Ok(value: final value) => Ok((
        server: endpoint.server,
        network: endpoint.network,
        granted: value?.granted ?? false,
        revision: value?.revision ?? 0,
      )),
      Err() => const Err(VaultStorageFailure()),
    };
  }

  @override
  Future<Result<void, RecoverBullFailure>> savePermission(
    Uri server,
    bool granted,
  ) async {
    final resolved = await _endpoint();
    if (resolved case Err(:final failure)) return Err(failure);
    final endpoint = (resolved as Ok<_Endpoint, RecoverBullFailure>).value;
    if (endpoint.server != server) {
      return const Err(VaultContextChangedFailure());
    }
    final saved = await _preferences.setPermission(
      granted,
      server: server,
      environment: endpoint.environment,
    );
    final failure = switch (saved) {
      Ok() => null,
      Err(failure: PreferencesContextChangedFailure()) =>
        const VaultContextChangedFailure(),
      Err() => const VaultStorageFailure(),
    };
    if (failure != null) return Err(failure);
    if (!await _stillEndpoint(endpoint)) {
      return const Err(VaultContextChangedFailure());
    }
    return const Ok(null);
  }

  @override
  Future<Result<BitcoinNetwork, RecoverBullFailure>> currentNetwork() async {
    final resolved = await _endpoint();
    return switch (resolved) {
      Ok(:final value) => Ok(value.network),
      Err(:final failure) => Err(failure),
    };
  }

  @override
  Stream<void> get networkChanges => _settings.environmentChangeStream
      .where((event) => event is Ok)
      .map((_) {});

  Future<Result<_Endpoint, RecoverBullFailure>> _endpoint() async {
    if (_closed) return const Err(VaultContextChangedFailure());
    try {
      final settings = switch (await _settings.fetch()) {
        Ok(:final value) => value,
        Err() => null,
      };
      if (settings == null) return const Err(VaultStorageFailure());
      return _resolve(settings);
    } on Exception {
      log.warning('recoverbull.environment.read.failed');
      return const Err(VaultStorageFailure());
    }
  }

  Result<_Endpoint, RecoverBullFailure> _resolve(SettingsEntity settings) {
    final resolved = _resolveServer(settings);
    final endpoint = switch (resolved) {
      Ok(:final value) => value,
      Err() => null,
    };
    _embeddedSelected = endpoint != null && !endpoint.usesExternalProxy;
    _trackLocal(endpoint?.proxy);
    return resolved;
  }

  Result<_Endpoint, RecoverBullFailure> _resolveServer(
    SettingsEntity settings,
  ) {
    switch (settings.environment) {
      case Environment.mainnet:
      case Environment.testnet:
        return Ok(
          _Endpoint(
            settings: settings,
            network: BitcoinNetwork.fromName(settings.environment.name),
            environment: settings.environment,
            server: _defaultServer,
            profile: null,
          ),
        );
      case Environment.regtest:
        if (settings.isSuperuser != true || settings.isDevModeEnabled != true) {
          return const Err(VaultContextChangedFailure());
        }
        final RegtestRecoverBullProfile profile;
        try {
          final selected =
              (_regtestProfileResolver ??
              () => RegtestProfile.forNetwork(NetworkEnv.regtest))();
          if (selected == null) {
            return const Err(
              KeyServerFailure(KeyServerFailureKind.unavailable),
            );
          }
          profile = RegtestRecoverBullProfile(selected);
        } on ArgumentError {
          return const Err(KeyServerFailure(KeyServerFailureKind.unavailable));
        }
        return Ok(
          _Endpoint(
            settings: settings,
            network: BitcoinNetwork.regtest,
            environment: Environment.regtest,
            server: profile.server,
            profile: profile,
          ),
        );
    }
  }

  /// A local transport state describes exactly one external proxy endpoint, so
  /// another endpoint — or no endpoint at all — never inherits its readiness.
  void _trackLocal(TorProxyEndpoint? endpoint) {
    if (_localEndpoint == endpoint) {
      return;
    }
    _localEndpoint = endpoint;
    _localState = const TorUninitialized();
  }

  Future<bool> _stillEndpoint(
    _Endpoint endpoint, {
    bool checkRoute = false,
  }) async {
    if (_closed) return false;
    try {
      final settings = switch (await _settings.fetch()) {
        Ok(:final value) => value,
        Err() => null,
      };
      if (settings == null) return false;
      return switch (_resolve(settings)) {
        Ok(:final value) =>
          value.server == endpoint.server &&
              (!checkRoute ||
                  _RouteIdentity.of(value) == _RouteIdentity.of(endpoint)),
        Err() => false,
      };
    } on Exception {
      return false;
    }
  }

  /// Observes the transport of the endpoint the active network resolves to.
  ///
  /// The listener follows the environment, so a network switch moves it to the
  /// new endpoint's transport instead of leaving it on the previous one. It
  /// only reads settings and relays states: it never verifies a proxy,
  /// bootstraps the engine or opens a session, so observing never starts
  /// network I/O — [open] stays the only holder of an acquired route.
  @override
  Stream<TorConnectionState> watch() => Stream.multi((controller) {
    final watcher = _RouteWatch(
      resolve: _endpoint,
      environmentChanges: _settings.environmentChangeStream,
      engineStates: () => _embedded.states,
      localStates: _localStateStream,
      add: controller.add,
      addError: controller.addError,
      complete: controller.close,
      forget: _watchers.remove,
    );
    _watchers.add(watcher);
    controller.onCancel = watcher.close;
    watcher.start();
  }, isBroadcast: false);

  Stream<TorConnectionState> _localStateStream() => Stream.multi((controller) {
    controller.add(_localState);
    final states = _localStates ??=
        StreamController<TorConnectionState>.broadcast(sync: true);
    final subscription = states.stream.listen(controller.add);
    controller.onCancel = subscription.cancel;
  }, isBroadcast: true);

  /// Publishes a state for the resolved local endpoint only.
  ///
  /// A verification still in flight when the user leaves [endpoint] never
  /// labels the endpoint they moved to as connecting or ready.
  void _publish(TorConnectionState state, TorProxyEndpoint endpoint) {
    if (_closed || _localEndpoint != endpoint) {
      return;
    }
    _localState = state;
    _localStates?.add(state);
  }

  @override
  bool get snowflakeAvailable =>
      _embeddedSelected && _embedded.mode == TorTransportMode.automatic;

  @override
  Future<void> warmUp() => _warming ??= _warmEmbeddedRoute().whenComplete(() {
    _warming = null;
  });

  Future<void> _warmEmbeddedRoute() async {
    if (_closed) return;
    final resolved = await _endpoint();
    if (_closed) return;
    switch (resolved) {
      case Err():
        log.warning('recoverbull.route.warmup.selection_failed');
      case Ok(:final value):
        if (value.usesExternalProxy) return;
        if (await _embedded.ensureReady() is! TorReady) {
          log.warning('recoverbull.route.warmup.not_ready');
        }
    }
  }

  @override
  Future<Result<RecoverBullRoute, RecoverBullFailure>> open({
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async {
    try {
      if (_closed) {
        return const Err(VaultCancelledFailure());
      }
      final resolved = await _endpoint();
      if (resolved case Err(:final failure)) return Err(failure);
      final endpoint = (resolved as Ok<_Endpoint, RecoverBullFailure>).value;
      // A retry can select a different proxy without switching networks.
      for (final watcher in _watchers) {
        watcher.useResolvedRoute(endpoint);
      }
      final RecoverBullAuthorization? authorization;
      switch (await _authorization(endpoint.server)) {
        case Ok(:final value):
          authorization = value;
        case Err(:final failure):
          return Err(failure);
      }
      if (endpoint.usesExternalProxy) {
        final proxy = endpoint.proxy;
        if (proxy == null) {
          return const Err(ExternalTorProxyUnavailableFailure());
        }
        _publish(const TorConnecting(source: TorSource.external), proxy);
        final ready = await _tor.external.verify(proxy);
        if (!await _stillEndpoint(endpoint, checkRoute: true)) {
          return const Err(VaultContextChangedFailure());
        }
        _publish(ready, proxy);
        if (ready is! TorReady || ready.route.source != TorSource.external) {
          return const Err(ExternalTorProxyUnavailableFailure());
        }
        return Ok(
          RecoverBullRoute(
            ready.route,
            () async {},
            authorization: authorization,
          ),
        );
      }
      // New route never restarts the shared engine or another flow's circuit;
      // only Retry after a failed or stalled bootstrap asks for a restart.
      final ready = restartEmbedded || viaSnowflake
          ? await _embedded.retry(snowflake: viaSnowflake)
          : await _embedded.ensureReady();
      if (!await _stillEndpoint(endpoint, checkRoute: true)) {
        return const Err(VaultContextChangedFailure());
      }
      if (ready is! TorReady || ready.route.source != TorSource.embedded) {
        return const Err(KeyServerFailure(KeyServerFailureKind.unavailable));
      }
      final session = await _embedded.sessions.open();
      if (!await _stillEndpoint(endpoint, checkRoute: true)) {
        await session.close();
        return const Err(VaultContextChangedFailure());
      }
      return Ok(
        RecoverBullRoute(
          TorRoute(
            source: TorSource.embedded,
            endpoint: session.endpoint,
            evidence: TorReadinessEvidence.embeddedBootstrap,
            transport: session.transport,
          ),
          session.close,
          authorization: authorization,
        ),
      );
    } on Exception {
      log.warning('recoverbull.route.open.failed');
      return const Err(KeyServerFailure(KeyServerFailureKind.unavailable));
    }
  }

  Future<Result<RecoverBullAuthorization?, RecoverBullFailure>> _authorization(
    Uri server,
  ) async {
    if (!RegtestProfile.isBehindLogin(server)) return const Ok(null);
    return (await _regtestLogin()).map(
      (header) => header == null
          ? null
          : RecoverBullAuthorization(server: server, header: header),
    );
  }

  Future<void> close() async {
    _closed = true;
    final watchers = _watchers.toList();
    _watchers.clear();
    for (final watcher in watchers) {
      await watcher.close();
    }
    await _localStates?.close();
  }
}

final class _Endpoint {
  final SettingsEntity settings;
  final BitcoinNetwork network;
  final Environment environment;
  final Uri server;
  final RegtestRecoverBullProfile? profile;

  const _Endpoint({
    required this.settings,
    required this.network,
    required this.environment,
    required this.server,
    required this.profile,
  });

  // Explicit regtest key servers always use embedded Tor, even when the user
  // has enabled the loopback proxy. The fixture onion uses the stack's SOCKS
  // endpoint. Only mainnet and testnet honor the loopback preference.
  bool get usesExternalProxy => switch (profile) {
    final selected? => selected.endpoint != null,
    null => settings.useTorProxy,
  };

  TorProxyEndpoint? get proxy {
    final selected = profile;
    if (selected != null) return selected.endpoint;
    return settings.useTorProxy
        ? TorProxyEndpoint.tryParse(
            '${InternetAddress.loopbackIPv4.address}:${settings.torProxyPort}',
          )
        : null;
  }

  /// Only the verified default endpoint may inherit the frozen historical
  /// consent; a regtest or custom server starts without one.
  bool get inheritsHistoricalConsent =>
      server == RecoverBullSettingsAdapter._defaultServer;
}

/// The transport a watched route describes.
enum _RouteKind { engine, local, refused }

/// The transport a watched route describes, compared by value so a repeated
/// resolution of the same endpoint never re-subscribes or re-emits.
final class _RouteIdentity {
  final _RouteKind kind;
  final TorProxyEndpoint? proxy;

  const _RouteIdentity(this.kind, [this.proxy]);

  static _RouteIdentity of(_Endpoint? endpoint) {
    if (endpoint == null) return const _RouteIdentity(_RouteKind.refused);
    if (!endpoint.usesExternalProxy) {
      return const _RouteIdentity(_RouteKind.engine);
    }
    final proxy = endpoint.proxy;
    return proxy == null
        ? const _RouteIdentity(_RouteKind.refused)
        : _RouteIdentity(_RouteKind.local, proxy);
  }

  @override
  bool operator ==(Object other) =>
      other is _RouteIdentity && other.kind == kind && other.proxy == proxy;

  @override
  int get hashCode => Object.hash(kind, proxy);
}

/// One `watch()` subscription: it follows the environment so it always relays
/// the transport of the endpoint it last resolved, and it drops the previous
/// transport's states instead of applying them to the new endpoint.
final class _RouteWatch {
  /// Resolves the endpoint the active settings select, without acquiring it.
  final Future<Result<_Endpoint, RecoverBullFailure>> Function() resolve;

  /// Announced network selections, re-resolved on each event.
  final Stream<Result<Environment, PreferencesFailure>> environmentChanges;

  /// The shared Tor engine's states, read only when the endpoint uses it.
  final Stream<TorConnectionState> Function() engineStates;

  /// The local stack's transport states, keyed by its proxy endpoint.
  final Stream<TorConnectionState> Function() localStates;

  final void Function(TorConnectionState) add;
  final void Function(Object error, StackTrace stackTrace) addError;
  final void Function() complete;
  final void Function(_RouteWatch) forget;

  StreamSubscription<Result<Environment, PreferencesFailure>>?
  _environmentSubscription;
  StreamSubscription<TorConnectionState>? _transportSubscription;
  _RouteIdentity? _identity;
  int _generation = 0;
  bool _resolving = false;
  bool _stale = false;
  bool _closed = false;

  _RouteWatch({
    required this.resolve,
    required this.environmentChanges,
    required this.engineStates,
    required this.localStates,
    required this.add,
    required this.addError,
    required this.complete,
    required this.forget,
  });

  void start() {
    _environmentSubscription = environmentChanges.listen(
      (_) => unawaited(_follow()),
      onError: (Object _) {},
    );
    unawaited(_follow());
  }

  Future<void> _follow() async {
    if (_closed) return;
    if (_resolving) {
      // A change that arrived while resolving is resolved once more, against
      // the settings as they are by then.
      _stale = true;
      return;
    }
    _resolving = true;
    try {
      do {
        _stale = false;
        final resolved = await resolve();
        if (_closed) return;
        _attach(switch (resolved) {
          Ok(:final value) => value,
          Err() => null,
        });
      } while (_stale && !_closed);
    } on Object catch (error, stackTrace) {
      // Delivered to the subscriber rather than left on an unawaited future:
      // a resolution failure is the watcher's error, exactly as the former
      // single-shot watch reported it.
      if (!_closed) addError(error, stackTrace);
    } finally {
      _resolving = false;
    }
  }

  void _attach(_Endpoint? endpoint) {
    final identity = _RouteIdentity.of(endpoint);
    if (identity == _identity) return;
    final previous = _identity;
    _identity = identity;
    _generation++;
    _transportSubscription?.cancel();
    _transportSubscription = null;
    switch (identity.kind) {
      case _RouteKind.local:
        _listen(localStates());
      case _RouteKind.engine:
        if (previous != null) add(const TorUninitialized());
        _listen(engineStates());
      case _RouteKind.refused:
        // No route state models a typed refusal, so the neutral non-ready
        // state is the only safe thing to publish: never the previous route's.
        add(const TorUninitialized());
    }
  }

  void useResolvedRoute(_Endpoint endpoint) {
    if (!_closed) _attach(endpoint);
  }

  void _listen(Stream<TorConnectionState> states) {
    final generation = _generation;
    bool current() => !_closed && generation == _generation;
    _transportSubscription = states.listen(
      (state) {
        if (!current()) return;
        add(state);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!current()) return;
        addError(error, stackTrace);
      },
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    forget(this);
    final environment = _environmentSubscription;
    final transport = _transportSubscription;
    _environmentSubscription = null;
    _transportSubscription = null;
    await environment?.cancel();
    await transport?.cancel();
    complete();
  }
}
