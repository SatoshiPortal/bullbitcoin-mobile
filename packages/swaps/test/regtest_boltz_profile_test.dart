import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/src/domain/boltz_endpoints.dart';
import 'package:swaps/src/domain/entities/regtest_boltz_profile.dart';
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/domain/entities/swap_server.dart';

void main() {
  test('production does not parse or expose the regtest host', () {
    for (final environment in [
      NetworkEnv.mainnet,
      NetworkEnv.testnet,
      NetworkEnv.signet,
    ]) {
      expect(
        RegtestBoltzProfile.forNetwork(
          environment,
          resolveProfile: () => fail('Non-regtest must not resolve regtest'),
        ),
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

  test('regtest uses the supplied profile and is absent without one', () {
    final selected = RegtestProfile.forRegtest(
      host: 'stack',
      defines: const {},
    );
    expect(
      RegtestBoltzProfile.forNetwork(
        NetworkEnv.regtest,
        resolveProfile: () => selected,
      )?.api,
      selected.boltzApi,
    );
    expect(
      RegtestBoltzProfile.forNetwork(
        NetworkEnv.regtest,
        resolveProfile: () => null,
      ),
      isNull,
    );
  });

  test('both engines resolve Regtest endpoints without reading public server settings', () async {
    final selected = RegtestProfile.forRegtest(
      host: 'stack',
      defines: const {
        'BULL_REGTEST_BOLTZ_API': 'https://api.example/v2',
        'BULL_REGTEST_BOLTZ_WS': 'wss://socket.example/v2/ws',
        'BULL_REGTEST_ESPLORA_BITCOIN': 'https://bitcoin.example',
        'BULL_REGTEST_ESPLORA_LIQUID': 'https://liquid.example',
      },
    );
    final (:server, :profile) = await resolveBoltzEndpoints(
      NetworkEnv.regtest,
      readServer: ({required isTestnet}) async =>
          fail('Regtest must not read a public-network server setting'),
      resolveRegtestProfile: () => selected,
    );
    expect(server, RegtestBoltzProfile.of(selected).server);
    expect(profile?.api, selected.boltzApi);
    expect(profile?.webSocket, selected.boltzWebSocket);
    expect(profile?.bitcoinExplorer, selected.esploraBitcoin);
    expect(profile?.liquidExplorer, selected.esploraLiquid);
  });

  for (final environment in [NetworkEnv.mainnet, NetworkEnv.testnet]) {
    test('${environment.name} reads only its own server settings', () async {
      final (:server, :profile) = await resolveBoltzEndpoints(
        environment,
        readServer: ({required isTestnet}) async {
          expect(isTestnet, environment == NetworkEnv.testnet);
          return SwapServer.defaultFor(isTestnet: isTestnet);
        },
        resolveRegtestProfile: () =>
            fail('A public network must not load Regtest'),
      );
      expect(
        server,
        SwapServer.defaultFor(isTestnet: environment == NetworkEnv.testnet),
      );
      expect(profile, isNull);
    });
  }

  test('Signet is refused without resolving any server', () async {
    await expectLater(
      resolveBoltzEndpoints(
        NetworkEnv.signet,
        readServer: ({required isTestnet}) async =>
            fail('Signet must not read another network’s server setting'),
        resolveRegtestProfile: () => fail('Signet must not load Regtest'),
      ),
      throwsA(isA<SwapsUnsupportedNetworkFailure>()),
    );
  });
}
