import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/regtest_silent_payments_profile.dart';

RegtestProfile? _fixture(String host) => RegtestProfile.forNetwork(
  NetworkEnv.regtest,
  host: host,
  defines: const {},
);

void main() {
  test('uses the local fixture ports for localhost', () {
    final profile = RegtestSilentPaymentsProfile.forNetwork(
      NetworkEnv.regtest,
      resolveProfile: () => _fixture('localhost'),
    );

    expect(profile?.blindbitUrl, 'http://localhost:8000');
    expect(profile?.electrumUrl, 'tcp://localhost:50000');
  });

  test('uses the custom host for both backends', () {
    final profile = RegtestSilentPaymentsProfile.forNetwork(
      NetworkEnv.regtest,
      resolveProfile: () => _fixture('stack.example'),
    );

    expect(profile?.blindbitUrl, 'http://stack.example:8000');
    expect(profile?.electrumUrl, 'tcp://stack.example:50000');
  });

  test('brackets the IPv6 host in both URLs', () {
    final profile = RegtestSilentPaymentsProfile.forNetwork(
      NetworkEnv.regtest,
      resolveProfile: () => _fixture('[::1]'),
    );

    expect(profile?.blindbitUrl, 'http://[::1]:8000');
    expect(profile?.electrumUrl, 'tcp://[::1]:50000');
  });

  for (final network in [
    NetworkEnv.mainnet,
    NetworkEnv.testnet,
    NetworkEnv.signet,
  ]) {
    test('returns null for $network even with a local host', () {
      expect(
        RegtestSilentPaymentsProfile.forNetwork(
          network,
          resolveProfile: () => _fixture('localhost'),
        ),
        isNull,
      );
    });
  }

  test('returns null for a malformed local host', () {
    expect(
      RegtestSilentPaymentsProfile.forNetwork(
        NetworkEnv.regtest,
        resolveProfile: () => _fixture('invalid/host'),
      ),
      isNull,
    );
  });

  test('returns null for explicit services without Blindbit', () {
    expect(
      RegtestSilentPaymentsProfile.forNetwork(
        NetworkEnv.regtest,
        resolveProfile: () => RegtestProfile.forNetwork(
          NetworkEnv.regtest,
          host: '',
          defines: const {
            'BULL_REGTEST_ELECTRUM_BITCOIN': 'ssl://electrum.example:443',
            'BULL_REGTEST_ELECTRUM_LIQUID': 'ssl://electrum.example:8443',
            'BULL_REGTEST_ESPLORA_BITCOIN': 'https://esplora.example',
            'BULL_REGTEST_ESPLORA_LIQUID': 'https://liquid.example',
            'BULL_REGTEST_BOLTZ_API': 'https://boltz.example/v2',
            'BULL_REGTEST_BOLTZ_WS': 'wss://boltz.example/v2/ws',
            'BULL_REGTEST_RECOVERBULL': 'https://recover.example',
          },
        ),
      ),
      isNull,
    );
  });

  test('uses the built-in regtest without any configuration', () {
    final profile = RegtestSilentPaymentsProfile.forNetwork(
      NetworkEnv.regtest,
      resolveProfile: () => _fixture(''),
    );
    expect(profile?.blindbitUrl, 'https://blindbit.regtest.bull-wallet.com');
    expect(
      profile?.electrumUrl,
      'ssl://electrum-btc.regtest.bull-wallet.com:50002',
    );
  });

  test('uses the explicit Electrum URL with the local Blindbit fixture', () {
    final profile = RegtestSilentPaymentsProfile.forNetwork(
      NetworkEnv.regtest,
      resolveProfile: () => RegtestProfile.forNetwork(
        NetworkEnv.regtest,
        host: 'stack.example',
        defines: const {
          'BULL_REGTEST_ELECTRUM_BITCOIN': 'ssl://electrum.example:443',
        },
      ),
    );
    expect(profile?.blindbitUrl, 'http://stack.example:8000');
    expect(profile?.electrumUrl, 'ssl://electrum.example:443');
  });
}
