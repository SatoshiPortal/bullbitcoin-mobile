import 'package:bb_mobile/network_banner.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_tor/tor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:preferences/testing.dart';
import 'package:primitives/primitives.dart';
import 'package:settings/setup.dart';

class _Preferences extends Mock implements Preferences {}

class _PreferencesDao extends Mock implements PreferencesDao {}

class _Tor extends Mock implements Tor {}

class _EmbeddedTor extends Mock implements EmbeddedTor {}

void main() {
  for (final production in [Environment.mainnet, Environment.testnet]) {
    for (final startsOnRegtest in [false, true]) {
      final initial = startsOnRegtest ? Environment.regtest : production;
      final target = startsOnRegtest ? production : Environment.regtest;
      testWidgets(
        '$initial to $target switches the one RecoverBull runtime without relaunch',
        (tester) async {
          var selected = SettingsEntity(
            environment: initial,
            bitcoinUnit: BitcoinUnit.btc,
            currencyCode: 'USD',
            isSuperuser: true,
            isDevModeEnabled: true,
          );
          final preferences = _Preferences();
          final tor = _Tor();
          final services = GetIt.asNewInstance();
          when(preferences.fetch).thenAnswer((_) async => Ok(selected));
          when(() => tor.embedded).thenReturn(_EmbeddedTor());
          services.registerSingleton<Preferences>(preferences);
          services.registerSingleton<RecoverBullPreferences>(
            PreferencesTesting.fromDao(_PreferencesDao()).recoverBull,
          );
          services.registerSingleton<Tor>(tor);
          addTearDown(services.reset);

          // One settings adapter serves every network: no storage path is
          // captured, so the switch below needs no relaunch.
          await SettingsRecoverBullBindings.setup(
            services,
            regtestProfileResolver: () => RegtestProfile.forNetwork(
              NetworkEnv.regtest,
              host: 'stack.example',
              defines: const {},
            ),
          );
          final environment = services<RecoverBullEnvironmentPort>();
          expect(
            identical(environment, services<RecoverBullRoutePort>()),
            isTrue,
          );
          expect(
            await environment.currentNetwork(),
            isA<Ok<BitcoinNetwork, RecoverBullFailure>>().having(
              (result) => result.value.name,
              'initial network',
              initial.name,
            ),
          );

          Future<void> pumpSelected() => tester.pumpWidget(
            AppliedNetworkBuilder(
              selected: selected.environment.networkEnv,
              builder: (context, applied) => MaterialApp(
                debugShowCheckedModeBanner: false,
                builder: (context, child) => networkBanner(
                  context: context,
                  network: applied,
                  beta: true,
                  child: child ?? const SizedBox.shrink(),
                ),
                home: const Scaffold(),
              ),
            ),
          );
          await pumpSelected();
          selected = selected.copyWith(environment: target);
          await pumpSelected();

          expect(
            await environment.currentNetwork(),
            isA<Ok<BitcoinNetwork, RecoverBullFailure>>().having(
              (result) => result.value.name,
              'network after the switch',
              target.name,
            ),
          );
          // The app banner follows the same live selection as the runtime.
          expect(
            tester.widget<Banner>(find.byType(Banner)).message,
            target == Environment.mainnet
                ? 'BETA'
                : target == Environment.testnet
                ? 'SHRINCSNET'
                : target.name.toUpperCase(),
          );
        },
      );
    }
  }
}
