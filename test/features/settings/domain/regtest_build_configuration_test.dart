import 'package:bull_ui/app_theme.dart';
import 'package:preferences/preferences.dart';
import 'package:settings/testing.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bull_ui/bull_ui.dart' show BullPickerChip;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mocktail/mocktail.dart';
import 'package:electrum/setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

class _Settings extends Mock implements SettingsCubit {}

const _explicit = {
  'BULL_REGTEST_ELECTRUM_BITCOIN': 'ssl://electrum.example:443',
  'BULL_REGTEST_ELECTRUM_LIQUID': 'ssl://electrum.example:8443',
  'BULL_REGTEST_ESPLORA_BITCOIN': 'https://esplora.example',
  'BULL_REGTEST_ESPLORA_LIQUID': 'https://liquid.example',
  'BULL_REGTEST_BOLTZ_API': 'https://boltz.example/v2',
  'BULL_REGTEST_BOLTZ_WS': 'wss://boltz.example/v2/ws',
  'BULL_REGTEST_RECOVERBULL': 'http://keyserver.onion',
};

void main() {
  for (final configured in [false, true]) {
    testWidgets(
      'regtest network choice follows the supplied profile ($configured)',
      (tester) async {
        final settings = _Settings();
        when(() => settings.state).thenReturn(
          const SettingsState(
            storedSettings: SettingsEntity(
              environment: Environment.mainnet,
              bitcoinUnit: BitcoinUnit.sats,
              currencyCode: 'CAD',
              isSuperuser: true,
              isDevModeEnabled: true,
            ),
          ),
        );
        when(() => settings.stream)
            .thenAnswer((_) => const Stream<SettingsState>.empty());
        await tester.pumpWidget(
          BlocProvider<SettingsCubit>.value(
            value: settings,
            child: MaterialApp(
              theme: AppTheme.themeData(AppThemeType.light),
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: TestnetModeSwitch(
                  regtestProfileResolver: () => configured
                      ? RegtestProfile.forRegtest(
                          host: 'stack',
                          defines: const {},
                        )
                      : null,
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final chip = tester.widget<BullPickerChip<Environment>>(
          find.byType(BullPickerChip<Environment>),
        );
        expect(
          chip.items.any((item) => item.value == Environment.regtest),
          configured,
        );
        expect(
          chip.items.any((item) => item.value == Environment.mainnet),
          isTrue,
        );
        expect(
          chip.items.any((item) => item.value == Environment.testnet),
          isTrue,
        );
      },
    );
  }

  test('an empty host selects the built-in Electrum servers', () {
    final builtIn = RegtestProfile.forRegtest(host: '', defines: const {});
    final electrum = RegtestElectrumProfile(host: '');
    expect(electrum.bitcoin, builtIn.electrumBitcoin.toString());
    expect(electrum.liquid, builtIn.electrumLiquid.toString());
  });

  for (final host in [
    ' localhost',
    'local host',
    'http://localhost',
    'localhost:9001',
    'user@localhost',
    'localhost/path',
    'localhost?query',
  ]) {
    test(
      'invalid regtest host refuses shared and Electrum profiles: $host',
      () {
        expect(
          () => RegtestProfile.forNetwork(NetworkEnv.regtest, host: host),
          throwsArgumentError,
        );
        expect(() => RegtestElectrumProfile(host: host), throwsFormatException);
      },
    );
  }

  test('regtest services follow the supplied profile', () {
    final profile = RegtestProfile.forRegtest(host: '', defines: _explicit);
    final electrum = RegtestElectrumProfile.of(profile);
    expect(electrum.bitcoin, profile.electrumBitcoin.toString());
    expect(electrum.liquid, profile.electrumLiquid.toString());
    expect(RegtestProfile.forNetwork(NetworkEnv.mainnet), isNull);
    expect(RegtestProfile.forNetwork(NetworkEnv.testnet), isNull);
    final local = RegtestProfile.forNetwork(
      NetworkEnv.regtest,
      host: 'stack.example',
      defines: const {},
    );
    expect(local?.host, 'stack.example');
    expect(local?.electrumBitcoin.toString(), startsWith('tcp://'));
  });

  test('Electrum follows the selected regtest stack', () {
    final local = RegtestElectrumProfile(host: 'stack.example');
    expect(local.endpoint(isLiquid: false), 'tcp://stack.example:50000');
    expect(local.endpoint(isLiquid: true), 'tcp://stack.example:50001');
    expect(
      RegtestElectrumProfile(host: '[::1]').endpoint(isLiquid: false),
      'tcp://[::1]:50000',
    );
    final profile = RegtestProfile.forNetwork(
      NetworkEnv.regtest,
      host: '',
      defines: _explicit,
    );
    if (profile == null) fail('Missing regtest profile');
    final explicit = RegtestElectrumProfile.of(profile);
    expect(explicit.endpoint(isLiquid: false), 'ssl://electrum.example:443');
    expect(explicit.endpoint(isLiquid: true), 'ssl://electrum.example:8443');
  });
}
