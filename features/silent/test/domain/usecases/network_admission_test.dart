import '../../sp_fakes.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_feature_gate_usecase.dart';
import 'package:primitives/primitives.dart';

class SettingsMock extends Mock implements Preferences {}

void main() {
  test(
    'Regtest SP admission requires flags and matching live config',
    () async {
      final settings = SettingsMock();
      var current = const SettingsEntity(
        environment: Environment.regtest,
        bitcoinUnit: BitcoinUnit.sats,
        currencyCode: 'CAD',
        isSuperuser: true,
        isDevModeEnabled: true,
      );
      when(() => settings.fetch()).thenAnswer((_) async => Ok(current));
      final config = FakeSpBackendConfigRepository();
      final gate = GetSpFeatureGateUsecase(
        settingsRepository: settings,
        configRepository: config,
      );

      expect(await gate.execute(allowUnconfigured: true), isTrue);
      expect(await gate.execute(), isFalse);
      expect(
        await gate.checkLinkGate(BitcoinNetwork.regtest),
        isA<Ok<bool, SilentFailure>>().having(
          (result) => result.value,
          'enabled',
          true,
        ),
      );
      expect(await gate.checkLinkGate(BitcoinNetwork.testnet), isA<Err>());
      expect(await gate.checkLinkGate(BitcoinNetwork.signet), isA<Err>());

      await config.save(spBackendConfig(network: BitcoinNetwork.testnet));
      expect(await gate.execute(allowUnconfigured: true), isFalse);
      await config.save(spBackendConfig(network: BitcoinNetwork.regtest));
      expect(await gate.execute(), isTrue);

      for (final (superuser, devMode) in [(false, true), (true, false)]) {
        current = current.copyWith(
          isSuperuser: superuser,
          isDevModeEnabled: devMode,
        );
        expect(await gate.execute(), isFalse);
        expect(
          await gate.checkLinkGate(BitcoinNetwork.regtest),
          isA<Ok<bool, SilentFailure>>().having(
            (result) => result.value,
            'enabled',
            false,
          ),
        );
      }
    },
  );
}
