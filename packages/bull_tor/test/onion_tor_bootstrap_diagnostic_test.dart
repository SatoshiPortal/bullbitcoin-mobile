import 'dart:async';
import 'dart:io';

import 'package:bull_tor/src/data/onion_tor_backend.dart';
import 'package:bull_tor/src/data/tor_logger.dart';
import 'package:bull_tor/src/data/tor_repository_impl.dart';
import 'package:bull_tor/src/domain/entities/tor_connection_state.dart';
import 'package:bull_tor/src/domain/entities/tor_transport.dart';
import 'package:bull_tor/src/domain/tor_failure.dart';
import 'package:bull_tor/src/domain/tor_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onion/testing.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:rust_bindings/onion.dart' as onion;

/// A bootstrap failure that follows a blocking diagnostic keeps that
/// diagnostic (#snowflake-filtered).
///
/// arti reports the blockage that explains a stall and then fails the
/// bootstrap. The repository decides from `TorBootstrapFailure.diagnostic`
/// whether a direct attempt on a filtered network is worth retrying through
/// Snowflake, and the settings card shows the same diagnostic. Unwinding the
/// failed attempt clears the backend's copy, so mapping the failure without
/// preserving it makes a censored network look like an ordinary Tor failure:
/// automatic mode never falls back, and the user reads a generic message.
void main() {
  const guard = Duration(seconds: 2);

  late _Api api;
  late PathProviderPlatform previousPaths;
  late Directory scratch;
  late _Logs logs;
  late List<OnionTorBackend> backends;
  late List<TorRepository> repositories;

  Future<T> observed<T>(Future<T> future) {
    future.then<void>((_) {}, onError: (Object error, StackTrace stack) {});
    return future;
  }

  Future<void> settle([int milliseconds = 50]) =>
      Future<void>.delayed(Duration(milliseconds: milliseconds));

  OnionTorBackend backend() {
    final created = OnionTorBackend(
      logs.logger,
      wait: (_) async {},
      // The host has no IPtProxy: the proxy lease is driven by the test.
      startSnowflake: () async => 7,
      stopSnowflake: () async {},
    );
    backends.add(created);
    return created;
  }

  setUpAll(() {
    api = _Api();
    onion.OnionCore.initMock(api: api);
  });

  tearDownAll(onion.OnionCore.dispose);

  setUp(() {
    previousPaths = PathProviderPlatform.instance;
    scratch = Directory.systemTemp.createTempSync('bull_tor_diagnostic_');
    PathProviderPlatform.instance = _Paths(scratch.path);
    logs = _Logs();
    backends = <OnionTorBackend>[];
    repositories = <TorRepository>[];
    api.reset();
  });

  tearDown(() async {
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
    PathProviderPlatform.instance = previousPaths;
    if (scratch.existsSync()) scratch.deleteSync(recursive: true);
  });

  test('B1 a failed bootstrap keeps the blocking diagnostic', () async {
    api.next = _BlindService(
      blockage: const onion.Blockage(
        kind: onion.BlockageKind.filtering,
        message: 'stuck at 0%: connecting to the Tor network',
      ),
      failure: const onion.TorFailure(
        kind: onion.TorFailureKind.bootstrap,
        logMessage: 'no usable directory',
      ),
    );
    final embedded = backend();

    await expectLater(
      embedded.start(TorTransport.direct).timeout(guard),
      throwsA(
        isA<TorBackendException>().having(
          (error) => error.failure,
          'failure',
          isA<TorBootstrapFailure>().having(
            (failure) => failure.diagnostic,
            'diagnostic',
            TorDiagnostic.filtering,
          ),
        ),
      ),
      reason: 'the diagnostic decides the fallback and what the user is told',
    );
  });

  test('B2 automatic mode tries Snowflake after a filtered direct '
      'bootstrap', () async {
    api.next = _BlindService(
      blockage: const onion.Blockage(
        kind: onion.BlockageKind.filtering,
        message: 'stuck at 0%: connecting to the Tor network',
      ),
      failure: const onion.TorFailure(
        kind: onion.TorFailureKind.bootstrap,
        logMessage: 'no usable directory',
      ),
    );
    final embedded = backend();
    final repository = TorRepositoryImpl(embedded);
    repositories.add(repository);

    observed(repository.ensureReady());
    await settle(400);

    expect(api.starts, [
      'direct',
      'snowflake',
    ], reason: 'a filtered direct attempt must hand over to Snowflake');
    expect(
      repository.current,
      isA<TorConnecting>().having(
        (state) => state.transport,
        'transport',
        TorTransport.snowflake,
      ),
      reason: 'the wallet must follow the attempt that is still running',
    );
    expect(
      logs.fine,
      contains('Embedded Tor Snowflake proxy listening on port 7'),
      reason: 'an exported log must show whether the proxy started at all',
    );
  });
}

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

/// The FRB side of `package:onion`, driven by the test.
final class _Api implements OnionCoreApi {
  final List<String> starts = <String>[];
  final List<Completer<onion.TorService>> pending =
      <Completer<onion.TorService>>[];

  /// Handle for the next construction; further constructions stay pending, so
  /// a test can watch a fallback begin without giving it a client.
  onion.TorService? next;

  void reset() {
    starts.clear();
    pending.clear();
    next = null;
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
    final ready = next;
    if (ready != null) {
      next = null;
      return Future<onion.TorService>.value(ready);
    }
    final completer = Completer<onion.TorService>();
    pending.add(completer);
    return completer.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
    'these tests never call ${invocation.memberName}',
  );
}

/// A native client that reports a blockage and then fails its bootstrap.
final class _BlindService implements onion.TorService {
  _BlindService({this.blockage, this.failure}) {
    final reported = blockage;
    if (reported != null) {
      // Buffered, so the backend reads it before the bootstrap it fails.
      _statuses.add(
        onion.TorStatus(
          fraction: 0.35,
          readyForTraffic: false,
          blockage: reported,
          stage: '',
          transport: onion.TorTransport.direct,
        ),
      );
    }
  }

  final onion.Blockage? blockage;
  final Object? failure;

  final StreamController<onion.TorStatus> _statuses =
      StreamController<onion.TorStatus>();
  bool isStopped = false;

  @override
  Future<void> bootstrap() => bootstrapWithTimeout();

  @override
  Future<void> bootstrapWithTimeout({BigInt? timeoutMs}) async {
    final thrown = failure;
    if (thrown != null) throw thrown;
  }

  @override
  Future<int> socksPort() async => 42001;

  @override
  Future<bool> proxyIsAlive() async => !isStopped;

  @override
  Future<void> setDormant({required bool dormant}) async {}

  @override
  Stream<onion.TorStatus> watchStatus() => _statuses.stream;

  @override
  Future<onion.TorStatus> status() async => onion.TorStatus(
    fraction: isStopped ? 0 : 0.35,
    readyForTraffic: false,
    blockage: isStopped ? null : blockage,
    stage: '',
    transport: onion.TorTransport.direct,
  );

  @override
  Future<void> stop() async {
    isStopped = true;
    if (!_statuses.isClosed) await _statuses.close();
  }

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
