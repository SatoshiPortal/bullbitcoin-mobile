import 'package:swaps/src/domain/entities/regtest_boltz_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

void main() {
  test('production does not parse or expose the regtest host', () {
    for (final environment in [
      NetworkEnv.mainnet,
      NetworkEnv.testnet,
      NetworkEnv.signet,
    ]) {
      expect(
        RegtestBoltzProfile.forNetwork(environment, host: 'invalid/host'),
        isNull,
      );
    }
  });

  test('regtest keeps Boltz HTTP and websocket on independent ports', () {
    final fixture = RegtestProfile.forNetwork(
      NetworkEnv.regtest,
      host: 'localhost',
      defines: const {},
    );
    if (fixture == null) fail('Missing regtest profile');
    final profile = RegtestBoltzProfile.of(fixture);
    expect(profile.api.toString(), 'http://localhost:9001/v2');
    expect(profile.webSocket.toString(), 'ws://localhost:9004');
    expect(profile.bitcoinExplorer.toString(), 'http://localhost:3000');
    expect(profile.liquidExplorer.toString(), 'http://localhost:3001');
  });

  test('an explicit profile supplies its Boltz and explorer endpoints', () {
    final selected = RegtestProfile.forNetwork(
      NetworkEnv.regtest,
      host: '',
      defines: const {
        'BULL_REGTEST_ELECTRUM_BITCOIN': 'ssl://electrum.example:443',
        'BULL_REGTEST_ELECTRUM_LIQUID': 'ssl://electrum.example:8443',
        'BULL_REGTEST_ESPLORA_BITCOIN': 'https://esplora.example',
        'BULL_REGTEST_ESPLORA_LIQUID': 'https://liquid.example',
        'BULL_REGTEST_BOLTZ_API': 'https://boltz.example/v2',
        'BULL_REGTEST_BOLTZ_WS': 'wss://boltz.example/v2/ws',
        'BULL_REGTEST_RECOVERBULL': 'http://keyserver.onion',
      },
    );
    if (selected == null) fail('Missing regtest profile');
    final profile = RegtestBoltzProfile.of(selected);
    expect(profile.api.toString(), 'https://boltz.example/v2');
    // The stream client appends `/ws` to this base.
    expect(profile.webSocket.toString(), 'wss://boltz.example/v2');
    expect(profile.bitcoinExplorer.toString(), 'https://esplora.example');
    expect(profile.liquidExplorer.toString(), 'https://liquid.example');
  });

  test('the build uses the selected profile or rejects regtest', () {
    if (RegtestProfile.isConfigured) {
      final api = RegtestBoltzProfile.forNetwork(NetworkEnv.regtest)?.api;
      expect(api, RegtestProfile.forNetwork(NetworkEnv.regtest)?.boltzApi);
      const host = String.fromEnvironment('BULL_REGTEST_HOST');
      if (host.isNotEmpty &&
          const String.fromEnvironment('BULL_REGTEST_BOLTZ_API').isEmpty) {
        expect(api?.host, Uri.parse('http://$host').host);
      }
    } else {
      expect(
        () => RegtestBoltzProfile.forNetwork(NetworkEnv.regtest),
        throwsArgumentError,
      );
    }
  });
}
