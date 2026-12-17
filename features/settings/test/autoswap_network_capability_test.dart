import 'package:settings/testing.dart';
import 'package:settings/generated/l10n/settings_localizations_en.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

void main() {
  for (final environment in [
    NetworkEnv.mainnet,
    NetworkEnv.testnet,
    NetworkEnv.regtest,
    NetworkEnv.signet,
    null,
  ]) {
    test('automatic swap settings match support on $environment', () {
      final items = buildSettingsItems(
        localization: SettingsLocalizationsEn(),
        environment: environment,
      );
      final swaps = items.byId(SettingsItemId.swaps);
      expect(
        swaps.keywords.contains('Auto swap'),
        environment == NetworkEnv.mainnet || environment == NetworkEnv.testnet,
      );
      expect(swaps.keywords, contains('Recover a swap'));
      expect(
        swaps.subtitle,
        environment == NetworkEnv.mainnet || environment == NetworkEnv.testnet
            ? 'Auto swap, routing, recovery'
            : 'Routing, recovery',
      );
      if (environment == NetworkEnv.regtest) {
        expect(
          NetworkCapabilities.supports(
            BitcoinNetwork.regtest,
            NetworkCapability.swaps,
          ),
          isTrue,
        );
        expect(
          NetworkCapabilities.supports(
            LiquidNetwork.regtest,
            NetworkCapability.swaps,
          ),
          isTrue,
        );
      }
    });
  }
}
