import 'dart:async';

import 'package:preferences/preferences.dart';
import 'package:preferences/testing.dart';
import 'package:settings/setup.dart';
import 'package:settings/testing.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_tor/tor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, BitcoinUnit, NetworkEnv, RegtestProfile;

import '../../../support/preferences_database.dart';

class _Settings extends Mock implements Preferences {}

class _Embedded extends Mock implements EmbeddedTor {}

class _External extends Mock implements ExternalTor {}

class _Sessions extends Mock implements TorSessions {}

class _Tor extends Mock implements Tor {}

SettingsEntity _selected(
  Environment environment, {
  bool enabled = true,
  bool useProxy = true,
}) => SettingsEntity(
  environment: environment,
  bitcoinUnit: BitcoinUnit.btc,
  currencyCode: 'USD',
  isSuperuser: true,
  isDevModeEnabled: enabled,
  useTorProxy: useProxy,
  torProxyPort: 9151,
);

const _onion =
    'http://jvoev3472o6kq5cja7h622jogk6duperesp35st66y5coirxjbs6pwid.onion';
const _fixtureOnion = 'http://regtest.recoverbull.onion:3000';
const _defaultUrl =
    'http://5m7enm5y77tdgmaf3d5xuwa5c7fjma7v5ljtwxu4q5jtq6b5utspmpyd.onion';

const _explicit = {
  'BULL_REGTEST_ELECTRUM_BITCOIN': 'ssl://electrum.example:443',
  'BULL_REGTEST_ELECTRUM_LIQUID': 'ssl://electrum.example:8443',
  'BULL_REGTEST_ESPLORA_BITCOIN': 'https://esplora.example',
  'BULL_REGTEST_ESPLORA_LIQUID': 'https://liquid.example',
  'BULL_REGTEST_BOLTZ_API': 'https://boltz.example/v2',
  'BULL_REGTEST_BOLTZ_WS': 'wss://boltz.example/v2/ws',
  'BULL_REGTEST_RECOVERBULL': _onion,
};

final _explicitHttps = {..._explicit}
  ..['BULL_REGTEST_RECOVERBULL'] = 'https://keyserver.example';

TorReady _ready(TorProxyEndpoint endpoint) => TorReady(
  TorRoute(
    source: TorSource.external,
    endpoint: endpoint,
    evidence: TorReadinessEvidence.externalSocksHandshake,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(
    () =>
        registerFallbackValue(TorProxyEndpoint(host: '127.0.0.1', port: 9151)),
  );
  late _Settings settings;
  late _Embedded embedded;
  late _External external;
  late _Tor tor;
  late PreferencesDatabase database;
  late SettingsEntity selected;
  late Result<String?, RecoverBullFailure> login;
  late int loginReads;
  final adapters = <RecoverBullSettingsAdapter>[];
  setUp(() async {
    settings = _Settings();
    embedded = _Embedded();
    external = _External();
    tor = _Tor();
    database = await createPreferencesDatabase();
    selected = _selected(Environment.mainnet);
    login = const Ok('Basic login');
    loginReads = 0;
    when(settings.fetch).thenAnswer((_) async => Ok(selected));
    when(() => settings.environmentChangeStream).thenAnswer(
      (_) => const Stream<Result<Environment, PreferencesFailure>>.empty(),
    );
    when(() => tor.external).thenReturn(external);
    when(() => tor.embedded).thenReturn(embedded);
    when(() => embedded.ensureReady())
        .thenAnswer((_) async => const TorStopped(TorSource.embedded));
    when(() => external.verify(any())).thenAnswer(
      (call) async =>
          _ready(call.positionalArguments.single as TorProxyEndpoint),
    );
  });
  tearDown(() async {
    for (final adapter in adapters) {
      await adapter.close();
    }
    adapters.clear();
    await database.close();
  });
  RecoverBullSettingsAdapter adapter({
    String? regtestHost,
    Map<String, String>? regtestDefines,
  }) {
    final value = RecoverBullSettingsAdapter(
      settings,
      PreferencesTesting.fromDao(PreferencesDao(database)).recoverBull,
      embedded,
      tor,
      regtestLogin: () async {
        loginReads++;
        return login;
      },
      regtestProfileResolver: () => RegtestProfile.forNetwork(
        NetworkEnv.regtest,
        host: regtestHost ?? '',
        defines: regtestDefines ?? (regtestHost == null ? _explicit : const {}),
      ),
    );
    adapters.add(value);
    return value;
  }

  for (final environment in [Environment.mainnet, Environment.testnet]) {
    test(
      '$environment resolves its network and the shared default server',
      () async {
        selected = _selected(environment);
        final value = adapter();
        expect(
          await value.currentNetwork(),
          isA<Ok<BitcoinNetwork, RecoverBullFailure>>().having(
            (r) => r.value.name,
            'network',
            environment.name,
          ),
        );
        expect(value.configuredServer.toString(), _defaultUrl);
        expect(
          await value.readPermission(),
          isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>().having(
            (r) => r.value.server.toString(),
            'server',
            _defaultUrl,
          ),
        );
      },
    );
  }

  test(
    'one adapter follows mainnet to regtest to testnet without relaunch',
    () async {
      selected = _selected(Environment.mainnet);
      final value = adapter(regtestHost: 'stack.example');
      Future<BitcoinNetwork> network() async =>
          (await value.currentNetwork()
                  as Ok<BitcoinNetwork, RecoverBullFailure>)
              .value;
      expect(await network(), BitcoinNetwork.mainnet);

      selected = _selected(Environment.regtest);
      expect(await network(), BitcoinNetwork.regtest);
      final regtestConsent =
          await value.readPermission()
              as Ok<RecoverBullEndpointConsent, RecoverBullFailure>;
      expect(regtestConsent.value.server.toString(), _fixtureOnion);

      selected = _selected(Environment.testnet);
      expect(await network(), BitcoinNetwork.testnet);
      final testnetConsent =
          await value.readPermission()
              as Ok<RecoverBullEndpointConsent, RecoverBullFailure>;
      expect(testnetConsent.value.server.toString(), _defaultUrl);
    },
  );

  test('regtest requires superuser and developer mode', () async {
    selected = _selected(Environment.regtest, enabled: false);
    final value = adapter(regtestHost: 'stack.example');
    expect(
      await value.currentNetwork(),
      isA<Err<BitcoinNetwork, RecoverBullFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<VaultContextChangedFailure>(),
      ),
    );
    expect(
      await value.open(),
      isA<Err<RecoverBullRoute, RecoverBullFailure>>(),
    );
    verifyZeroInteractions(external);
    verifyZeroInteractions(embedded);
  });

  test('local regtest uses only the fixture SOCKS route', () async {
    selected = _selected(Environment.regtest);
    final value = adapter(regtestHost: 'stack.example');
    expect(
      await value.currentNetwork(),
      isA<Ok<BitcoinNetwork, RecoverBullFailure>>().having(
        (r) => r.value,
        'network',
        BitcoinNetwork.regtest,
      ),
    );
    final result = await value.open();
    expect(result, isA<Ok<RecoverBullRoute, RecoverBullFailure>>());
    final endpoint =
        verify(() => external.verify(captureAny())).captured.single
            as TorProxyEndpoint;
    expect(endpoint.host, 'stack.example');
    expect(endpoint.port, 59051);
    expect(value.snowflakeAvailable, isFalse);
    verifyZeroInteractions(embedded);
  });

  group('regtest login', () {
    setUp(() {
      final sessions = _Sessions();
      final endpoint = TorProxyEndpoint(host: '127.0.0.1', port: 9151);
      when(sessions.open).thenAnswer(
        (_) async => TorSession(endpoint, TorTransport.direct, () async {}),
      );
      when(() => embedded.sessions).thenReturn(sessions);
      when(() => embedded.ensureReady()).thenAnswer(
        (_) async => TorReady(
          TorRoute(
            source: TorSource.embedded,
            endpoint: endpoint,
            evidence: TorReadinessEvidence.embeddedBootstrap,
          ),
        ),
      );
    });

    Future<RecoverBullRoute> open(RecoverBullSettingsAdapter value) async =>
        switch (await value.open()) {
          Ok(:final value) => value,
          Err(:final failure) => fail('open failed: $failure'),
        };

    test('goes to the built-in key server only', () async {
      selected = _selected(Environment.regtest, useProxy: false);
      final authorization = (await open(adapter(regtestDefines: const {})))
          .authorization;
      expect(authorization?.header, 'Basic login');
      expect(
        authorization?.server,
        RegtestProfile.forRegtest(host: '', defines: const {}).recoverBull,
      );
      loginReads = 0;

      expect((await open(adapter())).authorization, isNull);
      for (final other in [Environment.mainnet, Environment.testnet]) {
        selected = _selected(other, useProxy: false);
        expect(
          (await open(adapter(regtestDefines: const {}))).authorization,
          isNull,
        );
      }
      expect(loginReads, 0);
    });

    test('is optional, but an unreadable one opens no route', () async {
      selected = _selected(Environment.regtest, useProxy: false);
      login = const Ok(null);
      final value = adapter(regtestDefines: const {});
      expect((await open(value)).authorization, isNull);

      login = const Err(VaultStorageFailure());
      expect(
        await value.open(),
        isA<Err<RecoverBullRoute, RecoverBullFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<VaultStorageFailure>(),
        ),
      );
      verify(() => embedded.ensureReady()).called(1);
    });
  });

  group('explicit regtest key server', () {
    test('reaches its onion service over the embedded Tor route', () async {
      selected = _selected(Environment.regtest, useProxy: false);
      when(() => embedded.mode).thenReturn(TorTransportMode.automatic);
      const states = Stream<TorConnectionState>.empty();
      when(() => embedded.states).thenAnswer((_) => states);
      final value = adapter(regtestDefines: _explicit);
      final consent =
          await value.readPermission()
              as Ok<RecoverBullEndpointConsent, RecoverBullFailure>;
      expect(consent.value.server.toString(), _onion);
      expect(value.snowflakeAvailable, isTrue);
      expect(value.watch().isBroadcast, isFalse);
      // The embedded engine reports stopped here: the route fails on it,
      // without ever trying an external proxy.
      expect(
        await value.open(),
        isA<Err<RecoverBullRoute, RecoverBullFailure>>(),
      );
      verify(() => embedded.ensureReady()).called(1);
      verifyNever(() => external.verify(any()));
    });

    test(
      'explicit HTTPS uses embedded Tor despite the loopback preference',
      () async {
        selected = _selected(Environment.regtest);
        final value = adapter(regtestDefines: _explicitHttps);
        expect(
          await value.readPermission(),
          isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>()
              .having(
                (r) => r.value.server.toString(),
                'server',
                'https://keyserver.example',
              )
              .having(
                (r) => r.value.network,
                'network',
                BitcoinNetwork.regtest,
              ),
        );
        expect(
          await value.open(),
          isA<Err<RecoverBullRoute, RecoverBullFailure>>(),
        );
        verify(() => embedded.ensureReady()).called(1);
        verifyNever(() => external.verify(any()));
      },
    );

    test(
      'an explicit onion uses embedded Tor even with a local host',
      () async {
        selected = _selected(Environment.regtest);
        when(() => embedded.mode).thenReturn(TorTransportMode.automatic);
        final value = adapter(
          regtestHost: 'stack.example',
          regtestDefines: const {'BULL_REGTEST_RECOVERBULL': _onion},
        );
        expect(
          await value.readPermission(),
          isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>().having(
            (result) => result.value.server.toString(),
            'server',
            _onion,
          ),
        );
        expect(value.snowflakeAvailable, isTrue);
        expect(
          await value.open(),
          isA<Err<RecoverBullRoute, RecoverBullFailure>>(),
        );
        verify(() => embedded.ensureReady()).called(1);
        verifyNever(() => external.verify(any()));
      },
    );

    test('keeps the regtest permission keyed by its onion', () async {
      selected = _selected(Environment.regtest);
      await database.customStatement(
        'INSERT INTO recoverbull_permission_overrides '
        '(server_url, is_permission_granted) VALUES (?, 1)',
        [_onion],
      );
      final value = adapter(regtestDefines: _explicit);
      expect(
        await value.readPermission(),
        isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>().having(
          (r) => r.value.granted,
          'consent',
          true,
        ),
      );
      expect(
        await value.currentNetwork(),
        isA<Ok<BitcoinNetwork, RecoverBullFailure>>().having(
          (r) => r.value,
          'network',
          BitcoinNetwork.regtest,
        ),
      );
    });
  });

  test('consent is keyed by the effective server URL', () async {
    selected = _selected(Environment.regtest);
    await database.customStatement(
      'INSERT INTO recoverbull_permission_overrides '
      '(server_url, is_permission_granted) VALUES (?, 1)',
      [_fixtureOnion],
    );
    final value = adapter(regtestHost: 'stack.example');
    expect(
      await value.readPermission(),
      isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>().having(
        (r) => r.value.granted,
        'consent',
        true,
      ),
    );
    // A different network resolving another server never reuses that consent.
    selected = _selected(Environment.mainnet);
    expect(
      await value.readPermission(),
      isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>().having(
        (r) => r.value.granted,
        'consent',
        isFalse,
      ),
    );
  });

  test('an explicit regtest server does not inherit mainnet consent', () async {
    // A mainnet decision on the shared default server never follows the
    // developer onto the regtest profile's own server.
    selected = _selected(Environment.mainnet);
    final value = adapter();
    expect(
      await value.savePermission(Uri.parse(_defaultUrl), true),
      isA<Ok<void, RecoverBullFailure>>(),
    );
    expect(
      await value.readPermission(),
      isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>().having(
        (r) => r.value.granted,
        'mainnet consent',
        isTrue,
      ),
    );

    // The configured server starts without a decision of its own.
    selected = _selected(Environment.regtest, useProxy: false);
    expect(
      await value.readPermission(),
      isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>()
          .having(
            (r) => r.value.server.toString(),
            'explicit regtest server',
            _onion,
          )
          .having((r) => r.value.granted, 'no inherited consent', isFalse),
    );
    expect(
      await value.open(),
      isA<Err<RecoverBullRoute, RecoverBullFailure>>(),
    );
    verify(() => embedded.ensureReady()).called(1);
    verifyNever(() => external.verify(any()));
  });

  test(
    'a delayed consent for the server we left never reaches the new one',
    () async {
      selected = _selected(Environment.mainnet);
      final value = adapter(regtestHost: 'stack.example');
      final mainnet = await value.readPermission();
      expect(
        mainnet,
        isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>().having(
          (r) => r.value.server.toString(),
          'mainnet server',
          _defaultUrl,
        ),
      );
      final left =
          (mainnet as Ok<RecoverBullEndpointConsent, RecoverBullFailure>)
              .value
              .server;

      // The same adapter resolves regtest's own server; no consent is
      // inherited from the network it left.
      selected = _selected(Environment.regtest);
      final regtest = await value.readPermission();
      expect(
        regtest,
        isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>()
            .having(
              (r) => r.value.server.toString(),
              'regtest server',
              _fixtureOnion,
            )
            .having((r) => r.value.granted, 'regtest consent', isFalse),
      );
      final now =
          (regtest as Ok<RecoverBullEndpointConsent, RecoverBullFailure>)
              .value
              .server;

      expect(
        await value.savePermission(left, true),
        isA<Err<void, RecoverBullFailure>>().having(
          (r) => r.failure,
          'stale callback',
          isA<VaultContextChangedFailure>(),
        ),
      );
      expect(
        await database
            .customSelect(
              'SELECT server_url FROM recoverbull_permission_overrides',
            )
            .get(),
        isEmpty,
        reason: 'the stale server never gained consent',
      );

      // The owner row must agree with the active network before it records.
      await database.customStatement(
        "UPDATE settings SET environment = 'regtest', is_superuser = 1, "
        'is_dev_mode_enabled = 1 WHERE id = 1',
      );
      expect(
        await value.savePermission(now, true),
        isA<Ok<void, RecoverBullFailure>>(),
      );
      expect(
        await value.readPermission(),
        isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>().having(
          (r) => r.value.granted,
          'regtest consent',
          isTrue,
        ),
      );
      // Back on mainnet the frozen default server still has no decision.
      selected = _selected(Environment.mainnet);
      expect(
        await value.readPermission(),
        isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>().having(
          (r) => r.value.granted,
          'mainnet consent',
          isFalse,
        ),
      );
    },
  );

  test('saving consent for a stale server refuses', () async {
    selected = _selected(Environment.mainnet);
    final value = adapter();
    expect(
      await value.savePermission(Uri.parse('http://other.onion'), true),
      isA<Err<void, RecoverBullFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<VaultContextChangedFailure>(),
      ),
    );
  });

  test('route observation publishes the verified external state', () async {
    selected = _selected(Environment.regtest);
    final value = adapter(regtestHost: 'stack.example');
    final states = <TorConnectionState>[];
    final subscription = value.watch().listen(states.add);
    await pumpEventQueue();
    await value.open();
    await pumpEventQueue();
    expect(states.whereType<TorReady>(), hasLength(1));
    await subscription.cancel();
    verifyZeroInteractions(embedded);
  });

  group('watch follows the resolved endpoint', () {
    TorReady embeddedReady() => TorReady(
      TorRoute(
        source: TorSource.embedded,
        endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9050),
        evidence: TorReadinessEvidence.embeddedBootstrap,
      ),
    );

    StreamController<TorConnectionState> engineStates() {
      final controller = StreamController<TorConnectionState>.broadcast();
      addTearDown(controller.close);
      return controller;
    }

    StreamController<Result<Environment, PreferencesFailure>>
    environmentChanges() {
      final controller =
          StreamController<Result<Environment, PreferencesFailure>>.broadcast();
      addTearDown(controller.close);
      return controller;
    }

    for (final environment in [
      Environment.mainnet,
      Environment.testnet,
      Environment.regtest,
    ]) {
      test(
        '$environment configured proxy ignores unrelated embedded observations',
        () async {
          selected = _selected(environment);
          final engine = engineStates();
          when(() => embedded.states).thenAnswer((_) => engine.stream);
          when(() => embedded.mode).thenReturn(TorTransportMode.automatic);
          final pending = Completer<TorConnectionState>();
          when(() => external.verify(any())).thenAnswer((_) => pending.future);
          final isRegtest = environment == Environment.regtest;
          final value = adapter(
            regtestHost: isRegtest ? 'stack.example' : null,
          );
          final states = <TorConnectionState>[];
          final subscription = value.watch().listen(states.add);
          addTearDown(subscription.cancel);
          await pumpEventQueue();
          final attempt = value.open();
          await pumpEventQueue();
          engine
            ..add(const TorConnecting(source: .embedded, transport: .snowflake))
            ..add(
              const TorUnavailable(
                source: .embedded,
                failure: TorStorageFailure(),
              ),
            );
          await pumpEventQueue();
          pending.complete(
            _ready(
              isRegtest
                  ? TorProxyEndpoint(host: 'stack.example', port: 59051)
                  : TorProxyEndpoint(host: '127.0.0.1', port: 9151),
            ),
          );
          expect(
            await attempt,
            isA<Ok<RecoverBullRoute, RecoverBullFailure>>(),
          );
          await pumpEventQueue();

          expect(states.map((state) => state.source), [
            null,
            TorSource.external,
            TorSource.external,
          ]);
          expect(states[1], isA<TorConnecting>());
          expect(states.last, isA<TorReady>());
          expect(value.snowflakeAvailable, isFalse);
          verifyNever(() => embedded.states);
        },
      );
    }

    for (final mode in TorTransportMode.values) {
      test(
        'embedded $mode still relays its engine when no proxy is configured',
        () async {
          selected = _selected(Environment.regtest, useProxy: false);
          final engine = engineStates();
          when(() => embedded.states).thenAnswer((_) => engine.stream);
          when(() => embedded.mode).thenReturn(mode);
          final value = adapter(regtestDefines: _explicit);
          final states = <TorConnectionState>[];
          final subscription = value.watch().listen(states.add);
          addTearDown(subscription.cancel);
          await pumpEventQueue();
          const state = TorConnecting(source: .embedded, transport: .snowflake);
          engine.add(state);
          await pumpEventQueue();
          expect(states, [same(state)]);
          expect(value.snowflakeAvailable, mode == TorTransportMode.automatic);
          verifyNever(() => external.verify(any()));
        },
      );
    }

    test(
      'production to local regtest leaves the engine readiness behind',
      () async {
        selected = _selected(Environment.mainnet, useProxy: false);
        final engine = engineStates();
        when(() => embedded.states).thenAnswer((_) => engine.stream);
        final environment = environmentChanges();
        when(() => settings.environmentChangeStream)
            .thenAnswer((_) => environment.stream);

        final value = adapter(regtestHost: 'stack.example');
        final states = <TorConnectionState>[];
        final subscription = value.watch().listen(states.add);
        addTearDown(subscription.cancel);
        await pumpEventQueue();

        final engineReady = embeddedReady();
        engine.add(engineReady);
        await pumpEventQueue();
        expect(states, [same(engineReady)], reason: 'production watches Tor');

        selected = _selected(Environment.regtest);
        environment.add(const Ok(Environment.regtest));
        await pumpEventQueue();

        // The local endpoint has its own transport, which is not ready yet:
        // the engine's readiness never describes it.
        expect(
          states.last,
          isA<TorUninitialized>(),
          reason: 'the local endpoint starts from its own state',
        );
        states.clear();
        engine.add(embeddedReady());
        await pumpEventQueue();
        expect(states, isEmpty, reason: 'the engine is no longer watched');
        verifyNever(() => embedded.ensureReady());
        verifyNever(() => embedded.sessions);
        verifyNever(() => external.verify(any()));
      },
    );

    test('local regtest to a refused endpoint drops its readiness', () async {
      selected = _selected(Environment.regtest);
      final engine = engineStates();
      when(() => embedded.states).thenAnswer((_) => engine.stream);
      final environment = environmentChanges();
      when(() => settings.environmentChangeStream)
          .thenAnswer((_) => environment.stream);

      final value = adapter(regtestHost: 'stack.example');
      final states = <TorConnectionState>[];
      final subscription = value.watch().listen(states.add);
      addTearDown(subscription.cancel);
      await pumpEventQueue();
      expect(states.single, isA<TorUninitialized>());

      // Only the flow's own acquisition announces readiness.
      expect(
        await value.open(),
        isA<Ok<RecoverBullRoute, RecoverBullFailure>>(),
      );
      await pumpEventQueue();
      expect(states.whereType<TorReady>(), hasLength(1));

      // Regtest without developer mode no longer resolves an endpoint: the
      // verified local route is no longer the one the user is on.
      selected = _selected(Environment.regtest, enabled: false);
      environment.add(const Ok(Environment.regtest));
      await pumpEventQueue();

      expect(
        states.last,
        isA<TorUninitialized>(),
        reason: 'a refused endpoint never keeps the previous readiness',
      );
      expect(states.whereType<TorReady>(), hasLength(1));
      verify(() => external.verify(any())).called(1);
      verifyNever(() => embedded.ensureReady());
      verifyNever(() => embedded.sessions);
    });

    test('local regtest to production watches the engine again', () async {
      selected = _selected(Environment.regtest);
      final engine = engineStates();
      when(() => embedded.states).thenAnswer((_) => engine.stream);
      final environment = environmentChanges();
      when(() => settings.environmentChangeStream)
          .thenAnswer((_) => environment.stream);

      final value = adapter(regtestHost: 'stack.example');
      final states = <TorConnectionState>[];
      final subscription = value.watch().listen(states.add);
      addTearDown(subscription.cancel);
      await pumpEventQueue();
      expect(states.single, isA<TorUninitialized>());
      expect(
        await value.open(),
        isA<Ok<RecoverBullRoute, RecoverBullFailure>>(),
      );
      await pumpEventQueue();
      expect(states.whereType<TorReady>(), hasLength(1), reason: 'local ready');
      states.clear();

      selected = _selected(Environment.testnet, useProxy: false);
      environment.add(const Ok(Environment.testnet));
      await pumpEventQueue();

      // The local route's readiness never describes the shared engine.
      expect(states.whereType<TorReady>(), isEmpty);
      final engineReady = embeddedReady();
      engine.add(engineReady);
      await pumpEventQueue();
      expect(states, [
        isA<TorUninitialized>(),
        same(engineReady),
      ], reason: 'production watches Tor again');
      verify(() => external.verify(any())).called(1);
      verifyNever(() => embedded.ensureReady());
      verifyNever(() => embedded.sessions);
    });

    test(
      'retry reselects the proxy after a preference change on the same network',
      () async {
        selected = _selected(Environment.mainnet, useProxy: false);
        final engine = engineStates();
        when(() => embedded.states).thenAnswer((_) => engine.stream);
        final value = adapter();
        final states = <TorConnectionState>[];
        final subscription = value.watch().listen(states.add);
        addTearDown(subscription.cancel);
        await pumpEventQueue();
        engine.add(embeddedReady());
        await pumpEventQueue();
        expect(states.single.source, TorSource.embedded);

        selected = _selected(Environment.mainnet);
        expect(
          await value.open(),
          isA<Ok<RecoverBullRoute, RecoverBullFailure>>(),
        );
        engine.add(embeddedReady());
        await pumpEventQueue();
        expect(states.skip(1).map((state) => state.source), [
          null,
          TorSource.external,
          TorSource.external,
        ]);
      },
    );
  });

  for (final production in [Environment.mainnet, Environment.testnet]) {
    for (final stage in [
      'external',
      'bootstrap',
      'session',
      'session settings failure',
    ]) {
      test('late $production refuses regtest after $stage await', () async {
        selected = _selected(production, useProxy: stage == 'external');
        final pendingReady = Completer<TorConnectionState>();
        final pendingSession = Completer<TorSession>();
        final sessions = _Sessions();
        var sessionCloses = 0;
        final endpoint = TorProxyEndpoint(host: '127.0.0.1', port: 12345);
        final session = TorSession(endpoint, TorTransport.direct, () async {
          sessionCloses += 1;
        });
        final embeddedReady = TorReady(
          TorRoute(
            source: TorSource.embedded,
            endpoint: endpoint,
            evidence: TorReadinessEvidence.embeddedBootstrap,
            transport: TorTransport.direct,
          ),
        );
        when(() => embedded.sessions).thenReturn(sessions);
        when(sessions.open).thenAnswer((_) async => session);
        if (stage == 'external') {
          when(() => external.verify(any()))
              .thenAnswer((_) => pendingReady.future);
        } else if (stage == 'bootstrap') {
          when(embedded.ensureReady).thenAnswer((_) => pendingReady.future);
        } else {
          when(embedded.ensureReady).thenAnswer((_) async => embeddedReady);
          when(sessions.open).thenAnswer((_) => pendingSession.future);
        }
        final result = adapter(regtestHost: 'stack.example').open();
        await pumpEventQueue();
        selected = _selected(Environment.regtest);
        if (stage.startsWith('session')) {
          if (stage == 'session settings failure') {
            when(settings.fetch).thenThrow(Exception('Settings unavailable'));
          }
          pendingSession.complete(session);
        } else {
          pendingReady.complete(
            stage == 'external' ? _ready(endpoint) : embeddedReady,
          );
        }
        expect(
          await result,
          isA<Err<RecoverBullRoute, RecoverBullFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<VaultContextChangedFailure>(),
          ),
        );
        if (stage.startsWith('session')) {
          verify(sessions.open).called(1);
          expect(sessionCloses, 1);
        } else {
          verifyNever(sessions.open);
          expect(sessionCloses, 0);
        }
      });
    }
  }

  test(
    'an authorization change during verification refuses the route',
    () async {
      selected = _selected(Environment.regtest);
      final pending = Completer<TorConnectionState>();
      when(() => external.verify(any())).thenAnswer((_) => pending.future);
      final result = adapter(regtestHost: 'stack.example').open();
      await pumpEventQueue();
      selected = _selected(Environment.regtest, enabled: false);
      pending.complete(
        _ready(TorProxyEndpoint(host: 'stack.example', port: 59051)),
      );
      expect(
        await result,
        isA<Err<RecoverBullRoute, RecoverBullFailure>>().having(
          (r) => r.failure,
          'failure',
          isA<VaultContextChangedFailure>(),
        ),
      );
      verifyZeroInteractions(embedded);
    },
  );

  test('production uses the configured external route', () async {
    selected = _selected(Environment.mainnet);
    final value = adapter();
    expect(
      await PreferencesTesting.fromDao(PreferencesDao(database)).recoverBull
          .setPermission(
            true,
            server: Uri.parse(_defaultUrl),
            environment: Environment.mainnet,
          ),
      isA<Ok<void, PreferencesFailure>>(),
    );
    expect(
      await value.readPermission(),
      isA<Ok<RecoverBullEndpointConsent, RecoverBullFailure>>().having(
        (r) => r.value.granted,
        'permission',
        true,
      ),
    );
    expect(await value.open(), isA<Ok<RecoverBullRoute, RecoverBullFailure>>());
    final endpoint =
        verify(() => external.verify(captureAny())).captured.single
            as TorProxyEndpoint;
    expect(endpoint.host, '127.0.0.1');
    expect(endpoint.port, 9151);
    verifyZeroInteractions(embedded);
  });

  for (final environment in Environment.values) {
    test('$environment composition registers the one adapter', () async {
      selected = _selected(environment);
      final services = GetIt.asNewInstance();
      services.registerSingleton<Preferences>(settings);
      services.registerSingleton<RecoverBullPreferences>(
        PreferencesTesting.fromDao(PreferencesDao(database)).recoverBull,
      );
      services.registerSingleton<Tor>(tor);
      await SettingsRecoverBullBindings.setup(
        services,
        regtestProfileResolver: () => RegtestProfile.forNetwork(
          NetworkEnv.regtest,
          host: 'stack.example',
          defines: const {},
        ),
      );
      expect(
        identical(
          services<RecoverBullRoutePort>(),
          services<RecoverBullEnvironmentPort>(),
        ),
        isTrue,
      );
      expect(
        identical(
          services<RecoverBullRoutePort>(),
          services<RecoverBullPermissionPort>(),
        ),
        isTrue,
      );
      expect(
        await services<RecoverBullEnvironmentPort>().currentNetwork(),
        isA<Ok<BitcoinNetwork, RecoverBullFailure>>().having(
          (r) => r.value.name,
          'network',
          environment.name,
        ),
      );
      await services.reset();
    });
  }
}
