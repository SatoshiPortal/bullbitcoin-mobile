import 'package:bull_recoverbull/src/data/passkey_availability.dart';
import 'package:primitives/primitives.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool available({
    bool debug = true,
    bool android = true,
    bool web = false,
    String rpId = 'passkey-demo.ethicnology.com',
    BitcoinNetwork? network = BitcoinNetwork.regtest,
  }) => passkeysAvailableForBuild(
    debug: debug,
    android: android,
    web: web,
    rpId: rpId,
    network: network,
  );

  test('allows a configured Android debug build on Regtest only', () {
    expect(available(), isTrue);
    for (final denied in [
      available(debug: false),
      available(android: false),
      available(web: true),
      available(rpId: ''),
      available(network: null),
      available(network: BitcoinNetwork.mainnet),
      available(network: BitcoinNetwork.testnet),
    ]) {
      expect(denied, isFalse);
    }
  });
}
