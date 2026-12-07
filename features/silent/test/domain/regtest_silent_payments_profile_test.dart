import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/regtest_silent_payments_profile.dart';

void main() {
  test('uses the local fixture ports for localhost', () {
    final profile = RegtestSilentPaymentsProfile.forNetwork(
      NetworkEnv.regtest,
      host: 'localhost',
    );

    expect(profile?.blindbitUrl, 'http://localhost:8000');
    expect(profile?.electrumUrl, 'tcp://localhost:50000');
  });

  test('uses the custom host for both backends', () {
    final profile = RegtestSilentPaymentsProfile.forNetwork(
      NetworkEnv.regtest,
      host: 'stack.example',
    );

    expect(profile?.blindbitUrl, 'http://stack.example:8000');
    expect(profile?.electrumUrl, 'tcp://stack.example:50000');
  });

  test('brackets the IPv6 host in both URLs', () {
    final profile = RegtestSilentPaymentsProfile.forNetwork(
      NetworkEnv.regtest,
      host: '[::1]',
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
        RegtestSilentPaymentsProfile.forNetwork(network, host: 'localhost'),
        isNull,
      );
    });
  }

  test('returns null for a malformed local host', () {
    expect(
      RegtestSilentPaymentsProfile.forNetwork(
        NetworkEnv.regtest,
        host: 'invalid/host',
      ),
      isNull,
    );
  });

  test('returns null for a complete hosted stack', () {
    expect(
      RegtestSilentPaymentsProfile.forNetwork(
        NetworkEnv.regtest,
        host: '',
        hosted: const RegtestHostedDefines(
          electrumBitcoin: 'ssl://electrum.example:443',
          electrumLiquid: 'ssl://electrum.example:8443',
          esploraBitcoin: 'https://esplora.example',
          esploraLiquid: 'https://liquid.example',
          boltzApi: 'https://boltz.example/v2',
          boltzWebSocket: 'wss://boltz.example/v2/ws',
          recoverBull: 'https://recover.example',
        ),
      ),
      isNull,
    );
  });

  test('returns null without a local or hosted define', () {
    expect(
      RegtestSilentPaymentsProfile.forNetwork(
        NetworkEnv.regtest,
        host: '',
        hosted: const RegtestHostedDefines(
          electrumBitcoin: '',
          electrumLiquid: '',
          esploraBitcoin: '',
          esploraLiquid: '',
          boltzApi: '',
          boltzWebSocket: '',
          recoverBull: '',
        ),
      ),
      isNull,
    );
  });
}
