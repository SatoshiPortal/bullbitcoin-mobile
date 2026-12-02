import 'package:primitives/primitives.dart'
    show BitcoinNetwork, BitcoinUnit, Ok;

import '../../sp_fakes.dart';

import 'package:preferences/preferences.dart';
import 'package:silent/src/domain/usecases/get_sp_feature_gate_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockSettingsRepository extends Mock implements Preferences {}

SettingsEntity _settings({bool? isSuperuser, bool? isDevModeEnabled}) =>
    const SettingsEntity(
      environment: Environment.mainnet,
      bitcoinUnit: BitcoinUnit.sats,
      currencyCode: 'CAD',
      isSuperuser: null,
    ).copyWith(isSuperuser: isSuperuser, isDevModeEnabled: isDevModeEnabled);

void main() {
  late _MockSettingsRepository settingsRepo;
  late GetSpFeatureGateUsecase usecase;

  setUp(() async {
    settingsRepo = _MockSettingsRepository();
    final config = FakeSpBackendConfigRepository();
    await config.save(spBackendConfig(network: BitcoinNetwork.mainnet));
    usecase = GetSpFeatureGateUsecase(
      settingsRepository: settingsRepo,
      configRepository: config,
    );
  });

  Future<bool> gateWith({bool? isSuperuser, bool? isDevModeEnabled}) {
    when(() => settingsRepo.fetch()).thenAnswer(
      (_) async => Ok(
        _settings(isSuperuser: isSuperuser, isDevModeEnabled: isDevModeEnabled),
      ),
    );
    return usecase.execute();
  }

  group('GetSpFeatureGateUsecase', () {
    // Silent Payments is for everyone: superuser and developer mode, set or
    // not, never close the gate on a supported network.
    for (final superuser in [true, false, null]) {
      for (final devMode in [true, false, null]) {
        test(
          'enabled with superuser $superuser and dev mode $devMode',
          () async {
            expect(
              await gateWith(isSuperuser: superuser, isDevModeEnabled: devMode),
              isTrue,
            );
          },
        );
      }
    }
  });
}
