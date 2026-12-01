import 'package:flutter_test/flutter_test.dart';
import 'package:mempool/mempool.dart';
import 'package:network/src/mempool_settings/domain/mempool_settings_network.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

void main() {
  for (final (environment, bitcoin, liquid) in [
    (Environment.mainnet, BitcoinNetwork.mainnet, LiquidNetwork.mainnet),
    (Environment.testnet, BitcoinNetwork.testnet, LiquidNetwork.testnet),
  ]) {
    test(
      'resolves the selected chain on the active $environment environment',
      () async {
        for (final (selection, expected) in <(Network, Network)>[
          (BitcoinNetwork.mainnet, bitcoin),
          (LiquidNetwork.mainnet, liquid),
        ]) {
          final result = await withMempoolSettingsNetwork(
            Ok(environment),
            network: selection,
            operation: (network) async => Ok(network),
          );
          expect(
            result,
            isA<Ok<Network, MempoolFailure>>().having(
              (result) => result.value,
              'network',
              expected,
            ),
          );
        }
      },
    );
  }

  for (final (environment, selection, expected)
      in <(Environment, Network, Network)>[
        (Environment.mainnet, BitcoinNetwork.testnet, BitcoinNetwork.testnet),
        (Environment.mainnet, BitcoinNetwork.signet, BitcoinNetwork.signet),
        (Environment.mainnet, BitcoinNetwork.regtest, BitcoinNetwork.regtest),
        (Environment.mainnet, LiquidNetwork.testnet, LiquidNetwork.testnet),
        (Environment.mainnet, LiquidNetwork.regtest, LiquidNetwork.regtest),
        (Environment.testnet, BitcoinNetwork.signet, BitcoinNetwork.signet),
        (Environment.testnet, BitcoinNetwork.regtest, BitcoinNetwork.regtest),
        (Environment.testnet, LiquidNetwork.regtest, LiquidNetwork.regtest),
      ]) {
    test(
      'refuses $selection on the active $environment environment instead of reattributing it',
      () async {
        final result = await withMempoolSettingsNetwork<void>(
          Ok(environment),
          network: selection,
          operation: (_) async => fail('Must stop before the operation'),
        );
        expect(
          result,
          isA<Err<void, MempoolFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<MempoolUnsupportedNetworkFailure>().having(
              (failure) => failure.network,
              'network',
              expected,
            ),
          ),
        );
      },
    );
  }

  for (final selection in <Network>[
    BitcoinNetwork.testnet,
    LiquidNetwork.testnet,
  ]) {
    test(
      'accepts $selection when it matches the active testnet environment',
      () async {
        var operationRan = false;
        final result = await withMempoolSettingsNetwork(
          const Ok(Environment.testnet),
          network: selection,
          operation: (network) async {
            operationRan = true;
            return Ok(network);
          },
        );
        expect(operationRan, isTrue);
        expect(
          result,
          isA<Ok<Network, MempoolFailure>>().having(
            (result) => result.value,
            'network',
            selection,
          ),
        );
      },
    );
  }

  for (final (selection, expected) in <(Network, Network)>[
    (BitcoinNetwork.mainnet, BitcoinNetwork.regtest),
    (LiquidNetwork.mainnet, LiquidNetwork.regtest),
  ]) {
    test('rejects regtest for $selection before any operation', () async {
      final result = await withMempoolSettingsNetwork<void>(
        const Ok(Environment.regtest),
        network: selection,
        operation: (_) async => fail('Must stop before the operation'),
      );
      expect(
        result,
        isA<Err<void, MempoolFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<MempoolUnsupportedNetworkFailure>().having(
            (failure) => failure.network,
            'network',
            expected,
          ),
        ),
      );
    });
  }

  test('a failed environment read stops the settings operation', () async {
    const failure = PreferencesReadFailure();
    final result = await withMempoolSettingsNetwork<void>(
      const Err(failure),
      network: BitcoinNetwork.mainnet,
      operation: (_) async => fail('Must stop before the operation'),
    );
    expect(
      result,
      isA<Err<void, MempoolFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<MempoolUnexpectedFailure>(),
      ),
    );
  });
}
