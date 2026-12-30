import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../domain/entities/exchange_api_key.dart';
import '../domain/exchange_access.dart';
import '../domain/exchange_availability.dart';
import '../domain/exchange_environment.dart';
import '../domain/exchange_failure.dart';
import '../session/exchange_access_machine.dart';
import 'exchange_credentials.dart';

/// Foreground session authority. Platform storage and WebView cleanup are
/// supplied during setup; their ordering and the journal belong here.
///
/// Every state change goes through [transitionAccess]. A session starts only
/// when a key is stored or found for an environment without a current
/// session, so a failed sign-in or a repeated read ends nothing. The
/// notification socket is an effect of [ExchangeAccessSignedIn]: it is
/// opened on entering it and closed on leaving it.
abstract interface class ExchangeAccessLifecycle {
  factory ExchangeAccessLifecycle.open({
    required ExchangeCredentials apiKeyRepository,
    required Future<bool> Function() readEnvironment,
    required Future<bool> Function() platformAllowed,
    required Future<void> Function() disconnectNotifications,
    required Future<void> Function() clearCookies,
    required Future<Object?> Function() readPreference,
    required Future<bool> Function(String) writePreference,
    Future<void> Function(ExchangeEnvironment, {required bool reconnect})?
    connectNotifications,
    String Function()? newSessionId,
  }) = _ExchangeAccessLifecycle;

  static const preferenceKey = 'exchange_access';

  ExchangeAccess get current;

  /// The current session, only while signed in.
  ExchangeSession? get session;
  Stream<ExchangeAccess> watch();
  @useResult
  Future<Result<void, ExchangeFailure>> resolve();
  @useResult
  Future<Result<void, ExchangeFailure>> enable({
    bool onlyIfUnset = false,
    bool choice = true,
    bool forSupport = false,
  });

  /// Clears local credentials but leaves Exchange enabled.
  @useResult
  Future<Result<void, ExchangeFailure>> signOut();

  /// Clears local credentials and turns Exchange off.
  @useResult
  Future<Result<void, ExchangeFailure>> disableAccess();
  @useResult
  Future<Result<void, ExchangeFailure>> runAuthenticated(
    Future<Result<void, ExchangeFailure>> Function() operation,
  );

  /// Decides whether a trading route may open now. A signed-in session waits
  /// for queued reconciliation before it is trusted.
  @useResult
  Future<Result<ExchangeAvailability, ExchangeFailure>> tradingAvailability();

  /// Expires the session with [epoch] when its key was rejected. Any other
  /// session, or none, is left alone.
  @useResult
  Future<Result<void, ExchangeFailure>> expireSession({
    required int epoch,
    required bool isTestnet,
  });
  @useResult
  Future<Result<void, ExchangeFailure>> completeAuthentication({
    required Future<Result<ExchangeApiKey, ExchangeFailure>> Function()
    generateApiKey,
    required bool isTestnet,
    required bool Function() isCurrent,
  });

  /// Reopens the socket of the current session (the platform may have
  /// dropped it while the app was hidden). Nothing while signed out.
  Future<void> reconnectNotifications();
}

final class _PendingCleanup {
  ExchangeCleanupTarget target;
  bool readPersistedIntent;
  Future<Result<void, ExchangeFailure>>? running;

  _PendingCleanup(this.target, {this.readPersistedIntent = false});

  bool get enabled => target == ExchangeCleanupTarget.signedOut;
}

final class _ExchangeAccessLifecycle implements ExchangeAccessLifecycle {
  _ExchangeAccessLifecycle({
    required ExchangeCredentials apiKeyRepository,
    required this._readEnvironment,
    required this._platformAllowed,
    required this._disconnectNotifications,
    required this._clearCookies,
    required this._readPreference,
    required this._writePreference,
    Future<void> Function(ExchangeEnvironment, {required bool reconnect})?
    connectNotifications,
    String Function()? newSessionId,
  }) : _keys = apiKeyRepository,
       _connectNotifications = connectNotifications ?? _noSocket,
       _newSessionId = newSessionId ?? _randomSessionId;

  final ExchangeCredentials _keys;
  final Future<bool> Function() _readEnvironment;
  final Future<bool> Function() _platformAllowed;
  final Future<void> Function() _disconnectNotifications;
  final Future<void> Function(ExchangeEnvironment, {required bool reconnect})
  _connectNotifications;
  final Future<void> Function() _clearCookies;
  final Future<Object?> Function() _readPreference;
  final Future<bool> Function(String) _writePreference;
  final String Function() _newSessionId;
  final _changes = StreamController<ExchangeAccess>.broadcast(sync: true);
  Future<void> _queue = Future.value();
  Future<void> _preferenceWrites = Future.value();
  ExchangeAccess _current = const ExchangeAccessResolving();

  /// The epoch of the newest session of this run.
  int _sessions = 0;

  /// Lets a newer resolve, enable or sign-out supersede a queued older one.
  /// Never seen outside: sessions carry their own epoch.
  int _generation = 0;
  int _authenticationGeneration = 0;
  _PendingCleanup? _pendingCleanup;
  bool _expiryPendingMainnet = false;
  bool _expiryPendingTestnet = false;

  bool _isExpiryPending(bool isTestnet) =>
      isTestnet ? _expiryPendingTestnet : _expiryPendingMainnet;

  void _setExpiryPending(bool isTestnet, bool value) {
    if (isTestnet) {
      _expiryPendingTestnet = value;
    } else {
      _expiryPendingMainnet = value;
    }
  }

  static Future<void> _noSocket(
    ExchangeEnvironment _, {
    required bool reconnect,
  }) async {}

  static String _randomSessionId() {
    final random = Random.secure();
    return [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  @override
  ExchangeAccess get current => _current;

  @override
  ExchangeSession? get session => _current.signedInSession;

  /// The session a key found or stored now would start. Its epoch is taken
  /// only if the transition starts it.
  ExchangeSession _candidate(ExchangeEnvironment environment) =>
      ExchangeSession(
        environment: environment,
        epoch: _sessions + 1,
        sessionId: _newSessionId(),
      );

  void _apply(ExchangeAccessEvent event) {
    final previous = _current;
    final next = transitionAccess(previous, event);
    if (next == previous) return;
    final started = switch (next) {
      ExchangeAccessSignedIn(:final session) ||
      ExchangeAccessExpiring(:final session) => session.epoch,
      ExchangeAccessResolving() ||
      ExchangeAccessUnreadable() ||
      ExchangeAccessDisabled() ||
      ExchangeAccessSignOutIncomplete() ||
      ExchangeAccessSignedOut() ||
      ExchangeAccessCredentialUnreadable() => 0,
    };
    if (started > _sessions) _sessions = started;
    _current = next;
    _changes.add(next);
    final before = previous.signedInSession;
    final after = next.signedInSession;
    if (before == after) return;
    if (before != null) unawaited(_attempt(_disconnectNotifications));
    if (after != null) {
      unawaited(
        _attempt(
          () => _connectNotifications(after.environment, reconnect: false),
        ),
      );
    }
  }

  @override
  Stream<ExchangeAccess> watch() => Stream.multi((controller) {
    final subscription = _changes.stream.listen(
      controller.add,
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.add(_current);
    controller.onCancel = subscription.cancel;
  });

  Future<T> _serial<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<
    ({
      bool? enabled,
      bool pending,
      bool expiryPendingMainnet,
      bool expiryPendingTestnet,
    })
  >
  _read() async {
    final raw = await _readPreference();
    if (raw == null) {
      return (
        enabled: null,
        pending: false,
        expiryPendingMainnet: false,
        expiryPendingTestnet: false,
      );
    }
    if (raw is! String) {
      throw const FormatException();
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        (decoded['enabled'] != null && decoded['enabled'] is! bool) ||
        decoded['signOutPending'] is! bool ||
        !decoded.containsKey('enabled') ||
        (decoded.containsKey('expiryPendingMainnet') &&
            decoded['expiryPendingMainnet'] is! bool) ||
        (decoded.containsKey('expiryPendingTestnet') &&
            decoded['expiryPendingTestnet'] is! bool)) {
      throw const FormatException();
    }
    final expiryMainnet = decoded['expiryPendingMainnet'] as bool? ?? false;
    final expiryTestnet = decoded['expiryPendingTestnet'] as bool? ?? false;
    _expiryPendingMainnet = expiryMainnet;
    _expiryPendingTestnet = expiryTestnet;
    return (
      enabled: decoded['enabled'] as bool?,
      pending: decoded['signOutPending'] as bool,
      expiryPendingMainnet: expiryMainnet,
      expiryPendingTestnet: expiryTestnet,
    );
  }

  Future<bool> _write(
    bool enabled, {
    required bool pending,
    bool? expiryPendingMainnet,
    bool? expiryPendingTestnet,
    required bool Function() admit,
  }) {
    // Separate from the operation queue: journal promptly even during a slow
    // operation, but never let older preference writes overtake that journal.
    final write = _preferenceWrites.then((_) async {
      if (!admit()) return false;
      final nextMainnet = expiryPendingMainnet ?? _expiryPendingMainnet;
      final nextTestnet = expiryPendingTestnet ?? _expiryPendingTestnet;
      try {
        final ok = await _writePreference(
          jsonEncode({
            'enabled': enabled,
            'signOutPending': pending,
            if (nextMainnet) 'expiryPendingMainnet': true,
            if (nextTestnet) 'expiryPendingTestnet': true,
          }),
        );
        if (ok) {
          _expiryPendingMainnet = nextMainnet;
          _expiryPendingTestnet = nextTestnet;
        }
        return ok;
      } on Exception {
        return false;
      }
    });
    _preferenceWrites = write.then((_) {});
    return write;
  }

  Future<bool> _replayPendingExpiry({
    required bool isTestnet,
    required bool enabledForJournal,
    required bool Function() admit,
  }) async {
    if (!_isExpiryPending(isTestnet)) return true;
    var removed = false;
    try {
      final deleted = await _keys.deleteApiKey(isTestnet: isTestnet);
      removed = deleted is Ok;
    } on Exception catch (_) {}
    final cookies = await _attempt(_clearCookies);
    if (!removed || !cookies) return false;
    return _write(
      enabledForJournal,
      pending: false,
      expiryPendingMainnet: isTestnet ? null : false,
      expiryPendingTestnet: isTestnet ? false : null,
      admit: admit,
    );
  }

  static ExchangeEnvironment _environment(bool isTestnet) =>
      isTestnet ? ExchangeEnvironment.testnet : ExchangeEnvironment.mainnet;

  @override
  Future<Result<void, ExchangeFailure>> resolve() {
    if (_pendingCleanup?.running case final running?) return running;
    final token = ++_generation;
    return _serial(() async {
      try {
        if (token != _generation) return const Ok(null);
        if (_pendingCleanup case final cleanup?) {
          return await _runCleanup(cleanup);
        }
        final preference = await _read();
        if (token != _generation) {
          return const Ok(null);
        }
        if (preference.pending) {
          final cleanup = _PendingCleanup(
            preference.enabled == true
                ? ExchangeCleanupTarget.signedOut
                : ExchangeCleanupTarget.disabled,
          );
          _pendingCleanup = cleanup;
          ++_authenticationGeneration;
          final running = _runCleanup(cleanup);
          _apply(AccessFoundSignOutPending(cleanup.target));
          return await running;
        }
        final environment = _environment(await _readEnvironment());
        final isTestnet = environment == ExchangeEnvironment.testnet;
        if (_isExpiryPending(!isTestnet)) {
          await _replayPendingExpiry(
            isTestnet: !isTestnet,
            enabledForJournal: preference.enabled ?? true,
            admit: () => token == _generation && _pendingCleanup == null,
          );
          if (token != _generation) return const Ok(null);
        }
        if (_isExpiryPending(isTestnet)) {
          final cleared = await _replayPendingExpiry(
            isTestnet: isTestnet,
            enabledForJournal: preference.enabled ?? true,
            admit: () => token == _generation && _pendingCleanup == null,
          );
          if (token != _generation) return const Ok(null);
          if (!cleared) {
            _apply(
              preference.enabled == false
                  ? const AccessFoundDisabled()
                  : AccessKeyUnreadable(environment),
            );
            return const Err(ExchangeSessionClearFailure());
          }
        }
        final key = await _keys.readActiveApiKey(isTestnet: isTestnet);
        if (token != _generation) {
          return const Ok(null);
        }
        if (key case Err()) {
          _apply(
            preference.enabled == false
                ? const AccessFoundDisabled()
                : AccessKeyUnreadable(environment),
          );
          return const Err(ExchangeApiKeyStorageFailure());
        }
        final present = (key as Ok<String?, dynamic>).value != null;
        final enabled = preference.enabled ?? present;
        if (preference.enabled == null && present) {
          final saved = await _write(
            true,
            pending: false,
            admit: () => token == _generation && _pendingCleanup == null,
          );
          if (token != _generation) {
            return const Ok(null);
          }
          if (!saved) {
            _apply(const AccessChoiceUnreadable());
            return const Err(ExchangeUnexpectedFailure());
          }
        }
        if (token != _generation) {
          return const Ok(null);
        }
        _apply(
          !enabled
              ? const AccessFoundDisabled()
              : present
              ? AccessFoundKey(_candidate(environment))
              : AccessFoundSignedOut(environment),
        );
        return const Ok(null);
      } on Exception catch (_) {
        if (token == _generation) {
          _apply(const AccessChoiceUnreadable());
        }
        return const Err(ExchangeUnexpectedFailure());
      }
    });
  }

  @override
  Future<Result<void, ExchangeFailure>> enable({
    bool onlyIfUnset = false,
    bool choice = true,
    bool forSupport = false,
  }) {
    if (_pendingCleanup != null) {
      return Future.value(const Err(ExchangeSessionClearFailure()));
    }
    final token = onlyIfUnset ? _generation : ++_generation;
    return _serial(() async {
      if (token != _generation || _pendingCleanup != null) {
        return const Err(ExchangeSessionClearFailure());
      }
      try {
        final preference = await _read();
        if (preference.pending) {
          return const Err(ExchangeSessionClearFailure());
        }
        if (onlyIfUnset && preference.enabled != null) {
          return const Ok(null);
        }
        if (choice && !forSupport && !await _platformAllowed()) {
          return const Err(ExchangePlatformNotAllowedFailure());
        }
        final environment = _environment(await _readEnvironment());
        final isTestnet = environment == ExchangeEnvironment.testnet;
        if (_isExpiryPending(!isTestnet)) {
          await _replayPendingExpiry(
            isTestnet: !isTestnet,
            enabledForJournal: choice || (preference.enabled ?? false),
            admit: () => token == _generation && _pendingCleanup == null,
          );
          if (token != _generation || _pendingCleanup != null) {
            return const Err(ExchangeUnexpectedFailure());
          }
        }
        if (_isExpiryPending(isTestnet)) {
          final cleared = await _replayPendingExpiry(
            isTestnet: isTestnet,
            enabledForJournal: choice || (preference.enabled ?? false),
            admit: () => token == _generation && _pendingCleanup == null,
          );
          if (token != _generation || _pendingCleanup != null) {
            return const Err(ExchangeUnexpectedFailure());
          }
          if (!cleared) {
            _apply(AccessKeyUnreadable(environment));
            return const Err(ExchangeSessionClearFailure());
          }
        }
        final key = await _keys.readActiveApiKey(isTestnet: isTestnet);
        if (key case Err()) {
          return const Err(ExchangeApiKeyStorageFailure());
        }
        final present = (key as Ok<String?, dynamic>).value != null;
        final enabled = choice || present;
        if (token != _generation || _pendingCleanup != null) {
          return const Err(ExchangeUnexpectedFailure());
        }
        if (!await _write(
          enabled,
          pending: false,
          admit: () => token == _generation && _pendingCleanup == null,
        )) {
          return const Err(ExchangeUnexpectedFailure());
        }
        if (token != _generation) {
          return const Err(ExchangeUnexpectedFailure());
        }
        _apply(
          !enabled
              ? const AccessFoundDisabled()
              : present
              ? AccessFoundKey(_candidate(environment))
              : AccessFoundSignedOut(environment),
        );
        return const Ok(null);
      } on Exception catch (_) {
        if (token == _generation) {
          _apply(const AccessChoiceUnreadable());
        }
        return const Err(ExchangeUnexpectedFailure());
      }
    });
  }

  Future<bool> _attempt(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } on Exception catch (_) {
      return false;
    }
  }

  Future<Result<void, ExchangeFailure>> _runCleanup(
    _PendingCleanup cleanup, {
    Future<bool>? earlyJournal,
  }) {
    return cleanup.running = _signOutCleanup(
      cleanup,
      earlyJournal: earlyJournal,
    ).whenComplete(() => cleanup.running = null);
  }

  Future<bool> _journalCleanup(_PendingCleanup cleanup) async {
    bool current() => identical(_pendingCleanup, cleanup);
    if (!current()) return false;
    if (cleanup.readPersistedIntent) {
      // Read independently of the operation queue, just like the early
      // write: an unrelated environment read must not delay the journal.
      var enabled = false;
      try {
        enabled = (await _read()).enabled == true;
      } on Exception {
        // An unreadable preference must not block credential cleanup.
      }
      if (!current()) return false;
      if (!enabled) {
        cleanup.target = ExchangeCleanupTarget.disabled;
        _apply(AccessSignOutStarted(cleanup.target));
      }
      cleanup.readPersistedIntent = false;
    }
    return _write(cleanup.enabled, pending: true, admit: current);
  }

  Future<Result<void, ExchangeFailure>> _signOutCleanup(
    _PendingCleanup cleanup, {
    Future<bool>? earlyJournal,
  }) async {
    bool current() => identical(_pendingCleanup, cleanup);
    const superseded = Err<void, ExchangeFailure>(
      ExchangeOperationStaleFailure(),
    );
    if (!current()) return superseded;
    final journaled =
        (earlyJournal != null && await earlyJournal) ||
        await _journalCleanup(cleanup);
    if (!current()) return superseded;
    final disconnected = await _attempt(_disconnectNotifications);
    var mainCleared = false;
    var testCleared = false;
    try {
      final deleted = await _keys.deleteApiKey(isTestnet: false);
      mainCleared = deleted is Ok;
    } on Exception catch (_) {}
    try {
      final deleted = await _keys.deleteApiKey(isTestnet: true);
      testCleared = deleted is Ok;
    } on Exception catch (_) {}
    final cookiesCleared = await _attempt(_clearCookies);
    if (!current()) return superseded;
    if (!journaled ||
        !disconnected ||
        !mainCleared ||
        !testCleared ||
        !cookiesCleared) {
      _apply(const AccessSignOutFailed());
      return const Err(ExchangeSessionClearFailure());
    }
    ExchangeEnvironment? environment;
    if (cleanup.enabled) {
      try {
        environment = _environment(await _readEnvironment());
      } on Exception {
        return const Err(ExchangeSessionClearFailure());
      }
    }
    final saved = await _write(
      cleanup.enabled,
      pending: false,
      expiryPendingMainnet: false,
      expiryPendingTestnet: false,
      admit: current,
    );
    if (!current()) return superseded;
    if (!saved) {
      _apply(const AccessSignOutFailed());
      return const Err(ExchangeSessionClearFailure());
    }
    _pendingCleanup = null;
    _apply(AccessSignOutCompleted(environment));
    return const Ok(null);
  }

  @override
  Future<Result<void, ExchangeFailure>> signOut() => _requestCleanup(
    _current is ExchangeAccessDisabled
        ? ExchangeCleanupTarget.disabled
        : ExchangeCleanupTarget.signedOut,
  );

  @override
  Future<Result<void, ExchangeFailure>> disableAccess() =>
      _requestCleanup(ExchangeCleanupTarget.disabled);

  Future<Result<void, ExchangeFailure>> _requestCleanup(
    ExchangeCleanupTarget target,
  ) {
    final pending = _pendingCleanup;
    if (pending != null &&
        (pending.target == target ||
            pending.target == ExchangeCleanupTarget.disabled)) {
      return pending.running ?? resolve();
    }
    ++_generation;
    ++_authenticationGeneration;
    final cleanup = _PendingCleanup(
      target,
      readPersistedIntent:
          target == ExchangeCleanupTarget.signedOut &&
          (_current is ExchangeAccessResolving ||
              _current is ExchangeAccessUnreadable),
    );
    _pendingCleanup = cleanup;
    final journal = _journalCleanup(cleanup);
    final running = _serial(() async {
      try {
        return await _signOutCleanup(cleanup, earlyJournal: journal);
      } finally {
        cleanup.running = null;
      }
    });
    cleanup.running = running;
    _apply(AccessSignOutStarted(target));
    return running;
  }

  @override
  Future<Result<void, ExchangeFailure>> runAuthenticated(
    Future<Result<void, ExchangeFailure>> Function() operation,
  ) {
    // Queued behind any resolve or sign-out already asked for, so the
    // session it sees is the settled one.
    return _serial(() async {
      final session = _current.signedInSession;
      if (session == null) {
        return const Err(ExchangeNotAuthenticatedFailure());
      }
      final result = await operation();
      if (_current.signedInSession != session) {
        return const Err(ExchangeOperationStaleFailure());
      }
      return result;
    });
  }

  @override
  Future<Result<ExchangeAvailability, ExchangeFailure>>
  tradingAvailability() async {
    try {
      final availability = ExchangeAvailability.resolve(
        platformAllowed: await _platformAllowed(),
        access: _current,
      );
      if (availability == ExchangeAvailability.ready) {
        // Reconciliation uses the same queue. A displayed session is not
        // permission to trade before the active environment has been read.
        final settled = await runAuthenticated(() async => const Ok(null));
        if (settled case Err(:final failure)) {
          if (failure is! ExchangeNotAuthenticatedFailure) return Err(failure);
        }
      }
      return Ok(
        ExchangeAvailability.resolve(
          platformAllowed: await _platformAllowed(),
          access: _current,
        ),
      );
    } on Exception {
      return const Err(ExchangeAccountUnavailableFailure());
    }
  }

  @override
  Future<Result<void, ExchangeFailure>> expireSession({
    required int epoch,
    required bool isTestnet,
  }) {
    if (_current.signedInSession?.epoch != epoch) {
      return Future.value(const Ok(null));
    }
    return _serial(() async {
      final session = _current.signedInSession;
      if (session == null ||
          session.epoch != epoch ||
          session.environment != _environment(isTestnet)) {
        return const Ok(null);
      }
      try {
        final environment = await _readEnvironment();
        if (_current.signedInSession != session || environment != isTestnet) {
          return const Ok(null);
        }
        ++_generation;
        _apply(AccessSessionRejected(epoch));
        final saved = await _write(
          true,
          pending: false,
          expiryPendingMainnet: isTestnet ? null : true,
          expiryPendingTestnet: isTestnet ? true : null,
          admit: () =>
              _pendingCleanup == null &&
              _current == ExchangeAccessExpiring(session),
        );
        // A sign-out started meanwhile owns the credentials now.
        if (_current != ExchangeAccessExpiring(session)) {
          return const Ok(null);
        }
        if (!saved) {
          _apply(AccessExpiryFailed(epoch));
          return const Err(ExchangeUnexpectedFailure());
        }
        var removed = false;
        try {
          final deleted = await _keys.deleteApiKey(isTestnet: isTestnet);
          removed = deleted is Ok;
        } on Exception catch (_) {}
        final cookies = await _attempt(_clearCookies);
        if (!removed || !cookies) {
          _apply(AccessExpiryFailed(epoch));
          return const Err(ExchangeSessionClearFailure());
        }
        final clearedMarker = await _write(
          true,
          pending: false,
          expiryPendingMainnet: isTestnet ? null : false,
          expiryPendingTestnet: isTestnet ? false : null,
          admit: () =>
              _pendingCleanup == null &&
              _current == ExchangeAccessExpiring(session),
        );
        if (_current != ExchangeAccessExpiring(session)) {
          return const Ok(null);
        }
        if (!clearedMarker) {
          _apply(AccessExpiryFailed(epoch));
          return const Err(ExchangeSessionClearFailure());
        }
        _apply(AccessExpiryCompleted(epoch));
        return const Ok(null);
      } on Exception catch (_) {
        _apply(AccessExpiryFailed(epoch));
        return const Err(ExchangeSessionClearFailure());
      }
    });
  }

  @override
  Future<Result<void, ExchangeFailure>> completeAuthentication({
    required Future<Result<ExchangeApiKey, ExchangeFailure>> Function()
    generateApiKey,
    required bool isTestnet,
    required bool Function() isCurrent,
  }) async {
    final generation = _authenticationGeneration;
    bool acceptsKey() =>
        generation == _authenticationGeneration && accessAcceptsKey(_current);
    try {
      if (!isCurrent() || !acceptsKey()) {
        return const Err(ExchangeAuthenticationFailure());
      }
    } on Exception {
      return const Err(ExchangeAuthenticationFailure());
    }
    // Nothing changes before the key exists: a failed generation ends no
    // session and cancels no work.
    final generated = await generateApiKey();
    if (generated case Err(:final failure)) {
      return Err(failure);
    }
    return _serial(() async {
      if (!isCurrent() ||
          !acceptsKey() ||
          await _readEnvironment() != isTestnet ||
          !acceptsKey() ||
          !isCurrent()) {
        return const Err(ExchangeAuthenticationFailure());
      }
      // Crash-safe 3-step sequence when an expired key is still pending cleanup:
      // 1) delete expired key (+ atomic cache wipe) AND clear cookies,
      // 2) clear expiryPending, 3) recheck admission and save new key.
      var deletedExpiredKey = false;
      if (_isExpiryPending(isTestnet)) {
        final deleted = await _keys.deleteApiKey(isTestnet: isTestnet);
        final cookiesCleared = await _attempt(_clearCookies);
        if (deleted case Err()) {
          return const Err(ExchangeSessionClearFailure());
        }
        deletedExpiredKey = true;
        if (!cookiesCleared) {
          _apply(AccessFoundSignedOut(_environment(isTestnet)));
          return const Err(ExchangeSessionClearFailure());
        }
        final clearedMarker = await _write(
          true,
          pending: false,
          expiryPendingMainnet: isTestnet ? null : false,
          expiryPendingTestnet: isTestnet ? false : null,
          admit: () => _pendingCleanup == null && acceptsKey(),
        );
        if (!clearedMarker) {
          _setExpiryPending(isTestnet, true);
          _apply(AccessFoundSignedOut(_environment(isTestnet)));
          return const Err(ExchangeUnexpectedFailure());
        }
        if (!isCurrent() ||
            !acceptsKey() ||
            await _readEnvironment() != isTestnet ||
            !acceptsKey() ||
            !isCurrent()) {
          _apply(AccessFoundSignedOut(_environment(isTestnet)));
          return const Err(ExchangeAuthenticationFailure());
        }
      }
      final result = await _keys.saveApiKey(
        (generated as Ok).value,
        isTestnet: isTestnet,
      );
      if (result case Err()) {
        if (deletedExpiredKey) {
          _apply(AccessFoundSignedOut(_environment(isTestnet)));
        }
        return const Err(ExchangeApiKeyStorageFailure());
      }
      // A committed native write cannot be undone by merely closing its view.
      // Explicit sign-out is queued behind this write and owns credential deletion.
      if (!acceptsKey()) {
        return const Err(ExchangeOperationStaleFailure());
      }
      _apply(AccessKeyStored(_candidate(_environment(isTestnet))));
      return const Ok(null);
    });
  }

  @override
  Future<void> reconnectNotifications() async {
    final session = _current.signedInSession;
    if (session == null) return;
    await _attempt(
      () => _connectNotifications(session.environment, reconnect: true),
    );
  }
}
