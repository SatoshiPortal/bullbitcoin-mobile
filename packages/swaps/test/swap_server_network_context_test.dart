import 'package:preferences/preferences.dart' as settings;
import 'package:swaps/src/swap_engine_switcher.dart';
import 'package:swaps/swaps.dart'
    show SwapServer, SwapStore, SwapsFailure, SwapsUnsupportedNetworkFailure;
import 'package:swaps/src/domain/swap_server_setting_repository.dart';
import 'package:swaps/src/domain/swap_server_control.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

class _Settings extends Mock implements settings.Preferences {}

class _Servers extends Mock implements SwapServerSettingRepository {}

class _Switcher extends Mock implements SwapEngineSwitcher {}

class _Store extends Mock implements SwapStore {}

void main() {
  for (final (environment, host, api, expected) in [
    (settings.Environment.mainnet, null, null, SwapServer.mainnetDefault.host),
    (settings.Environment.testnet, null, null, SwapServer.mainnetDefault.host),
    (settings.Environment.regtest, null, null, null),
    (settings.Environment.regtest, '[::1]', null, 'http://[::1]:9001/v2'),
    (settings.Environment.regtest, 'stack', null, 'http://stack:9001/v2'),
    (
      settings.Environment.regtest,
      'stack.example',
      null,
      'http://stack.example:9001/v2',
    ),
    (
      settings.Environment.regtest,
      'stack',
      'https://[::1]:9443',
      '[::1]:9443/v2',
    ),
    (
      settings.Environment.regtest,
      'stack.example',
      'https://stack.example:9443/v2',
      'stack.example:9443/v2',
    ),
  ]) {
    test(
      'swap server result preserves exact context ${environment.name} $host $api',
      () async {
        final preferences = _Settings();
        final servers = _Servers();
        when(preferences.fetch).thenAnswer(
          (_) async => Ok(
            settings.SettingsEntity(
              environment: environment,
              bitcoinUnit: BitcoinUnit.sats,
              currencyCode: 'CAD',
            ),
          ),
        );
        when(() => servers.fetch(isTestnet: any(named: 'isTestnet')))
            .thenAnswer((_) async => SwapServer.mainnetDefault);
        final result = await SwapServerControl(
          swapServerSettingRepository: servers,
          settingsRepository: preferences,
          swapEngineSwitcher: _Switcher(),
          swapStore: _Store(),
          regtestProfileResolver: () => host == null
              ? null
              : RegtestProfile.forRegtest(
                  host: host,
                  defines: {'BULL_REGTEST_BOLTZ_API': ?api},
                ),
        ).readServer();
        if (expected == null) {
          expect(
            result,
            isA<Err>().having(
              (result) => result.failure,
              'failure',
              isA<SwapsUnsupportedNetworkFailure>(),
            ),
          );
          verifyZeroInteractions(servers);
          return;
        }
        expect(
          result,
          isA<Ok<({SwapServer server, NetworkEnv environment}), SwapsFailure>>()
              .having(
                (result) => result.value.environment,
                'environment',
                environment.networkEnv,
              )
              .having((result) => result.value.server.host, 'server', expected),
        );
        if (environment == settings.Environment.regtest) {
          verifyZeroInteractions(servers);
        }
      },
    );
  }
}
