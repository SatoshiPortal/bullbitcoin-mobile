import 'package:apocalypse/apocalypse.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:bull_tor/tor.dart' hide TorTransportMode;
import 'package:electrum/electrum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mempool/mempool.dart';
import 'package:mocktail/mocktail.dart';
import 'package:network/network.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:silent/silent.dart';

final class _Preferences extends Mock implements Preferences {}

final class _Tor extends Mock implements Tor {}

final class _EmbeddedTor extends Mock implements EmbeddedTor {}

final class _Electrum extends Mock implements Electrum {}

final class _ElectrumServers extends Mock implements ElectrumServers {}

final class _ElectrumOptions extends Mock implements ElectrumServerOptions {}

final class _Mempool extends Mock implements Mempool {}

final class _MempoolServers extends Mock implements MempoolServerSettings {}

final class _MempoolServerFallback extends Fake implements MempoolServer {}

final class _Inventory extends Mock implements WalletInventory {}

final class _Silent extends Mock implements Silent {}

final class _Apocalypse extends Mock implements Apocalypse {}

final class _Logger extends Mock implements Logger {}

const _mode = TorTransportMode.snowflake;
const _electrumNetwork = ElectrumServerNetwork.bitcoinTestnet;
const _electrumUrl = 'electrum.example:50002';
const _mempoolHost = 'mempool.example';
const _foreignDetail = 'https://user:dummy-password@mempool.example';

void main() {
  late _Preferences preferences;
  late _EmbeddedTor embeddedTor;
  late _ElectrumServers electrumServers;
  late _ElectrumOptions electrumOptions;
  late _MempoolServers mempoolServers;
  late _Logger logger;
  late NetworkPrivacy privacy;

  setUpAll(() {
    registerFallbackValue(_MempoolServerFallback());
    registerFallbackValue(
      const ElectrumOptions(
        stopGap: 20,
        timeout: 5,
        retry: 1,
        validateDomain: false,
        network: _electrumNetwork,
      ),
    );
  });

  setUp(() {
    preferences = _Preferences();
    when(preferences.readActiveEnvironment)
        .thenAnswer((_) async => const Ok(Environment.testnet));

    final tor = _Tor();
    embeddedTor = _EmbeddedTor();
    when(() => tor.embedded).thenReturn(embeddedTor);

    final electrum = _Electrum();
    electrumServers = _ElectrumServers();
    electrumOptions = _ElectrumOptions();
    when(() => electrum.servers).thenReturn(electrumServers);
    when(() => electrumServers.options).thenReturn(electrumOptions);

    final mempool = _Mempool();
    mempoolServers = _MempoolServers();
    when(() => mempool.servers).thenReturn(mempoolServers);

    final previousLogger = log;
    logger = _Logger();
    log = logger;
    addTearDown(() => log = previousLogger);

    final services = GetIt.asNewInstance();
    addTearDown(services.reset);
    services.registerSingleton<Tor>(tor);
    services.registerSingleton<Electrum>(electrum);
    services.registerSingleton<Mempool>(mempool);
    NetworkFeature.mount(
      services: services,
      preferences: preferences,
      inventory: _Inventory(),
      readBackup: (_) async => const Ok(null),
      silent: _Silent(),
      apocalypse: _Apocalypse(),
    );
    privacy = services<NetworkPrivacy>();
    expect(services<NetworkPrivacy>(), same(privacy));
  });

  void expectSafeFailure(
    Result<void, NetworkPrivacyFailure> result,
    NetworkPrivacyFailure expected,
  ) {
    expect(
      result,
      isA<Err<void, NetworkPrivacyFailure>>().having(
        (result) => result.failure,
        'mapped failure',
        same(expected),
      ),
    );
    verify(
      () => logger.warning(
        'Network privacy update failed: ${expected.runtimeType}',
      ),
    ).called(1);
    verifyNoMoreInteractions(logger);
  }

  void electrumSettings(ElectrumServerNetwork network) {
    when(() => electrumServers.fetch(network: network)).thenAnswer(
      (_) async => Ok([
        ElectrumEndpoint(
          url: 'older.example:50002',
          network: network,
          isCustom: true,
          priority: 4,
        ),
      ]),
    );
    when(() => electrumOptions.fetch(network: network)).thenAnswer(
      (_) async => Ok(
        ElectrumOptions(
          stopGap: 20,
          timeout: 5,
          retry: 1,
          validateDomain: true,
          network: network,
        ),
      ),
    );
  }

  test('persists the Tor mode before applying it to embedded Tor', () async {
    when(() => preferences.setTorTransportMode(_mode))
        .thenAnswer((_) async => const Ok(null));
    when(() => embeddedTor.setMode(_mode)).thenAnswer(
      (_) async => TorReady(
        TorRoute(
          source: TorSource.embedded,
          endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 41001),
          evidence: TorReadinessEvidence.embeddedBootstrap,
          transport: TorTransport.snowflake,
        ),
      ),
    );

    expect(await privacy.setTorTransport(_mode), isA<Ok>());
    verifyInOrder([
      () => preferences.setTorTransportMode(_mode),
      () => embeddedTor.setMode(_mode),
    ]);
  });

  test('refuses to apply a Tor mode that could not be persisted', () async {
    when(() => preferences.setTorTransportMode(_mode)).thenAnswer(
      (_) async => const Err(PreferencesWriteFailure(_foreignDetail)),
    );

    expectSafeFailure(
      await privacy.setTorTransport(_mode),
      const NetworkPrivacyTorFailure(),
    );
    verifyNever(() => embeddedTor.setMode(_mode));
  });

  test('maps unavailable embedded Tor without exposing its details', () async {
    when(() => preferences.setTorTransportMode(_mode))
        .thenAnswer((_) async => const Ok(null));
    when(() => embeddedTor.setMode(_mode)).thenAnswer(
      (_) async => const TorUnavailable(
        source: TorSource.embedded,
        failure: TorBootstrapFailure(_foreignDetail),
      ),
    );

    expectSafeFailure(
      await privacy.setTorTransport(_mode),
      const NetworkPrivacyTorFailure(),
    );
  });

  for (final (environment, network) in [
    (Environment.testnet, ElectrumServerNetwork.bitcoinTestnet),
    (Environment.regtest, ElectrumServerNetwork.bitcoinRegtest),
  ]) {
    test('wizard adds Electrum without relaxing TLS on $environment', () async {
      when(preferences.readActiveEnvironment)
          .thenAnswer((_) async => Ok(environment));
      electrumSettings(network);
      when(
        () => electrumServers.store(
          _electrumUrl,
          network: network,
          priority: 5,
          enableSsl: true,
        ),
      ).thenAnswer(
        (_) async => Ok(
          ElectrumEndpoint(
            url: _electrumUrl,
            network: network,
            isCustom: true,
            priority: 5,
          ),
        ),
      );
      when(() => electrumOptions.store(any())).thenAnswer((invocation) async {
        final saved = invocation.positionalArguments.single as ElectrumOptions;
        when(() => electrumOptions.fetch(network: network))
            .thenAnswer((_) async => Ok(saved));
        return const Ok(null);
      });
      when(() => electrumServers.hasCustomOnionServer(network: network))
          .thenAnswer((_) async => const Ok(false));

      expect(
        await privacy.addElectrumServer(url: _electrumUrl, enableSsl: true),
        isA<Ok>(),
      );
      verify(
        () => electrumServers.store(
          _electrumUrl,
          network: network,
          priority: 5,
          enableSsl: true,
        ),
      ).called(1);
      final connectionPolicy = await electrumOptions.fetch(network: network);
      expect(
        connectionPolicy.fold((value) => value.validateDomain, (_) => null),
        isTrue,
      );
    });
  }

  test('maps a failed Electrum probe without exposing its details', () async {
    electrumSettings(_electrumNetwork);
    when(
      () => electrumServers.store(
        _electrumUrl,
        network: _electrumNetwork,
        priority: 5,
        enableSsl: false,
      ),
    ).thenAnswer(
      (_) async => const Err(ElectrumServerUnreachableFailure(_foreignDetail)),
    );

    expectSafeFailure(
      await privacy.addElectrumServer(url: _electrumUrl, enableSsl: false),
      const NetworkPrivacyElectrumFailure(),
    );
    verifyNever(() => electrumOptions.store(any()));
  });

  test('stops before Electrum when the environment cannot be read', () async {
    when(preferences.readActiveEnvironment).thenAnswer(
      (_) async => const Err(PreferencesReadFailure(_foreignDetail)),
    );

    expectSafeFailure(
      await privacy.addElectrumServer(url: _electrumUrl, enableSsl: true),
      const NetworkPrivacyUnexpectedFailure(),
    );
    verifyNever(() => electrumServers.fetch(network: _electrumNetwork));
  });

  test('probes and stores a custom Mempool server on active testnet', () async {
    when(() => mempoolServers.store(any()))
        .thenAnswer((_) async => const Ok(null));

    expect(
      await privacy.setMempoolServer(url: _mempoolHost, enableSsl: true),
      isA<Ok>(),
    );
    final server = verify(() => mempoolServers.store(captureAny()))
        .captured
        .single;
    expect(
      server,
      isA<MempoolServer>()
          .having((server) => server.network, 'network', BitcoinNetwork.testnet)
          .having((server) => server.url, 'url', _mempoolHost)
          .having((server) => server.enableSsl, 'TLS', true)
          .having((server) => server.isCustom, 'custom', true),
    );
  });

  test('maps a failed Mempool probe without exposing its details', () async {
    when(() => mempoolServers.store(any())).thenAnswer(
      (_) async => const Err(MempoolValidationTimeoutFailure(_foreignDetail)),
    );

    expectSafeFailure(
      await privacy.setMempoolServer(url: _mempoolHost, enableSsl: true),
      const NetworkPrivacyMempoolFailure(),
    );
  });

  test('refuses to probe a Mempool server on unsupported regtest', () async {
    when(preferences.readActiveEnvironment)
        .thenAnswer((_) async => const Ok(Environment.regtest));

    expectSafeFailure(
      await privacy.setMempoolServer(url: _mempoolHost, enableSsl: true),
      const NetworkPrivacyMempoolFailure(),
    );
    verifyNever(() => mempoolServers.store(any()));
  });

  test(
    'maps unexpected recoverable exceptions without logging details',
    () async {
      when(() => mempoolServers.store(any()))
          .thenThrow(const FormatException(_foreignDetail));

      expectSafeFailure(
        await privacy.setMempoolServer(url: _mempoolHost, enableSsl: true),
        const NetworkPrivacyUnexpectedFailure(),
      );
    },
  );
}
