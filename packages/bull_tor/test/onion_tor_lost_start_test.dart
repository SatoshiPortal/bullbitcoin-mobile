import 'dart:async';
import 'dart:io';

import 'package:bull_tor/src/data/onion_tor_backend.dart';
import 'package:bull_tor/src/data/tor_logger.dart';
import 'package:bull_tor/src/data/tor_repository_impl.dart';
import 'package:bull_tor/src/domain/entities/tor_connection_state.dart';
import 'package:bull_tor/src/domain/entities/tor_proxy_endpoint.dart';
import 'package:bull_tor/src/domain/entities/tor_transport.dart';
import 'package:bull_tor/src/domain/ports/embedded_tor_port.dart';
import 'package:bull_tor/src/domain/tor_failure.dart';
import 'package:bull_tor/src/domain/tor_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onion/testing.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:rust_bindings/onion.dart' as onion;

/// Embedded Tor startup whose native reply never reaches Dart (#3575).
///
/// The native constructor is a `flutter_rust_bridge` future with no
/// cancellation token: a reply that never arrives leaves the Dart future
/// pending forever, and nothing on the Dart side can stop the Rust task behind
/// it. What these tests pin is the Dart lifecycle: a pending construction must
/// not hold the serialized queue, so stop, retry, the attempt budget and the
/// automatic fallback all keep making progress, and a handle that arrives after
/// its attempt was abandoned is closed instead of becoming the active route.
void main() {
  /// Upper bound for work that must not depend on the pending native reply.
  /// Only a regression turns these waits into a timeout, never the fix.
  const guard = Duration(seconds: 2);

  late _OnionApi api;
  late PathProviderPlatform previousPaths;
  late Directory scratch;
  late _Logs logs;
  late List<OnionTorBackend> backends;
  late List<TorRepository> repositories;
  late List<_FakeService> services;

  /// Observes a future the test does not always await: an abandoned attempt
  /// failing later must not surface as an unhandled error from another test.
  Future<T> observed<T>(Future<T> future) {
    future.then<void>((_) {}, onError: (Object error, StackTrace stack) {});
    return future;
  }

  Future<void> settle([int milliseconds = 20]) =>
      Future<void>.delayed(Duration(milliseconds: milliseconds));

  _FakeService service(
    int port, {
    onion.TorTransport? transport,
    Completer<void>? bootstrapGate,
    Object? bootstrapFailure,
    bool aliveAfterBootstrap = true,
  }) {
    final created = _FakeService(
      port,
      transport ?? onion.TorTransport.direct,
      bootstrapGate: bootstrapGate,
      bootstrapFailure: bootstrapFailure,
      aliveAfterBootstrap: aliveAfterBootstrap,
    );
    services.add(created);
    return created;
  }

  OnionTorBackend backend({
    Future<int> Function()? startSnowflake,
    Future<void> Function()? stopSnowflake,
  }) {
    final created = OnionTorBackend(
      logs.logger,
      // The readiness hold is a measured delay, not part of this contract.
      wait: (_) async {},
      // The host has no IPtProxy: the proxy lease is driven by the test.
      startSnowflake: startSnowflake,
      stopSnowflake: stopSnowflake,
    );
    backends.add(created);
    return created;
  }

  tearDownAll(onion.OnionCore.dispose);

  setUpAll(() {
    api = _OnionApi();
    onion.OnionCore.initMock(api: api);
  });

  setUp(() {
    previousPaths = PathProviderPlatform.instance;
    scratch = Directory.systemTemp.createTempSync('bull_tor_lost_start_');
    PathProviderPlatform.instance = _Paths(scratch.path);
    logs = _Logs();
    backends = <OnionTorBackend>[];
    repositories = <TorRepository>[];
    services = <_FakeService>[];
    api.reset();
  });

  tearDown(() async {
    // Release whatever a failing run left pending, so one test cannot hang the
    // suite or leak into the next one.
    api.failPending();
    for (final repository in repositories) {
      await repository
          .close()
          .timeout(guard)
          .then<void>((_) {}, onError: (Object error, StackTrace stack) {});
    }
    for (final started in backends) {
      await started
          .close()
          .timeout(guard)
          .then<void>((_) {}, onError: (Object error, StackTrace stack) {});
    }
    for (final created in services) {
      if (!created.isStopped) await created.stop();
    }
    PathProviderPlatform.instance = previousPaths;
    if (scratch.existsSync()) scratch.deleteSync(recursive: true);
  });

  test('T1 stop returns while the native start is still pending', () async {
    final embedded = backend();
    final events = <EmbeddedTorEvent>[];
    embedded.watch().listen(events.add);

    final first = observed(embedded.start(TorTransport.direct));
    await settle();
    expect(api.starts, [
      'direct',
    ], reason: 'the native constructor must have been asked to start');

    // The whole defect: this used to join the queued construction it should
    // cancel, so it never returned.
    await expectLater(embedded.stop().timeout(guard), completes);
    await settle();

    expect(
      events.whereType<EmbeddedTorStopped>(),
      isNotEmpty,
      reason: 'watchers must learn the client is gone',
    );
    expect(await embedded.isAlive(), isFalse);

    // The abandoned construction is still awaited by someone: its late failure
    // is observed and logged as a cancellation, not as an uncaught error.
    api.pending.single.completeError(StateError('native reply never arrived'));
    await expectLater(first, throwsA(isA<TorBackendException>()));
    expect(logs.fine.join(), contains('Embedded Tor direct start stopped'));
  });

  test('T2 a new start is not queued behind a pending native start', () async {
    final embedded = backend();

    final first = observed(embedded.start(TorTransport.direct));
    await settle();
    expect(api.starts, ['direct']);

    // A retry replaces the client: it must reach the native constructor
    // instead of queueing behind the one that never answered.
    final second = observed(embedded.start(TorTransport.direct));
    await settle();
    expect(api.starts, [
      'direct',
      'direct',
    ], reason: 'the retry must not wait for the pending construction');

    final replacement = service(41001);
    api.pending.last.complete(replacement);
    expect(await second, TorProxyEndpoint(host: '127.0.0.1', port: 41001));
    expect(await embedded.isAlive(), isTrue);
    expect(replacement.isStopped, isFalse);

    api.pending.first.completeError(StateError('native reply never arrived'));
    await expectLater(first, throwsA(isA<TorBackendException>()));
  });

  test('T3 the direct budget ends an attempt whose reply is pending', () async {
    final embedded = backend();
    final repository = TorRepositoryImpl(
      embedded,
      initialMode: TorTransportMode.direct,
      directBudget: const Duration(milliseconds: 20),
    );
    repositories.add(repository);

    final pending = observed(repository.ensureReady());
    await settle();
    expect(api.starts, ['direct']);

    final state = await pending.timeout(guard);
    expect(
      state,
      isA<TorUnavailable>().having(
        (value) => value.failure,
        'failure',
        isA<TorBootstrapTimeoutFailure>(),
      ),
      reason: 'no fallback exists in direct mode, so the deadline must report',
    );
    expect(api.starts, [
      'direct',
    ], reason: 'a direct-only mode never falls back');
  });

  test('T4 a stalled direct start hands over to Snowflake', () async {
    final embedded = backend();
    final repository = TorRepositoryImpl(
      embedded,
      stallFallbackAfter: const Duration(milliseconds: 25),
    );
    repositories.add(repository);

    observed(repository.ensureReady());
    await settle(150);
    expect(api.starts, ['direct'], reason: 'the direct reply never arrived');

    // The host has no IPtProxy on Linux, so the Snowflake constructor itself
    // cannot start here: what this pins is that the attempt is reached at all,
    // which the stuck direct construction used to prevent.
    expect(
      logs.config,
      contains(startsWith('Starting embedded Tor with snowflake transport')),
      reason: 'the automatic fallback must begin while direct is pending',
    );
    await settle();
    expect(
      repository.current,
      isA<TorUnavailable>(),
      reason: 'the wallet must leave the hung attempt with a retryable failure',
    );
    expect(
      logs.warning.join(),
      contains('Embedded Tor snowflake start failed'),
    );
  });

  test(
    'T5 a late handle is stopped and never replaces the active route',
    () async {
      final embedded = backend();

      final first = observed(embedded.start(TorTransport.direct));
      await settle();
      final second = observed(embedded.start(TorTransport.direct));
      await settle();
      expect(api.starts, [
        'direct',
        'direct',
      ], reason: 'the replacement attempt must reach the constructor');

      final active = service(41002);
      api.pending.last.complete(active);
      final route = await second.timeout(guard);
      expect(route, TorProxyEndpoint(host: '127.0.0.1', port: 41002));

      // The first construction answers after its attempt was abandoned.
      final late = service(49999);
      api.pending.first.complete(late);
      await expectLater(first, throwsA(isA<TorBackendException>()));
      await settle();

      expect(
        late.isStopped,
        isTrue,
        reason: 'a handle delivered after cancellation must be closed at once',
      );
      expect(
        await embedded.start(TorTransport.direct).timeout(guard),
        route,
        reason: 'the active route must still be the adopted second client',
      );
      expect(api.starts, [
        'direct',
        'direct',
      ], reason: 'adoption must not construct a third client');
      expect(await embedded.isAlive(), isTrue);
    },
  );

  test(
    'T6 a superseded install tears its own client down before the next start',
    () async {
      final embedded = backend();
      final gate = Completer<void>();

      final first = observed(embedded.start(TorTransport.direct));
      await settle();
      final installed = service(42001, bootstrapGate: gate);
      api.pending.single.complete(installed);
      await settle();
      expect(
        installed.calls,
        contains('bootstrap'),
        reason: 'the first client must be installed and bootstrapping',
      );

      // The second start supersedes an install that is still waiting on its
      // bootstrap; it cannot run until that queued operation settles.
      final second = observed(embedded.start(TorTransport.direct));
      await settle();
      expect(api.starts, ['direct']);

      gate.complete();
      await expectLater(first, throwsA(isA<TorBackendException>()));
      await settle();

      expect(
        installed.isStopped,
        isTrue,
        reason: 'an install that lost its generation must close its own client',
      );

      // The replacement must build a client instead of adopting the one the
      // abandoned install left behind before it was ready.
      expect(api.starts, [
        'direct',
        'direct',
      ], reason: 'the superseded install must not be adopted');
      final replacement = service(42002);
      api.pending.last.complete(replacement);
      expect(
        await second.timeout(guard),
        TorProxyEndpoint(host: '127.0.0.1', port: 42002),
      );
      expect(await embedded.isAlive(), isTrue);
    },
  );

  test('T7 a late Snowflake acquisition by an abandoned attempt releases the proxy', () async {
    final snowflake = Completer<int>();
    final stops = <int>[];
    final embedded = backend(
      startSnowflake: () => snowflake.future,
      stopSnowflake: () async => stops.add(1),
    );

    final first = observed(embedded.start(TorTransport.snowflake));
    await settle();
    expect(
      api.starts,
      isEmpty,
      reason: 'the client waits for the proxy port it was given',
    );

    // stop() reaches the queue while the proxy acquisition is still pending:
    // nothing holds the lease yet, so nothing there can release it.
    await expectLater(embedded.stop().timeout(guard), completes);
    snowflake.complete(47000);
    await settle();

    final late = service(42003, transport: onion.TorTransport.snowflake);
    api.pending.single.complete(late);
    await expectLater(first, throwsA(isA<TorBackendException>()));
    await settle();

    expect(late.isStopped, isTrue);
    expect(
      stops,
      hasLength(1),
      reason: 'the abandoned attempt must release the proxy it acquired',
    );
  });

  test('T8 a failed client construction by an abandoned attempt releases the proxy', () async {
    final snowflake = Completer<int>();
    final stops = <int>[];
    final embedded = backend(
      startSnowflake: () => snowflake.future,
      stopSnowflake: () async => stops.add(1),
    );

    final first = observed(embedded.start(TorTransport.snowflake));
    await settle();
    await expectLater(embedded.stop().timeout(guard), completes);

    snowflake.complete(47001);
    await settle();
    expect(
      api.pending,
      hasLength(1),
      reason: 'the abandoned attempt still reaches the native constructor',
    );
    api.pending.single.completeError(
      const onion.TorFailure(
        kind: onion.TorFailureKind.listenerBind,
        logMessage: 'native reply never arrived',
      ),
    );
    await expectLater(first, throwsA(isA<TorBackendException>()));
    await settle();

    expect(
      stops,
      hasLength(1),
      reason:
          'a construction that never produced a client still owes the proxy',
    );
  });

  test(
    'T9 an abandoned attempt never stops a proxy a newer attempt holds',
    () async {
      final acquisitions = <Completer<int>>[];
      final stops = <int>[];
      final embedded = backend(
        startSnowflake: () {
          final acquisition = Completer<int>();
          acquisitions.add(acquisition);
          return acquisition.future;
        },
        stopSnowflake: () async => stops.add(1),
      );

      final first = observed(embedded.start(TorTransport.snowflake));
      await settle();
      final second = observed(embedded.start(TorTransport.snowflake));
      await settle();
      expect(acquisitions, hasLength(2));

      // The newer attempt acquires the shared proxy first; the abandoned one
      // answers late and must not take ownership back.
      acquisitions[1].complete(47002);
      await settle();
      acquisitions[0].complete(47002);
      await settle();

      final older = service(42004, transport: onion.TorTransport.snowflake);
      api.pending[1].complete(older);
      await expectLater(first, throwsA(isA<TorBackendException>()));
      await settle();

      expect(older.isStopped, isTrue);
      expect(
        stops,
        isEmpty,
        reason: 'the newer attempt still needs the shared proxy',
      );

      final active = service(42005, transport: onion.TorTransport.snowflake);
      api.pending[0].complete(active);
      expect(
        await second.timeout(guard),
        TorProxyEndpoint(host: '127.0.0.1', port: 42005),
      );

      await embedded.stop().timeout(guard);
      expect(
        stops,
        hasLength(1),
        reason: 'the proxy is released once its last owner stops',
      );
    },
  );

  test('T10 a superseded install whose bootstrap fails still tears its client down', () async {
    final embedded = backend();
    final gate = Completer<void>();

    final first = observed(embedded.start(TorTransport.direct));
    await settle();
    final installed = service(
      42006,
      bootstrapGate: gate,
      bootstrapFailure: const onion.TorFailure(
        kind: onion.TorFailureKind.bootstrap,
        logMessage: 'directory consensus lost',
      ),
    );
    api.pending.single.complete(installed);
    await settle();
    expect(installed.calls, contains('bootstrap'));

    // Superseded while its bootstrap is pending: the failure below never
    // reaches a generation check on the way out.
    final second = observed(embedded.start(TorTransport.direct));
    await settle();
    gate.complete();
    await expectLater(first, throwsA(isA<TorBackendException>()));
    await settle();

    expect(
      installed.isStopped,
      isTrue,
      reason: 'a failed install must close the client it already installed',
    );
    expect(
      api.starts,
      ['direct', 'direct'],
      reason:
          'the replacement must construct instead of adopting a client '
          'whose bootstrap failed',
    );

    final replacement = service(42007);
    api.pending.last.complete(replacement);
    expect(
      await second.timeout(guard),
      TorProxyEndpoint(host: '127.0.0.1', port: 42007),
    );
  });

  test(
    'T11 an install whose listener died still releases the Snowflake proxy',
    () async {
      final stops = <int>[];
      final embedded = backend(
        startSnowflake: () async => 47003,
        stopSnowflake: () async => stops.add(1),
      );

      final first = observed(embedded.start(TorTransport.snowflake));
      await settle();
      final broken = service(
        42008,
        transport: onion.TorTransport.snowflake,
        aliveAfterBootstrap: false,
      );
      api.pending.single.complete(broken);

      await expectLater(
        first,
        throwsA(
          isA<TorBackendException>().having(
            (error) => error.failure,
            'failure',
            isA<TorUnexpectedFailure>(),
          ),
        ),
      );
      await settle();

      expect(broken.isStopped, isTrue);
      expect(
        stops,
        hasLength(1),
        reason: 'the failed install must release the proxy exactly once',
      );
    },
  );
}

/// Captures the backend's own log lines, which are part of its contract here:
/// a failed start says why, and a superseded one is not reported as a failure.
final class _Logs {
  final List<String> config = <String>[];
  final List<String> fine = <String>[];
  final List<String> warning = <String>[];

  TorLogger get logger => TorLogger(
    configCallback: (message, {error, trace}) => config.add('$message'),
    fineCallback: (message, {error, trace}) => fine.add('$message'),
    warningCallback: (message, {error, trace}) => warning.add('$message'),
  );
}

/// The FRB side of `package:onion`, held open until a test releases it.
///
/// `initMock` swaps the whole bridge, so the real `OnionTorBackend` is exercised
/// against a native constructor whose reply the test controls.
final class _OnionApi implements OnionCoreApi {
  final List<String> starts = <String>[];
  final List<Completer<onion.TorService>> pending =
      <Completer<onion.TorService>>[];

  void reset() {
    starts.clear();
    pending.clear();
  }

  void failPending() {
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('native reply never arrived'));
      }
    }
  }

  @override
  Future<onion.TorService> crateApiClientTorServiceStartWithConnectTimeout({
    required String stateDir,
    required String cacheDir,
    required int socksPort,
    required onion.SocksPolicy policy,
    BigInt? connectTimeoutMs,
  }) => _hold('direct');

  @override
  Future<onion.TorService>
  crateApiClientTorServiceStartWithSnowflakeConnectTimeout({
    required String stateDir,
    required String cacheDir,
    required int socksPort,
    required int snowflakePort,
    required onion.SocksPolicy policy,
    BigInt? connectTimeoutMs,
  }) => _hold('snowflake');

  Future<onion.TorService> _hold(String transport) {
    starts.add(transport);
    final completer = Completer<onion.TorService>();
    pending.add(completer);
    return completer.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
    'these tests never call ${invocation.memberName}',
  );
}

/// A native service handle the test owns: no FFI, no listener, no clock.
final class _FakeService implements onion.TorService {
  _FakeService(
    this.port,
    this.transport, {
    this.bootstrapGate,
    this.bootstrapFailure,
    this.aliveAfterBootstrap = true,
  });

  final int port;
  final onion.TorTransport transport;

  /// Held open by a test that needs an install to stay mid-bootstrap.
  final Completer<void>? bootstrapGate;

  /// Thrown once the gate releases, as a bootstrap that fails on the device.
  final Object? bootstrapFailure;

  /// Whether the SOCKS listener survives bootstrap; false models one that dies.
  final bool aliveAfterBootstrap;
  final List<String> calls = <String>[];

  /// Arti reports `readyForTraffic` as soon as a listener exists.
  ///
  /// Broadcast, so closing it on [stop] does not wait for a listener: a handle
  /// the backend discards is never subscribed to.
  late final StreamController<onion.TorStatus> _statuses =
      StreamController<onion.TorStatus>.broadcast(
        onListen: () => scheduleMicrotask(_announceReady),
      );
  bool isStopped = false;

  @override
  Future<void> bootstrap() => bootstrapWithTimeout();

  @override
  Future<void> bootstrapWithTimeout({BigInt? timeoutMs}) async {
    calls.add('bootstrap');
    final gate = bootstrapGate;
    if (gate != null) await gate.future;
    final failure = bootstrapFailure;
    if (failure != null) throw failure;
  }

  @override
  Future<int> socksPort() async => port;

  @override
  Future<bool> proxyIsAlive() async => aliveAfterBootstrap && !isStopped;

  @override
  Future<void> setDormant({required bool dormant}) async {
    calls.add('setDormant');
  }

  @override
  Stream<onion.TorStatus> watchStatus() => _statuses.stream;

  @override
  Future<onion.TorStatus> status() async => onion.TorStatus(
    fraction: isStopped ? 0 : 1,
    readyForTraffic: !isStopped,
    stage: '',
    transport: transport,
  );

  @override
  Future<void> stop() async {
    isStopped = true;
    calls.add('stop');
    if (!_statuses.isClosed) await _statuses.close();
  }

  // Sessions are not part of this contract; a silent failure would hide a
  // changed call path, so an unexpected call is a test failure.
  @override
  Future<onion.TorSession> openSession({
    required int socksPort,
    required onion.SocksPolicy policy,
  }) => throw UnimplementedError('openSession is not used by these tests');

  @override
  Future<onion.TorSession> openSessionWithConnectTimeout({
    required int socksPort,
    required onion.SocksPolicy policy,
    BigInt? connectTimeoutMs,
  }) => throw UnimplementedError(
    'openSessionWithConnectTimeout is not used by these tests',
  );

  @override
  Future<int> probe({
    required String host,
    required int port,
    required int timeoutMs,
  }) => throw UnimplementedError('probe is not used by these tests');

  @override
  void dispose() {}

  @override
  bool get isDisposed => false;

  void _announceReady() {
    if (isStopped || _statuses.isClosed) return;
    _statuses.add(
      onion.TorStatus(
        fraction: 1,
        readyForTraffic: true,
        stage: '',
        transport: transport,
      ),
    );
  }
}

/// App-support and cache directories, without the platform channels.
final class _Paths extends PathProviderPlatform {
  _Paths(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getApplicationCachePath() async => root;
}
