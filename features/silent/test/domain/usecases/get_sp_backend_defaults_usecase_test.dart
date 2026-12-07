import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_backend_defaults.dart';
import 'package:silent/src/domain/regtest_silent_payments_profile.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_backend_defaults_usecase.dart';

import '../../sp_fakes.dart';

void main() {
  late FakeSpBackendProbe probe;
  late GetSpBackendDefaultsUsecase usecase;

  setUp(() {
    probe = FakeSpBackendProbe();
    usecase = GetSpBackendDefaultsUsecase(
      probe: probe,
      resolveRegtestProfile: () => null,
    );
  });

  Future<SpBackendDefaults> defaultsFor(BitcoinNetwork network) async {
    final result = await usecase.execute(network);
    return (result as Ok<SpBackendDefaults, SilentFailure>).value;
  }

  group('static networks', () {
    test('does not resolve the regtest profile', () async {
      var resolverCalls = 0;
      usecase = GetSpBackendDefaultsUsecase(
        probe: probe,
        resolveRegtestProfile: () {
          resolverCalls++;
          return null;
        },
      );

      await defaultsFor(BitcoinNetwork.mainnet);

      expect(resolverCalls, 0);
      expect(probe.fetchRegtestDefaultsCalls, 0);
    });

    test('mainnet resolves to the mainnet endpoints', () async {
      final defaults = await defaultsFor(BitcoinNetwork.mainnet);

      expect(defaults.blindbitUrl, 'https://blindbit.bullbitcoin.com');
      expect(defaults.electrumUrl, 'ssl://electrum.bullbitcoin.com:50002');
      expect(probe.fetchRegtestDefaultsCalls, 0);
    });

    test('signet resolves to the signet endpoints', () async {
      final defaults = await defaultsFor(BitcoinNetwork.signet);

      expect(defaults.blindbitUrl, 'https://blindbit-signet.bullbitcoin.com');
      expect(
        defaults.electrumUrl,
        'ssl://electrum-signet.bullbitcoin.com:50002',
      );
      expect(probe.fetchRegtestDefaultsCalls, 0);
    });

    test('testnet resolves to the testnet endpoints', () async {
      final defaults = await defaultsFor(BitcoinNetwork.testnet);

      expect(defaults.blindbitUrl, 'https://blindbit-testnet.bullbitcoin.com');
      expect(
        defaults.electrumUrl,
        'ssl://electrum-testnet.bullbitcoin.com:50002',
      );
      expect(probe.fetchRegtestDefaultsCalls, 0);
    });
  });

  group('regtest', () {
    test('uses the local profile without calling the probe', () async {
      usecase = GetSpBackendDefaultsUsecase(
        probe: probe,
        resolveRegtestProfile: () => RegtestSilentPaymentsProfile.forNetwork(
          NetworkEnv.regtest,
          resolveProfile: () => RegtestProfile.forNetwork(
            NetworkEnv.regtest,
            host: 'stack.example',
            defines: const {},
          ),
        ),
      );

      final defaults = await defaultsFor(BitcoinNetwork.regtest);

      expect(defaults.blindbitUrl, 'http://stack.example:8000');
      expect(defaults.electrumUrl, 'tcp://stack.example:50000');
      expect(probe.fetchRegtestDefaultsCalls, 0);
    });

    test(
      'reads regtest infra through the probe without a local profile',
      () async {
        probe.regtestDefaults = const Ok(
          SpBackendDefaults(
            blindbitUrl: 'http://127.0.0.1:8000',
            electrumUrl: 'tcp://127.0.0.1:50001',
          ),
        );

        final defaults = await defaultsFor(BitcoinNetwork.regtest);

        expect(defaults.blindbitUrl, 'http://127.0.0.1:8000');
        expect(defaults.electrumUrl, 'tcp://127.0.0.1:50001');
        expect(probe.fetchRegtestDefaultsCalls, 1);
      },
    );

    test('forwards the probe failure instead of falling back', () async {
      probe.regtestDefaults = const Err(
        SilentBackendUnreachable('regtest infra down'),
      );

      final result = await usecase.execute(BitcoinNetwork.regtest);

      final failure = (result as Err<SpBackendDefaults, SilentFailure>).failure;
      expect(failure, isA<SilentBackendUnreachable>());
      expect(failure.logMessage, 'regtest infra down');
    });
  });
}
